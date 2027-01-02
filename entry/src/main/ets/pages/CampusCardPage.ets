/**
 * CampusCardPage.ets — 哈工大本部校园卡（余额查询、消费统计、近七天趋势与本地持久化账本）。
 *
 * 遵循 Apple HIG 双层模型：
 *  - 内容层卡片使用纯净实色分层表面与高对比文字（全部达到 WCAG AA >= 4.5:1）；
 *  - 顶部栏与交互控件保持 44vp 触控热区、原生 SymbolGlyph 图标与完整无障碍朗读标签。
 */
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { GradAppearanceConfig, GradSession } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import {
  BENBU_CARD_SCRIPT,
  BENBU_CARD_URL,
  BENBU_PORTAL_HOME,
  BenbuSpendingSummary,
  benbuSpendingScript,
  buildCardHistoryView,
  CardBalance,
  CardHistoryRange,
  CardHistoryView,
  CardSnapshot,
  CardTransaction,
  createDemoCardSnapshot,
  formatShanghaiTime,
  isBenbuCardPage,
  isBenbuHome,
  mergeCardTransactions,
  normalizeCardReply,
  parseBenbuCard,
  parseBenbuSpending,
  spendingErrorMessage
} from '../feature/card/BenbuCardService';

const SHANGHAI_OFFSET_MS: number = 8 * 3600000;

