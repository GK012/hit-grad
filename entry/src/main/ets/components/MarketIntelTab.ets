/**
 * MarketIntelTab.ets — 「校内」主视图：哈工大官方全站检索 + 校内官方通知（含全部学院/部处自由筛选）+ 就业查询。
 *
 * 兼容双模式交互：
 *  1. 零 API Key 纯官方模式：多源并发抓取哈工大全部官方网站（可自由勾选 71 个校级/研院/32学院/24部处），
 *     自动折叠例行水贴、置顶封楼/紧急与硕博通知，支持全站官方检索并直接读取官方正文；
 *  2. 配置 API Key 增强模式：检索自动读取最新官方正文并给出严格带引用 [1] 的精准结论，
 *     同时解锁单篇通知/招聘「AI 划重点」与「AI 读原文提炼硕博要事」。
 */
import { common } from '@kit.AbilityKit';
import { uiMaterial } from '@kit.ArkUI';
import { GradAppearanceConfig } from '../common/model/GradModels';
import {
  ArticleDetailDigest,
  BUILTIN_PUBLIC_SOURCES,
  CAMPUS_FILTER_CODES,
  findPublicSourceById,
  getMarketCategoryMeta,
  HitJobItem,
  MarketAiConfig,
  MarketCategoryMeta,
  MarketFeedMeta,
  MarketIntelItem,
  OfficialSearchCitation,
  OfficialSearchResult,
  PublicSourceDef,
  QUICK_SEARCH_PRESETS
} from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import {
  AcademicTalkItem,
  CultivationMilestone,
  generateHubId,
  GradProfileConfig,
  ResearchHubHelper,
  ResearchHubState
} from '../feature/research/ResearchHubModels';
import { DATA_REVISION_KEY, GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { LiquidSegmentedControl } from './LiquidSegmentedControl';
import { MarketIntelService, MarketParseResult } from '../feature/market/MarketIntelService';
import {
  ArticleTextResult,
  JobFetchReport,
  PublicFeedFetcher,
  RealtimeFetchReport
} from '../feature/market/PublicFeedFetcher';

/** 轻量通用 LazyForEach 数据源，为校内通知与就业列表提供原生 List 节点复用与 120Hz 流畅滚动。 */
class BasicLazyDataSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  replaceAll(next: T[]): void {
    this.items = next.slice();
    for (let i: number = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }
}

@Component
export struct MarketIntelTab {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(DATA_REVISION_KEY) @Watch('onStorageChanged') dataRevision: number = 0;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  /** 0 = 校内通知 | 1 = 就业查询 */
  @State activeChannel: number = 0;
  @State config: MarketAiConfig = new MarketAiConfig();
  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();

  // 顶部跨站官方精准检索状态
  @State searchInput: string = '';
  @State searchFocused: boolean = false;
  @State isPullRefreshing: boolean = false;
  @State searchingOfficial: boolean = false;
  @State searchingAiAnswer: boolean = false;
  @State searchResult: OfficialSearchResult | undefined = undefined;

  // 栏一：校内官方通知
  @State noticeItems: MarketIntelItem[] = [];
  @State noticeMeta: MarketFeedMeta = new MarketFeedMeta();
  @State noticeCategoryFilter: string = 'all';
  @State noticeSourceFilter: string = 'all';
  @State showRoutineOverride: boolean = false;
  @State fetchingNotices: boolean = false;
  @State summarizingNotices: boolean = false;
  @State filteredNoticeCount: number = 0;

  // 栏二：就业查询
  @State jobItems: HitJobItem[] = [];
  @State jobMeta: MarketFeedMeta = new MarketFeedMeta();
  @State jobKindFilter: string = 'all';
  @State jobSearchDraft: string = '';
  @State activeJobKeyword: string = '';
  @State fetchingJobs: boolean = false;
  @State summarizingJobs: boolean = false;
  @State filteredJobCount: number = 0;

  // 状态提示
  @State statusTip: string = '';
  @State statusIsError: boolean = false;

  // 单篇官方原文 & 可选 AI 划重点详情弹窗
  @State showDetailModal: boolean = false;
  @State detailTitle: string = '';
  @State detailSource: string = '';
  @State detailDate: string = '';
  @State detailUrl: string = '';
  @State detailLoadingText: boolean = false;
  @State detailPlainText: string = '';
  @State detailAiLoading: boolean = false;
  @State detailDigest: ArticleDetailDigest | undefined = undefined;

  private autoFetchedNotices: boolean = false;
  private autoFetchedJobs: boolean = false;
  private searchReqGen: number = 0;
  private detailReqGen: number = 0;
  private blurTimer: number = -1;
  private noticeDataSource: BasicLazyDataSource<MarketIntelItem> = new BasicLazyDataSource<MarketIntelItem>();
  private jobDataSource: BasicLazyDataSource<HitJobItem> = new BasicLazyDataSource<HitJobItem>();

  aboutToDisappear(): void {
    if (this.blurTimer !== -1) {
      clearTimeout(this.blurTimer);
      this.blurTimer = -1;
    }
    this.searchReqGen++;
    this.detailReqGen++;
  }

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.appearance.themeMode, this.systemIsDark);
  }

  private syncFilteredSources(): void {
    const notices: MarketIntelItem[] = this.filteredNotices();
    this.filteredNoticeCount = notices.length;
    this.noticeDataSource.replaceAll(notices);
    const jobs: HitJobItem[] = this.filteredJobs();
    this.filteredJobCount = jobs.length;
    this.jobDataSource.replaceAll(jobs);
  }

  private async handlePullRefresh(): Promise<void> {
    GradHaptics.select();
    try {
      if (this.searchResult !== undefined && this.searchInput.trim().length > 0) {
        await this.runOfficialSearch(this.searchInput);
      } else if (this.activeChannel === 0) {
        await this.refreshOfficialNotices(false);
      } else {
        await this.refreshHitJobs(false);
      }
    } finally {
      this.isPullRefreshing = false;
    }
  }

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    await this.loadAllFromStorage();
    const accepted: boolean = await GradStorage.getInstance().hasAcceptedPrivacy();
    if (accepted && this.noticeItems.length === 0 && !this.autoFetchedNotices) {
      this.autoFetchedNotices = true;
      void this.refreshOfficialNotices(true);
    }
  }

  private onStorageChanged(): void {
    void this.loadAllFromStorage();
  }

  private async loadAllFromStorage(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    this.config = await store.loadMarketConfig();
    this.noticeItems = await store.loadMarketItems();
    this.noticeMeta = await store.loadMarketMeta();
    this.jobItems = await store.loadJobItems();
    this.jobMeta = await store.loadJobMeta();
    this.appearance = await store.loadAppearance();
    this.syncFilteredSources();
  }

  private showToast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  private setStatus(msg: string, isErr: boolean = false): void {
    this.statusTip = msg;
    this.statusIsError = isErr;
  }

  private openPage(url: string, params?: Record<string, Object>): void {
    this.getUIContext().getRouter().pushUrl({ url, params }).catch(() => {
    });
  }

  private openSourceUrl(url: string, title: string): void {
    if (url.length === 0) {
      this.showToast('该条目暂无可打开的原文链接');
      return;
    }
    this.openPage('pages/WebBrowserPage', { 'url': url, 'title': title });
  }

  // ==================== 栏一：校内官方通知抓取与 AI 原文精编 ====================

  private async refreshOfficialNotices(silent: boolean = false): Promise<void> {
    if (this.fetchingNotices) {
      return;
    }
    this.fetchingNotices = true;
    if (!silent) {
      this.setStatus('正在并发抓取 ' + this.config.enabledSourceIds.length.toString() + ' 个哈工大官方网站...');
    }
    try {
      const report: RealtimeFetchReport = await PublicFeedFetcher.fetchOfficialCampusSources(this.config);
      if (report.items.length === 0) {
        this.setStatus('暂未拉取到官方通知，请检查网络连接或点击右上角“官网筛选”确认已勾选官方源', true);
        return;
      }
      const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.noticeItems, report.items);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.updatedAt = Date.now();
      meta.totalFetched = report.items.length;
      meta.sourceLabel = report.succeededSources.length.toString() + ' 个哈工大官方源';
      meta.digestSummary = this.noticeMeta.digestSummary;

      await GradStorage.getInstance().saveMarketItems(merged);
      await GradStorage.getInstance().saveMarketMeta(meta);
      this.noticeItems = merged;
      this.noticeMeta = meta;
      this.syncFilteredSources();
      const tip: string = '已更新 ' + report.items.length.toString() + ' 条官方通知（' +
        report.succeededSources.length.toString() + ' 个官网直连' +
        (report.routineCount > 0 ? '，自动折叠例行水贴 ' + report.routineCount.toString() + ' 条' : '') + '）';
      this.setStatus(tip, false);
      if (!silent) {
        this.showToast('已同步最新校内官方通知');
      }
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : '校内官方通知刷新失败';
      this.setStatus(msg, true);
    } finally {
      this.fetchingNotices = false;
    }
  }

  private async summarizeNoticesWithAi(): Promise<void> {
    if (this.summarizingNotices) {
      return;
    }
    if (!this.config.hasAiReady()) {
      this.openPage('pages/MarketSettingsPage');
      this.showToast('AI 精编为可选增强功能，请先填入 API Key');
      return;
    }
    this.summarizingNotices = true;
    this.setStatus('正在读取最新高优官方通知正文并由 ' + this.config.model + ' 提炼硕博要事...');
    try {
      let base: MarketIntelItem[] = this.noticeItems;
      if (base.length === 0) {
        const rep: RealtimeFetchReport = await PublicFeedFetcher.fetchOfficialCampusSources(this.config);
        base = rep.items;
      }
      const parsed: MarketParseResult = await MarketIntelService.summarizeOfficialNoticesWithAi(base, this.config);
      const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(base, parsed.items);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.updatedAt = Date.now();
      meta.sourceLabel = 'AI 官方原文精编 · ' + this.config.model;
      meta.digestSummary = parsed.digestSummary;
      meta.totalFetched = merged.length;

      await GradStorage.getInstance().saveMarketItems(merged);
      await GradStorage.getInstance().saveMarketMeta(meta);
      this.noticeItems = merged;
      this.noticeMeta = meta;
      this.syncFilteredSources();
      this.setStatus('已完成官方正文提炼（共精编 ' + parsed.items.length.toString() + ' 条重点通知）');
      this.showToast('硕博要事简报已更新');
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : 'AI 提炼失败';
      this.setStatus(msg, true);
      this.showToast(msg);
    } finally {
      this.summarizingNotices = false;
    }
  }

  // ==================== 顶部统一精准检索（零 Key 官方检索 + 可选 AI 读原文问答） ====================

  private async runOfficialSearch(customQuery?: string, forceAi: boolean = false): Promise<void> {
    const q: string = (customQuery !== undefined ? customQuery : this.searchInput).trim();
    if (q.length === 0) {
      this.showToast('请输入要检索的关键词，如“正心楼封楼”“硕博答辩”');
      return;
    }
    this.searchInput = q;
    const reqGen: number = ++this.searchReqGen;
    this.searchingOfficial = true;
    this.setStatus('正在检索哈工大官方网站并自动读取候选正文...');
    try {
      const res: OfficialSearchResult = await PublicFeedFetcher.searchHitOfficial(
        q, this.noticeItems, this.jobItems
      );
      if (reqGen !== this.searchReqGen) {
        return;
      }
      this.searchResult = res;
      this.setStatus(res.statusNote, false);

      // 若已配置 API Key 且用户允许自动 AI 原文作答（或显式点击 AI 精准问答），则无缝升级为带引用的原文精准回答
      const shouldRunAi: boolean = (forceAi || this.config.enableAiSearch) &&
        this.config.hasAiReady() && res.citations.length > 0;
      if (shouldRunAi) {
        await this.enhanceSearchResultWithAi(res, reqGen);
      } else if (forceAi && !this.config.hasAiReady()) {
        this.showToast('已返回纯官方检索结果；如需 AI 自动读正文总结，请在设置中填写 API Key');
      }
    } catch (e) {
      if (reqGen !== this.searchReqGen) {
        return;
      }
      const msg: string = e instanceof Error ? e.message : '官方检索失败，请检查网络';
      this.setStatus(msg, true);
      this.showToast(msg);
    } finally {
      if (reqGen === this.searchReqGen) {
        this.searchingOfficial = false;
      }
    }
  }

  private async enhanceSearchResultWithAi(current: OfficialSearchResult, reqGen?: number): Promise<void> {
    const token: number = reqGen !== undefined ? reqGen : ++this.searchReqGen;
    if (!this.config.hasAiReady()) {
      this.openPage('pages/MarketSettingsPage');
      this.showToast('请先配置 API Key 以解锁 AI 原文精准总结');
      return;
    }
    this.searchingAiAnswer = true;
    this.setStatus('正在由 ' + this.config.model + ' 研读官方正文并生成带引用结论...');
    try {
      const enriched: OfficialSearchResult = await MarketIntelService.answerOfficialQueryWithAi(current, this.config);
      if (token !== this.searchReqGen) {
        return;
      }
      const updated: OfficialSearchResult = new OfficialSearchResult();
      updated.query = enriched.query;
      updated.usedAi = enriched.usedAi;
      updated.aiAnswer = enriched.aiAnswer;
      updated.keyPoints = enriched.keyPoints.slice();
      updated.citations = enriched.citations.slice();
      updated.matchedNotices = enriched.matchedNotices.slice();
      updated.matchedJobs = enriched.matchedJobs.slice();
      updated.searchedAt = enriched.searchedAt;
      updated.statusNote = enriched.statusNote;
      this.searchResult = updated;
      this.setStatus('已完成官方原文 AI 精准检索（基于 ' + updated.citations.length.toString() + ' 篇官网原文）', false);
    } catch (e) {
      if (token !== this.searchReqGen) {
        return;
      }
      const msg: string = e instanceof Error ? e.message : 'AI 原文总结失败（下方仍保留纯官方检索结果）';
      this.setStatus(msg, true);
    } finally {
      if (token === this.searchReqGen) {
        this.searchingAiAnswer = false;
      }
    }
  }

  private clearSearch(): void {
    this.searchReqGen++;
    this.searchingOfficial = false;
    this.searchingAiAnswer = false;
    this.searchInput = '';
    this.searchResult = undefined;
    this.statusTip = '';
  }

  // ==================== 单篇官方通知 / 招聘正文阅读与 AI 划重点 ====================

  private async openOfficialDetail(title: string, source: string, date: string, url: string, fallbackSummary: string): Promise<void> {
    const reqGen: number = ++this.detailReqGen;
    this.detailTitle = title;
    this.detailSource = source;
    this.detailDate = date;
    this.detailUrl = url;
    this.detailPlainText = fallbackSummary;
    this.detailDigest = undefined;
    this.detailAiLoading = false;
    this.showDetailModal = true;

    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      this.detailLoadingText = false;
      return;
    }
    this.detailLoadingText = true;
    try {
      const res: ArticleTextResult = await PublicFeedFetcher.fetchArticleFullText(url);
      if (reqGen !== this.detailReqGen) {
        return;
      }
      if (res.plainText.length > 20) {
        this.detailPlainText = res.plainText;
      }
      if (this.detailDate.length === 0 && res.publishedAt.length > 0) {
        this.detailDate = res.publishedAt;
      }
    } finally {
      if (reqGen === this.detailReqGen) {
        this.detailLoadingText = false;
      }
    }
  }

  private async runSingleArticleAiHighlight(): Promise<void> {
    if (this.detailAiLoading) {
      return;
    }
    if (!this.config.hasAiReady()) {
      this.showDetailModal = false;
      this.openPage('pages/MarketSettingsPage');
      this.showToast('配置 API Key 后即可一键 AI 划重点');
      return;
    }
    this.detailAiLoading = true;
    try {
      const d: ArticleDetailDigest = await MarketIntelService.summarizeSingleArticleWithAi(
        this.detailTitle, this.detailSource, this.detailDate, this.detailUrl, this.detailPlainText, this.config
      );
      this.detailDigest = d;
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : 'AI 划重点失败';
      this.showToast(msg);
    } finally {
      this.detailAiLoading = false;
    }
  }

  // ==================== 栏二：就业查询抓取与检索 ====================

  private currentJobKeywords(): string[] {
    const q: string = this.activeJobKeyword.trim();
    return q.length > 0 ? MarketIntelService.parseKeywordsInput(q) : [];
  }

  private async refreshHitJobs(silent: boolean = false): Promise<void> {
    if (this.fetchingJobs) {
      return;
    }
    this.fetchingJobs = true;
    const kws: string[] = this.currentJobKeywords();
    if (!silent) {
      this.setStatus(kws.length > 0
        ? ('正在哈工大就业网查询「' + kws.join(' / ') + '」...')
        : '正在直连哈工大就业网（job.hit.edu.cn）...');
    }
    try {
      const report: JobFetchReport = await PublicFeedFetcher.fetchHitGraduateJobs(kws, this.config.jobMasterOnly);
      if (report.items.length === 0) {
        this.setStatus('暂未拉取到哈工大就业网数据，请检查网络后重试', true);
        return;
      }
      const favMap: Map<string, boolean> = new Map<string, boolean>();
      for (let i: number = 0; i < this.jobItems.length; i++) {
        if (this.jobItems[i].favorite) {
          favMap.set(this.jobItems[i].id, true);
        }
      }
      for (let i: number = 0; i < report.items.length; i++) {
        if (favMap.get(report.items[i].id) === true) {
          report.items[i].favorite = true;
        }
      }
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.updatedAt = Date.now();
      meta.totalFetched = report.items.length;
      meta.sourceLabel = '哈工大就业网 + 今日哈工大';
      meta.digestSummary = this.jobMeta.digestSummary;

      await GradStorage.getInstance().saveJobItems(report.items);
      await GradStorage.getInstance().saveJobMeta(meta);
      this.jobItems = report.items;
      this.jobMeta = meta;
      this.syncFilteredSources();

      this.setStatus('已更新 ' + report.items.length.toString() + ' 条哈工大官方就业信息' +
        (kws.length > 0 ? ('（关键词：' + kws.join(' / ') + '）') : ''));
      if (!silent) {
        this.showToast('就业信息已更新');
      }
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : '就业信息抓取失败';
      this.setStatus(msg, true);
    } finally {
      this.fetchingJobs = false;
    }
  }

  private async runJobKeywordQuery(): Promise<void> {
    this.activeJobKeyword = this.jobSearchDraft.trim();
    this.syncFilteredSources();
    await this.refreshHitJobs(false);
  }

  private async clearJobKeywordQuery(): Promise<void> {
    this.jobSearchDraft = '';
    this.activeJobKeyword = '';
    this.syncFilteredSources();
    await this.refreshHitJobs(false);
  }

  private async toggleJobMasterOnly(): Promise<void> {
    this.config.jobMasterOnly = !this.config.jobMasterOnly;
    await GradStorage.getInstance().saveMarketConfig(this.config);
    void this.refreshHitJobs(false);
  }

  private async summarizeJobsWithAi(): Promise<void> {
    if (this.summarizingJobs) {
      return;
    }
    if (!this.config.hasAiReady()) {
      this.openPage('pages/MarketSettingsPage');
      this.showToast('请先配置 API Key 以解锁 AI 就业简报');
      return;
    }
    this.summarizingJobs = true;
    this.setStatus('正在生成哈工大就业简报...');
    try {
      const digest: string = await MarketIntelService.summarizeJobsWithAi(
        this.filteredJobs(), this.currentJobKeywords(), this.config
      );
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.updatedAt = Date.now();
      meta.sourceLabel = 'AI 就业简报 · ' + this.config.model;
      meta.digestSummary = digest;
      meta.totalFetched = this.jobItems.length;
      await GradStorage.getInstance().saveJobMeta(meta);
      this.jobMeta = meta;
      this.setStatus('就业简报已生成');
      this.showToast('AI 就业简报已更新');
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : '生成失败';
      this.setStatus(msg, true);
      this.showToast(msg);
    } finally {
      this.summarizingJobs = false;
    }
  }

  // ==================== 筛选与收藏辅助 ====================

  private async toggleNoticeFavorite(itemId: string): Promise<void> {
    GradHaptics.tick();
    const next: MarketIntelItem[] = this.noticeItems.map((it: MarketIntelItem): MarketIntelItem => {
      if (it.id === itemId) {
        it.favorite = !it.favorite;
      }
      return it;
    });
    this.noticeItems = next;
    this.syncFilteredSources();
    await GradStorage.getInstance().saveMarketItems(next);
  }

  private async toggleJobFavorite(jobId: string): Promise<void> {
    GradHaptics.tick();
    const next: HitJobItem[] = this.jobItems.map((j: HitJobItem): HitJobItem => {
      if (j.id === jobId) {
        j.favorite = !j.favorite;
      }
      return j;
    });
    this.jobItems = next;
    this.syncFilteredSources();
    await GradStorage.getInstance().saveJobItems(next);
  }

  private routineNoticeCount(): number {
    let n: number = 0;
    for (let i: number = 0; i < this.noticeItems.length; i++) {
      if (this.noticeItems[i].isRoutine) {
        n++;
      }
    }
    return n;
  }

  private filteredNotices(): MarketIntelItem[] {
    const hideRoutine: boolean = this.config.hideRoutineNotices && !this.showRoutineOverride;
    const out: MarketIntelItem[] = [];
    for (let i: number = 0; i < this.noticeItems.length; i++) {
      const it: MarketIntelItem = this.noticeItems[i];
      if (this.noticeCategoryFilter === 'fav') {
        if (!it.favorite) continue;
      } else {
        if (hideRoutine && it.isRoutine) continue;
        if (this.noticeCategoryFilter !== 'all' && it.category !== this.noticeCategoryFilter) continue;
      }
      if (this.noticeSourceFilter === 'group_grad' && it.sourceGroup !== 'grad') continue;
      if (this.noticeSourceFilter === 'group_college' && it.sourceGroup !== 'college') continue;
      if (this.noticeSourceFilter === 'group_office' && it.sourceGroup !== 'office') continue;
      if (this.noticeSourceFilter !== 'all' &&
        !this.noticeSourceFilter.startsWith('group_') &&
        it.sourceId !== this.noticeSourceFilter) {
        continue;
      }
      out.push(it);
    }
    return out;
  }

  private enabledCollegeAndOfficePills(): PublicSourceDef[] {
    const out: PublicSourceDef[] = [];
    for (let i: number = 0; i < this.config.enabledSourceIds.length; i++) {
      const def: PublicSourceDef | undefined = findPublicSourceById(this.config.enabledSourceIds[i]);
      if (def !== undefined && (def.group === 'college' || def.group === 'office')) {
        out.push(def);
      }
    }
    return out;
  }

  private filteredJobs(): HitJobItem[] {
    const kws: string[] = this.currentJobKeywords();
    const out: HitJobItem[] = [];
    for (let i: number = 0; i < this.jobItems.length; i++) {
      const j: HitJobItem = this.jobItems[i];
      if (this.jobKindFilter === 'fav' && !j.favorite) continue;
      if (this.jobKindFilter !== 'all' && this.jobKindFilter !== 'fav' && j.kind !== this.jobKindFilter) continue;
      if (kws.length > 0 && j.matchedMajors.length === 0) {
        const hay: string = (j.title + ' ' + j.company + ' ' + j.industry + ' ' + j.location + ' ' + j.summary).toLowerCase();
        let hit: boolean = false;
        for (let k: number = 0; k < kws.length; k++) {
          if (hay.includes(kws[k].toLowerCase())) {
            hit = true;
            break;
          }
        }
        if (!hit) continue;
      }
      out.push(j);
    }
    return out;
  }

  private formatUpdatedTime(ts: number): string {
    if (ts <= 0) return '尚未同步';
    const d: Date = new Date(ts);
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mm: string = d.getMinutes().toString().padStart(2, '0');
    return hh + ':' + mm;
  }

  private switchChannel(ch: number): void {
    this.activeChannel = ch;
    this.statusTip = '';
    if (ch === 1 && this.jobItems.length === 0 && !this.autoFetchedJobs) {
      this.autoFetchedJobs = true;
      void this.refreshHitJobs(false);
    }
  }

  // ==================== 主界面渲染 ====================

  build() {
    Stack() {
      Column() {
        // 顶部标题栏
        this.topHeader();

        // 统一哈工大官方跨站精准检索栏
        this.officialSearchBar();

        // 两大专栏切换（校内通知 | 就业查询）
        if (this.searchResult === undefined) {
          this.channelSwitchBar();
        }

        // 状态提示条
        if (this.statusTip.length > 0) {
          Text(this.statusTip)
            .fontSize(11)
            .lineHeight(16)
            .fontColor(this.statusIsError ? GradTheme.DANGER : GradTheme.PRIMARY)
            .width('100%')
            .padding({ left: 16, right: 16, top: 5, bottom: 5 })
            .backgroundColor(this.statusIsError ? GradTheme.DANGER_BG : GradTheme.PRIMARY_SOFT);
        }

        // 鸿蒙原生下拉刷新 + 节点复用 List（120Hz 顺滑滚动）
        Refresh({ refreshing: $$this.isPullRefreshing }) {
          List({ space: 10 }) {
            if (this.searchResult !== undefined) {
              ListItem() {
                this.searchResultView(this.searchResult);
              }
            } else if (this.activeChannel === 0) {
              ListItem() {
                this.campusNoticeHeaderBlock();
              }
              if (this.filteredNoticeCount === 0) {
                ListItem() {
                  Column({ space: 8 }) {
                    Text(this.fetchingNotices ? '正在同步哈工大官方网站通知...' : '当前筛选条件下暂无官方通知')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT);
                    Text('下拉即可刷新，或前往“官网筛选”勾选所在学院。')
                      .fontSize(12)
                      .fontColor(GradTheme.TEXT_MUTED)
                      .textAlign(TextAlign.Center);
                  }
                  .width('100%')
                  .padding(24)
                  .backgroundColor(GradTheme.SURFACE)
                  .borderRadius(14);
                }
              } else {
                LazyForEach(this.noticeDataSource, (item: MarketIntelItem) => {
                  ListItem() {
                    this.noticeCard(item);
                  }
                }, (item: MarketIntelItem) => item.id + '_' + (item.favorite ? '1' : '0') + '_' + (item.aiSummarized ? 'a' : 'r'));
              }
            } else {
              ListItem() {
                this.hitJobsHeaderBlock();
              }
              if (this.filteredJobCount === 0) {
                ListItem() {
                  Column({ space: 8 }) {
                    Text(this.fetchingJobs ? '正在直连哈工大就业信息网...' : '当前条件下暂无就业信息')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT);
                    Text('下拉即可刷新，或清空关键词查看全校最新招聘与宣讲。')
                      .fontSize(12)
                      .fontColor(GradTheme.TEXT_MUTED);
                  }
                  .width('100%')
                  .padding(24)
                  .backgroundColor(GradTheme.SURFACE)
                  .borderRadius(14);
                }
              } else {
                LazyForEach(this.jobDataSource, (job: HitJobItem) => {
                  ListItem() {
                    this.jobCard(job);
                  }
                }, (job: HitJobItem) => job.id + '_' + (job.favorite ? '1' : '0') + '_' + job.matchedMajors.join(','));
              }
            }
          }
          .width('100%')
          .height('100%')
          .cachedCount(6)
          .contentStartOffset(8)
          .contentEndOffset(this.navBarInset + 86)
          .padding({ left: 16, right: 16 })
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .scrollBar(BarState.Off);
        }
        .pullToRefresh(true)
        .onRefreshing(() => {
          void this.handlePullRefresh();
        })
        .layoutWeight(1)
        .width('100%');
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent);

      // 官方正文阅读与可选 AI 划重点液态玻璃半模态
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showDetailModal, this.articleDetailSheet(), {
          height: SheetSize.MEDIUM,
          detents: [SheetSize.MEDIUM, SheetSize.LARGE],
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: GradTheme.safeImmersiveMaterial(
            true, true, this.isDarkTheme(), this.appearance.liquidGlass
          ),
          onDisappear: () => {
            this.showDetailModal = false;
          }
        });
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private topHeader() {
    Row({ space: 8 }) {
      Text('校内')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT);
      Text(this.config.enabledSourceIds.length.toString() + ' 官网' +
        (this.config.hasAiReady() ? ' · AI 精读' : ' · 下拉刷新'))
        .fontSize(11)
        .fontColor(GradTheme.TEXT_MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1);

      Button('查人员')
        .height(34)
        .padding({ left: 11, right: 11 })
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(17)
        .clickEffect(GradTheme.lightPressFeedback())
        .onClick(() => {
          GradHaptics.tick();
          this.openPage('pages/PeopleSearchPage');
        });

      Button('官网筛选')
        .height(34)
        .padding({ left: 12, right: 12 })
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(GradTheme.PRIMARY)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .borderRadius(17)
        .clickEffect(GradTheme.lightPressFeedback())
        .onClick(() => {
          GradHaptics.tick();
          this.openPage('pages/MarketSettingsPage');
        });
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: this.statusBarInset + 6, bottom: 6 })
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private officialSearchBar() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .fontColor([GradTheme.TEXT_MUTED]);

          TextInput({
            text: this.searchInput,
            placeholder: '搜全校官网：正心楼封楼 / 博士答辩 / 校招...'
          })
            .layoutWeight(1)
            .height(36)
            .fontSize(13)
            .backgroundColor(Color.Transparent)
            .padding({ left: 2, right: 4 })
            .onFocus(() => {
              if (this.blurTimer !== -1) {
                clearTimeout(this.blurTimer);
                this.blurTimer = -1;
              }
              this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
                this.searchFocused = true;
              });
            })
            .onBlur(() => {
              // 延时 180ms 收起热词栏，避免点选预设热词时 onBlur 抢先销毁按钮导致点击失效
              if (this.blurTimer !== -1) {
                clearTimeout(this.blurTimer);
              }
              this.blurTimer = setTimeout(() => {
                this.blurTimer = -1;
                this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
                  this.searchFocused = false;
                });
              }, 180);
            })
            .onChange((v: string) => {
              this.searchInput = v;
              if (v.trim().length === 0 && this.searchResult !== undefined) {
                this.searchResult = undefined;
              }
            })
            .onSubmit(() => {
              this.searchFocused = false;
              void this.runOfficialSearch();
            });

          if (this.searchInput.length > 0) {
            Text('清空')
              .fontSize(11)
              .fontColor(GradTheme.TEXT_MUTED)
              .padding({ left: 4, right: 6 })
              .onClick(() => this.clearSearch());
          }
        }
        .layoutWeight(1)
        .height(40)
        .padding({ left: 12, right: 8 })
        .backgroundColor(GradTheme.SURFACE)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .borderRadius(12);

        if (this.searchInput.trim().length > 0 || this.searchFocused || this.searchingOfficial) {
          Button(this.searchingOfficial ? '检索中' : (this.config.hasAiReady() && this.config.enableAiSearch ? 'AI 查' : '搜索'))
            .height(40)
            .padding({ left: 14, right: 14 })
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
            .clickEffect(GradTheme.lightPressFeedback())
            .enabled(!this.searchingOfficial)
            .onClick(() => {
              this.searchFocused = false;
              void this.runOfficialSearch();
            });
        }
      }
      .width('100%');

      // 预设热词仅在聚焦搜索框时展开，平时把首屏阅读空间完全让给通知内容
      if (this.searchFocused) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(QUICK_SEARCH_PRESETS, (preset: string) => {
              Text(preset)
                .fontSize(12)
                .fontColor(this.searchInput === preset ? Color.White : GradTheme.TEXT_SECONDARY)
                .backgroundColor(this.searchInput === preset ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .borderRadius(999)
                .onClick(() => {
                  GradHaptics.tick();
                  this.searchFocused = false;
                  void this.runOfficialSearch(preset);
                });
            }, (preset: string) => preset);
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%');
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 2, bottom: 6 })
    .backgroundColor(GradTheme.BG);
  }

  /** 液态玻璃弹簧透镜分段控制器（修复 width+margin 横向溢出） */
  @Builder
  private channelSwitchBar() {
    Column() {
      LiquidSegmentedControl({
        labels: [
          this.noticeItems.length > 0 ? ('校内官方通知 (' + this.noticeItems.length.toString() + ')') : '校内官方通知',
          this.jobItems.length > 0 ? ('就业查询 (' + this.jobItems.length.toString() + ')') : '就业查询'
        ],
        selectedIndex: this.activeChannel,
        isDark: this.isDarkTheme(),
        onSelect: (idx: number) => {
          this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
            this.switchChannel(idx);
          });
        }
      });
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 2, bottom: 6 });
  }

  @Builder
  private channelTabBtn(idx: number, label: string, countText: string) {
    Row({ space: 6 }) {
      Text(label)
        .fontSize(13.5)
        .fontWeight(this.activeChannel === idx ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.activeChannel === idx ? GradTheme.TEXT : GradTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
      if (countText !== '0') {
        Text(countText)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.activeChannel === idx ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED)
          .backgroundColor(this.activeChannel === idx ? GradTheme.PRIMARY_SOFT : Color.Transparent)
          .padding({ left: 6, right: 6, top: 1, bottom: 1 })
          .borderRadius(999);
      }
    }
    .justifyContent(FlexAlign.Center)
    .layoutWeight(1)
    .height(36)
    .padding({ left: 8, right: 8 })
    .backgroundColor(this.activeChannel === idx ?
      (this.isDarkTheme() ? '#2A374C' : GradTheme.SURFACE) : Color.Transparent)
    .borderRadius(10)
    .shadow(this.activeChannel === idx ?
      { radius: 6, color: this.isDarkTheme() ? '#33000000' : '#140F172A', offsetX: 0, offsetY: 1 } : undefined)
    .clickEffect(GradTheme.lightPressFeedback())
    .animation({ curve: GradTheme.springFast() })
    .onClick(() => {
      if (this.activeChannel !== idx) {
        GradHaptics.tick();
      }
      this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
        this.switchChannel(idx);
      });
    });
  }

  // ==================== 精准检索结果视图（同时兼容纯官方模式 & AI 原文模式） ====================

  @Builder
  private searchResultView(res: OfficialSearchResult) {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('全校官方检索：「' + res.query + '」')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text(res.statusNote)
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Button('返回列表')
          .height(30)
          .padding({ left: 10, right: 10 })
          .fontSize(11)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(8)
          .onClick(() => this.clearSearch());
      }
      .width('100%');

      // AI 读官方原文精准结论卡片（若已运行 AI）
      if (res.usedAi && res.aiAnswer.length > 0) {
        Column({ space: 8 }) {
          Row() {
            Text('AI 官方原文精准结论')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.PRIMARY)
              .layoutWeight(1);
            Text(this.config.model)
              .fontSize(10.5)
              .fontColor(GradTheme.PRIMARY)
              .backgroundColor(GradTheme.SURFACE)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(999);
          }
          .width('100%');

          Text(res.aiAnswer)
            .fontSize(13)
            .lineHeight(21)
            .fontColor(GradTheme.TEXT)
            .width('100%');

          if (res.keyPoints.length > 0) {
            Column({ space: 4 }) {
              ForEach(res.keyPoints, (pt: string, idx: number) => {
                Text('• ' + pt)
                  .fontSize(12)
                  .lineHeight(18)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .width('100%');
              }, (pt: string, idx: number) => idx.toString() + pt);
            }
            .width('100%')
            .padding(10)
            .backgroundColor(GradTheme.SURFACE)
            .borderRadius(10);
          }

          Text('以上结论严格基于下方抓取的哈工大官网原文提炼，可点击任意引用核对原公告。')
            .fontSize(10)
            .fontColor(GradTheme.TEXT_MUTED)
            .width('100%');
        }
        .width('100%')
        .padding(14)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .borderRadius(14);
      } else if (res.citations.length > 0) {
        // 纯官方模式：优雅提供可选升级入口，绝不强迫
        Row({ space: 8 }) {
          Text(this.searchingAiAnswer
            ? '正在研读官方正文生成精准回答...'
            : (this.config.hasAiReady()
              ? '已抓取前 ' + res.citations.length.toString() + ' 篇官方正文，可一键用 AI 综合归纳'
              : '当前为纯官方检索结果（已直接提取原文关键段落）'))
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .layoutWeight(1);

          if (this.config.hasAiReady()) {
            Button(this.searchingAiAnswer ? '归纳中' : 'AI 归纳正文')
              .height(32)
              .padding({ left: 10, right: 10 })
              .fontSize(11.5)
              .fontColor(Color.White)
              .backgroundColor(GradTheme.PRIMARY_FILL)
              .borderRadius(8)
              .enabled(!this.searchingAiAnswer)
              .onClick(() => {
                void this.enhanceSearchResultWithAi(res);
              });
          } else {
            Text('配置 AI ›')
              .fontSize(11)
              .fontColor(GradTheme.PRIMARY)
              .onClick(() => this.openPage('pages/MarketSettingsPage'));
          }
        }
        .width('100%')
        .padding(10)
        .backgroundColor(GradTheme.SURFACE)
        .borderRadius(12);
      }

      // 官方正文命中引用列表（前 6~8 条带精准正文切片）
      if (res.citations.length > 0) {
        Text('命中的哈工大官方原文（点击阅读完整正文）')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .width('100%');

        ForEach(res.citations, (cit: OfficialSearchCitation) => {
          Column({ space: 6 }) {
            Row({ space: 6 }) {
              Text('[' + cit.index.toString() + ']')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(Color.White)
                .backgroundColor(cit.itemType === 'job' ? '#059669' : GradTheme.PRIMARY_FILL)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6);

              Text(cit.sourceName)
                .fontSize(11)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1);

              Text(cit.publishedAt.length > 0 ? cit.publishedAt : '官方')
                .fontSize(11)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            .width('100%');

            Text(cit.title)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT)
              .lineHeight(20)
              .width('100%');

            if (cit.snippet.length > 0) {
              Text(cit.snippet)
                .fontSize(12)
                .lineHeight(18)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .maxLines(4)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%');
            }

            Row({ space: 12 }) {
              Text('阅读正文 / AI 划重点 ›')
                .fontSize(11)
                .fontColor(GradTheme.PRIMARY)
                .onClick(() => {
                  void this.openOfficialDetail(cit.title, cit.sourceName, cit.publishedAt, cit.url, cit.fullText || cit.snippet);
                });
              if (cit.url.length > 0) {
                Text('浏览器打开官网')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .onClick(() => this.openSourceUrl(cit.url, cit.title));
              }
            }
            .width('100%');
          }
          .width('100%')
          .padding(12)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(14)
          .onClick(() => {
            void this.openOfficialDetail(cit.title, cit.sourceName, cit.publishedAt, cit.url, cit.fullText || cit.snippet);
          });
        }, (cit: OfficialSearchCitation) => cit.index.toString() + cit.url + cit.title);
      } else {
        Column({ space: 8 }) {
          Text('未在哈工大官网查到与「' + res.query + '」直接匹配的记录')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.TEXT);
          Text('建议缩短关键词（例如用“正心楼”或“封楼”或“答辩”），或在右上角“官网筛选”中勾选你的所在学院后刷新。')
            .fontSize(12)
            .lineHeight(18)
            .fontColor(GradTheme.TEXT_MUTED)
            .textAlign(TextAlign.Center);
        }
        .width('100%')
        .padding(24)
        .backgroundColor(GradTheme.SURFACE)
        .borderRadius(14);
      }

      // 附带命中的更多官方通知 / 就业岗位
      if (res.matchedJobs.length > 0) {
        Text('同步命中的哈工大就业信息（' + res.matchedJobs.length.toString() + '）')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .width('100%');
        ForEach(res.matchedJobs.slice(0, 5), (job: HitJobItem) => {
          this.jobCard(job);
        }, (job: HitJobItem) => 'sjob_' + job.id);
      }
    }
    .width('100%');
  }

  // ==================== 栏一视图：哈工大校内官方通知 ====================

  @Builder
  private campusNoticeHeaderBlock() {
    Column({ space: 10 }) {
      // 专题分类筛选条（深浅色自适应语义色彩，彻底消除暗黑模式刺眼白底）
      Scroll() {
        Row({ space: 6 }) {
          this.topicChip('all', '全部', GradTheme.PRIMARY, GradTheme.PRIMARY_SOFT, GradTheme.PRIMARY_FILL);
          ForEach(CAMPUS_FILTER_CODES, (code: string) => {
            this.topicChipByCode(code);
          }, (code: string) => code);
          this.topicChip('fav', '收藏', GradTheme.WARNING, GradTheme.WARNING_BG, '#B45309');
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      // 来源快筛 + 水贴折叠开关
      Scroll() {
        Row({ space: 6 }) {
          this.sourceFilterChip('all', '全部已选官网');
          this.sourceFilterChip('group_grad', '研院硕博专项');
          if (this.enabledCollegeAndOfficePills().length > 0) {
            this.sourceFilterChip('group_college', '已选学院');
          }
          ForEach(this.enabledCollegeAndOfficePills(), (def: PublicSourceDef) => {
            this.sourceFilterChip(def.id, def.name);
          }, (def: PublicSourceDef) => 'sf_' + def.id);

          Text('+ 勾选学院/官网')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(999)
            .onClick(() => this.openPage('pages/MarketSettingsPage'));
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      // 同步信息 + 例行水贴折叠切换 + 可选 AI 精编入口
      Row({ space: 8 }) {
        Text('更新 ' + this.formatUpdatedTime(this.noticeMeta.updatedAt) + ' · 显示 ' +
          this.filteredNoticeCount.toString() + ' 条')
          .fontSize(11)
          .fontColor(GradTheme.TEXT_MUTED)
          .layoutWeight(1);

        if (this.routineNoticeCount() > 0) {
          Text((this.config.hideRoutineNotices && !this.showRoutineOverride)
            ? ('已折叠例行(' + this.routineNoticeCount().toString() + ')')
            : ('隐藏例行(' + this.routineNoticeCount().toString() + ')'))
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .backgroundColor(GradTheme.SURFACE)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(8)
            .onClick(() => {
              GradHaptics.tick();
              this.showRoutineOverride = !this.showRoutineOverride;
              this.syncFilteredSources();
            });
        }

        if (this.config.hasAiReady()) {
          Button(this.summarizingNotices ? '精编中' : 'AI 读正文提炼')
            .height(28)
            .padding({ left: 10, right: 10 })
            .fontSize(11)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(8)
            .enabled(!this.summarizingNotices && this.noticeItems.length > 0)
            .onClick(() => {
              void this.summarizeNoticesWithAi();
            });
        }
      }
      .width('100%');

      // 可选 AI 硕博要事简报卡（仅当用户生成过简报时展示，纯官方模式下零打扰）
      if (this.noticeMeta.digestSummary.length > 0) {
        Column({ space: 6 }) {
          Row() {
            Text('硕博要事简报（基于官网正文）')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.PRIMARY)
              .layoutWeight(1);
            Text(this.noticeMeta.sourceLabel)
              .fontSize(10)
              .fontColor(GradTheme.TEXT_MUTED);
          }
          .width('100%');
          Text(this.noticeMeta.digestSummary)
            .fontSize(12)
            .lineHeight(19)
            .fontColor(GradTheme.TEXT)
            .width('100%');
        }
        .width('100%')
        .padding(12)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .borderRadius(14);
      }
    }
    .width('100%');
  }

  @Builder
  private topicChipByCode(code: string) {
    this.topicChip(
      code,
      getMarketCategoryMeta(code).label,
      this.isDarkTheme() ? getMarketCategoryMeta(code).darkAccentColor : getMarketCategoryMeta(code).accentColor,
      this.isDarkTheme() ? getMarketCategoryMeta(code).darkSoftBgColor : getMarketCategoryMeta(code).softBgColor,
      this.isDarkTheme() ? getMarketCategoryMeta(code).darkFillColor : getMarketCategoryMeta(code).accentColor
    );
  }

  @Builder
  private topicChip(code: string, label: string, accent: ResourceColor, softBg: ResourceColor, fillBg: ResourceColor) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.noticeCategoryFilter === code ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.noticeCategoryFilter === code ? Color.White : accent)
      .backgroundColor(this.noticeCategoryFilter === code ? fillBg : softBg)
      .padding({ left: 11, right: 11, top: 6, bottom: 6 })
      .borderRadius(999)
      .onClick(() => {
        GradHaptics.tick();
        this.noticeCategoryFilter = code;
        this.syncFilteredSources();
      });
  }

  /** 修复暗黑模式白底白字缺陷：选中态在夜间用高对比深蓝灰 #2B3A52（白字 10.9:1），白天用墨蓝 #1E293B（白字 14.7:1） */
  @Builder
  private sourceFilterChip(code: string, label: string) {
    Text(label)
      .fontSize(11.5)
      .fontWeight(this.noticeSourceFilter === code ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.noticeSourceFilter === code ? Color.White : GradTheme.TEXT_SECONDARY)
      .backgroundColor(this.noticeSourceFilter === code ?
        (this.isDarkTheme() ? '#2B3A52' : '#1E293B') : GradTheme.SURFACE)
      .border({
        width: 0.6,
        color: this.noticeSourceFilter === code ?
          (this.isDarkTheme() ? '#60A5FA' : '#1E293B') : GradTheme.DIVIDER
      })
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(999)
      .onClick(() => {
        GradHaptics.tick();
        this.noticeSourceFilter = code;
        this.syncFilteredSources();
      });
  }

  @Builder
  private noticeCard(item: MarketIntelItem) {
    Column({ space: 7 }) {
      Row({ space: 6 }) {
        Text(getMarketCategoryMeta(item.category).shortLabel)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isDarkTheme() ?
            getMarketCategoryMeta(item.category).darkAccentColor :
            getMarketCategoryMeta(item.category).accentColor)
          .backgroundColor(this.isDarkTheme() ?
            getMarketCategoryMeta(item.category).darkSoftBgColor :
            getMarketCategoryMeta(item.category).softBgColor)
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(6);

        Text(item.sourceName)
          .fontSize(11.5)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);

        if (item.aiSummarized) {
          Text('AI 精编')
            .fontSize(10.5)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(6);
        }

        Text(item.publishedAt)
          .fontSize(11)
          .fontColor(GradTheme.TEXT_MUTED);

        Text(item.favorite ? '★' : '☆')
          .fontSize(17)
          .fontColor(item.favorite ? GradTheme.WARNING : GradTheme.TEXT_MUTED)
          .padding({ left: 6, right: 2, top: 2, bottom: 2 })
          .accessibilityText(item.favorite ? '取消收藏' : '收藏此通知')
          .onClick(() => {
            void this.toggleNoticeFavorite(item.id);
          });
      }
      .width('100%');

      Text(item.title)
        .fontSize(14.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(item.isRoutine ? GradTheme.TEXT_SECONDARY : GradTheme.TEXT)
        .lineHeight(21)
        .width('100%');

      if (item.summary.length > 0) {
        Text(item.summary)
          .fontSize(12.5)
          .lineHeight(19)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%');
      }

      if (item.highlights.length > 0) {
        Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 5, unit: 1 }, cross: { value: 5, unit: 1 } } }) {
          ForEach(item.highlights, (h: string, idx: number) => {
            Text(h)
              .fontSize(11)
              .fontColor(GradTheme.PRIMARY)
              .backgroundColor(GradTheme.PRIMARY_SOFT)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(6);
          }, (h: string, idx: number) => idx.toString() + h);
        }
        .width('100%');
      }

      if (MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).length > 0) {
        Row({ space: 4 }) {
          Text('命中关注：' + MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).slice(0, 3).join(' · '))
            .fontSize(11)
            .fontColor(GradTheme.WARNING)
            .backgroundColor(GradTheme.WARNING_BG)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(6);
        }
        .width('100%');
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .borderRadius(16)
    .border({
      width: item.category === 'urgent' ? 1 : 0.6,
      color: item.category === 'urgent' ? GradTheme.DANGER : GradTheme.DIVIDER
    })
    .clickEffect(GradTheme.pressFeedback())
    .onClick(() => {
      void this.openOfficialDetail(item.title, item.sourceName, item.publishedAt, item.sourceUrl, item.summary);
    });
  }

  // ==================== 栏二视图：就业查询 ====================

  @Builder
  private hitJobsHeaderBlock() {
    Column({ space: 10 }) {
      // 简洁的就业查询栏（不强行标专业，按需输入关键词直查 job.hit.edu.cn）
      Column({ space: 8 }) {
        Row() {
          Text('哈工大就业查询（job.hit.edu.cn）')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .layoutWeight(1);

          Text(this.config.jobMasterOnly ? '仅硕博优先' : '不限学历')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.config.jobMasterOnly ? Color.White : GradTheme.TEXT_SECONDARY)
            .backgroundColor(this.config.jobMasterOnly ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(999)
            .onClick(() => {
              void this.toggleJobMasterOnly();
            });
        }
        .width('100%');

        Row({ space: 8 }) {
          TextInput({ text: this.jobSearchDraft, placeholder: '输入单位、岗位、地点或关键词（留空看全部最新）' })
            .layoutWeight(1)
            .height(36)
            .fontSize(12)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(10)
            .onChange((v: string) => {
              this.jobSearchDraft = v;
            })
            .onSubmit(() => {
              void this.runJobKeywordQuery();
            });

          if (this.activeJobKeyword.length > 0 || this.jobSearchDraft.length > 0) {
            Button('清空')
              .height(36)
              .padding({ left: 8, right: 8 })
              .fontSize(11)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .borderRadius(10)
              .onClick(() => {
                void this.clearJobKeywordQuery();
              });
          }

          Button('查询')
            .height(38)
            .padding({ left: 14, right: 14 })
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(10)
            .onClick(() => {
              void this.runJobKeywordQuery();
            });
        }
        .width('100%');
      }
      .width('100%')
      .padding(12)
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(14);

      // 类型子筛选 + 可选 AI 就业简报
      Scroll() {
        Row({ space: 6 }) {
          this.jobKindChip('all', '全部');
          this.jobKindChip('recruit', '招聘信息');
          this.jobKindChip('talk', '专场宣讲');
          this.jobKindChip('notice', '就业公告');
          this.jobKindChip('fav', '★ 收藏');

          if (this.config.hasAiReady()) {
            Text(this.summarizingJobs ? '生成简报中...' : 'AI 就业简报')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.PRIMARY)
              .backgroundColor(GradTheme.PRIMARY_SOFT)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(999)
              .onClick(() => {
                void this.summarizeJobsWithAi();
              });
          }
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      if (this.jobMeta.digestSummary.length > 0) {
        Column({ space: 6 }) {
          Text('AI 就业简报' + (this.activeJobKeyword.length > 0 ? ('（' + this.activeJobKeyword + '）') : ''))
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.PRIMARY)
            .width('100%');
          Text(this.jobMeta.digestSummary)
            .fontSize(12)
            .lineHeight(19)
            .fontColor(GradTheme.TEXT)
            .width('100%');
        }
        .width('100%')
        .padding(12)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .borderRadius(14);
      }
    }
    .width('100%');
  }

  @Builder
  private jobKindChip(code: string, label: string) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.jobKindFilter === code ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.jobKindFilter === code ? Color.White : GradTheme.TEXT_SECONDARY)
      .backgroundColor(this.jobKindFilter === code ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE)
      .border({ width: 0.6, color: this.jobKindFilter === code ? Color.Transparent : GradTheme.DIVIDER })
      .padding({ left: 11, right: 11, top: 6, bottom: 6 })
      .borderRadius(999)
      .onClick(() => {
        GradHaptics.tick();
        this.jobKindFilter = code;
        this.syncFilteredSources();
      });
  }

  @Builder
  private jobCard(job: HitJobItem) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(job.kind === 'talk' ? '宣讲会' : (job.kind === 'notice' ? '公告' : '招聘'))
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor(job.kind === 'talk' ? GradTheme.PRIMARY : (job.kind === 'notice' ? GradTheme.PRIMARY : GradTheme.SUCCESS))
          .backgroundColor(job.kind === 'talk' ? GradTheme.PRIMARY_SOFT : (job.kind === 'notice' ? GradTheme.PRIMARY_SOFT : GradTheme.SUCCESS_BG))
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(6);

        if (job.isDefense) {
          Text('国防重点')
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.DANGER)
            .backgroundColor(GradTheme.DANGER_BG)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(6);
        }
        if (job.isCentralSoe) {
          Text('央企')
            .fontSize(10)
            .fontColor(GradTheme.WARNING)
            .backgroundColor(GradTheme.WARNING_BG)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(6);
        }

        Blank();

        Text(job.eventDate.length > 0 ? job.eventDate : job.publishDate)
          .fontSize(11)
          .fontColor(GradTheme.TEXT_MUTED);

        Text(job.favorite ? '★' : '☆')
          .fontSize(16)
          .fontColor(job.favorite ? GradTheme.WARNING : GradTheme.TEXT_MUTED)
          .padding({ left: 4 })
          .onClick(() => {
            void this.toggleJobFavorite(job.id);
          });
      }
      .width('100%');

      Text(job.title)
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .lineHeight(20)
        .width('100%');

      if (job.summary.length > 0) {
        Text(job.summary)
          .fontSize(12)
          .lineHeight(18)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%');
      }

      if (job.matchedMajors.length > 0) {
        Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 5, unit: 1 }, cross: { value: 4, unit: 1 } } }) {
          ForEach(job.matchedMajors, (m: string) => {
            Text('匹配 · ' + m)
              .fontSize(10)
              .fontColor(GradTheme.SUCCESS)
              .backgroundColor(GradTheme.SUCCESS_BG)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(6);
          }, (m: string) => m);
        }
        .width('100%');
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(GradTheme.SURFACE)
    .borderRadius(14)
    .clickEffect(GradTheme.pressFeedback())
    .onClick(() => {
      void this.openOfficialDetail(
        job.title,
        job.sourceName,
        job.eventDate.length > 0 ? job.eventDate : job.publishDate,
        job.url,
        job.summary
      );
    });
  }

  private async saveNoticeAsAcademicTalk(): Promise<void> {
    if (this.detailTitle.trim().length === 0) return;
    const store: GradStorage = GradStorage.getInstance();
    const profile: GradProfileConfig = await store.loadProfile();
    const hub: ResearchHubState = await store.loadResearchHub(profile.track);
    const talk: AcademicTalkItem = new AcademicTalkItem();
    talk.title = this.detailTitle.trim();
    talk.dateYmd = /^\d{4}-\d{2}-\d{2}/.test(this.detailDate) ?
      this.detailDate.substring(0, 10) : ResearchHubHelper.todayYmd();
    talk.speaker = this.detailSource.trim();
    talk.location = this.detailDigest?.locationOrScope ?? '';
    talk.sourceUrl = this.detailUrl;
    hub.talks.unshift(talk);
    await store.saveResearchHub(hub);
    GradHaptics.select();
    this.getUIContext().getPromptAction().showToast({ message: '已记入「硕博科研台账 · 学术报告」' });
  }

  private async saveNoticeAsMilestone(): Promise<void> {
    if (this.detailTitle.trim().length === 0) return;
    const store: GradStorage = GradStorage.getInstance();
    const profile: GradProfileConfig = await store.loadProfile();
    const hub: ResearchHubState = await store.loadResearchHub(profile.track);
    const ms: CultivationMilestone = new CultivationMilestone();
    ms.id = generateHubId('ms');
    ms.title = this.detailTitle.trim();
    ms.stage = this.detailSource.trim() || '校内通知节点';
    ms.status = 'doing';
    const rawDeadline: string = this.detailDigest?.deadlineOrTime ?? '';
    const m: RegExpExecArray | null = /(\d{4})-(\d{1,2})-(\d{1,2})/.exec(rawDeadline);
    ms.targetDateYmd = m !== null ?
      (m[1] + '-' + m[2].padStart(2, '0') + '-' + m[3].padStart(2, '0')) : '';
    ms.note = (rawDeadline.length > 0 ? '关键时间：' + rawDeadline + ' · ' : '') +
      (this.detailDigest?.aiSummary || this.detailSource);
    ms.linkedNoticeUrl = this.detailUrl;
    hub.milestones.push(ms);
    await store.saveResearchHub(hub);
    GradHaptics.select();
    this.getUIContext().getPromptAction().showToast({ message: '已写入「硕博培养时间轴」' });
  }

  // ==================== 单篇官方正文阅读 + 可选 AI 划重点弹层 ====================

  @Builder
  private articleDetailSheet() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.detailTitle)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
          Text(this.detailSource + (this.detailDate.length > 0 ? ' · ' + this.detailDate : ''))
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Text('关闭')
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10)
          .clickEffect(GradTheme.lightPressFeedback())
          .onClick(() => {
            this.showDetailModal = false;
          });
      }
      .width('100%');

      Scroll() {
        Column({ space: 10 }) {
          // AI 划重点结果区（仅当用户触发时展示）
          if (this.detailDigest !== undefined && this.detailDigest.aiGenerated) {
            Column({ space: 6 }) {
              Text('AI 原文划重点')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.PRIMARY);
              if (this.detailDigest.aiSummary.length > 0) {
                Text(this.detailDigest.aiSummary)
                  .fontSize(13)
                  .lineHeight(20)
                  .fontColor(GradTheme.TEXT);
              }
              if (this.detailDigest.targetAudience.length > 0) {
                Text('🎓 面向群体：' + this.detailDigest.targetAudience)
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              if (this.detailDigest.deadlineOrTime.length > 0) {
                Text('⏰ 关键时间：' + this.detailDigest.deadlineOrTime)
                  .fontSize(12)
                  .fontColor(GradTheme.DANGER);
              }
              if (this.detailDigest.locationOrScope.length > 0) {
                Text('📍 地点/范围：' + this.detailDigest.locationOrScope)
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              ForEach(this.detailDigest.keyPoints, (pt: string, idx: number) => {
                Text('• ' + pt)
                  .fontSize(12)
                  .lineHeight(18)
                  .fontColor(GradTheme.TEXT);
              }, (pt: string, idx: number) => idx.toString() + pt);
            }
            .width('100%')
            .padding(12)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(12)
            .alignItems(HorizontalAlign.Start);
          }

          // 官方原文正文（零 Key 即可直接阅读）
          Text(this.detailLoadingText ? '正在拉取哈工大官网正文...' : '官方原文正文')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .width('100%');

          Text(this.detailPlainText.length > 0 ? this.detailPlainText : '暂未提取到正文，请点击下方“浏览器打开原文”查看完整附件与排版。')
            .fontSize(13)
            .lineHeight(21)
            .fontColor(GradTheme.TEXT)
            .width('100%');
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start);
      }
      .layoutWeight(1)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .scrollBar(BarState.Auto);

      // 一键转存至硕博培养与科研台账（学术报告 / 培养节点）
      Row({ space: 8 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.checkmark_square')).fontSize(13).fontColor([GradTheme.SUCCESS]);
          Text('记入学术报告')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.SUCCESS);
        }
        .layoutWeight(1)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .borderRadius(10)
        .backgroundColor(GradTheme.SUCCESS_BG)
        .onClick(() => { void this.saveNoticeAsAcademicTalk(); });

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.calendar')).fontSize(13).fontColor([GradTheme.WARNING]);
          Text('写入培养时间轴')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.WARNING);
        }
        .layoutWeight(1)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .borderRadius(10)
        .backgroundColor(GradTheme.WARNING_BG)
        .onClick(() => { void this.saveNoticeAsMilestone(); });
      }
      .width('100%');

      Row({ space: 10 }) {
        Button(this.detailAiLoading ? '提炼中...' : (this.config.hasAiReady() ? 'AI 划重点' : '配置 AI 划重点'))
          .layoutWeight(1)
          .height(40)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(12)
          .clickEffect(GradTheme.lightPressFeedback())
          .enabled(!this.detailAiLoading && !this.detailLoadingText)
          .onClick(() => {
            void this.runSingleArticleAiHighlight();
          });

        Button('浏览器打开原文')
          .layoutWeight(1)
          .height(40)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(12)
          .clickEffect(GradTheme.lightPressFeedback())
          .enabled(this.detailUrl.length > 0)
          .onClick(() => {
            const targetUrl: string = this.detailUrl;
            const targetTitle: string = this.detailTitle;
            this.showDetailModal = false;
            this.openSourceUrl(targetUrl, targetTitle);
          });
      }
      .width('100%');
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }
}
