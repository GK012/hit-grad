/**
 * MarketIntelTab.ets — 底部导航栏「情报」主板块（校园集市 AI 情报看板）。
 *
 * 支持：
 *  - 分类浏览：校园八卦 / 二手买卖 / 校园福利 / 婚恋交友 / 校园综合 / 雷达命中 / 收藏
 *  - 三大接入通道：内置 ArkWeb 网页提取总结、粘贴文本 AI 归纳、自定义标准 JSON 订阅源拉取
 *  - 关键词雷达高亮、离线缓存、单条详情/收藏/复制/跳转原文
 */
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  getMarketCategoryMeta,
  MARKET_AI_PRESETS,
  MARKET_CATEGORIES,
  MarketAiConfig,
  MarketAiPreset,
  MarketCategoryMeta,
  MarketFeedMeta,
  MarketIntelItem
} from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import { DATA_REVISION_KEY, GradTheme, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradDemoData } from '../feature/demo/GradDemoData';
import { MarketIntelService, MarketParseResult } from '../feature/market/MarketIntelService';

const SAMPLE_PASTE_TEXT: string =
  '【二手】出闲置罗技 MX Master 3S 鼠标，去年双十一购入九五新，科学园自提 320 元。\n' +
  '【福利】本周四晚 18:30 活动中心 301 有新能源与 AI 前沿学术讲座，签到送定制笔记本并计入学术报告一次。\n' +
  '【八卦】听说一校区图书馆四楼自习区这周开始试行静音预约座了，大家觉得体验怎么样？\n' +
  '【脱单】研一女生 02 年，身高 165，工科在读，喜欢跑步、看展和美食，想找一位性格温和、三观正的本部男生认识一下。';

@Component
export struct MarketIntelTab {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(DATA_REVISION_KEY) @Watch('onDataChanged') dataRevision: number = 0;

  @State config: MarketAiConfig = new MarketAiConfig();
  @State items: MarketIntelItem[] = [];
  @State meta: MarketFeedMeta = new MarketFeedMeta();
  /** all | radar | gossip | trade | perk | dating | other | fav */
  @State activeFilter: string = 'all';
  @State searchKeyword: string = '';
  @State refreshingFeed: boolean = false;
  @State summarizing: boolean = false;
  @State statusMessage: string = '';

  // 粘贴总结弹窗
  @State showPasteModal: boolean = false;
  @State pasteSourceName: string = '校园集市 / 社群粘贴';
  @State pasteRawText: string = '';

  // 快捷 API Key 一键配置（无需进高级设置）
  @State quickApiKey: string = '';
  @State quickPresetIndex: number = 0;

