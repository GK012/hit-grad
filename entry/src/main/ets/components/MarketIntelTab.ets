/**
 * MarketIntelTab.ets — 底部导航栏「情报」三专栏主看板。
 *
 * 三大独立专栏：
 *  1. 「AI 实时」：校内公开网 + 校外全网热榜 + 科技社区 RSS 多源并发实时抓取，支持零 Key 看实时流与一键 AI 深度精编；
 *  2. 「哈工大就业」：直连哈工大就业网（job.hit.edu.cn）与今日哈工大招聘/实习栏目，默认力学/机械研究生筛选，支持自定义专业关键词与专场宣讲日程；
 *  3. 「校园吃瓜」：公开社区（B站/CSDN/掘金）中涉及哈工大的吐槽、导师科研、实习避雷、生活动态与异地研究院/联培舆论实时汇总（仅供参考）。
 */
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  DEFAULT_JOB_MAJORS,
  getMarketCategoryMeta,
  GOSSIP_FILTER_CODES,
  HitJobItem,
  JOB_MAJOR_PRESETS,
  MARKET_AI_PRESETS,
  MarketAiConfig,
  MarketAiPreset,
  MarketCategoryMeta,
  MarketFeedMeta,
  MarketIntelItem,
  REALTIME_FILTER_CODES
} from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import { DATA_REVISION_KEY, GradTheme, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { MarketIntelService, MarketParseResult } from '../feature/market/MarketIntelService';
import { JobFetchReport, PublicFeedFetcher, RealtimeFetchReport } from '../feature/market/PublicFeedFetcher';

const SAMPLE_PASTE_TEXT: string =
  '【联培动态】有同学分享了哈工大郑州研究院和苏州研究院的宿舍与补助情况，大家选联培基地前建议先问清课题组安排。\n' +
  '【实习避雷】某车企结构仿真暑期实习反馈加班较多但转正率不错，力学/机械方向需要熟悉 Abaqus 或 Ansys。\n' +
  '【校园生活】一校区学苑楼二楼新窗口排队较长，建议下课错峰去吃。';

@Component
export struct MarketIntelTab {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(DATA_REVISION_KEY) @Watch('onDataChanged') dataRevision: number = 0;

  @State config: MarketAiConfig = new MarketAiConfig();
  /** realtime | jobs | gossip */
  @State activeChannel: string = 'realtime';

  // 专栏 1：AI 实时信息
  @State realtimeItems: MarketIntelItem[] = [];
  @State realtimeMeta: MarketFeedMeta = new MarketFeedMeta();
  @State realtimeFilter: string = 'all';
  @State realtimeSearch: string = '';

  // 专栏 2：哈工大研究生就业
  @State jobItems: HitJobItem[] = [];
  @State jobMeta: MarketFeedMeta = new MarketFeedMeta();
  /** all | recruit | talk | notice | fav */
  @State jobKindFilter: string = 'all';
  @State jobMatchedOnly: boolean = false;
  @State customMajorInput: string = '';
  @State jobSearch: string = '';

  // 专栏 3：校园吃瓜（哈工大吐槽/导师/舆情/实习避雷/研究院联培）
  @State gossipItems: MarketIntelItem[] = [];
  @State gossipMeta: MarketFeedMeta = new MarketFeedMeta();
  @State gossipFilter: string = 'all';
  @State gossipQueryInput: string = '';

  // 通用异步状态
  @State busyFetching: boolean = false;
  @State busyAi: boolean = false;
  @State statusMessage: string = '';

  // 外置快捷 AI Key + Model ID 卡片
  @State hideQuickKeyCard: boolean = false;
  @State quickPresetIndex: number = 0;
  @State quickModel: string = 'deepseek-chat';
  @State quickApiKey: string = '';

  // 粘贴总结弹窗
  @State showPasteModal: boolean = false;
  @State pasteSourceName: string = '社群 / 帖子粘贴';
  @State pasteRawText: string = '';

  // 情报详情弹窗
  @State selectedItem: MarketIntelItem | undefined = undefined;

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    await this.reloadAll();
    if (this.realtimeItems.length === 0) {
      void this.refreshRealtimeRaw(true);
    }
  }

  private onDataChanged(): void {
    void this.reloadAll();
  }

  private async reloadAll(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    this.config = await store.loadMarketConfig();
    this.realtimeItems = await store.loadMarketItems();
    this.realtimeMeta = await store.loadMarketMeta();
    this.jobItems = await store.loadJobItems();
    this.jobMeta = await store.loadJobMeta();
    this.gossipItems = await store.loadGossipItems();
    this.gossipMeta = await store.loadGossipMeta();

    this.quickModel = this.config.model;
    for (let i: number = 0; i < MARKET_AI_PRESETS.length; i++) {
      if (MARKET_AI_PRESETS[i].baseUrl === this.config.baseUrl) {
        this.quickPresetIndex = i;
        break;
      }
    }
  }

  private openPage(url: string, params?: Record<string, string>): void {
    this.getUIContext().getRouter().pushUrl({ url: url, params: params });
  }

  private showToast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  private switchChannel(next: string): void {
    if (this.activeChannel === next) {
      return;
    }
    this.activeChannel = next;
    this.statusMessage = '';
    if (next === 'realtime' && this.realtimeItems.length === 0) {
      void this.refreshRealtimeRaw(true);
    } else if (next === 'jobs' && this.jobItems.length === 0) {
      void this.refreshJobs(true);
    } else if (next === 'gossip' && this.gossipItems.length === 0) {
      void this.refreshGossip('', true);
    }
  }

  // ==================== 外置 Model ID + API Key 快捷保存 ====================

  private async saveQuickAiConfig(): Promise<void> {
    const key: string = this.quickApiKey.trim();
    const model: string = this.quickModel.trim();
    if (model.length === 0) {
      this.showToast('请填写模型 ID（Model ID）');
      return;
    }
    if (key.length < 6) {
      this.showToast('请先粘贴你的 API Key');
      return;
    }
    const preset: MarketAiPreset = MARKET_AI_PRESETS[this.quickPresetIndex] ?? MARKET_AI_PRESETS[0];
    const cfg: MarketAiConfig = await GradStorage.getInstance().loadMarketConfig();
    cfg.baseUrl = preset.baseUrl;
    cfg.model = model;
    cfg.apiKey = key;
    await GradStorage.getInstance().saveMarketConfig(cfg);
    this.config = cfg;
    this.quickApiKey = '';
    this.showToast('已保存 ' + preset.name + '（' + model + '）');
    if (this.activeChannel === 'realtime') {
      await this.summarizeRealtimeWithAi();
    } else if (this.activeChannel === 'jobs') {
      await this.summarizeJobsWithAi();
    } else {
      await this.summarizeGossipWithAi();
    }
  }

  // ==================== 专栏 1：AI 实时信息逻辑 ====================

  private async refreshRealtimeRaw(silent: boolean = false): Promise<void> {
    if (this.busyFetching) {
      return;
    }
    this.busyFetching = true;
    this.statusMessage = '正在并发拉取校内 + 校外多公开源最新动态…';
    try {
      if (this.config.hasFeedUrl()) {
        const res: MarketParseResult = await MarketIntelService.fetchFeedFromUrl(this.config);
        const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.realtimeItems, res.items);
        const meta: MarketFeedMeta = new MarketFeedMeta();
        meta.digestSummary = res.digestSummary;
        meta.updatedAt = Date.now();
        meta.sourceLabel = res.sourceLabel || '自定义订阅源';
        meta.totalFetched = res.items.length;
        await GradStorage.getInstance().saveMarketItems(merged);
        await GradStorage.getInstance().saveMarketMeta(meta);
        await this.reloadAll();
        this.statusMessage = '';
        if (!silent) this.showToast('已更新 ' + res.items.length.toString() + ' 条订阅情报');
        return;
      }

      const report: RealtimeFetchReport = await PublicFeedFetcher.fetchRealtimePublicSources(this.config);
      if (report.items.length === 0) {
        this.statusMessage = '暂未拉取到公开源数据，请检查手机网络或在配置页开启公开源';
        if (!silent) this.showToast('暂未拉取到公开源数据');
        return;
      }
      const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.realtimeItems, report.items, 180);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.updatedAt = Date.now();
      meta.totalFetched = report.items.length;
      meta.sourceLabel = '已连通 ' + report.succeededSources.length.toString() + ' 个公开源';
      meta.digestSummary = this.realtimeMeta.digestSummary.length > 0 && !this.realtimeMeta.digestSummary.startsWith('已实时抓取')
        ? this.realtimeMeta.digestSummary
        : '已实时抓取 ' + report.succeededSources.length.toString() + ' 个校内外公开源（共 ' +
          report.items.length.toString() + ' 条最新动态）。点击「AI 精编」可跨源去噪并生成深度简报。';
      await GradStorage.getInstance().saveMarketItems(merged);
      await GradStorage.getInstance().saveMarketMeta(meta);
      await this.reloadAll();
      this.statusMessage = '';
      if (!silent) {
        this.showToast('实时更新 ' + report.items.length.toString() + ' 条（' +
          report.succeededSources.length.toString() + ' 个公开源）');
      }
    } catch (e) {
      const msg: string = (e as Error)?.message ?? '刷新实时源失败';
      this.statusMessage = msg;
      if (!silent) this.showToast(msg);
    } finally {
      this.busyFetching = false;
    }
  }

  private async summarizeRealtimeWithAi(): Promise<void> {
    if (this.busyAi) {
      return;
    }
    if (!this.config.hasAiReady()) {
      this.hideQuickKeyCard = false;
      this.showToast('请先填写 Model ID 与 API Key');
      return;
    }
    this.busyAi = true;
    try {
      if (this.realtimeItems.length === 0) {
        this.statusMessage = '先拉取最新公开源，再交给 AI 精编…';
        await this.refreshRealtimeRaw(true);
      }
      this.statusMessage = 'AI（' + this.config.model + '）正在跨源去噪、分类并生成今日简报…';
      const parsed: MarketParseResult = await MarketIntelService.summarizeRealtimeItemsWithAi(
        this.realtimeItems, this.config
      );
      const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.realtimeItems, parsed.items, 180);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.digestSummary = parsed.digestSummary;
      meta.updatedAt = Date.now();
      meta.sourceLabel = 'AI 多源精编 · ' + this.config.model;
      meta.totalFetched = parsed.items.length;
      await GradStorage.getInstance().saveMarketItems(merged);
      await GradStorage.getInstance().saveMarketMeta(meta);
      await this.reloadAll();
      this.statusMessage = '';
      this.showToast('AI 已精编 ' + parsed.items.length.toString() + ' 条重点情报');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? 'AI 精编失败';
      this.statusMessage = msg;
      this.showToast(msg);
    } finally {
      this.busyAi = false;
    }
  }

  // ==================== 专栏 2：哈工大研究生就业逻辑 ====================

  private async refreshJobs(silent: boolean = false): Promise<void> {
    if (this.busyFetching) {
      return;
    }
    this.busyFetching = true;
    const majors: string[] = this.activeJobMajors();
    this.statusMessage = '正在检索哈工大就业网与今日哈工大招聘（' + majors.join('/') + '）…';
    try {
      const report: JobFetchReport = await PublicFeedFetcher.fetchHitGraduateJobs(majors, this.config.jobMasterOnly);
      if (report.items.length === 0) {
        this.statusMessage = '暂未从哈工大就业网拉取到数据，请检查网络后重试';
        if (!silent) this.showToast('暂未获取到就业信息');
        return;
      }
      // 保留已有收藏标记
      const favIds: Set<string> = new Set<string>();
      for (let i: number = 0; i < this.jobItems.length; i++) {
        if (this.jobItems[i].favorite) {
          favIds.add(this.jobItems[i].id);
        }
      }
      for (let i: number = 0; i < report.items.length; i++) {
        if (favIds.has(report.items[i].id)) {
          report.items[i].favorite = true;
        }
      }
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.updatedAt = Date.now();
      meta.sourceLabel = '哈工大就业网 · ' + majors.join('/');
      meta.totalFetched = report.items.length;
      meta.digestSummary = this.jobMeta.digestSummary;
      await GradStorage.getInstance().saveJobItems(report.items);
      await GradStorage.getInstance().saveJobMeta(meta);
      await this.reloadAll();
      this.statusMessage = '';
      const matchedCount: number = this.countMatchedJobs();
      if (!silent) {
        this.showToast('已拉取 ' + report.items.length.toString() + ' 条就业信息，命中专业 ' + matchedCount.toString() + ' 条');
      }
    } catch (e) {
      const msg: string = (e as Error)?.message ?? '获取哈工大就业信息失败';
      this.statusMessage = msg;
      if (!silent) this.showToast(msg);
    } finally {
      this.busyFetching = false;
    }
  }

  private async summarizeJobsWithAi(): Promise<void> {
    if (this.busyAi) {
      return;
    }
    if (!this.config.hasAiReady()) {
      this.hideQuickKeyCard = false;
      this.showToast('请先填写 Model ID 与 API Key');
      return;
    }
    this.busyAi = true;
    try {
      if (this.jobItems.length === 0) {
        await this.refreshJobs(true);
      }
      const majors: string[] = this.activeJobMajors();
      this.statusMessage = 'AI 正在按「' + majors.join('/') + '」为你提炼重点单位与宣讲会…';
      const digest: string = await MarketIntelService.summarizeJobsWithAi(this.jobItems, majors, this.config);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.digestSummary = digest;
      meta.updatedAt = Date.now();
      meta.sourceLabel = 'AI 就业顾问 · ' + majors.join('/');
      meta.totalFetched = this.jobItems.length;
      await GradStorage.getInstance().saveJobMeta(meta);
      await this.reloadAll();
      this.statusMessage = '';
      this.showToast('已生成 AI 就业简报');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? 'AI 就业提炼失败';
      this.statusMessage = msg;
      this.showToast(msg);
    } finally {
      this.busyAi = false;
    }
  }

  private activeJobMajors(): string[] {
    return this.config.jobMajorKeywords.length > 0 ? this.config.jobMajorKeywords : DEFAULT_JOB_MAJORS;
  }

  private async updateJobMajors(nextMajors: string[], triggerFetch: boolean): Promise<void> {
    const cfg: MarketAiConfig = await GradStorage.getInstance().loadMarketConfig();
    cfg.jobMajorKeywords = nextMajors.slice();
    await GradStorage.getInstance().saveMarketConfig(cfg);
    this.config = cfg;

    // 立即按新专业重算当前列表的匹配标签，秒级响应 UI
    const retagged: HitJobItem[] = this.jobItems.map((it: HitJobItem): HitJobItem => {
      it.matchedMajors = PublicFeedFetcher.matchJobMajors(it, nextMajors);
      return it;
    });
    retagged.sort((a: HitJobItem, b: HitJobItem): number => {
      const ma: number = a.matchedMajors.length > 0 ? 1 : 0;
      const mb: number = b.matchedMajors.length > 0 ? 1 : 0;
      if (ma !== mb) return mb - ma;
      if (a.matchedMajors.length !== b.matchedMajors.length) return b.matchedMajors.length - a.matchedMajors.length;
      return (b.eventDate || b.publishDate).localeCompare(a.eventDate || a.publishDate);
    });
    this.jobItems = retagged;
    await GradStorage.getInstance().saveJobItems(retagged);

    if (triggerFetch) {
      void this.refreshJobs(false);
    }
  }

  private async toggleJobMajor(kw: string): Promise<void> {
    const cur: string[] = this.config.jobMajorKeywords.slice();
    const idx: number = cur.indexOf(kw);
    if (idx >= 0) {
      cur.splice(idx, 1);
      await this.updateJobMajors(cur, false);
    } else {
      cur.push(kw);
      await this.updateJobMajors(cur, true);
    }
  }

  private async addCustomMajorAndSearch(): Promise<void> {
    const kws: string[] = MarketIntelService.parseKeywordsInput(this.customMajorInput);
    if (kws.length === 0) {
      this.showToast('请输入专业或岗位方向关键词');
      return;
    }
    const cur: string[] = this.config.jobMajorKeywords.slice();
    for (let i: number = 0; i < kws.length; i++) {
      if (cur.indexOf(kws[i]) < 0) {
        cur.push(kws[i]);
      }
    }
    this.customMajorInput = '';
    await this.updateJobMajors(cur, true);
  }

  private async toggleJobMasterOnly(): Promise<void> {
    const cfg: MarketAiConfig = await GradStorage.getInstance().loadMarketConfig();
    cfg.jobMasterOnly = !cfg.jobMasterOnly;
    await GradStorage.getInstance().saveMarketConfig(cfg);
    this.config = cfg;
    void this.refreshJobs(false);
  }

  private async toggleJobFavorite(id: string): Promise<void> {
    this.jobItems = this.jobItems.map((it: HitJobItem): HitJobItem => {
      if (it.id === id) {
        it.favorite = !it.favorite;
      }
      return it;
    });
    await GradStorage.getInstance().saveJobItems(this.jobItems);
  }

  private countMatchedJobs(): number {
    let n: number = 0;
    for (let i: number = 0; i < this.jobItems.length; i++) {
      if (this.jobItems[i].matchedMajors.length > 0) n++;
    }
    return n;
  }

  private countJobsByKind(kind: string): number {
    let n: number = 0;
    for (let i: number = 0; i < this.jobItems.length; i++) {
      const it: HitJobItem = this.jobItems[i];
      if (this.jobMatchedOnly && it.matchedMajors.length === 0) continue;
      if (kind === 'all') n++;
      else if (kind === 'fav' && it.favorite) n++;
      else if (it.kind === kind) n++;
    }
    return n;
  }

  private filteredJobs(): HitJobItem[] {
    const kw: string = this.jobSearch.trim().toLowerCase();
    const out: HitJobItem[] = [];
    for (let i: number = 0; i < this.jobItems.length; i++) {
      const it: HitJobItem = this.jobItems[i];
      if (this.jobMatchedOnly && it.matchedMajors.length === 0) continue;
      if (this.jobKindFilter === 'fav' && !it.favorite) continue;
      if (this.jobKindFilter !== 'all' && this.jobKindFilter !== 'fav' && it.kind !== this.jobKindFilter) continue;
      if (kw.length > 0) {
        const hay: string = (it.title + ' ' + it.company + ' ' + it.orgType + ' ' +
          it.industry + ' ' + it.location + ' ' + it.venue + ' ' + it.summary).toLowerCase();
        if (!hay.includes(kw)) continue;
      }
      out.push(it);
    }
    return out;
  }

  // ==================== 专栏 3：校园吃瓜逻辑 ====================

  private async refreshGossip(customTopic: string = '', silent: boolean = false): Promise<void> {
    if (this.busyFetching) {
      return;
    }
    this.busyFetching = true;
    const topic: string = customTopic.trim();
    this.statusMessage = topic.length > 0
      ? '正在公开社区定向搜索「哈工大 · ' + topic + '」相关讨论…'
      : '正在公开社区实时拉取哈工大吐槽 / 导师 / 实习避雷 / 研究院与联培动态…';
    try {
      const report: RealtimeFetchReport = await PublicFeedFetcher.fetchHitCampusGossip(topic);
      if (report.items.length === 0) {
        this.statusMessage = '本次暂未检索到新的公开讨论，可换个关键词重试或使用粘贴补充';
        if (!silent) this.showToast('暂未检索到新讨论');
        return;
      }
      const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.gossipItems, report.items, 150);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.updatedAt = Date.now();
      meta.totalFetched = report.items.length;
      meta.sourceLabel = topic.length > 0
        ? ('定向检索 · ' + topic)
        : ('公开社区 ' + report.succeededSources.join(' / '));
      meta.digestSummary = this.gossipMeta.digestSummary;
      await GradStorage.getInstance().saveGossipItems(merged);
      await GradStorage.getInstance().saveGossipMeta(meta);
      await this.reloadAll();
      this.statusMessage = '';
      if (!silent) {
        this.showToast('已拉取 ' + report.items.length.toString() + ' 条哈工大公开社区讨论');
      }
    } catch (e) {
      const msg: string = (e as Error)?.message ?? '拉取校园吃瓜失败';
      this.statusMessage = msg;
      if (!silent) this.showToast(msg);
    } finally {
      this.busyFetching = false;
    }
  }

  private async summarizeGossipWithAi(): Promise<void> {
    if (this.busyAi) {
      return;
    }
    if (!this.config.hasAiReady()) {
      this.hideQuickKeyCard = false;
      this.showToast('请先填写 Model ID 与 API Key');
      return;
    }
    this.busyAi = true;
    try {
      if (this.gossipItems.length === 0) {
        await this.refreshGossip('', true);
      }
      this.statusMessage = 'AI 正在汇总哈工大吐槽、避雷与研究院/联培社区动态…';
      const parsed: MarketParseResult = await MarketIntelService.summarizeGossipItemsWithAi(
        this.gossipItems, this.config
      );
      const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.gossipItems, parsed.items, 150);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.digestSummary = parsed.digestSummary;
      meta.updatedAt = Date.now();
      meta.sourceLabel = 'AI 吃瓜精编（仅供参考）';
      meta.totalFetched = parsed.items.length;
      await GradStorage.getInstance().saveGossipItems(merged);
      await GradStorage.getInstance().saveGossipMeta(meta);
      await this.reloadAll();
      this.statusMessage = '';
      this.showToast('AI 已提炼 ' + parsed.items.length.toString() + ' 条吃瓜/避雷要点');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? 'AI 吃瓜汇总失败';
      this.statusMessage = msg;
      this.showToast(msg);
    } finally {
      this.busyAi = false;
    }
  }

  // ==================== 粘贴总结 & 卡片操作 ====================

  private async runPasteSummarize(): Promise<void> {
    if (this.busyAi) {
      return;
    }
    if (!this.config.hasAiReady()) {
      this.showToast('请先填写 Model ID 与 API Key');
      this.showPasteModal = false;
      this.openPage('pages/MarketSettingsPage');
      return;
    }
    const text: string = this.pasteRawText.trim();
    if (text.length < 8) {
      this.showToast('请先粘贴至少一段帖子或群聊文本');
      return;
    }
    this.busyAi = true;
    this.statusMessage = 'AI 正在去噪、分类并提炼要点…';
    try {
      const src: string = this.pasteSourceName.trim().length > 0 ? this.pasteSourceName.trim() : '文本导入';
      const res: MarketParseResult = await MarketIntelService.summarizeWithAi(text, src, '', this.config);
      const toGossip: boolean = this.activeChannel === 'gossip';
      for (let i: number = 0; i < res.items.length; i++) {
        res.items[i].channel = toGossip ? 'gossip' : 'realtime';
        res.items[i].aiSummarized = true;
      }
      const store: GradStorage = GradStorage.getInstance();
      if (toGossip) {
        const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.gossipItems, res.items, 150);
        const meta: MarketFeedMeta = new MarketFeedMeta();
        meta.digestSummary = res.digestSummary;
        meta.updatedAt = Date.now();
        meta.sourceLabel = src;
        await store.saveGossipItems(merged);
        await store.saveGossipMeta(meta);
      } else {
        const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.realtimeItems, res.items, 180);
        const meta: MarketFeedMeta = new MarketFeedMeta();
        meta.digestSummary = res.digestSummary;
        meta.updatedAt = Date.now();
        meta.sourceLabel = src;
        await store.saveMarketItems(merged);
        await store.saveMarketMeta(meta);
      }
      await this.reloadAll();
      this.showPasteModal = false;
      this.pasteRawText = '';
      this.statusMessage = '';
      this.showToast('AI 已提炼 ' + res.items.length.toString() + ' 条情报');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? 'AI 总结失败';
      this.statusMessage = msg;
      this.showToast(msg);
    } finally {
      this.busyAi = false;
    }
  }

  private async tryReadClipboard(): Promise<void> {
    try {
      const data: pasteboard.PasteData = await pasteboard.getSystemPasteboard().getData();
      const text: string = data.getPrimaryText();
      if (text !== undefined && text !== null && text.trim().length > 0) {
        this.pasteRawText = text.trim();
        this.showToast('已读取剪贴板 ' + this.pasteRawText.length.toString() + ' 字');
      } else {
        this.showToast('剪贴板为空，请直接在下方长按粘贴');
      }
    } catch (_) {
      this.showToast('请直接在下方输入框长按粘贴');
    }
  }

  private async toggleIntelFavorite(itemId: string, isGossip: boolean): Promise<void> {
    if (isGossip) {
      this.gossipItems = this.gossipItems.map((it: MarketIntelItem): MarketIntelItem => {
        if (it.id === itemId) {
          it.favorite = !it.favorite;
          if (this.selectedItem !== undefined && this.selectedItem.id === itemId) this.selectedItem = it;
        }
        return it;
      });
      await GradStorage.getInstance().saveGossipItems(this.gossipItems);
    } else {
      this.realtimeItems = this.realtimeItems.map((it: MarketIntelItem): MarketIntelItem => {
        if (it.id === itemId) {
          it.favorite = !it.favorite;
          if (this.selectedItem !== undefined && this.selectedItem.id === itemId) this.selectedItem = it;
        }
        return it;
      });
      await GradStorage.getInstance().saveMarketItems(this.realtimeItems);
    }
  }

  private async deleteIntelItem(itemId: string, isGossip: boolean): Promise<void> {
    if (this.selectedItem !== undefined && this.selectedItem.id === itemId) {
      this.selectedItem = undefined;
    }
    if (isGossip) {
      this.gossipItems = this.gossipItems.filter((it: MarketIntelItem): boolean => it.id !== itemId);
      await GradStorage.getInstance().saveGossipItems(this.gossipItems);
    } else {
      this.realtimeItems = this.realtimeItems.filter((it: MarketIntelItem): boolean => it.id !== itemId);
      await GradStorage.getInstance().saveMarketItems(this.realtimeItems);
    }
    this.showToast('已删除该条情报');
  }

  private copyItemText(item: MarketIntelItem): void {
    try {
      const cat: MarketCategoryMeta = getMarketCategoryMeta(item.category);
      let text: string = '[' + cat.label + '] ' + item.title + '\n' + item.summary;
      if (item.highlights.length > 0) text += '\n要点：' + item.highlights.join(' | ');
      if (item.sourceUrl.length > 0) text += '\n链接：' + item.sourceUrl;
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.showToast('已复制摘要到剪贴板');
    } catch (_) {
      this.showToast('复制失败');
    }
  }

  // ==================== 列表筛选工具 ====================

  private countIntel(list: MarketIntelItem[], code: string): number {
    let n: number = 0;
    for (let i: number = 0; i < list.length; i++) {
      if (code === 'all') n++;
      else if (code === 'fav' && list[i].favorite) n++;
      else if (code === 'radar' &&
        MarketIntelService.matchWatchKeywords(list[i], this.config.watchKeywords).length > 0) n++;
      else if (list[i].category === code) n++;
    }
    return n;
  }

  private filterIntel(list: MarketIntelItem[], filterCode: string, keyword: string): MarketIntelItem[] {
    const kw: string = keyword.trim().toLowerCase();
    const out: MarketIntelItem[] = [];
    for (let i: number = 0; i < list.length; i++) {
      const item: MarketIntelItem = list[i];
      if (filterCode === 'fav' && !item.favorite) continue;
      if (filterCode === 'radar' &&
        MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).length === 0) continue;
      if (filterCode !== 'all' && filterCode !== 'fav' && filterCode !== 'radar' &&
        item.category !== filterCode) continue;
      if (kw.length > 0) {
        const hay: string = (item.title + ' ' + item.summary + ' ' +
          item.sourceName + ' ' + item.highlights.join(' ') + ' ' + item.tags.join(' ')).toLowerCase();
        if (!hay.includes(kw)) continue;
      }
      out.push(item);
    }
    return out.slice().sort((a: MarketIntelItem, b: MarketIntelItem): number => {
      // AI 精编或雷达命中的优先展示
      const ra: number = (a.aiSummarized ? 2 : 0) +
        (MarketIntelService.matchWatchKeywords(a, this.config.watchKeywords).length > 0 ? 1 : 0);
      const rb: number = (b.aiSummarized ? 2 : 0) +
        (MarketIntelService.matchWatchKeywords(b, this.config.watchKeywords).length > 0 ? 1 : 0);
      if (ra !== rb) return rb - ra;
      return b.createdAt - a.createdAt;
    });
  }

  private currentMeta(): MarketFeedMeta {
    if (this.activeChannel === 'jobs') return this.jobMeta;
    if (this.activeChannel === 'gossip') return this.gossipMeta;
    return this.realtimeMeta;
  }

  private formatUpdatedSubtitle(): string {
    const meta: MarketFeedMeta = this.currentMeta();
    if (meta.updatedAt <= 0) {
      if (this.activeChannel === 'jobs') return '哈工大就业网 · 默认力学/机械专业筛选';
      if (this.activeChannel === 'gossip') return '哈工大公开社区吐槽 / 导师 / 实习避雷 / 研究院联培';
      return '校内 + 校外多公开源实时汇总';
    }
    const d: Date = new Date(meta.updatedAt);
    const mm: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mi: string = d.getMinutes().toString().padStart(2, '0');
    const src: string = meta.sourceLabel.length > 0 ? ' · ' + meta.sourceLabel : '';
    return '更新于 ' + mm + '-' + dd + ' ' + hh + ':' + mi + src;
  }

  // ==================== UI Build ====================

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        // 顶部标题栏
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('工大情报')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text(this.formatUpdatedSubtitle())
              .fontSize(11)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis });
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1);

          Button('配置')
            .fontSize(13)
            .height(34)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(17)
            .onClick(() => {
              this.openPage('pages/MarketSettingsPage');
            });
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: this.statusBarInset + 8, bottom: 8 });

        // 三专栏顶部切换栏：AI 实时 | 哈工大就业 | 校园吃瓜
        Row({ space: 6 }) {
          this.channelPill('realtime', 'AI 实时', this.realtimeItems.length);
          this.channelPill('jobs', '哈工大就业', this.jobItems.length);
          this.channelPill('gossip', '校园吃瓜', this.gossipItems.length);
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 });

        Scroll() {
          Column({ space: 12 }) {
            // 未配 API Key 时的极简外置配置条（含 Model ID + API Key，可先收起直接看实时流）
            if (!this.config.hasAiReady() && !this.hideQuickKeyCard) {
              this.quickKeySetupCard();
            }

            if (this.statusMessage.length > 0) {
              Text(this.statusMessage)
                .fontSize(12)
                .lineHeight(18)
                .fontColor(GradTheme.WARNING)
                .width('100%')
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .borderRadius(10)
                .backgroundColor(GradTheme.WARNING_BG);
            }

            if (this.activeChannel === 'realtime') {
              this.realtimeChannelBody();
            } else if (this.activeChannel === 'jobs') {
              this.jobsChannelBody();
            } else {
              this.gossipChannelBody();
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 22 });
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%');

      if (this.showPasteModal) {
        this.pasteSummarizeOverlay();
      }

      if (this.selectedItem !== undefined) {
        this.itemDetailOverlay(this.selectedItem, this.activeChannel === 'gossip');
      }
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private channelPill(code: string, label: string, count: number) {
    Row({ space: 4 }) {
      Text(label)
        .fontSize(13)
        .fontWeight(this.activeChannel === code ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.activeChannel === code ? '#FFFFFF' : GradTheme.TEXT_SECONDARY);
      if (count > 0) {
        Text(count.toString())
          .fontSize(10)
          .fontColor(this.activeChannel === code ? '#DBEAFE' : GradTheme.TEXT_MUTED);
      }
    }
    .layoutWeight(1)
    .height(36)
    .justifyContent(FlexAlign.Center)
    .borderRadius(12)
    .backgroundColor(this.activeChannel === code ? GradTheme.PRIMARY : GradTheme.SURFACE)
    .border({ width: 1, color: this.activeChannel === code ? GradTheme.PRIMARY : GradTheme.DIVIDER })
    .onClick(() => {
      this.switchChannel(code);
    });
  }

  // ==================== 专栏 1 UI：AI 实时信息 ====================

  @Builder
  private realtimeChannelBody() {
    Column({ space: 12 }) {
      // 操作栏
      Row({ space: 8 }) {
        this.quickActionCard(
          this.busyFetching ? '抓取中…' : '刷新实时源',
          this.config.enabledSourceIds.length.toString() + '个公开源',
          '#059669',
          '#ECFDF5',
          () => {
            void this.refreshRealtimeRaw(false);
          }
        );
        this.quickActionCard(
          this.busyAi ? 'AI 精编中…' : 'AI 深度提炼',
          this.config.hasAiReady() ? this.config.model : '需填 Key/模型',
          '#0A4DA2',
          '#EBF3FF',
          () => {
            void this.summarizeRealtimeWithAi();
          }
        );
        this.quickActionCard(
          '网页/粘贴',
          '公开页或群聊',
          '#7C3AED',
          '#F5F3FF',
          () => {
            this.openPage('pages/MarketWebCapturePage', { 'url': this.config.marketWebUrl });
          }
        );
      }
      .width('100%');

      // 总览 Hero 卡
      if (this.realtimeMeta.digestSummary.length > 0 || this.realtimeItems.length > 0) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Text('多源实时简报')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(8)
              .backgroundColor('#1E40AF');
            Text('共 ' + this.realtimeItems.length.toString() + ' 条')
              .fontSize(12)
              .fontColor('#DBEAFE')
              .layoutWeight(1);
            Text('粘贴总结 ›')
              .fontSize(11)
              .fontColor('#FFFFFF')
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(10)
              .backgroundColor('rgba(255,255,255,0.18)')
              .onClick(() => {
                this.pasteSourceName = '文本粘贴导入';
                this.showPasteModal = true;
              });
          }
          .width('100%');

          Text(this.realtimeMeta.digestSummary.length > 0
            ? this.realtimeMeta.digestSummary
            : '聚合今日哈工大、研究生院及校外全网实时热榜与科技社区，点「AI 深度提炼」可一键降噪归纳。')
            .fontSize(13)
            .lineHeight(20)
            .fontColor('#F8FAFC')
            .width('100%');

          Row({ space: 6 }) {
            this.digestStatPill('校内', this.countIntel(this.realtimeItems, 'campus'));
            this.digestStatPill('热议', this.countIntel(this.realtimeItems, 'hot'));
            this.digestStatPill('科技', this.countIntel(this.realtimeItems, 'tech'));
            this.digestStatPill('福利', this.countIntel(this.realtimeItems, 'perk'));
          }
          .width('100%');
        }
        .width('100%')
        .padding(15)
        .borderRadius(16)
        .linearGradient({
          angle: 135,
          colors: [['#0F3D8A', 0.0], ['#1D4ED8', 0.55], ['#3B82F6', 1.0]]
        });
      }

      // 搜索框
      this.searchBar(this.realtimeSearch, '搜索校内通知、全网热点、科技AI或关键词…', (v: string) => {
        this.realtimeSearch = v;
      });

      // 分类胶囊
      Scroll() {
        Row({ space: 8 }) {
          this.filterChip('all', '全部', this.countIntel(this.realtimeItems, 'all'), '#0A4DA2',
            this.realtimeFilter, (c: string) => { this.realtimeFilter = c; });
          if (this.config.watchKeywords.length > 0) {
            this.filterChip('radar', '雷达命中', this.countIntel(this.realtimeItems, 'radar'), '#DC2626',
              this.realtimeFilter, (c: string) => { this.realtimeFilter = c; });
          }
          ForEach(REALTIME_FILTER_CODES, (code: string) => {
            this.filterChip(code, getMarketCategoryMeta(code).label, this.countIntel(this.realtimeItems, code),
              getMarketCategoryMeta(code).accentColor, this.realtimeFilter, (c: string) => { this.realtimeFilter = c; });
          }, (code: string): string => 'rt_' + code);
          this.filterChip('fav', '收藏', this.countIntel(this.realtimeItems, 'fav'), '#D97706',
            this.realtimeFilter, (c: string) => { this.realtimeFilter = c; });
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      if (this.filterIntel(this.realtimeItems, this.realtimeFilter, this.realtimeSearch).length === 0) {
        this.emptyStateBox('暂无匹配实时情报', '点击上方「刷新实时源」即可免登录拉取校内外多公开源最新信息。');
      } else {
        Column({ space: 10 }) {
          ForEach(this.filterIntel(this.realtimeItems, this.realtimeFilter, this.realtimeSearch),
            (item: MarketIntelItem) => {
              this.intelCard(item, false);
            }, (item: MarketIntelItem): string => item.id + '_' + (item.favorite ? '1' : '0'));
        }
        .width('100%');
      }
    }
    .width('100%');
  }

  // ==================== 专栏 2 UI：哈工大研究生就业专栏 ====================

  @Builder
  private jobsChannelBody() {
    Column({ space: 12 }) {
      // 就业 Hero 卡片
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text('哈工大研究生就业')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(8)
            .backgroundColor('#0F766E');
          Text('当前方向：' + this.activeJobMajors().join(' / '))
            .fontSize(12)
            .fontColor('#CCFBF1')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1);
        }
        .width('100%');

        Text(this.jobMeta.digestSummary.length > 0
          ? this.jobMeta.digestSummary
          : '直连哈工大就业信息网（job.hit.edu.cn）与今日哈工大招聘栏，默认匹配力学/机械方向研究生岗位与专场宣讲会，点下方胶囊可随时切换专业词。')
          .fontSize(13)
          .lineHeight(20)
          .fontColor('#F0FDFA')
          .width('100%');

        Row({ space: 6 }) {
          this.digestStatPill('命中专业', this.countMatchedJobs());
          this.digestStatPill('招聘', this.countJobsByKind('recruit'));
          this.digestStatPill('宣讲会', this.countJobsByKind('talk'));
          this.digestStatPill('公告', this.countJobsByKind('notice'));
        }
        .width('100%');
      }
      .width('100%')
      .padding(15)
      .borderRadius(16)
      .linearGradient({
        angle: 135,
        colors: [['#115E59', 0.0], ['#0F766E', 0.55], ['#14B8A6', 1.0]]
      });

      // 操作栏
      Row({ space: 8 }) {
        this.quickActionCard(
          this.busyFetching ? '检索中…' : '刷新就业源',
          '就业网 + 今日哈工大',
          '#0F766E',
          '#F0FDFA',
          () => {
            void this.refreshJobs(false);
          }
        );
        this.quickActionCard(
          this.busyAi ? 'AI 提炼中…' : 'AI 就业简报',
          '按专业推荐重点单位',
          '#0A4DA2',
          '#EBF3FF',
          () => {
            void this.summarizeJobsWithAi();
          }
        );
        this.quickActionCard(
          '就业网原站',
          '浏览全部岗位',
          '#475569',
          '#F1F5F9',
          () => {
            this.openPage('pages/WebBrowserPage', {
              'title': '哈工大就业信息网',
              'url': 'https://job.hit.edu.cn/zhxy-xszyfzpt/zpxx?xxfl=0'
            });
          }
        );
      }
      .width('100%');

      // 专业关键词自由筛选卡片（默认力学/机械 + 备选一键点选 + 自定义输入）
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text('专业关键词筛选')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .layoutWeight(1);

          Text(this.jobMatchedOnly ? '仅看命中 ✓' : '看全部')
            .fontSize(11)
            .fontColor(this.jobMatchedOnly ? '#FFFFFF' : '#0F766E')
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(this.jobMatchedOnly ? '#0F766E' : '#F0FDFA')
            .onClick(() => {
              this.jobMatchedOnly = !this.jobMatchedOnly;
            });

          Text(this.config.jobMasterOnly ? '硕博优先 ✓' : '不限学历')
            .fontSize(11)
            .fontColor(this.config.jobMasterOnly ? '#FFFFFF' : GradTheme.PRIMARY)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(this.config.jobMasterOnly ? GradTheme.PRIMARY : GradTheme.PRIMARY_SOFT)
            .onClick(() => {
              void this.toggleJobMasterOnly();
            });
        }
        .width('100%');

        // 预设 + 当前激活专业词（点击切换激活态）
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.allJobMajorChips(), (kw: string) => {
            Text((this.isJobMajorActive(kw) ? '✓ ' : '+ ') + kw)
              .fontSize(11)
              .fontColor(this.isJobMajorActive(kw) ? '#FFFFFF' : GradTheme.TEXT_SECONDARY)
              .padding({ left: 9, right: 9, top: 5, bottom: 5 })
              .margin({ right: 6, bottom: 6 })
              .borderRadius(12)
              .backgroundColor(this.isJobMajorActive(kw) ? '#0F766E' : GradTheme.SURFACE_ALT)
              .onClick(() => {
                void this.toggleJobMajor(kw);
              });
          }, (kw: string): string => kw + '_' + (this.isJobMajorActive(kw) ? '1' : '0'));
        }
        .width('100%');

        // 自定义专业词输入 + 立即检索
        Row({ space: 6 }) {
          TextInput({ text: this.customMajorInput, placeholder: '自定义专业/意向词（如 有限元、选调、航天一院）' })
            .fontSize(12)
            .height(36)
            .borderRadius(10)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.customMajorInput = v;
            })
            .onSubmit(() => {
              void this.addCustomMajorAndSearch();
            });
          Button('添加检索')
            .fontSize(12)
            .height(36)
            .backgroundColor('#0F766E')
            .onClick(() => {
              void this.addCustomMajorAndSearch();
            });
        }
        .width('100%');
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(13)
      .borderRadius(14)
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: 1, color: GradTheme.DIVIDER });

      // 就业搜索框
      this.searchBar(this.jobSearch, '在已拉取岗位中搜索单位、城市或宣讲场地…', (v: string) => {
        this.jobSearch = v;
      });

      // 子分类胶囊
      Scroll() {
        Row({ space: 8 }) {
          this.filterChip('all', '全部', this.countJobsByKind('all'), '#0F766E',
            this.jobKindFilter, (c: string) => { this.jobKindFilter = c; });
          this.filterChip('recruit', '招聘信息', this.countJobsByKind('recruit'), '#0A4DA2',
            this.jobKindFilter, (c: string) => { this.jobKindFilter = c; });
          this.filterChip('talk', '专场宣讲', this.countJobsByKind('talk'), '#7C3AED',
            this.jobKindFilter, (c: string) => { this.jobKindFilter = c; });
          this.filterChip('notice', '就业公告', this.countJobsByKind('notice'), '#475569',
            this.jobKindFilter, (c: string) => { this.jobKindFilter = c; });
          this.filterChip('fav', '收藏', this.countJobsByKind('fav'), '#D97706',
            this.jobKindFilter, (c: string) => { this.jobKindFilter = c; });
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      if (this.filteredJobs().length === 0) {
        this.emptyStateBox(
          this.jobMatchedOnly ? '当前勾选的专业词暂无精确命中' : '暂无就业数据',
          this.jobMatchedOnly
            ? '可点上方「仅看命中 ✓」切回「看全部」，或添加航天/结构/制造等关联方向词。'
            : '点击上方「刷新就业源」即可直连哈工大就业网拉取最新研究生招聘与专场宣讲。'
        );
      } else {
        Column({ space: 10 }) {
          ForEach(this.filteredJobs(), (job: HitJobItem) => {
            this.jobCard(job);
          }, (job: HitJobItem): string => job.id + '_' + (job.favorite ? '1' : '0') + '_' + job.matchedMajors.join(','));
        }
        .width('100%');
      }
    }
    .width('100%');
  }

  private allJobMajorChips(): string[] {
    const out: string[] = JOB_MAJOR_PRESETS.slice();
    for (let i: number = 0; i < this.config.jobMajorKeywords.length; i++) {
      const k: string = this.config.jobMajorKeywords[i];
      if (out.indexOf(k) < 0) {
        out.unshift(k);
      }
    }
    return out;
  }

  private isJobMajorActive(kw: string): boolean {
    return this.config.jobMajorKeywords.indexOf(kw) >= 0;
  }

  @Builder
  private jobCard(job: HitJobItem) {
    Column({ space: 7 }) {
      // 头部徽章行
      Row({ space: 6 }) {
        Text(job.kind === 'talk' ? '专场宣讲' : (job.kind === 'notice' ? '就业公告' : '招聘信息'))
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(job.kind === 'talk' ? '#7C3AED' : (job.kind === 'notice' ? '#475569' : '#0F766E'))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(7)
          .backgroundColor(job.kind === 'talk' ? '#F5F3FF' : (job.kind === 'notice' ? '#F1F5F9' : '#F0FDFA'));

        if (job.isDefense) {
          Text('国防重点')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#B91C1C')
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(7)
            .backgroundColor('#FEE2E2');
        }
        if (job.isCentralSoe) {
          Text('央企')
            .fontSize(10)
            .fontColor('#1D4ED8')
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(7)
            .backgroundColor('#DBEAFE');
        }
        if (job.matchedMajors.length > 0) {
          Text('匹配: ' + job.matchedMajors.join('/'))
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#9A3412')
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(7)
            .backgroundColor('#FFEDD5')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }

        Blank();

        Text(job.favorite ? '★' : '☆')
          .fontSize(15)
          .fontColor(job.favorite ? '#D97706' : GradTheme.TEXT_MUTED)
          .padding({ left: 6, right: 2 })
          .onClick(() => {
            void this.toggleJobFavorite(job.id);
          });
      }
      .width('100%');

      Text(job.title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .lineHeight(21)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%');

      // 专场宣讲会高亮时间地点条
      if (job.kind === 'talk' && (job.eventDate.length > 0 || job.venue.length > 0)) {
        Text('宣讲：' + (job.eventDate.length > 0 ? job.eventDate + ' ' + job.eventTime : '近期') +
          (job.venue.length > 0 ? ' · ' + job.venue : (job.campus.length > 0 ? ' · ' + job.campus : '')))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#6D28D9')
          .width('100%')
          .padding({ left: 9, right: 9, top: 5, bottom: 5 })
          .borderRadius(8)
          .backgroundColor('#F5F3FF');
      }

      if (job.summary.length > 0) {
        Text(job.summary)
          .fontSize(12)
          .lineHeight(18)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%');
      }

      Row({ space: 8 }) {
        Text(job.sourceName + (job.publishDate.length > 0 ? ' · ' + job.publishDate : ''))
          .fontSize(11)
          .fontColor(GradTheme.TEXT_MUTED)
          .layoutWeight(1);
        Text('查看详情 ›')
          .fontSize(12)
          .fontColor(GradTheme.PRIMARY);
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .borderRadius(15)
    .backgroundColor(GradTheme.SURFACE)
    .border({
      width: job.matchedMajors.length > 0 ? 1.5 : 1,
      color: job.matchedMajors.length > 0 ? '#0F766E' : GradTheme.DIVIDER
    })
    .onClick(() => {
      if (job.url.length > 0) {
        this.openPage('pages/WebBrowserPage', { 'title': job.title, 'url': job.url });
      }
    });
  }

  // ==================== 专栏 3 UI：校园吃瓜 ====================

  @Builder
  private gossipChannelBody() {
    Column({ space: 12 }) {
      // 舆论提示声明条
      Row({ space: 6 }) {
        Text('公开社区学生吐槽、导师/实习避雷、生活动态与异地研究院/联培舆论实时检索（来源 B站/CSDN/掘金等公开讨论，不保证准确性，仅供吃瓜参考）')
          .fontSize(11)
          .lineHeight(16)
          .fontColor('#9D174D')
          .width('100%');
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .borderRadius(12)
      .backgroundColor('#FDF2F8')
      .border({ width: 1, color: '#FBCFE8' });

      // 操作栏
      Row({ space: 8 }) {
        this.quickActionCard(
          this.busyFetching ? '吃瓜检索中…' : '实时抓吃瓜',
          '吐槽/避雷/联培',
          '#DB2777',
          '#FDF2F8',
          () => {
            void this.refreshGossip('', false);
          }
        );
        this.quickActionCard(
          this.busyAi ? 'AI 汇总中…' : 'AI 吃瓜总结',
          '去噪归纳风向',
          '#7C3AED',
          '#F5F3FF',
          () => {
            void this.summarizeGossipWithAi();
          }
        );
        this.quickActionCard(
          '粘贴补充',
          '微信/群聊帖子',
          '#EA580C',
          '#FFF7ED',
          () => {
            this.pasteSourceName = '校园吐槽/吃瓜粘贴';
            this.showPasteModal = true;
          }
        );
      }
      .width('100%');

      // 定向吃瓜全网检索条（可搜特定研究院/学院/导师/联培基地）
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          TextInput({ text: this.gossipQueryInput, placeholder: '定向检索哈工大话题（如 郑州研究院、联培宿舍、避雷…）' })
            .fontSize(12)
            .height(36)
            .borderRadius(10)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.gossipQueryInput = v;
            })
            .onSubmit(() => {
              void this.refreshGossip(this.gossipQueryInput, false);
            });
          Button('定向搜')
            .fontSize(12)
            .height(36)
            .backgroundColor('#DB2777')
            .onClick(() => {
              void this.refreshGossip(this.gossipQueryInput, false);
            });
        }
        .width('100%');

        Scroll() {
          Row({ space: 6 }) {
            this.gossipTopicQuickBtn('郑州/重庆/苏州研究院', '研究院 联培');
            this.gossipTopicQuickBtn('导师与课题组', '导师 避雷');
            this.gossipTopicQuickBtn('实习与求职避雷', '实习 避雷');
            this.gossipTopicQuickBtn('宿舍与食堂吐槽', '宿舍 食堂 吐槽');
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%');
      }
      .width('100%')
      .padding(12)
      .borderRadius(14)
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: 1, color: GradTheme.DIVIDER });

      // AI 吃瓜简报卡片（如有）
      if (this.gossipMeta.digestSummary.length > 0) {
        Column({ space: 6 }) {
          Text('AI 吃瓜风向简报（仅供参考）')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF');
          Text(this.gossipMeta.digestSummary)
            .fontSize(13)
            .lineHeight(20)
            .fontColor('#FCE7F3')
            .width('100%');
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(14)
        .borderRadius(15)
        .linearGradient({
          angle: 135,
          colors: [['#9D174D', 0.0], ['#BE185D', 0.55], ['#DB2777', 1.0]]
        });
      }

      // 吃瓜子分类胶囊
      Scroll() {
        Row({ space: 8 }) {
          this.filterChip('all', '全部', this.countIntel(this.gossipItems, 'all'), '#DB2777',
            this.gossipFilter, (c: string) => { this.gossipFilter = c; });
          ForEach(GOSSIP_FILTER_CODES, (code: string) => {
            this.filterChip(code, getMarketCategoryMeta(code).label, this.countIntel(this.gossipItems, code),
              getMarketCategoryMeta(code).accentColor, this.gossipFilter, (c: string) => { this.gossipFilter = c; });
          }, (code: string): string => 'gp_' + code);
          this.filterChip('fav', '收藏', this.countIntel(this.gossipItems, 'fav'), '#D97706',
            this.gossipFilter, (c: string) => { this.gossipFilter = c; });
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      if (this.filterIntel(this.gossipItems, this.gossipFilter, '').length === 0) {
        this.emptyStateBox('暂无该分类吃瓜内容', '点击上方「实时抓吃瓜」或输入想了解的研究院/避雷词定向检索。');
      } else {
        Column({ space: 10 }) {
          ForEach(this.filterIntel(this.gossipItems, this.gossipFilter, ''), (item: MarketIntelItem) => {
            this.intelCard(item, true);
          }, (item: MarketIntelItem): string => item.id + '_' + (item.favorite ? '1' : '0'));
        }
        .width('100%');
      }
    }
    .width('100%');
  }

  @Builder
  private gossipTopicQuickBtn(label: string, query: string) {
    Text('搜: ' + label)
      .fontSize(11)
      .fontColor('#BE185D')
      .padding({ left: 9, right: 9, top: 5, bottom: 5 })
      .borderRadius(11)
      .backgroundColor('#FDF2F8')
      .onClick(() => {
        this.gossipQueryInput = query;
        void this.refreshGossip(query, false);
      });
  }

  // ==================== 共用组件 ====================

  @Builder
  private quickKeySetupCard() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text('配置 AI（可选，解锁深度提炼简报）')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Text('暂不配')
          .fontSize(11)
          .fontColor(GradTheme.TEXT_MUTED)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onClick(() => {
            this.hideQuickKeyCard = true;
          });
      }
      .width('100%');

      Text('不填也能直接刷三栏实时信息；填入你的 Model ID 和 API Key（仅存本机）即可一键 AI 去噪总结：')
        .fontSize(11)
        .lineHeight(17)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%');

      Scroll() {
        Row({ space: 6 }) {
          ForEach(MARKET_AI_PRESETS, (preset: MarketAiPreset, idx: number) => {
            Text(preset.name)
              .fontSize(11)
              .fontColor(this.quickPresetIndex === idx ? '#FFFFFF' : GradTheme.PRIMARY)
              .padding({ left: 9, right: 9, top: 5, bottom: 5 })
              .borderRadius(11)
              .backgroundColor(this.quickPresetIndex === idx ? GradTheme.PRIMARY : GradTheme.PRIMARY_SOFT)
              .onClick(() => {
                this.quickPresetIndex = idx;
                this.quickModel = preset.model;
              });
          }, (preset: MarketAiPreset): string => preset.name);
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      TextInput({ text: this.quickModel, placeholder: '模型 ID（如 deepseek-chat / qwen-plus / ep-xxxx）' })
        .fontSize(12)
        .height(38)
        .borderRadius(10)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .onChange((v: string) => {
          this.quickModel = v;
        });

      TextInput({ text: this.quickApiKey, placeholder: '粘贴你的 API Key（如 sk-...）' })
        .type(InputType.Password)
        .fontSize(12)
        .height(38)
        .borderRadius(10)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .onChange((v: string) => {
          this.quickApiKey = v;
        });

      Button(this.busyAi ? '正在 AI 提炼…' : '保存并 AI 提炼当前栏')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .height(38)
        .width('100%')
        .enabled(!this.busyAi)
        .backgroundColor(GradTheme.PRIMARY)
        .onClick(() => {
          void this.saveQuickAiConfig();
        });
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(13)
    .borderRadius(15)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 1.5, color: GradTheme.PRIMARY });
  }

  @Builder
  private quickActionCard(title: string, subtitle: string, accent: string, softBg: string, onTap: () => void) {
    Column({ space: 3 }) {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(accent)
        .maxLines(1);
      Text(subtitle)
        .fontSize(10)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding({ left: 10, right: 8, top: 10, bottom: 10 })
    .borderRadius(13)
    .backgroundColor(softBg)
    .onClick(onTap);
  }

  @Builder
  private digestStatPill(label: string, count: number) {
    Row({ space: 4 }) {
      Text(label)
        .fontSize(11)
        .fontColor('rgba(255,255,255,0.82)');
      Text(count.toString())
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF');
    }
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ top: 4, bottom: 4 })
    .borderRadius(9)
    .backgroundColor('rgba(255,255,255,0.16)');
  }

  @Builder
  private searchBar(value: string, placeholder: string, onChange: (v: string) => void) {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(15)
        .fontColor([GradTheme.TEXT_MUTED]);
      TextInput({ text: value, placeholder: placeholder })
        .fontSize(12)
        .fontColor(GradTheme.TEXT)
        .placeholderColor(GradTheme.TEXT_MUTED)
        .backgroundColor(Color.Transparent)
        .layoutWeight(1)
        .height(34)
        .onChange(onChange);
      if (value.length > 0) {
        Text('清除')
          .fontSize(12)
          .fontColor(GradTheme.PRIMARY)
          .onClick(() => {
            onChange('');
          });
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 3, bottom: 3 })
    .borderRadius(12)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 1, color: GradTheme.DIVIDER });
  }

  @Builder
  private filterChip(code: string, label: string, count: number, accent: string,
    activeCode: string, onSelect: (c: string) => void) {
    Row({ space: 4 }) {
      Text(label)
        .fontSize(12)
        .fontWeight(activeCode === code ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(activeCode === code ? '#FFFFFF' : GradTheme.TEXT_SECONDARY);
      if (count > 0) {
        Text(count.toString())
          .fontSize(10)
          .fontColor(activeCode === code ? '#E0E7FF' : GradTheme.TEXT_MUTED);
      }
    }
    .padding({ left: 11, right: 11, top: 6, bottom: 6 })
    .borderRadius(15)
    .backgroundColor(activeCode === code ? accent : GradTheme.SURFACE)
    .border({ width: 1, color: activeCode === code ? accent : GradTheme.DIVIDER })
    .onClick(() => {
      onSelect(code);
    });
  }

  @Builder
  private emptyStateBox(title: string, desc: string) {
    Column({ space: 6 }) {
      Text(title)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(GradTheme.TEXT);
      Text(desc)
        .fontSize(12)
        .lineHeight(18)
        .fontColor(GradTheme.TEXT_MUTED);
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(18)
    .borderRadius(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 1, color: GradTheme.DIVIDER });
  }

  @Builder
  private intelCard(item: MarketIntelItem, isGossip: boolean) {
    Column({ space: 7 }) {
      Row({ space: 6 }) {
        Text(getMarketCategoryMeta(item.category).label)
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(getMarketCategoryMeta(item.category).accentColor)
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(7)
          .backgroundColor(getMarketCategoryMeta(item.category).softBgColor);

        if (item.aiSummarized) {
          Text('AI精编')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#1E40AF')
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(7)
            .backgroundColor('#DBEAFE');
        }

        if (MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).length > 0) {
          Text('命中: ' + MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).slice(0, 2).join('/'))
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#9A3412')
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(7)
            .backgroundColor('#FFEDD5')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }

        Blank();

        Text(item.favorite ? '★' : '☆')
          .fontSize(15)
          .fontColor(item.favorite ? '#D97706' : GradTheme.TEXT_MUTED)
          .padding({ left: 6, right: 2 })
          .onClick(() => {
            void this.toggleIntelFavorite(item.id, isGossip);
          });
      }
      .width('100%');

      Text(item.title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .lineHeight(21)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%');

      if (item.summary.length > 0) {
        Text(item.summary)
          .fontSize(12)
          .lineHeight(19)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%');
      }

      if (item.highlights.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(item.highlights, (hl: string, idx: number) => {
            Text(hl)
              .fontSize(10)
              .fontColor(GradTheme.TEXT)
              .padding({ left: 7, right: 7, top: 3, bottom: 3 })
              .margin({ right: 6, bottom: 4 })
              .borderRadius(7)
              .backgroundColor(GradTheme.SURFACE_ALT);
          }, (hl: string, idx: number): string => item.id + '_hl_' + idx.toString());
        }
        .width('100%');
      }

      Row({ space: 8 }) {
        Text(item.sourceName + (item.publishedAt.length > 0 ? ' · ' + item.publishedAt : ''))
          .fontSize(11)
          .fontColor(GradTheme.TEXT_MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);

        if (item.sourceUrl.length > 0) {
          Text('原文 ›')
            .fontSize(12)
            .fontColor(GradTheme.PRIMARY)
            .onClick(() => {
              this.openPage('pages/WebBrowserPage', { 'title': item.title, 'url': item.sourceUrl });
            });
        }
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .borderRadius(15)
    .backgroundColor(GradTheme.SURFACE)
    .border({
      width: MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).length > 0 ? 1.5 : 1,
      color: MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).length > 0
        ? '#F97316'
        : GradTheme.DIVIDER
    })
    .onClick(() => {
      this.selectedItem = item;
    });
  }

  @Builder
  private pasteSummarizeOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(15, 23, 42, 0.55)')
        .onClick(() => {
          if (!this.busyAi) this.showPasteModal = false;
        });

      Column({ space: 12 }) {
        Row() {
          Text('粘贴文本 · AI 分类总结')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .layoutWeight(1);
          Text('关闭')
            .fontSize(13)
            .fontColor(GradTheme.TEXT_MUTED)
            .onClick(() => {
              if (!this.busyAi) this.showPasteModal = false;
            });
        }
        .width('100%');

        Text('适合从微信/QQ群、贴吧或校园讨论复制任意帖子文本，AI 自动去噪并归入当前专栏。')
          .fontSize(12)
          .lineHeight(18)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .width('100%');

        Row({ space: 8 }) {
          PasteButton({ text: PasteDescription.PASTE })
            .height(32)
            .fontSize(12)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
              if (result === PasteButtonOnClickResult.SUCCESS) {
                void this.tryReadClipboard();
              } else {
                this.showToast('请直接在下方输入框长按粘贴');
              }
            });
          Button('填入测试文本')
            .fontSize(12)
            .height(32)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .onClick(() => {
              this.pasteRawText = SAMPLE_PASTE_TEXT;
              this.pasteSourceName = '测试文本';
            });
          Blank();
          Text(this.pasteRawText.length.toString() + ' 字')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED);
        }
        .width('100%');

        TextInput({ text: this.pasteSourceName, placeholder: '来源名称（如：群聊 / 社区）' })
          .fontSize(13)
          .height(38)
          .borderRadius(10)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onChange((v: string) => {
            this.pasteSourceName = v;
          });

        TextArea({
          text: this.pasteRawText,
          placeholder: '请在此长按粘贴帖子、群聊记录或网页正文…'
        })
          .fontSize(13)
          .height(160)
          .borderRadius(12)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onChange((v: string) => {
            this.pasteRawText = v;
          });

        Button(this.busyAi ? 'AI 正在提炼中，请稍候…' : '开始 AI 分类总结')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .height(44)
          .width('100%')
          .enabled(!this.busyAi)
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => {
            void this.runPasteSummarize();
          });
      }
      .width('92%')
      .padding(18)
      .borderRadius(18)
      .backgroundColor(GradTheme.SURFACE);
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private itemDetailOverlay(item: MarketIntelItem, isGossip: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(15, 23, 42, 0.55)')
        .onClick(() => {
          this.selectedItem = undefined;
        });

      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text(getMarketCategoryMeta(item.category).label)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(getMarketCategoryMeta(item.category).accentColor)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(getMarketCategoryMeta(item.category).softBgColor);
          Blank();
          Text('关闭')
            .fontSize(13)
            .fontColor(GradTheme.TEXT_MUTED)
            .onClick(() => {
              this.selectedItem = undefined;
            });
        }
        .width('100%');

        Text(item.title)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .lineHeight(24)
          .width('100%');

        Scroll() {
          Column({ space: 10 }) {
            Text(item.summary)
              .fontSize(14)
              .lineHeight(22)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .width('100%');

            if (item.highlights.length > 0) {
              Column({ space: 6 }) {
                Text('核心要点')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT_MUTED);
                ForEach(item.highlights, (hl: string, idx: number) => {
                  Text('• ' + hl)
                    .fontSize(13)
                    .fontColor(GradTheme.TEXT);
                }, (hl: string, idx: number): string => 'det_hl_' + idx.toString());
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(12)
              .borderRadius(12)
              .backgroundColor(GradTheme.SURFACE_ALT);
            }

            Text('来源：' + item.sourceName + (item.publishedAt.length > 0 ? ' · ' + item.publishedAt : ''))
              .fontSize(12)
              .fontColor(GradTheme.TEXT_MUTED)
              .width('100%');
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%');
        }
        .constraintSize({ maxHeight: 280 });

        Row({ space: 8 }) {
          Button(item.favorite ? '取消收藏' : '收藏')
            .fontSize(13)
            .height(38)
            .layoutWeight(1)
            .fontColor('#D97706')
            .backgroundColor('#FFFBEB')
            .onClick(() => {
              void this.toggleIntelFavorite(item.id, isGossip);
            });
          Button('复制摘要')
            .fontSize(13)
            .height(38)
            .layoutWeight(1)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .onClick(() => {
              this.copyItemText(item);
            });
          Button('删除')
            .fontSize(13)
            .height(38)
            .fontColor(GradTheme.DANGER)
            .backgroundColor(GradTheme.DANGER_BG)
            .onClick(() => {
              void this.deleteIntelItem(item.id, isGossip);
            });
        }
        .width('100%');

        if (item.sourceUrl.length > 0) {
          Button('在内置浏览器查看原文')
            .fontSize(13)
            .height(40)
            .width('100%')
            .backgroundColor(GradTheme.PRIMARY)
            .onClick(() => {
              const u: string = item.sourceUrl;
              const t: string = item.title;
              this.selectedItem = undefined;
              this.openPage('pages/WebBrowserPage', { 'title': t, 'url': u });
            });
        }
      }
      .width('90%')
      .padding(18)
      .borderRadius(18)
      .backgroundColor(GradTheme.SURFACE);
    }
    .width('100%')
    .height('100%');
  }
}