@Entry
@Component
struct CampusCardPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State session: GradSession | undefined = undefined;
  /** 'loading' | 'portal' | 'ready' | 'failed' */
  @State phase: string = 'loading';
  @State card: CardBalance | undefined = undefined;
  @State spending: BenbuSpendingSummary | undefined = undefined;
  @State transactions: CardTransaction[] = [];
  @State historyView: CardHistoryView = new CardHistoryView();
  @State historyRange: CardHistoryRange = CardHistoryRange.MONTH;
  @State historyYear: number = 0;
  @State historyMonth: number = 0;
  @State historyPage: number = 1;
  @State selectedDay: number = 6;
  @State trendTimeMs: number = Date.now();
  @State updatedLabel: string = '';
  @State portalVisible: boolean = false;
  @State balanceHint: string = '';
  @State offerDetail: boolean = false;
  @State spendingBusy: boolean = false;
  @State spendingMessage: string = '';
  @State errorText: string = '';
  @State privateLogin: boolean = false;
  @State showRechargeSheet: boolean = false;
  @State portalProgress: number = 0;
  @State bgRefreshing: boolean = false;
  @State bgLoginNeeded: boolean = false;

  private webCtrl: webview.WebviewController = new webview.WebviewController();
  private pendingRechargeRefresh: boolean = false;
  private generation: number = 0;
  private pageRevision: number = 0;
  private spendingRevision: number = 0;
  private readTimer: number = -1;
  private readDeadline: number = -1;
  private spendingTimer: number = -1;
  private spendingDeadline: number = -1;
  private openedDetail: boolean = false;
  private manualBalance: boolean = false;
  private studentId: string = '';

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.appearance = await GradStorage.getInstance().loadAppearance();
    await this.initCard(false);
  }

  aboutToDisappear(): void {
    this.stopCardRead();
    this.stopSpending();
    this.generation++;
  }

  onPageShow(): void {
    if (this.pendingRechargeRefresh) {
      this.pendingRechargeRefresh = false;
      if (this.session?.demoMode !== true) {
        this.getUIContext().getPromptAction().showToast({ message: '欢迎回来，正在自动刷新校园卡余额…' });
        void this.initCard(false);
      }
    }
  }

  private openRechargeEntry(): void {
    GradHaptics.tick();
    if (this.session?.demoMode === true) {
      this.getUIContext().getPromptAction().showToast({ message: '本地示例模式下不连接校内服务大厅，请登录正式账号后使用' });
      return;
    }
    this.showRechargeSheet = true;
  }

  private openXykHallRecharge(externalBrowser: boolean = false): void {
    this.showRechargeSheet = false;
    this.pendingRechargeRefresh = true;
    const targetUrl: string = 'https://xyk.hit.edu.cn/cassyno/index';
    if (externalBrowser) {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      ctx.openLink(targetUrl, { appLinkingOnly: false }).catch(() => {
        this.pendingRechargeRefresh = false;
        this.getUIContext().getPromptAction().showToast({ message: '无法拉起系统浏览器，请使用应用内服务大厅' });
      });
      return;
    }
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/WebBrowserPage',
      params: {
        title: '哈工大校园卡服务大厅',
        url: targetUrl
      }
    });
  }

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.appearance.themeMode, this.systemIsDark);
  }

  private configureWebCookies(): void {
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
      webview.WebviewController.addIntelligentTrackingPreventionBypassingList(GradEasUrls.ITP_BYPASS_HOSTS);
    } catch (_) {
    }
  }

  private async initCard(forcePortal: boolean): Promise<void> {
    const attempt: number = ++this.generation;
    this.stopCardRead();
    this.stopSpending();
    this.errorText = '';
    this.spendingMessage = '';
    this.portalVisible = false;
    this.openedDetail = false;

    const store: GradStorage = GradStorage.getInstance();
    const session: GradSession | undefined = await store.loadSession();
    if (attempt !== this.generation) {
      return;
    }
    this.session = session;
    this.studentId = session?.studentId?.trim() ?? '';

    if (session !== undefined && session.demoMode) {
      const demo: CardSnapshot = createDemoCardSnapshot(Date.now());
      this.applySnapshot(demo);
      this.phase = 'ready';
      return;
    }

    const cached: CardSnapshot | undefined = await store.loadCardSnapshot();
    if (attempt !== this.generation) {
      return;
    }
    if (cached !== undefined && cached.balance.amount.length > 0 &&
      (this.studentId.length === 0 || cached.studentId.length === 0 || cached.studentId === this.studentId)) {
      this.applySnapshot(cached);
    }

    this.configureWebCookies();
    const alreadyMounted: boolean = this.phase === 'portal' ||
      (this.phase === 'ready' && this.session?.demoMode !== true);
    if (!alreadyMounted) {
      this.webCtrl = new webview.WebviewController();
    }
    this.bgLoginNeeded = false;
    this.portalProgress = 0;
    // 有本地缓存且非手动强制登录时，优先秒开仪表盘并静默后台刷新，杜绝每次打开先闪登录网页的卡顿感
    const hasCache: boolean = this.card !== undefined && this.card.amount.length > 0;
    if (hasCache && !forcePortal) {
      this.phase = 'ready';
      this.bgRefreshing = true;
    } else {
      this.phase = 'portal';
      this.bgRefreshing = false;
      this.balanceHint = '请在下方完成哈工大统一身份认证，登录成功后自动读取校园卡余额与流水';
    }
    if (alreadyMounted) {
      try {
        this.webCtrl.loadUrl(BENBU_PORTAL_HOME);
      } catch (_) {
      }
    }
  }

  private applySnapshot(snap: CardSnapshot): void {
    this.card = snap.balance;
    this.spending = snap.spending;
    this.transactions = snap.transactions;
    this.trendTimeMs = snap.updatedAt > 0 ? snap.updatedAt : Date.now();
    this.updatedLabel = snap.updatedAt > 0 ? formatShanghaiTime(snap.updatedAt) : '';
    this.bgRefreshing = false;
    this.bgLoginNeeded = false;
    this.rebuildHistory(this.historyRange, this.historyYear, this.historyMonth, 1);
  }

  private rebuildHistory(range: CardHistoryRange, year: number, month: number, page: number): void {
    this.historyRange = range;
    this.historyYear = year;
    this.historyMonth = month;
    this.historyPage = page;
    this.historyView = buildCardHistoryView(
      this.transactions, range, year, month, page, this.trendTimeMs
    );
  }

  private stopCardRead(): void {
    this.pageRevision++;
    if (this.readTimer !== -1) {
      clearTimeout(this.readTimer);
      this.readTimer = -1;
    }
    if (this.readDeadline !== -1) {
      clearTimeout(this.readDeadline);
      this.readDeadline = -1;
    }
    this.balanceHint = '';
    this.offerDetail = false;
  }

  private stopSpending(): void {
    this.spendingRevision++;
    this.spendingBusy = false;
    if (this.spendingTimer !== -1) {
      clearTimeout(this.spendingTimer);
      this.spendingTimer = -1;
    }
    if (this.spendingDeadline !== -1) {
      clearTimeout(this.spendingDeadline);
      this.spendingDeadline = -1;
    }
  }

  private openBenbuDetail(): void {
    this.stopCardRead();
    try {
      this.openedDetail = true;
      this.webCtrl.loadUrl(BENBU_CARD_URL);
    } catch (_) {
      this.errorText = '无法打开校园卡详情，请重新登录门户';
      this.phase = 'failed';
    }
  }

  private startBalanceRead(delayMs: number, manual: boolean = false): void {
    this.stopCardRead();
    this.manualBalance = manual;
    const rev: number = this.pageRevision;
    this.readTimer = setTimeout(() => {
      void this.readBenbuCard(rev, 40);
    }, delayMs);
  }

  private showBalanceError(msg: string): void {
    this.stopCardRead();
    this.offerDetail = true;
    if (this.manualBalance) {
      this.balanceHint = msg;
    }
  }

  private async readBenbuCard(revision: number, remaining: number): Promise<void> {
    if (revision !== this.pageRevision || (this.phase !== 'portal' && !this.bgRefreshing)) {
      return;
    }
    let raw: string = '';
    try {
      const url: string = this.webCtrl.getUrl();
      if (isBenbuHome(url)) {
        if (!this.openedDetail || this.manualBalance) {
          this.openBenbuDetail();
        } else {
          this.showBalanceError('门户未能自动进入校园卡详情，请点击「进入卡详情」');
        }
        return;
      }
      if (!isBenbuCardPage(url)) {
        if (!/^https:\/\/i\.hit\.edu\.cn(?::443)?\//.test(url)) {
          return;
        }
      } else {
        if (this.readDeadline === -1) {
          if (this.manualBalance) {
            this.balanceHint = '正在读取校园卡余额…';
          }
          this.readDeadline = setTimeout(() => {
            if (revision === this.pageRevision) {
              this.showBalanceError('余额读取超时，请点击重试');
            }
          }, 12000);
        }
        raw = normalizeCardReply(await this.webCtrl.runJavaScript(BENBU_CARD_SCRIPT));
        if (revision !== this.pageRevision) {
          return;
        }
        if (!isBenbuCardPage(this.webCtrl.getUrl())) {
          raw = '';
        }
      }
    } catch (_) {
      raw = '';
    }
    if (revision !== this.pageRevision) {
      return;
    }
    let parsed: CardBalance | undefined = undefined;
    try {
      parsed = parseBenbuCard(raw, this.studentId);
    } catch (e) {
      this.stopCardRead();
      this.errorText = e instanceof Error ? e.message : '门户账号与教务学号不一致';
      this.phase = 'failed';
      return;
    }
    if (parsed !== undefined) {
      this.stopCardRead();
      this.card = parsed;
      this.trendTimeMs = Date.now();
      this.updatedLabel = formatShanghaiTime(this.trendTimeMs);
      this.phase = 'ready';
      await this.persistSnapshot();
      this.loadSpending();
      return;
    }
    if (remaining > 1) {
      this.readTimer = setTimeout(() => {
        void this.readBenbuCard(revision, remaining - 1);
      }, 300);
    } else {
      this.showBalanceError('未检测到校园卡余额卡片，请确认门户已加载完成后重试');
    }
  }

  private loadSpending(): void {
    if (this.session?.demoMode === true) {
      return;
    }
    this.stopSpending();
    const rev: number = ++this.spendingRevision;
    this.spendingBusy = true;
    this.spendingMessage = '';
    this.spendingDeadline = setTimeout(() => {
      if (rev === this.spendingRevision) {
        this.spendingBusy = false;
        this.spendingMessage = spendingErrorMessage('timeout');
      }
    }, 30000);
    void this.pollSpending(rev);
  }

  private async pollSpending(rev: number): Promise<void> {
    if (rev !== this.spendingRevision || this.phase !== 'ready') {
      return;
    }
    let raw: string = '';
    try {
      raw = normalizeCardReply(await this.webCtrl.runJavaScript(benbuSpendingScript(rev, true)));
    } catch (_) {
      raw = '"network"';
    }
    if (rev !== this.spendingRevision || this.phase !== 'ready') {
      return;
    }
    if (raw.length === 0) {
      this.spendingTimer = setTimeout(() => {
        void this.pollSpending(rev);
      }, 350);
      return;
    }
    this.stopSpending();
    const parsed: BenbuSpendingSummary | undefined = parseBenbuSpending(raw);
    if (parsed === undefined) {
      this.spendingMessage = spendingErrorMessage(raw);
      return;
    }
    this.spending = parsed;
    this.trendTimeMs = Date.now();
    this.updatedLabel = formatShanghaiTime(this.trendTimeMs);
    if (parsed.rows.length > 0) {
      this.transactions = mergeCardTransactions(this.transactions, parsed.rows);
      this.rebuildHistory(this.historyRange, this.historyYear, this.historyMonth, 1);
    }
    await this.persistSnapshot();
  }

  private async persistSnapshot(): Promise<void> {
    if (this.card === undefined || this.session?.demoMode === true) {
      return;
    }
    const snap: CardSnapshot = new CardSnapshot();
    snap.studentId = this.studentId;
    snap.balance = this.card;
    snap.spending = this.spending;
    snap.transactions = this.transactions;
    snap.updatedAt = this.trendTimeMs;
    await GradStorage.getInstance().saveCardSnapshot(snap);
  }

  private dayLabel(index: number): string {
    if (index === 6) {
      return '今天';
    }
    const d: Date = new Date(this.trendTimeMs + SHANGHAI_OFFSET_MS - (6 - index) * 86400000);
    return (d.getUTCMonth() + 1).toString() + '/' + d.getUTCDate().toString();
  }

  private dayAmountText(index: number): string {
    const daily: number[] = this.spending?.daily ?? [];
    if (index < 0 || index >= daily.length) {
      return '¥ 0.00';
    }
    return '¥ ' + (daily[index] / 100).toFixed(2);
  }

  private barHeight(cents: number): number {
    const daily: number[] = this.spending?.daily ?? [0];
    let maxVal: number = 1;
    for (let i: number = 0; i < daily.length; i++) {
      if (daily[i] > maxVal) {
        maxVal = daily[i];
      }
    }
    return cents <= 0 ? 4 : Math.max(8, Math.round((cents * 88) / maxVal));
  }

  private shiftMonth(delta: number): void {
    GradHaptics.tick();
    let y: number = this.historyView.year;
    let m: number = this.historyView.month + delta;
    if (m < 1) {
      y--;
      m = 12;
    } else if (m > 12) {
      y++;
      m = 1;
    }
    this.rebuildHistory(CardHistoryRange.MONTH, y, m, 1);
  }

  private shiftYear(delta: number): void {
    GradHaptics.tick();
    this.rebuildHistory(CardHistoryRange.YEAR, this.historyView.year + delta, this.historyView.month, 1);
  }

  build() {
    Column() {
      // 顶部导航栏（44vp 触控目标 + 原生 SymbolGlyph）
      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([GradTheme.TEXT]);
        }
        .width(40)
        .height(40)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('返回')
        .onClick(() => {
          this.getUIContext().getRouter().back();
        });

        Column({ space: 1 }) {
          Text(this.phase === 'portal' && this.card === undefined ? '本部校园门户' : '本部校园卡')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          if (this.updatedLabel.length > 0 && this.phase === 'ready') {
            Text('更新于 ' + this.updatedLabel)
              .fontSize(11)
              .fontColor(GradTheme.TEXT_MUTED);
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        if (this.phase === 'portal' && this.portalVisible) {
          Button('读取余额')
            .height(36)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(18)
            .onClick(() => {
              this.startBalanceRead(0, true);
            });
        } else if (this.phase === 'ready') {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(18)
              .fontColor([GradTheme.PRIMARY]);
          }
          .width(40)
          .height(40)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .accessibilityText('刷新校园卡数据')
          .onClick(() => {
            GradHaptics.tick();
            void this.initCard(true);
          });
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 0.5 }, color: GradTheme.DIVIDER });

      // 主体区域：隐藏保活的门户 WebView（用于流水查询）+ 校园卡统计视图
      Stack({ alignContent: Alignment.Top }) {
        // 门户 ArkWeb：ready 状态隐藏但保活 DOM，以便读取/重试消费流水
        if (this.phase === 'portal' || (this.phase === 'ready' && this.session?.demoMode !== true)) {
          Column() {
            if (this.balanceHint.length > 0 && this.phase === 'portal') {
              Row({ space: 10 }) {
                Text(this.balanceHint)
                  .fontSize(12.5)
                  .fontColor(GradTheme.PRIMARY)
                  .layoutWeight(1);
                if (this.offerDetail) {
                  Button('进入卡详情')
                    .height(34)
                    .fontSize(12)
                    .fontColor(Color.White)
                    .backgroundColor(GradTheme.PRIMARY_FILL)
                    .borderRadius(12)
                    .onClick(() => {
                      this.openBenbuDetail();
                    });
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              .backgroundColor(GradTheme.PRIMARY_SOFT);
            }

            if (this.phase === 'portal' && this.card !== undefined) {
              Row({ space: 8 }) {
                Text('上次余额 ¥ ' + this.card.amount + ' · 正在连接门户同步最新数据')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .layoutWeight(1);
                Text('查看缓存')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.PRIMARY)
                  .padding({ left: 8, right: 4, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.phase = 'ready';
                  });
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .backgroundColor(GradTheme.SURFACE_ALT);
            }

            if (this.phase === 'portal' && this.portalProgress > 0 && this.portalProgress < 100) {
              Progress({ value: this.portalProgress, total: 100, type: ProgressType.Linear })
                .width('100%')
                .height(3)
                .color(GradTheme.PRIMARY);
            }

            Web({ src: BENBU_PORTAL_HOME, controller: this.webCtrl, incognitoMode: this.privateLogin })
              .width('100%')
              .layoutWeight(1)
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .mixedMode(MixedMode.All)
              .multiWindowAccess(false)
              .allowWindowOpenMethod(true)
              .onProgressChange((event) => {
                this.portalProgress = event?.newProgress ?? 0;
              })
              .onLoadIntercept((event) => {
                const reqUrl: string = (event?.data?.getRequestUrl() ?? '').trim();
                const lower: string = reqUrl.toLowerCase();
                if (reqUrl.length > 0 &&
                  !lower.startsWith('http://') && !lower.startsWith('https://') &&
                  !lower.startsWith('about:') && !lower.startsWith('data:') &&
                  !lower.startsWith('blob:') && !lower.startsWith('javascript:') &&
                  /^[a-z][a-z0-9+.-]*:/i.test(reqUrl)) {
                  const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
                  ctx.openLink(reqUrl, { appLinkingOnly: false }).catch(() => {});
                  return true;
                }
                return false;
              })
              .onPageBegin((event) => {
                if (this.phase !== 'portal' && !this.bgRefreshing) {
                  return;
                }
                this.stopCardRead();
                this.portalVisible = false;
                if (event?.url && /^https:\/\/ids\.hit\.edu\.cn\//.test(event.url)) {
                  this.openedDetail = false;
                  if (this.bgRefreshing) {
                    this.bgRefreshing = false;
                    this.bgLoginNeeded = true;
                  }
                }
              })
              .onPageEnd((event) => {
                if (!event || (this.phase !== 'portal' && !this.bgRefreshing)) {
                  return;
                }
                if (/^https:\/\/ids\.hit\.edu\.cn\//.test(event.url)) {
                  if (this.bgRefreshing) {
                    this.bgRefreshing = false;
                    this.bgLoginNeeded = true;
                  }
                  return;
                }
                const visible: boolean = isBenbuHome(event.url) || isBenbuCardPage(event.url);
                this.portalVisible = visible;
                if (visible) {
                  this.startBalanceRead(isBenbuHome(event.url) ? 1000 : 300, false);
                }
              })
              .onErrorReceive((event) => {
                if (event?.request.isMainFrame()) {
                  if (this.bgRefreshing) {
                    this.bgRefreshing = false;
                    return;
                  }
                  if (this.phase === 'portal') {
                    this.stopCardRead();
                    this.errorText = '门户页面加载失败，请检查校园网或网络后重试';
                    this.phase = 'failed';
                  }
                }
              });
          }
          .width('100%')
          .height('100%')
          .visibility(this.phase === 'ready' ? Visibility.None : Visibility.Visible);
        }

        if (this.phase === 'loading') {
          Column({ space: 12 }) {
            LoadingProgress().width(36).height(36).color(GradTheme.PRIMARY);
            Text('正在准备本部校园卡…')
              .fontSize(13)
              .fontColor(GradTheme.TEXT_SECONDARY);
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center);
        } else if (this.phase === 'failed') {
          Column({ space: 14 }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
              .fontSize(40)
              .fontColor([GradTheme.DANGER]);
            Text(this.errorText || '校园卡加载失败')
              .fontSize(14)
              .fontColor(GradTheme.TEXT)
              .textAlign(TextAlign.Center);
            Row({ space: 10 }) {
              if (this.card !== undefined) {
                Button('查看缓存记录')
                  .height(42)
                  .fontSize(14)
                  .fontColor(GradTheme.PRIMARY)
                  .backgroundColor(GradTheme.PRIMARY_SOFT)
                  .borderRadius(12)
                  .onClick(() => {
                    this.phase = 'ready';
                  });
              }
              Button('重新登录门户')
                .height(42)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(Color.White)
                .backgroundColor(GradTheme.PRIMARY_FILL)
                .borderRadius(12)
                .onClick(() => {
                  this.privateLogin = true;
                  void this.initCard(true);
                });
            }
          }
          .width('100%')
          .height('100%')
          .padding(24)
          .justifyContent(FlexAlign.Center);
        } else if (this.phase === 'ready' && this.card !== undefined) {
          this.cardDashboard();
        }
      }
      .width('100%')
      .layoutWeight(1);

      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showRechargeSheet, this.rechargeSheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: GradTheme.safeImmersiveMaterial(
            true, true, this.isDarkTheme(), this.appearance.liquidGlass
          ),
          onDisappear: () => {
            this.showRechargeSheet = false;
          }
        });
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private cardDashboard() {
    Scroll() {
      Column({ space: 14 }) {
        if (this.bgRefreshing) {
          Row({ space: 8 }) {
            LoadingProgress().width(16).height(16).color(GradTheme.PRIMARY);
            Text('正在后台静默同步最新校园卡余额与流水…')
              .fontSize(12)
              .fontColor(GradTheme.PRIMARY)
              .layoutWeight(1);
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 9, bottom: 9 })
          .borderRadius(12)
          .backgroundColor(GradTheme.PRIMARY_SOFT);
        } else if (this.bgLoginNeeded) {
          Row({ space: 8 }) {
            Text('统一认证已过期，当前显示本地缓存余额')
              .fontSize(12)
              .fontColor(GradTheme.WARNING)
              .layoutWeight(1);
            Button('验证并刷新')
              .height(28)
              .fontSize(11.5)
              .fontColor(Color.White)
              .backgroundColor(GradTheme.PRIMARY_FILL)
              .borderRadius(9)
              .padding({ left: 10, right: 10 })
              .onClick(() => {
                this.bgLoginNeeded = false;
                this.phase = 'portal';
              });
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .borderRadius(12)
          .backgroundColor(GradTheme.SURFACE_ALT);
        }

        // 1. 余额签名 Hero 卡片
        Column({ space: 10 }) {
          Row() {
            Text('校园卡余额（元）')
              .fontSize(13)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .layoutWeight(1);
            Text(this.card?.status || '本部校园卡')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.PRIMARY)
              .padding({ left: 10, right: 10, top: 3, bottom: 3 })
              .borderRadius(10)
              .backgroundColor(GradTheme.PRIMARY_SOFT);
          }
          .width('100%');

          Row({ space: 12 }) {
            Text('¥ ' + (this.card?.amount ?? '0.00'))
              .fontSize(36)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT)
              .layoutWeight(1);

            Button('去充值')
              .height(38)
              .padding({ left: 16, right: 16 })
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
              .backgroundColor(GradTheme.PRIMARY_FILL)
              .borderRadius(19)
              .clickEffect(GradTheme.lightPressFeedback())
              .accessibilityText('打开校园卡快捷充值通道')
              .onClick(() => {
                this.openRechargeEntry();
              });
          }
          .width('100%')
          .alignItems(VerticalAlign.Center);

          if (this.studentId.length > 0) {
            Text('绑定学号：' + this.studentId)
              .fontSize(12)
              .fontColor(GradTheme.TEXT_MUTED);
          }
        }
        .width('100%')
        .padding(20)
        .backgroundColor(GradTheme.SURFACE)
        .borderRadius(20)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .alignItems(HorizontalAlign.Start);

        // 2. 消费统计四宫格（今日 / 昨日 / 本周 / 本月）
        Column({ space: 12 }) {
          Row() {
            Text('消费统计')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT)
              .layoutWeight(1);
            if (this.spendingBusy) {
              Row({ space: 6 }) {
                LoadingProgress().width(16).height(16).color(GradTheme.PRIMARY);
                Text('正在读取流水…')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
            } else if (this.spending !== undefined) {
              Text(this.spending.count === 0 ? '近七天暂无消费' :
                '近七天 ' + this.spending.count.toString() + ' 笔 · ¥ ' + this.spending.total)
                .fontSize(12)
                .fontColor(GradTheme.TEXT_SECONDARY);
            }
          }
          .width('100%');

          if (this.spending !== undefined) {
            Row({ space: 10 }) {
              this.statCell('今日消费', '¥ ' + this.spending.today, true);
              this.statCell('昨日消费', '¥ ' + this.spending.yesterday, false);
            }
            .width('100%');

            Row({ space: 10 }) {
              this.statCell('本周消费', '¥ ' + this.spending.week, false);
              this.statCell('本月消费', '¥ ' + this.spending.month, false);
            }
            .width('100%');

            if (this.spending.skipped > 0) {
              Text('仅统计已识别消费，另有 ' + this.spending.skipped.toString() + ' 笔非消费记录未计入')
                .fontSize(11.5)
                .fontColor(GradTheme.TEXT_MUTED);
            }
          } else if (!this.spendingBusy) {
            Row({ space: 10 }) {
              Text(this.spendingMessage || '暂未拉取近一月消费流水')
                .fontSize(13)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .layoutWeight(1);
              Button('重试')
                .height(34)
                .fontSize(12.5)
                .fontColor(Color.White)
                .backgroundColor(GradTheme.PRIMARY_FILL)
                .borderRadius(12)
                .onClick(() => {
                  this.loadSpending();
                });
            }
            .width('100%');
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor(GradTheme.SURFACE)
        .borderRadius(20)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .alignItems(HorizontalAlign.Start);

        // 3. 近七天消费趋势交互柱状图
        if (this.spending !== undefined && this.spending.daily.length === 7) {
          Column({ space: 12 }) {
            Row() {
              Text('近七天消费趋势')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text(this.dayLabel(this.selectedDay) + '  ' + this.dayAmountText(this.selectedDay))
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.PRIMARY);
            }
            .width('100%');

            Row({ space: 4 }) {
              ForEach(this.spending.daily, (cents: number, idx: number) => {
                Column({ space: 6 }) {
                  Blank().layoutWeight(1);
                  Column()
                    .width('56%')
                    .height(this.barHeight(cents))
                    .borderRadius(6)
                    .backgroundColor(this.selectedDay === idx ? GradTheme.PRIMARY_FILL : GradTheme.PRIMARY_SOFT);
                  Text(this.dayLabel(idx))
                    .fontSize(11)
                    .fontWeight(this.selectedDay === idx ? FontWeight.Bold : FontWeight.Regular)
                    .fontColor(this.selectedDay === idx ? GradTheme.PRIMARY : GradTheme.TEXT_SECONDARY)
                    .maxLines(1);
                }
                .layoutWeight(1)
                .height(126)
                .accessibilityText(this.dayLabel(idx) + '消费 ' + (cents / 100).toFixed(2) + ' 元')
                .onClick(() => {
                  GradHaptics.tick();
                  this.selectedDay = idx;
                });
              }, (cents: number, idx: number) => idx.toString() + '_' + cents.toString());
            }
            .width('100%');
          }
          .width('100%')
          .padding(16)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(20)
          .border({ width: 0.6, color: GradTheme.DIVIDER })
          .alignItems(HorizontalAlign.Start);
        }

        // 4. 本地持久化消费账本（按月 / 按年 / 全部 + 分页）
        Column({ space: 12 }) {
          Row() {
            Text('消费账本')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT)
              .layoutWeight(1);
            Text(this.historyView.count.toString() + ' 笔 · 合计 ¥ ' + this.historyView.amount)
              .fontSize(12)
              .fontColor(GradTheme.PRIMARY);
          }
          .width('100%');

          // 分段筛选：按月 / 按年 / 全部
          Row({ space: 6 }) {
            this.rangeChip('按月', CardHistoryRange.MONTH);
            this.rangeChip('按年', CardHistoryRange.YEAR);
            this.rangeChip('全部', CardHistoryRange.ALL);
          }
          .width('100%');

          if (this.historyRange !== CardHistoryRange.ALL) {
            Row() {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.chevron_left'))
                  .fontSize(16)
                  .fontColor([GradTheme.TEXT]);
              }
              .width(36)
              .height(36)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .accessibilityText(this.historyRange === CardHistoryRange.MONTH ? '上个月' : '上一年')
              .onClick(() => {
                if (this.historyRange === CardHistoryRange.MONTH) {
                  this.shiftMonth(-1);
                } else {
                  this.shiftYear(-1);
                }
              });

              Text(this.historyRange === CardHistoryRange.MONTH ?
                this.historyView.year.toString() + ' 年 ' + this.historyView.month.toString() + ' 月' :
                this.historyView.year.toString() + ' 年')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1)
                .textAlign(TextAlign.Center);

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(16)
                  .fontColor([GradTheme.TEXT]);
              }
              .width(36)
              .height(36)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .accessibilityText(this.historyRange === CardHistoryRange.MONTH ? '下个月' : '下一年')
              .onClick(() => {
                if (this.historyRange === CardHistoryRange.MONTH) {
                  this.shiftMonth(1);
                } else {
                  this.shiftYear(1);
                }
              });
            }
            .width('100%');
          }

          if (this.historyView.rows.length === 0) {
            Text('该时间段暂无已同步的消费记录（本部每次同步近一个月流水并累计保存在本机）')
              .fontSize(12.5)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .padding({ top: 8, bottom: 8 });
          } else {
            Column() {
              ForEach(this.historyView.rows, (tx: CardTransaction, idx: number) => {
                Row({ space: 10 }) {
                  Column({ space: 3 }) {
                    Text(tx.merchant.length > 0 ? tx.merchant : (tx.type || '校园卡消费'))
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis });
                    Text(formatShanghaiTime(tx.time) + (tx.merchant.length > 0 && tx.type.length > 0 ? ' · ' + tx.type : ''))
                      .fontSize(11.5)
                      .fontColor(GradTheme.TEXT_MUTED);
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start);

                  Text('-¥ ' + (Math.abs(tx.cents) / 100).toFixed(2))
                    .fontSize(14.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT);
                }
                .width('100%')
                .padding({ top: 11, bottom: 11 })
                .border(idx > 0 ? { width: { top: 0.5 }, color: GradTheme.DIVIDER } : { width: 0 });
              }, (tx: CardTransaction) => tx.id);
            }
            .width('100%');

            if (this.historyView.pages > 1) {
              Row({ space: 12 }) {
                Button('上一页')
                  .height(36)
                  .fontSize(12.5)
                  .enabled(this.historyView.page > 1)
                  .fontColor(GradTheme.TEXT)
                  .backgroundColor(GradTheme.SURFACE_ALT)
                  .borderRadius(10)
                  .onClick(() => {
                    this.rebuildHistory(this.historyRange, this.historyView.year, this.historyView.month, this.historyView.page - 1);
                  });
                Text(this.historyView.page.toString() + ' / ' + this.historyView.pages.toString())
                  .fontSize(12.5)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center);
                Button('下一页')
                  .height(36)
                  .fontSize(12.5)
                  .enabled(this.historyView.page < this.historyView.pages)
                  .fontColor(GradTheme.TEXT)
                  .backgroundColor(GradTheme.SURFACE_ALT)
                  .borderRadius(10)
                  .onClick(() => {
                    this.rebuildHistory(this.historyRange, this.historyView.year, this.historyView.month, this.historyView.page + 1);
                  });
              }
              .width('100%');
            }
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor(GradTheme.SURFACE)
        .borderRadius(20)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .alignItems(HorizontalAlign.Start);

        Text('说明：本部校园门户每次提供近一个月消费流水，本应用将在设备本地累积保存历史账本，不上传任何服务器。')
          .fontSize(11.5)
          .fontColor(GradTheme.TEXT_MUTED)
          .width('100%')
          .padding({ left: 4, right: 4 });

        Blank().height(this.navBarInset + 20);
      }
      .padding(16);
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .scrollBar(BarState.Off);
  }

  @Builder
  private statCell(label: string, value: string, highlight: boolean) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(12)
        .fontColor(GradTheme.TEXT_SECONDARY);
      Text(value)
        .fontSize(19)
        .fontWeight(FontWeight.Bold)
        .fontColor(highlight ? GradTheme.PRIMARY : GradTheme.TEXT)
        .maxLines(1);
    }
    .layoutWeight(1)
    .padding(12)
    .borderRadius(14)
    .backgroundColor(GradTheme.SURFACE_ALT)
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private rangeChip(label: string, range: CardHistoryRange) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.historyRange === range ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.historyRange === range ? Color.White : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(36)
      .layoutWeight(1)
      .borderRadius(12)
      .backgroundColor(this.historyRange === range ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
      .onClick(() => {
        GradHaptics.tick();
        this.rebuildHistory(range, this.historyView.year, this.historyView.month, 1);
      });
  }

  @Builder
  private rechargeSheet() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('校园卡官方服务与充值')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('通过学校官网办理，完成后返回本页自动刷新余额')
            .fontSize(12)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([GradTheme.TEXT_SECONDARY]);
        }
        .width(34)
        .height(34)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('关闭充值面板')
        .onClick(() => {
          this.showRechargeSheet = false;
        });
      }
      .width('100%');

      // 哈工大校园卡官方服务大厅（统一认证免登）
      Column({ space: 10 }) {
        Row({ space: 12 }) {
          Stack() {
            SymbolGlyph($r('sys.symbol.globe_badge_heart'))
              .fontSize(20)
              .fontColor([Color.White]);
          }
          .width(42)
          .height(42)
          .borderRadius(13)
          .backgroundColor(GradTheme.PRIMARY_FILL);

          Column({ space: 2 }) {
            Text('哈工大校园卡官方服务大厅')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text('访问 xyk.hit.edu.cn 办理校园卡充值、挂失/解挂、改密码与缴网费')
              .fontSize(11.5)
              .lineHeight(16)
              .fontColor(GradTheme.TEXT_SECONDARY);
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start);
        }
        .width('100%');

        Row({ space: 8 }) {
          Button('应用内充值（支持唤起支付宝）')
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
            .onClick(() => { this.openXykHallRecharge(false); });
          Button('系统浏览器')
            .height(40)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(12)
            .padding({ left: 14, right: 14 })
            .onClick(() => { this.openXykHallRecharge(true); });
        }
        .width('100%');
      }
      .width('100%')
      .padding(14)
      .borderRadius(16)
      .backgroundColor(GradTheme.SURFACE_ALT);

      Column({ space: 4 }) {
        Text('校内自助服务指引')
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
        Text('• 线下自助终端：一校区师生服务中心 / 学苑·学士餐厅 / 二校区主楼 / 科学园南苑餐厅')
          .fontSize(11.5)
          .lineHeight(17)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Text('• 校园卡服务中心热线：0451-86414659（一校区 22 号楼）')
          .fontSize(11.5)
          .lineHeight(17)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .width('100%')
      .padding(12)
      .borderRadius(14)
      .backgroundColor(GradTheme.SURFACE_ALT)
      .alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }
}