  // 情报详情弹窗
  @State selectedItem: MarketIntelItem | undefined = undefined;

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    await this.reloadData();
  }

  private onDataChanged(): void {
    void this.reloadData();
  }

  private async reloadData(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    this.config = await store.loadMarketConfig();
    this.items = await store.loadMarketItems();
    this.meta = await store.loadMarketMeta();
    // 同步当前模型预设选中态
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

  private async saveQuickApiKeyAndRun(): Promise<void> {
    const key: string = this.quickApiKey.trim();
    if (key.length < 6) {
      this.showToast('请先粘贴你的 AI API Key');
      return;
    }
    const preset: MarketAiPreset = MARKET_AI_PRESETS[this.quickPresetIndex] ?? MARKET_AI_PRESETS[0];
    const cfg: MarketAiConfig = await GradStorage.getInstance().loadMarketConfig();
    cfg.baseUrl = preset.baseUrl;
    cfg.model = preset.model;
    cfg.apiKey = key;
    await GradStorage.getInstance().saveMarketConfig(cfg);
    this.config = cfg;
    this.quickApiKey = '';
    this.showToast('已保存 ' + preset.name + ' 密钥，正在为你抓取最新校园情报…');
    await this.refreshSmart();
  }

  /** 智能一键刷新：已配私有订阅源则拉订阅源；否则零配置直接抓取校内最新动态并 AI 汇总！ */
  private async refreshSmart(): Promise<void> {
    if (this.refreshingFeed) {
      return;
    }
    if (this.config.hasFeedUrl()) {
      this.refreshingFeed = true;
      this.statusMessage = '正在拉取自定义 JSON 订阅源…';
      try {
        const res: MarketParseResult = await MarketIntelService.fetchFeedFromUrl(this.config);
        await this.saveParsedResult(res);
        this.statusMessage = '';
        this.showToast('已更新 ' + res.items.length.toString() + ' 条校园情报');
      } catch (e) {
        const msg: string = (e as Error)?.message ?? '订阅源拉取失败';
        this.statusMessage = msg;
        this.showToast(msg);
      } finally {
        this.refreshingFeed = false;
      }
      return;
    }

    if (!this.config.hasAiReady()) {
      this.showToast('请先在上方填入你的 AI API Key，其他已全部预填好');
      return;
    }

    this.refreshingFeed = true;
    this.statusMessage = '正在抓取今日哈工大 & 研究生院最新动态并调用 AI 分类提炼…';
    try {
      const res: MarketParseResult = await MarketIntelService.fetchLiveCampusDigestWithAi(this.config);
      await this.saveParsedResult(res);
      this.statusMessage = '';
      this.showToast('AI 已为你提炼 ' + res.items.length.toString() + ' 条最新校园情报');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? '一键刷新失败';
      this.statusMessage = msg;
      this.showToast(msg);
    } finally {
      this.refreshingFeed = false;
    }
  }

  private async runPasteSummarize(): Promise<void> {
    if (this.summarizing) {
      return;
    }
    if (!this.config.hasAiReady()) {
      this.showToast('请先配置 AI 接口（Base URL 与 API Key）');
      this.showPasteModal = false;
      this.openPage('pages/MarketSettingsPage');
      return;
    }
    const text: string = this.pasteRawText.trim();
    if (text.length < 8) {
      this.showToast('请先粘贴至少一段校园帖子文本');
      return;
    }
    this.summarizing = true;
    this.statusMessage = 'AI 正在去噪、分类并提炼要点…';
    try {
      const src: string = this.pasteSourceName.trim().length > 0 ? this.pasteSourceName.trim() : '文本导入';
      const res: MarketParseResult = await MarketIntelService.summarizeWithAi(text, src, '', this.config);
      await this.saveParsedResult(res);
      this.showPasteModal = false;
      this.pasteRawText = '';
      this.statusMessage = '';
      this.showToast('AI 已提炼 ' + res.items.length.toString() + ' 条情报');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? 'AI 总结失败';
      this.statusMessage = msg;
      this.showToast(msg);
    } finally {
      this.summarizing = false;
    }
  }

  private async saveParsedResult(res: MarketParseResult): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    const existing: MarketIntelItem[] = await store.loadMarketItems();
    const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(existing, res.items);
    const meta: MarketFeedMeta = new MarketFeedMeta();
    meta.digestSummary = res.digestSummary;
    meta.updatedAt = Date.now();
    meta.sourceLabel = res.sourceLabel.length > 0 ? res.sourceLabel : 'AI 整理';
    await store.saveMarketItems(merged);
    await store.saveMarketMeta(meta);
    await this.reloadData();
  }

  private async loadDemoPreview(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    const demoItems: MarketIntelItem[] = GradDemoData.createDemoMarketItems();
    const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(this.items, demoItems);
    await store.saveMarketItems(merged);
    await store.saveMarketMeta(GradDemoData.createDemoMarketMeta());
    await this.reloadData();
    this.showToast('已载入示例校园情报，可点击体验分类与筛选');
  }

  private async tryReadClipboard(): Promise<void> {
    try {
      const data: pasteboard.PasteData = await pasteboard.getSystemPasteboard().getData();
      const text: string = data.getPrimaryText();
      if (text !== undefined && text !== null && text.trim().length > 0) {
        this.pasteRawText = text.trim();
        this.showToast('已从剪贴板读取 ' + this.pasteRawText.length.toString() + ' 字');
      } else {
        this.showToast('剪贴板为空，请直接在输入框内长按粘贴');
      }
    } catch (_) {
      this.showToast('系统限制静默读剪贴板，请直接在下方输入框长按粘贴');
    }
  }

  private async toggleFavorite(itemId: string): Promise<void> {
    this.items = this.items.map((item: MarketIntelItem): MarketIntelItem => {
      if (item.id === itemId) {
        item.favorite = !item.favorite;
        if (this.selectedItem !== undefined && this.selectedItem.id === itemId) {
          this.selectedItem = item;
        }
      }
      return item;
    });
    await GradStorage.getInstance().saveMarketItems(this.items);
  }

  private async deleteItem(itemId: string): Promise<void> {
    this.items = this.items.filter((item: MarketIntelItem): boolean => item.id !== itemId);
    if (this.selectedItem !== undefined && this.selectedItem.id === itemId) {
      this.selectedItem = undefined;
    }
    await GradStorage.getInstance().saveMarketItems(this.items);
    this.showToast('已删除该条情报');
  }

  private copyItemText(item: MarketIntelItem): void {
    try {
      const cat: MarketCategoryMeta = getMarketCategoryMeta(item.category);
      let text: string = '[' + cat.label + '] ' + item.title + '\n' + item.summary;
      if (item.highlights.length > 0) {
        text += '\n要点：' + item.highlights.join(' | ');
      }
      if (item.sourceUrl.length > 0) {
        text += '\n链接：' + item.sourceUrl;
      }
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.showToast('已复制情报摘要到剪贴板');
    } catch (_) {
      this.showToast('复制失败');
    }
  }

  private countByCategory(code: string): number {
    let n: number = 0;
    for (let i: number = 0; i < this.items.length; i++) {
      if (code === 'all') {
        n++;
      } else if (code === 'fav') {
        if (this.items[i].favorite) n++;
      } else if (code === 'radar') {
        if (MarketIntelService.matchWatchKeywords(this.items[i], this.config.watchKeywords).length > 0) n++;
      } else if (this.items[i].category === code) {
        n++;
      }
    }
    return n;
  }

  private filteredItems(): MarketIntelItem[] {
    const kw: string = this.searchKeyword.trim().toLowerCase();
    const out: MarketIntelItem[] = [];
    for (let i: number = 0; i < this.items.length; i++) {
      const item: MarketIntelItem = this.items[i];
      if (this.activeFilter === 'fav' && !item.favorite) {
        continue;
      }
      if (this.activeFilter === 'radar' &&
        MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).length === 0) {
        continue;
      }
      if (this.activeFilter !== 'all' && this.activeFilter !== 'fav' && this.activeFilter !== 'radar' &&
        item.category !== this.activeFilter) {
        continue;
      }
      if (kw.length > 0) {
        const hay: string = (item.title + ' ' + item.summary + ' ' +
          item.highlights.join(' ') + ' ' + item.tags.join(' ')).toLowerCase();
        if (!hay.includes(kw)) {
          continue;
        }
      }
      out.push(item);
    }
    // 关键词雷达命中的排在前面，其次按入库时间降序
    if (this.config.watchKeywords.length > 0) {
      return out.slice().sort((a: MarketIntelItem, b: MarketIntelItem): number => {
        const ma: number = MarketIntelService.matchWatchKeywords(a, this.config.watchKeywords).length > 0 ? 1 : 0;
        const mb: number = MarketIntelService.matchWatchKeywords(b, this.config.watchKeywords).length > 0 ? 1 : 0;
        if (ma !== mb) {
          return mb - ma;
        }
        return b.createdAt - a.createdAt;
      });
    }
    return out;
  }

  private formatUpdatedTime(): string {
    if (this.meta.updatedAt <= 0) {
      return '尚未同步 · 支持 AI 网页提取 / 粘贴归纳 / 自定义订阅';
    }
    const d: Date = new Date(this.meta.updatedAt);
    const mm: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mi: string = d.getMinutes().toString().padStart(2, '0');
    const src: string = this.meta.sourceLabel.length > 0 ? ' · ' + this.meta.sourceLabel : '';
    return '更新于 ' + mm + '-' + dd + ' ' + hh + ':' + mi + src;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        // 顶部标题栏
        Row({ space: 8 }) {
          Column({ space: 3 }) {
            Text('校园情报')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text(this.formatUpdatedTime())
              .fontSize(12)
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
        .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 10 });

        Scroll() {
          Column({ space: 12 }) {
            // 三大核心快捷操作入口
            Row({ space: 8 }) {
              this.quickActionCard(
                this.refreshingFeed ? 'AI 刷新中…' : '一键 AI 刷新',
                this.config.hasFeedUrl() ? '同步订阅日报' : '直采校内最新动态',
                '#059669',
                '#ECFDF5',
                () => {
                  void this.refreshSmart();
                }
              );
              this.quickActionCard(
                '刷校园集市',
                '打开集市一键总结',
                '#0A4DA2',
                '#EBF3FF',
                () => {
                  this.openPage('pages/MarketWebCapturePage', {
                    'url': this.config.marketWebUrl
                  });
                }
              );
              this.quickActionCard(
                '粘贴总结',
                '群聊/小程序文本',
                '#7C3AED',
                '#F5F3FF',
                () => {
                  this.showPasteModal = true;
                }
              );
            }
            .width('100%');

            // 未填 API Key 时直接在顶部给出“只填一个密钥即可开用”的极简卡片
            if (!this.config.hasAiReady()) {
              this.quickKeySetupCard();
            }

            // 状态提示条
            if (this.statusMessage.length > 0) {
              Text(this.statusMessage)
                .fontSize(12)
                .fontColor(GradTheme.WARNING)
                .width('100%')
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .borderRadius(10)
                .backgroundColor(GradTheme.WARNING_BG);
            }

            // AI 今日总览 Hero 卡
            if (this.meta.digestSummary.length > 0 || this.items.length > 0) {
              this.digestHeroCard();
            }

            // 搜索框
            if (this.items.length > 0) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.magnifyingglass'))
                  .fontSize(16)
                  .fontColor([GradTheme.TEXT_MUTED]);
                TextInput({ text: this.searchKeyword, placeholder: '搜索八卦、二手物品、福利或关键词…' })
                  .fontSize(13)
                  .fontColor(GradTheme.TEXT)
                  .placeholderColor(GradTheme.TEXT_MUTED)
                  .backgroundColor(Color.Transparent)
                  .layoutWeight(1)
                  .height(34)
                  .onChange((v: string) => {
                    this.searchKeyword = v;
                  });
                if (this.searchKeyword.length > 0) {
                  Text('清除')
                    .fontSize(12)
                    .fontColor(GradTheme.PRIMARY)
                    .onClick(() => {
                      this.searchKeyword = '';
                    });
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 4, bottom: 4 })
              .borderRadius(12)
              .backgroundColor(GradTheme.SURFACE)
              .border({ width: 1, color: GradTheme.DIVIDER });
            }

            // 分类筛选胶囊栏
            Scroll() {
              Row({ space: 8 }) {
                this.filterChip('all', '全部', this.countByCategory('all'), '#0A4DA2');
                if (this.config.watchKeywords.length > 0) {
                  this.filterChip('radar', '雷达命中', this.countByCategory('radar'), '#DC2626');
                }
                ForEach(MARKET_CATEGORIES, (cat: MarketCategoryMeta) => {
                  this.filterChip(cat.code, cat.label, this.countByCategory(cat.code), cat.accentColor);
                }, (cat: MarketCategoryMeta): string => cat.code);
                this.filterChip('fav', '收藏', this.countByCategory('fav'), '#D97706');
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%');

            // 情报列表或空状态
            if (this.items.length === 0) {
              this.emptyGuideCard();
            } else if (this.filteredItems().length === 0) {
              Column({ space: 8 }) {
                Text('当前筛选条件下暂无情报')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT);
                Text('可切换其他分类，或点击上方「网页提取 / 粘贴总结」获取最新动态。')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .width('100%')
              .padding(24)
              .borderRadius(14)
              .backgroundColor(GradTheme.SURFACE)
              .border({ width: 1, color: GradTheme.DIVIDER });
            } else {
              Column({ space: 10 }) {
                ForEach(this.filteredItems(), (item: MarketIntelItem) => {
                  this.intelCard(item);
                }, (item: MarketIntelItem): string => item.id + '_' + (item.favorite ? '1' : '0'));
              }
              .width('100%');
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 20 });
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%');

      // 粘贴总结弹窗
      if (this.showPasteModal) {
        this.pasteSummarizeOverlay();
      }

      // 详情弹窗
      if (this.selectedItem !== undefined) {
        this.itemDetailOverlay(this.selectedItem);
      }
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private quickActionCard(title: string, subtitle: string, accent: string, softBg: string, onTap: () => void) {
    Column({ space: 4 }) {
      Text(title)
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(accent);
      Text(subtitle)
        .fontSize(11)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding({ left: 12, right: 10, top: 11, bottom: 11 })
    .borderRadius(14)
    .backgroundColor(softBg)
    .onClick(onTap);
  }

  @Builder
  private digestHeroCard() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        Text('AI 情报简报')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
          .backgroundColor('#1E40AF');
        Text('共 ' + this.items.length.toString() + ' 条')
          .fontSize(12)
          .fontColor('#DBEAFE')
          .layoutWeight(1);
        if (this.config.watchKeywords.length > 0 && this.countByCategory('radar') > 0) {
          Text('雷达命中 ' + this.countByCategory('radar').toString())
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FEF2F2')
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(10)
            .backgroundColor('#DC2626');
        }
      }
      .width('100%');

      Text(this.meta.digestSummary.length > 0
        ? this.meta.digestSummary
        : '已为你按校园八卦、二手买卖、校园福利、婚恋交友自动分类整理。')
        .fontSize(13)
        .lineHeight(20)
        .fontColor('#F8FAFC')
        .width('100%');

      Row({ space: 8 }) {
        this.digestStatPill('八卦', this.countByCategory('gossip'));
        this.digestStatPill('二手', this.countByCategory('trade'));
        this.digestStatPill('福利', this.countByCategory('perk'));
        this.digestStatPill('婚恋', this.countByCategory('dating'));
      }
      .width('100%');
    }
    .width('100%')
    .padding(16)
    .borderRadius(18)
    .linearGradient({
      angle: 135,
      colors: [['#0F3D8A', 0.0], ['#1D4ED8', 0.55], ['#3B82F6', 1.0]]
    });
  }

  @Builder
  private digestStatPill(label: string, count: number) {
    Row({ space: 4 }) {
      Text(label)
        .fontSize(11)
        .fontColor('#DBEAFE');
      Text(count.toString())
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF');
    }
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ top: 5, bottom: 5 })
    .borderRadius(10)
    .backgroundColor('rgba(255,255,255,0.14)');
  }

  @Builder
  private filterChip(code: string, label: string, count: number, accent: string) {
    Row({ space: 4 }) {
      Text(label)
        .fontSize(12)
        .fontWeight(this.activeFilter === code ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.activeFilter === code ? '#FFFFFF' : GradTheme.TEXT_SECONDARY);
      if (count > 0) {
        Text(count.toString())
          .fontSize(11)
          .fontColor(this.activeFilter === code ? '#E0E7FF' : GradTheme.TEXT_MUTED);
      }
    }
    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
    .borderRadius(16)
    .backgroundColor(this.activeFilter === code ? accent : GradTheme.SURFACE)
    .border({ width: 1, color: this.activeFilter === code ? accent : GradTheme.DIVIDER })
    .onClick(() => {
      this.activeFilter = code;
    });
  }

  @Builder
  private intelCard(item: MarketIntelItem) {
    Column({ space: 8 }) {
      // 头部：分类标 + 热度 + 雷达命中 + 收藏按钮
      Row({ space: 6 }) {
        Text(getMarketCategoryMeta(item.category).label)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(getMarketCategoryMeta(item.category).accentColor)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
          .backgroundColor(getMarketCategoryMeta(item.category).softBgColor);

        if (item.heatScore >= 82) {
          Text('热议 ' + item.heatScore.toString())
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#B91C1C')
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(8)
            .backgroundColor('#FEE2E2');
        }

        if (MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).length > 0) {
          Text('命中: ' + MarketIntelService.matchWatchKeywords(item, this.config.watchKeywords).join('/'))
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#9A3412')
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .borderRadius(8)
            .backgroundColor('#FFEDD5')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }

        Blank();

        Text(item.favorite ? '★ 已藏' : '☆ 收藏')
          .fontSize(12)
          .fontColor(item.favorite ? '#D97706' : GradTheme.TEXT_MUTED)
          .padding({ left: 6, right: 4, top: 2, bottom: 2 })
          .onClick(() => {
            void this.toggleFavorite(item.id);
          });
      }
      .width('100%');

      // 标题
      Text(item.title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .lineHeight(21)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%');

      // AI 摘要
      Text(item.summary)
        .fontSize(13)
        .lineHeight(20)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .maxLines(4)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%');

      // 关键要点标签（价格/地点/时间/条件）
      if (item.highlights.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(item.highlights, (hl: string, idx: number) => {
            Text(hl)
              .fontSize(11)
              .fontColor(GradTheme.TEXT)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .margin({ right: 6, bottom: 6 })
              .borderRadius(8)
              .backgroundColor(GradTheme.SURFACE_ALT);
          }, (hl: string, idx: number): string => item.id + '_hl_' + idx.toString());
        }
        .width('100%');
      }

      // 底部来源与时间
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
              this.openPage('pages/WebBrowserPage', {
                'title': item.title,
                'url': item.sourceUrl
              });
            });
        }
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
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
  private quickKeySetupCard() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        Text('只需填一个 API Key 即可开用')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Text('其余已全预填')
          .fontSize(11)
          .fontColor(GradTheme.SUCCESS)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
          .backgroundColor(GradTheme.SUCCESS_BG);
      }
      .width('100%');

      Text('接口地址、模型名、校园集市入口、关键词雷达和 Prompt 都已预填好。选你的模型厂商，粘贴 API Key（仅存本机）即可一键 AI 总结：')
        .fontSize(12)
        .lineHeight(18)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%');

      Scroll() {
        Row({ space: 6 }) {
          ForEach(MARKET_AI_PRESETS, (preset: MarketAiPreset, idx: number) => {
            Text(preset.name)
              .fontSize(11)
              .fontColor(this.quickPresetIndex === idx ? '#FFFFFF' : GradTheme.PRIMARY)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(12)
              .backgroundColor(this.quickPresetIndex === idx ? GradTheme.PRIMARY : GradTheme.PRIMARY_SOFT)
              .onClick(() => {
                this.quickPresetIndex = idx;
              });
          }, (preset: MarketAiPreset): string => preset.name);
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      TextInput({ text: this.quickApiKey, placeholder: '粘贴你的 API Key（如 sk-...）' })
        .type(InputType.Password)
        .fontSize(13)
        .height(42)
        .borderRadius(10)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .onChange((v: string) => {
          this.quickApiKey = v;
        });

      Row({ space: 8 }) {
        Button(this.refreshingFeed ? '正在 AI 汇总…' : '保存并一键获取最新情报')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .height(40)
          .layoutWeight(1)
          .enabled(!this.refreshingFeed)
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => {
            void this.saveQuickApiKeyAndRun();
          });
        Button('先看示例')
          .fontSize(13)
          .height(40)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .onClick(() => {
            void this.loadDemoPreview();
          });
      }
      .width('100%');
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 1.5, color: GradTheme.PRIMARY });
  }

  @Builder
  private emptyGuideCard() {
    Column({ space: 10 }) {
      Text('还没有情报卡片？点上方按钮立即开始')
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT);

      Column({ space: 6 }) {
        Text('• 一键 AI 刷新：直接抓今日哈工大 & 研究生院最新讲座、补贴、福利并 AI 提炼')
          .fontSize(12)
          .lineHeight(18)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Text('• 刷校园集市：打开校园集市网页（c.zanao.com），登录后点底部「AI 总结当前页」抓八卦/二手/婚恋')
          .fontSize(12)
          .lineHeight(18)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Text('• 粘贴总结：从微信小程序 / QQ 群复制任意帖子，一键 AI 分类存档')
          .fontSize(12)
          .lineHeight(18)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(12)
      .borderRadius(12)
      .backgroundColor(GradTheme.SURFACE_ALT);

      if (this.config.hasAiReady()) {
        Row({ space: 10 }) {
          Button('一键 AI 刷新校内动态')
            .fontSize(13)
            .height(40)
            .layoutWeight(1)
            .backgroundColor(GradTheme.PRIMARY)
            .onClick(() => {
              void this.refreshSmart();
            });
          Button('载入示例预览')
            .fontSize(13)
            .height(40)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .onClick(() => {
              void this.loadDemoPreview();
            });
        }
        .width('100%');
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .borderRadius(16)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 1, color: GradTheme.DIVIDER });
  }

  @Builder
  private pasteSummarizeOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(15, 23, 42, 0.55)')
        .onClick(() => {
          if (!this.summarizing) {
            this.showPasteModal = false;
          }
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
              if (!this.summarizing) {
                this.showPasteModal = false;
              }
            });
        }
        .width('100%');

        Text('适合从微信校园集市小程序、QQ 群或微信群复制的一批帖子文本。AI 将自动过滤广告并归类为八卦/二手/福利/婚恋。')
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
                this.showToast('授权粘贴失败，请直接在下方输入框长按粘贴');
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

        TextInput({ text: this.pasteSourceName, placeholder: '来源名称（如：校园集市 / 二手群）' })
          .fontSize(13)
          .height(38)
          .borderRadius(10)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onChange((v: string) => {
            this.pasteSourceName = v;
          });

        TextArea({
          text: this.pasteRawText,
          placeholder: '请在此长按粘贴校园集市帖子、群聊记录或网页正文…'
        })
          .fontSize(13)
          .height(170)
          .borderRadius(12)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onChange((v: string) => {
            this.pasteRawText = v;
          });

        Button(this.summarizing ? 'AI 正在提炼中，请稍候…' : '开始 AI 分类总结')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .height(44)
          .width('100%')
          .enabled(!this.summarizing)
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
  private itemDetailOverlay(item: MarketIntelItem) {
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
          Text('热度 ' + item.heatScore.toString())
            .fontSize(12)
            .fontColor(GradTheme.TEXT_MUTED);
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

            if (item.tags.length > 0) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(item.tags, (tag: string, idx: number) => {
                  Text('#' + tag)
                    .fontSize(11)
                    .fontColor(GradTheme.PRIMARY)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .margin({ right: 6, bottom: 6 })
                    .borderRadius(8)
                    .backgroundColor(GradTheme.PRIMARY_SOFT);
                }, (tag: string, idx: number): string => 'det_tag_' + idx.toString());
              }
              .width('100%');
            }

            Text('来源：' + item.sourceName + (item.publishedAt.length > 0 ? ' · ' + item.publishedAt : ''))
              .fontSize(12)
              .fontColor(GradTheme.TEXT_MUTED)
              .width('100%');
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%');
        }
        .constraintSize({ maxHeight: 300 });

        Row({ space: 8 }) {
          Button(item.favorite ? '取消收藏' : '收藏')
            .fontSize(13)
            .height(38)
            .layoutWeight(1)
            .fontColor('#D97706')
            .backgroundColor('#FFFBEB')
            .onClick(() => {
              void this.toggleFavorite(item.id);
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
              void this.deleteItem(item.id);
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
