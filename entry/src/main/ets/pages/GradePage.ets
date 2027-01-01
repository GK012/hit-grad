/**
 * GradePage.ets — 哈工大本部研究生成绩与加权绩点查询页面。
 */
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { GradAppearanceConfig, GradGradeItem, GradGradeResult, GradSession } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import { GradCreditCategory, GradEasError, GradEasErrorKind, GradEasService, GradGradeSummary } from '../feature/eas/GradEasService';
import { GradeAnalysis, GradeChangeItem, GradeDistribution, ScoreBandBucket, TermTrendPoint } from '../feature/eas/GradeAnalysis';
import { GradHttpClient } from '../feature/eas/GradHttpClient';

@Entry
@Component
struct GradePage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  @State session: GradSession | undefined = undefined;
  @State allItems: GradGradeItem[] = [];
  @State visibleItems: GradGradeItem[] = [];
  @State termFilters: string[] = ['全部学期'];
  @State selectedFilter: string = '全部学期';
  @State avgText: string = '--';
  @State gpaText: string = '--';
  @State creditsText: string = '0';
  @State coursesText: string = '0';
  @State allTotalCredits: number = 0;
  @State creditGoal: number = 32;
  @State creditCategories: GradCreditCategory[] = [];
  @State distribution: GradeDistribution = new GradeDistribution();
  @State selectedBand: number = -1;
  @State trendPoints: TermTrendPoint[] = [];
  @State trendWeighted: boolean = true;
  @State gradeChanges: GradeChangeItem[] = [];
  @State searchKeyword: string = '';
  @State showGoalEditor: boolean = false;
  @State goalDraft: string = '32';
  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State needRelogin: boolean = false;
  @State webBridgeActive: boolean = false;
  @State webHint: string = '';
  @State webProgress: number = 0;
  @State webCurrentUrl: string = '';

  private webCtrl: webview.WebviewController = new webview.WebviewController();
  private webGeneration: number = 0;
  private webAttempt: number = 0;
  private webTimeout: number = -1;
  private webProbe: number = -1;
  private hasAppeared: boolean = false;

  aboutToDisappear(): void {
    this.closeWebBridge();
  }

  onPageShow(): void {
    if (this.hasAppeared && !this.loading && !this.webBridgeActive) {
      void this.reloadAfterReturn();
    }
  }

  private async reloadAfterReturn(): Promise<void> {
    const fresh: GradSession | undefined = await GradStorage.getInstance().loadSession();
    const prevLogin: number = this.session?.loginTimeMs ?? 0;
    this.session = fresh;
    if (fresh !== undefined && fresh.isLoggedIn() && (fresh.loginTimeMs !== prevLogin || this.needRelogin)) {
      void this.refreshGrades();
    }
  }

  private closeWebBridge(message: string = ''): void {
    this.webGeneration++;
    this.webBridgeActive = false;
    this.webProgress = 0;
    clearTimeout(this.webTimeout);
    clearTimeout(this.webProbe);
    this.webTimeout = -1;
    this.webProbe = -1;
    if (message.length > 0) {
      this.errorMsg = message;
    }
  }

  async aboutToAppear(): Promise<void> {
    this.configureWebCookies();
    this.hasAppeared = true;
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.appearance = await GradStorage.getInstance().loadAppearance();
    this.creditGoal = this.appearance.creditGoal;
    this.goalDraft = this.creditGoal.toString();
    this.session = await GradStorage.getInstance().loadSession();
    const cached: GradGradeResult | undefined = await GradStorage.getInstance().loadGradesCache();
    const prevCached: GradGradeResult | undefined = await GradStorage.getInstance().loadPreviousGradesCache();
    if (cached !== undefined && cached.items.length > 0) {
      if (prevCached !== undefined && prevCached.items.length > 0) {
        this.gradeChanges = GradeAnalysis.diffGrades(prevCached.items, cached.items);
      }
      this.applyItems(cached.items);
    }
    if (this.session !== undefined && this.session.isLoggedIn()) {
      void this.refreshGrades();
    } else if (this.allItems.length === 0) {
      this.needRelogin = true;
      this.errorMsg = '请先登录本部研究生教务系统后查询成绩';
    }
  }

  private configureWebCookies(): void {
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
      webview.WebviewController.addIntelligentTrackingPreventionBypassingList(GradEasUrls.ITP_BYPASS_HOSTS);
    } catch (_) {
    }
  }

  private async seedWebCookiesIfEmpty(session: GradSession): Promise<void> {
    try {
      const existingYjsgl: string = await webview.WebCookieManager.fetchCookie(
        GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_PROFILE_PATH
      );
      if (!existingYjsgl || existingYjsgl.trim().length === 0) {
        session.yjsglCookies.forEach((value: string, key: string) => {
          try {
            const cookiePath: string = key.toLowerCase() === 'jsessionid' ? '/yjsgl' : '/';
            webview.WebCookieManager.configCookieSync(
              GradEasUrls.YJSGL_BASE + '/', key + '=' + value + '; Path=' + cookiePath
            );
          } catch (_) {
          }
        });
      }
      const existingGcourse: string = await webview.WebCookieManager.fetchCookie(
        GradEasUrls.GCOURSE_BASE + GradEasUrls.GCOURSE_GRADE_PAGE
      );
      if ((!existingGcourse || existingGcourse.trim().length === 0) && session.gcourseCookies.size > 0) {
        session.gcourseCookies.forEach((value: string, key: string) => {
          try {
            webview.WebCookieManager.configCookieSync(GradEasUrls.GCOURSE_BASE + '/', key + '=' + value + '; Path=/');
          } catch (_) {
          }
        });
      }
      await webview.WebCookieManager.saveCookieAsync();
    } catch (_) {
    }
  }

  private applyItems(items: GradGradeItem[]): void {
    this.allItems = items;
    const set: Set<string> = new Set<string>();
    for (let i: number = 0; i < items.length; i++) {
      if (items[i].termName.length > 0) {
        set.add(items[i].termName);
      }
    }
    this.termFilters = ['全部学期', ...Array.from(set.values()).sort().reverse()];
    if (this.termFilters.indexOf(this.selectedFilter) < 0) {
      this.selectedFilter = '全部学期';
    }
    this.filterVisible();
  }

  private filterVisible(): void {
    let list: GradGradeItem[] = this.selectedFilter === '全部学期' ?
      this.allItems :
      this.allItems.filter((g: GradGradeItem): boolean => g.termName === this.selectedFilter);
    const kw: string = this.searchKeyword.trim().toLowerCase();
    if (kw.length > 0) {
      list = list.filter((g: GradGradeItem): boolean =>
        g.courseName.toLowerCase().includes(kw) ||
        g.courseProperty.toLowerCase().includes(kw) ||
        g.termName.toLowerCase().includes(kw)
      );
    }
    this.distribution = GradeAnalysis.computeDistribution(list);
    if (this.selectedBand >= 0) {
      list = list.filter((g: GradGradeItem): boolean => GradeAnalysis.bandIndexOf(g) === this.selectedBand);
    }
    this.visibleItems = list;
    const summary: GradGradeSummary = GradEasService.computeGradeSummary(this.visibleItems);
    const allSummary: GradGradeSummary = GradEasService.computeGradeSummary(this.allItems);
    this.avgText = summary.weightedAvg > 0 ? summary.weightedAvg.toFixed(2) : '--';
    this.gpaText = summary.weightedGpa > 0 ? summary.weightedGpa.toFixed(2) : '--';
    this.creditsText = summary.totalCredits.toString();
    this.allTotalCredits = allSummary.totalCredits;
    this.coursesText = summary.totalCourses.toString();
    this.creditCategories = GradEasService.computeCreditBreakdown(this.allItems);
    this.trendPoints = GradeAnalysis.computeTermTrend(this.allItems);
  }

  private changeBadgeFor(item: GradGradeItem): GradeChangeItem | undefined {
    const key: string = GradeAnalysis.courseIdentity(item);
    return this.gradeChanges.find((c: GradeChangeItem): boolean => c.courseKey === key);
  }

  private async saveCreditGoal(target: number): Promise<void> {
    if (!Number.isFinite(target) || target < 1 || target > 200) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入 1 至 200 之间的毕业学分目标' });
      return;
    }
    const rounded: number = Math.round(target * 10) / 10;
    this.creditGoal = rounded;
    this.goalDraft = rounded.toString();
    this.appearance.creditGoal = rounded;
    await GradStorage.getInstance().saveAppearance(this.appearance);
    this.showGoalEditor = false;
    GradHaptics.select();
    this.getUIContext().getPromptAction().showToast({ message: '已更新毕业学分目标为 ' + rounded.toString() + ' 学分' });
  }

  private async openWebBridge(initialHint: string): Promise<void> {
    const session: GradSession | undefined = this.session;
    if (session === undefined || !session.isLoggedIn() || session.demoMode) {
      return;
    }
    this.configureWebCookies();
    await this.seedWebCookiesIfEmpty(session);
    this.loading = false;
    this.errorMsg = '';
    this.needRelogin = false;
    this.webGeneration++;
    this.webCtrl = new webview.WebviewController();
    this.webAttempt = 0;
    this.webProgress = 10;
    this.webCurrentUrl = this.bridgeEntryUrl(session);
    this.webHint = initialHint;
    this.webBridgeActive = true;
    clearTimeout(this.webTimeout);
    this.webTimeout = setTimeout(() => {
      this.closeWebBridge('网页通道等待超时，请点击右上角“刷新”或“网页同步”重试');
    }, 120000);
  }

  private bridgeEntryUrl(session: GradSession): string {
    const xh: string = session.studentId.trim();
    if (xh.length >= 4) {
      return GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_GRADE_ENTRY + '?xh=' + encodeURIComponent(xh);
    }
    return GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_GRADE_ENTRY;
  }

  private async refreshGrades(): Promise<void> {
    if (this.loading || this.session === undefined || !this.session.isLoggedIn()) {
      return;
    }
    this.loading = true;
    this.errorMsg = '';
    this.needRelogin = false;
    const generation: number = this.webGeneration;
    try {
      const res: GradGradeResult = await GradEasService.fetchGrades(this.session);
      if (generation !== this.webGeneration) {
        return;
      }
      const prevItems: GradGradeItem[] = this.allItems.slice();
      this.gradeChanges = GradeAnalysis.diffGrades(prevItems, res.items);
      this.applyItems(res.items);
      await GradStorage.getInstance().saveSession(this.session);
      await GradStorage.getInstance().saveGradesCache(res);
    } catch (e) {
      if (generation !== this.webGeneration) {
        return;
      }
      if (e instanceof GradEasError && e.kind === GradEasErrorKind.GCOURSE_BRIDGE_NEEDED) {
        await this.openWebBridge('正在通过校内 VPN 网页通道读取研究生成绩…');
        return;
      }
      if (e instanceof GradEasError && e.kind === GradEasErrorKind.YJSGL_EXPIRED) {
        this.needRelogin = true;
      }
      this.errorMsg = e instanceof Error ? e.message : '成绩查询失败，请稍后重试';
    } finally {
      this.loading = false;
    }
  }

  private async handleWebPageEnd(url: string): Promise<void> {
    const session: GradSession | undefined = this.session;
    if (!this.webBridgeActive || session === undefined) {
      return;
    }
    this.webCurrentUrl = url;
    this.webProgress = 100;
    clearTimeout(this.webProbe);
    const generation: number = this.webGeneration;
    const attempt: number = ++this.webAttempt;

    const path: string = GradEasUrls.pathOf(url);
    if (path.includes('/authserver/login') || path.includes('/authserver/reauthcheck/')) {
      this.webHint = '需要完成哈工大统一身份认证，登录后将自动读取成绩';
      return;
    }
    if (!GradEasUrls.isBenbuGradHost(url)) {
      this.webHint = '正在完成校内 VPN 跳转，若出现登录页请完成认证…';
      return;
    }
    if (path.includes('/to-welcome')) {
      // /to-welcome?credential=... 可能是正常 SSO 过渡页；延时检测是否停留在“没有参与研究生教学工作”错误页
      this.webHint = '正在完成课程系统身份票据交接…';
      this.webProbe = setTimeout(() => {
        void this.checkToWelcomeError(generation, attempt);
      }, 900);
      return;
    }
    this.webHint = '已进入研究生系统，正在提取成绩表…';
    await this.probeGrades(session, generation, attempt, 0, false);
  }

  private async checkToWelcomeError(generation: number, attempt: number): Promise<void> {
    if (generation !== this.webGeneration || attempt !== this.webAttempt || !this.webBridgeActive) {
      return;
    }
    try {
      const raw: string = await this.webCtrl.runJavaScript(
        '(function(){ return document.body ? (document.body.innerText || "") : ""; })()'
      );
      if (raw.includes('没有参与研究生教学工作')) {
        this.needRelogin = true;
        this.webHint = '课程系统提示“没有参与研究生教学工作”：会话已过期或刚切换 HTTPS 通道，请点击下方「重新登录教务」刷新会话';
        return;
      }
    } catch (_) {
    }
    if (this.session !== undefined) {
      await this.probeGrades(this.session, generation, attempt, 0, false);
    }
  }

  private async probeGrades(session: GradSession, generation: number, attempt: number,
    retry: number, manual: boolean): Promise<void> {
    if (generation !== this.webGeneration || attempt !== this.webAttempt) {
      return;
    }
    const xh: string = session.studentId.trim();
    const endpoint: string = xh.length >= 4 ?
      GradEasUrls.GCOURSE_GRADE_PAGE + '?xh=' + encodeURIComponent(xh) :
      GradEasUrls.GCOURSE_GRADE_PAGE;
    const gcourseHost: string = JSON.stringify(GradEasUrls.hostOf(GradEasUrls.GCOURSE_BASE));
    const script: string =
      '(function(){' +
      '  var chunks = [];' +
      '  function collect(doc, depth){' +
      '    if(!doc || depth > 3) return;' +
      '    try { if(doc.documentElement) chunks.push(doc.documentElement.outerHTML); } catch(e){}' +
      '    try {' +
      '      var frames = doc.querySelectorAll("iframe, frame");' +
      '      for(var i=0;i<frames.length;i++){' +
      '        try { collect(frames[i].contentDocument, depth + 1); } catch(e){}' +
      '      }' +
      '    } catch(e){}' +
      '  }' +
      '  if(location.hostname.toLowerCase() === ' + gcourseHost + ' && !window.__hitGradGradeRequested){' +
      '    window.__hitGradGradeRequested = true;' +
      '    try {' +
      '      fetch(' + JSON.stringify(endpoint) + ', { credentials: "same-origin" })' +
      '        .then(function(r){ return r.ok ? r.text() : ""; })' +
      '        .then(function(t){ window.__hitGradGradeHtml = t; })' +
      '        .catch(function(){ window.__hitGradGradeRequested = false; });' +
      '    } catch(e){ window.__hitGradGradeRequested = false; }' +
      '  }' +
      '  if(window.__hitGradGradeHtml) chunks.push(window.__hitGradGradeHtml);' +
      '  collect(document, 0);' +
      '  return chunks.join("\\n<!--FRAME-->\\n");' +
      '})()';

    let items: GradGradeItem[] | undefined = undefined;
    let htmlCombined: string = '';
    try {
      const raw: string = await this.webCtrl.runJavaScript(script);
      htmlCombined = raw.startsWith('"') ? JSON.parse(raw) as string : raw;
      items = GradEasService.parseGradesHtml(htmlCombined);
    } catch (_) {
    }
    if (generation !== this.webGeneration || attempt !== this.webAttempt) {
      return;
    }

    const explicitlyEmpty: boolean = items !== undefined && items.length === 0 &&
      GradEasService.hasExplicitEmptyGradeNotice(htmlCombined);

    if (items === undefined || (items.length === 0 && !explicitlyEmpty && retry < 8)) {
      if (!manual && retry < 8) {
        this.webProbe = setTimeout(() => {
          void this.probeGrades(session, generation, attempt, retry + 1, false);
        }, 1000);
      } else {
        this.webHint = '暂未自动识别到成绩表：若页面已显示成绩，可点击右上角“立即读取”，或手动点开成绩菜单后再点读取';
      }
      return;
    }

    this.closeWebBridge();
    this.errorMsg = '';
    const prevItems: GradGradeItem[] = this.allItems.slice();
    this.gradeChanges = GradeAnalysis.diffGrades(prevItems, items);
    this.applyItems(items);
    const result: GradGradeResult = new GradGradeResult();
    result.items = items;
    result.includesAllTerms = true;
    result.fetchedAt = Date.now();
    try {
      await GradStorage.getInstance().saveGradesCache(result);
      const cookie: string = await webview.WebCookieManager.fetchCookie(GradEasUrls.GCOURSE_BASE + endpoint);
      const parsed: Map<string, string> = GradHttpClient.parseCookieHeader(cookie ?? '');
      GradHttpClient.extractGatewayCookies(session.yjsglCookies).forEach((value: string, key: string) => {
        if (!parsed.has(key)) {
          parsed.set(key, value);
        }
      });
      if (parsed.size > 0) {
        session.gcourseCookies = parsed;
        session.gcourseSyncedAtMs = Date.now();
        await GradStorage.getInstance().saveSession(session);
      }
    } catch (_) {
    }
    try {
      this.getUIContext().getPromptAction().showToast({
        message: items.length > 0 ? ('已同步 ' + items.length.toString() + ' 门课程成绩') : '已同步成绩单（当前暂无已公布成绩）'
      });
    } catch (_) {
    }
  }

  private triggerManualRead(): void {
    const session: GradSession | undefined = this.session;
    if (!this.webBridgeActive || session === undefined) {
      return;
    }
    clearTimeout(this.webProbe);
    const generation: number = this.webGeneration;
    const attempt: number = ++this.webAttempt;
    this.webHint = '正在读取当前网页中的成绩表…';
    void this.probeGrades(session, generation, attempt, 8, true);
  }

  build() {
    Column() {
      // 顶栏
      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([GradTheme.TEXT]);
        }
        .width(38)
        .height(38)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .onClick(() => {
          if (this.webBridgeActive) {
            this.closeWebBridge();
          } else {
            this.getUIContext().getRouter().back();
          }
        });

        Text(this.webBridgeActive ? '网页通道读取成绩' : '研究生成绩与绩点')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);

        if (this.webBridgeActive) {
          Button('立即读取')
            .fontSize(13)
            .height(34)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(17)
            .onClick(() => {
              this.triggerManualRead();
            });
        } else {
          if (this.session !== undefined && this.session.isLoggedIn() && !this.session.demoMode) {
            Button('网页同步')
              .fontSize(12)
              .height(32)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .enabled(!this.loading)
              .onClick(() => {
                void this.openWebBridge('正在通过网页通道打开研究生成绩单…');
              });
          }

          Button(this.loading ? '刷新中' : '刷新')
            .fontSize(13)
            .height(32)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .enabled(!this.loading && this.session !== undefined && this.session.isLoggedIn())
            .onClick(() => {
              void this.refreshGrades();
            });
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      if (this.webBridgeActive && this.session !== undefined) {
        Column() {
          Column({ space: 6 }) {
            Text(this.webHint)
              .fontSize(13)
              .fontColor(GradTheme.PRIMARY)
              .width('100%');
            if (this.webCurrentUrl.length > 0) {
              Text(this.webCurrentUrl)
                .fontSize(11)
                .fontColor(GradTheme.TEXT_MUTED)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%');
            }
            if (this.needRelogin) {
              Row({ space: 8 }) {
                Button('重新登录教务')
                  .height(34)
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Color.White)
                  .backgroundColor(GradTheme.PRIMARY_FILL)
                  .borderRadius(10)
                  .onClick(async () => {
                    this.closeWebBridge();
                    try {
                      await webview.WebCookieManager.clearAllCookies();
                    } catch (_) {
                    }
                    void this.getUIContext().getRouter().pushUrl({ url: 'pages/GradLoginPage' });
                  });
                Button('从研究生首页进入')
                  .height(34)
                  .fontSize(12.5)
                  .fontColor(GradTheme.PRIMARY)
                  .backgroundColor(GradTheme.SURFACE)
                  .borderRadius(10)
                  .onClick(() => {
                    this.needRelogin = false;
                    this.webHint = '已打开研究生系统首页，请点击菜单进入成绩查询后点右上角「立即读取」';
                    try {
                      this.webCtrl.loadUrl(GradEasUrls.YJSGL_INDEX);
                    } catch (_) {
                    }
                  });
              }
              .width('100%')
              .padding({ top: 2 });
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .backgroundColor(GradTheme.PRIMARY_SOFT);

          if (this.webProgress > 0 && this.webProgress < 100) {
            Progress({ value: this.webProgress, total: 100, type: ProgressType.Linear })
              .width('100%')
              .height(3)
              .color(GradTheme.PRIMARY);
          }

          Web({
            src: this.bridgeEntryUrl(this.session),
            controller: this.webCtrl
          })
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .mixedMode(MixedMode.All)
            .multiWindowAccess(true)
            .allowWindowOpenMethod(true)
            .onControllerAttached(() => {
              try {
                this.webCtrl.setCustomUserAgent(GradEasUrls.DESKTOP_UA);
              } catch (_) {
              }
            })
            .onOverrideUrlLoading((request: WebResourceRequest): boolean => {
              if (!request.isMainFrame()) {
                return false;
              }
              const rawUrl: string = request.getRequestUrl();
              const upgraded: string = GradEasUrls.secureBenbuVpnUrl(rawUrl);
              if (upgraded !== rawUrl) {
                try {
                  this.webCtrl.loadUrl(upgraded);
                  return true;
                } catch (_) {
                }
              }
              return false;
            })
            .onWindowNew((event) => {
              if (event && event.targetUrl && event.targetUrl.length > 0) {
                try {
                  this.webCtrl.loadUrl(GradEasUrls.secureBenbuVpnUrl(event.targetUrl));
                } catch (_) {
                }
              }
            })
            .onPageBegin((event) => {
              const url: string = event?.url ?? '';
              if (url.length > 0) {
                this.webCurrentUrl = url;
              }
            })
            .onProgressChange((event) => {
              this.webProgress = event?.newProgress ?? 0;
            })
            .onErrorReceive((event) => {
              if (event && event.request && event.request.isMainFrame()) {
                const desc: string = event.error ? event.error.getErrorInfo() : '页面加载失败';
                this.webHint = '网页加载异常（' + desc + '），请确认已连接校园网/VPN 或返回重试';
              }
            })
            .onHttpErrorReceive((event) => {
              if (event && event.request && event.request.isMainFrame()) {
                const code: number = event.response ? event.response.getResponseCode() : 0;
                if (code >= 400) {
                  this.webHint = '教务网页返回 HTTP ' + code.toString() + '，请尝试重新登录教务系统';
                }
              }
            })
            .onPageEnd((event) => {
              void this.handleWebPageEnd(event?.url ?? '');
            })
            .width('100%')
            .layoutWeight(1);
        }
        .width('100%')
        .layoutWeight(1);
      } else {
        Scroll() {
          Column({ space: 12 }) {
            // 成绩汇总卡片（直接绑定 @State，避免 @Builder 值传递不刷新）
            Row() {
              Column({ space: 4 }) {
                Text(this.avgText).fontSize(19).fontWeight(FontWeight.Bold).fontColor(Color.White);
                Text('加权均分').fontSize(11).fontColor('#D8E8FF');
              }.layoutWeight(1).alignItems(HorizontalAlign.Center);

              Column({ space: 4 }) {
                Text(this.gpaText).fontSize(19).fontWeight(FontWeight.Bold).fontColor(Color.White);
                Text('参考 GPA').fontSize(11).fontColor('#D8E8FF');
              }.layoutWeight(1).alignItems(HorizontalAlign.Center);

              Column({ space: 4 }) {
                Text(this.creditsText).fontSize(19).fontWeight(FontWeight.Bold).fontColor(Color.White);
                Text('已修学分').fontSize(11).fontColor('#D8E8FF');
              }.layoutWeight(1).alignItems(HorizontalAlign.Center);

              Column({ space: 4 }) {
                Text(this.coursesText).fontSize(19).fontWeight(FontWeight.Bold).fontColor(Color.White);
                Text('课程数').fontSize(11).fontColor('#D8E8FF');
              }.layoutWeight(1).alignItems(HorizontalAlign.Center);
            }
            .width('100%')
            .padding(18)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(18);

            // 学业变动提示卡（自动检测新出成绩或分数更正）
            if (this.gradeChanges.length > 0) {
              Column({ space: 6 }) {
                Row() {
                  Text('检测到 ' + this.gradeChanges.length.toString() + ' 项成绩变动')
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.SUCCESS)
                    .layoutWeight(1);
                  Text('知道了')
                    .fontSize(12)
                    .fontColor(GradTheme.TEXT_SECONDARY)
                    .onClick(() => {
                      GradHaptics.tick();
                      this.gradeChanges = [];
                    });
                }
                .width('100%');

                ForEach(this.gradeChanges.slice(0, 4), (chg: GradeChangeItem) => {
                  Row({ space: 8 }) {
                    Text(chg.label)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Color.White)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(chg.label === '新成绩' ? GradTheme.SUCCESS : GradTheme.WARNING);
                    Text(chg.courseName)
                      .fontSize(12.5)
                      .fontColor(GradTheme.TEXT)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1);
                    Text(chg.detail)
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(GradTheme.PRIMARY);
                  }
                  .width('100%');
                }, (chg: GradeChangeItem) => chg.courseKey + '_' + chg.detail);
              }
              .width('100%')
              .padding(14)
              .backgroundColor(GradTheme.SUCCESS_BG)
              .borderRadius(16)
              .alignItems(HorizontalAlign.Start);
            }

            // 毕业学分进度与分类统计（支持硕士 32 / 博士 14 / 直博 38 / 自定义目标）
            Column({ space: 10 }) {
              Row() {
                Column({ space: 2 }) {
                  Text('毕业学分进度')
                    .fontSize(14.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT);
                  Text('总已修 ' + this.allTotalCredits.toString() +
                    ' / 目标 ' + this.creditGoal.toString() + ' 学分')
                    .fontSize(12)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1);

                Button('教学评价')
                  .height(34)
                  .padding({ left: 10, right: 10 })
                  .margin({ right: 6 })
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .backgroundColor(GradTheme.SURFACE_ALT)
                  .borderRadius(12)
                  .onClick(() => {
                    GradHaptics.tick();
                    this.getUIContext().getRouter().pushUrl({
                      url: 'pages/WebBrowserPage',
                      params: { 'title': '研究生课程评价', 'url': GradEasUrls.GCOURSE_BASE + '/' }
                    }).catch(() => {});
                  });

                Button('设置目标')
                  .height(34)
                  .padding({ left: 12, right: 12 })
                  .fontSize(12.5)
                  .fontColor(GradTheme.PRIMARY)
                  .backgroundColor(GradTheme.PRIMARY_SOFT)
                  .borderRadius(12)
                  .onClick(() => {
                    GradHaptics.tick();
                    this.goalDraft = this.creditGoal.toString();
                    this.showGoalEditor = !this.showGoalEditor;
                  });
              }
              .width('100%');

              Progress({
                value: Math.min(this.creditGoal, this.allTotalCredits),
                total: Math.max(1, this.creditGoal),
                type: ProgressType.Linear
              })
                .width('100%')
                .height(8)
                .color(GradTheme.PRIMARY)
                .backgroundColor(GradTheme.SURFACE_ALT);

              if (this.showGoalEditor) {
                Column({ space: 8 }) {
                  Row({ space: 6 }) {
                    Button('硕士 32')
                      .height(34)
                      .layoutWeight(1)
                      .fontSize(12)
                      .fontColor(this.creditGoal === 32 ? Color.White : GradTheme.PRIMARY)
                      .backgroundColor(this.creditGoal === 32 ? GradTheme.PRIMARY_FILL : GradTheme.PRIMARY_SOFT)
                      .borderRadius(10)
                      .onClick(() => { void this.saveCreditGoal(32); });
                    Button('博士 14')
                      .height(34)
                      .layoutWeight(1)
                      .fontSize(12)
                      .fontColor(this.creditGoal === 14 ? Color.White : GradTheme.PRIMARY)
                      .backgroundColor(this.creditGoal === 14 ? GradTheme.PRIMARY_FILL : GradTheme.PRIMARY_SOFT)
                      .borderRadius(10)
                      .onClick(() => { void this.saveCreditGoal(14); });
                    Button('直博 38')
                      .height(34)
                      .layoutWeight(1)
                      .fontSize(12)
                      .fontColor(this.creditGoal === 38 ? Color.White : GradTheme.PRIMARY)
                      .backgroundColor(this.creditGoal === 38 ? GradTheme.PRIMARY_FILL : GradTheme.PRIMARY_SOFT)
                      .borderRadius(10)
                      .onClick(() => { void this.saveCreditGoal(38); });
                  }
                  .width('100%');

                  Row({ space: 8 }) {
                    TextInput({ placeholder: '自定义毕业学分', text: this.goalDraft })
                      .type(InputType.NUMBER_DECIMAL)
                      .height(38)
                      .layoutWeight(1)
                      .backgroundColor(GradTheme.SURFACE_ALT)
                      .borderRadius(10)
                      .onChange((v: string) => { this.goalDraft = v; });
                    Button('保存')
                      .height(38)
                      .padding({ left: 16, right: 16 })
                      .fontSize(13)
                      .fontColor(Color.White)
                      .backgroundColor(GradTheme.PRIMARY_FILL)
                      .borderRadius(10)
                      .onClick(() => { void this.saveCreditGoal(Number(this.goalDraft)); });
                  }
                  .width('100%');
                }
                .width('100%')
                .padding({ top: 4 });
              }

              if (this.creditCategories.length > 0) {
                Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 8, unit: 1 }, cross: { value: 8, unit: 1 } } }) {
                  ForEach(this.creditCategories, (cat: GradCreditCategory) => {
                    Row({ space: 6 }) {
                      Blank()
                        .width(8)
                        .height(8)
                        .borderRadius(4)
                        .backgroundColor(cat.color);
                      Text(cat.name + ' ' + cat.credits.toString() + ' 学分（' + cat.courseCount.toString() + ' 门）')
                        .fontSize(12)
                        .fontColor(GradTheme.TEXT);
                    }
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(10)
                    .backgroundColor(GradTheme.SURFACE_ALT);
                  }, (cat: GradCreditCategory) => cat.name + '_' + cat.credits.toString());
                }
                .width('100%');
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor(GradTheme.SURFACE)
            .borderRadius(16)
            .border({ width: 0.6, color: GradTheme.DIVIDER })
            .alignItems(HorizontalAlign.Start);

            // 成绩分布直方图（点击任意分数段筛选对应课程）
            if (this.distribution.counted > 0) {
              Column({ space: 10 }) {
                Row() {
                  Text('成绩分布')
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT)
                    .layoutWeight(1);
                  if (this.selectedBand >= 0) {
                    Text('清除分段筛选')
                      .fontSize(12)
                      .fontColor(GradTheme.PRIMARY)
                      .onClick(() => {
                        GradHaptics.tick();
                        this.selectedBand = -1;
                        this.filterVisible();
                      });
                  } else {
                    Text('点击柱条按分段筛选 · 共 ' + this.distribution.counted.toString() + ' 门百分制')
                      .fontSize(11)
                      .fontColor(GradTheme.TEXT_MUTED);
                  }
                }
                .width('100%');

                Row({ space: 10 }) {
                  ForEach(this.distribution.bands, (band: ScoreBandBucket) => {
                    Column({ space: 4 }) {
                      Text(band.count.toString())
                        .fontSize(12)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.selectedBand === band.index ? GradTheme.PRIMARY : GradTheme.TEXT);
                      Column() {
                        Blank().layoutWeight(1);
                        Column()
                          .width('100%')
                          .height(band.count > 0 ?
                            Math.max(8, Math.round((band.count / Math.max(1, this.distribution.maxCount)) * 56)) : 4)
                          .borderRadius(6)
                          .backgroundColor(this.selectedBand === band.index || this.selectedBand < 0 ?
                            band.color : GradTheme.DIVIDER);
                      }
                      .width(34)
                      .height(60)
                      .justifyContent(FlexAlign.End);

                      Text(band.label)
                        .fontSize(11)
                        .fontWeight(this.selectedBand === band.index ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor(this.selectedBand === band.index ? GradTheme.PRIMARY : GradTheme.TEXT_SECONDARY);
                    }
                    .layoutWeight(1)
                    .padding({ top: 6, bottom: 6 })
                    .borderRadius(10)
                    .backgroundColor(this.selectedBand === band.index ? GradTheme.PRIMARY_SOFT : Color.Transparent)
                    .onClick(() => {
                      GradHaptics.tick();
                      this.selectedBand = this.selectedBand === band.index ? -1 : band.index;
                      this.filterVisible();
                    });
                  }, (band: ScoreBandBucket) => band.index.toString() + '_' + band.count.toString() + '_' + this.selectedBand.toString());
                }
                .width('100%');
              }
              .width('100%')
              .padding(14)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(16)
              .border({ width: 0.6, color: GradTheme.DIVIDER });
            }

            // 跨学期均分趋势图（>= 2 个学期时展示）
            if (this.trendPoints.length >= 2) {
              Column({ space: 10 }) {
                Row() {
                  Text('学期均分趋势')
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT)
                    .layoutWeight(1);
                  Text(this.trendWeighted ? '学分加权' : '算术均分')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.PRIMARY)
                    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                    .borderRadius(10)
                    .backgroundColor(GradTheme.PRIMARY_SOFT)
                    .onClick(() => {
                      GradHaptics.tick();
                      this.trendWeighted = !this.trendWeighted;
                    });
                }
                .width('100%');

                Row({ space: 8 }) {
                  ForEach(this.trendPoints, (pt: TermTrendPoint) => {
                    Column({ space: 4 }) {
                      Text((this.trendWeighted ? pt.weightedAvg : pt.arithmeticAvg).toFixed(1))
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(GradTheme.PRIMARY);
                      Column() {
                        Blank().layoutWeight(1);
                        Column()
                          .width(24)
                          .height(Math.max(10, Math.round((((this.trendWeighted ? pt.weightedAvg : pt.arithmeticAvg) - 50) / 50) * 56)))
                          .borderRadius(6)
                          .backgroundColor(GradTheme.PRIMARY_FILL);
                      }
                      .height(60)
                      .justifyContent(FlexAlign.End);
                      Text(pt.shortLabel)
                        .fontSize(11)
                        .fontColor(GradTheme.TEXT_SECONDARY);
                    }
                    .layoutWeight(1);
                  }, (pt: TermTrendPoint) => pt.termKey + '_' + (this.trendWeighted ? 'w' : 'a'));
                }
                .width('100%');
              }
              .width('100%')
              .padding(14)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(16)
              .border({ width: 0.6, color: GradTheme.DIVIDER });
            }

            // 跨学期课程搜索框
            if (this.allItems.length > 0) {
              TextInput({ placeholder: '搜索课程名称 / 性质 / 学期…', text: this.searchKeyword })
                .height(38)
                .fontSize(13)
                .backgroundColor(GradTheme.SURFACE)
                .border({ width: 0.6, color: GradTheme.DIVIDER })
                .borderRadius(12)
                .onChange((v: string) => {
                  this.searchKeyword = v;
                  this.filterVisible();
                });
            }

            // 学期筛选条
            if (this.termFilters.length > 1) {
              Scroll() {
                Row({ space: 8 }) {
                  ForEach(this.termFilters, (label: string) => {
                    Text(label)
                      .fontSize(12.5)
                      .fontColor(this.selectedFilter === label ? Color.White : GradTheme.TEXT_SECONDARY)
                      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                      .borderRadius(16)
                      .backgroundColor(this.selectedFilter === label ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE)
                      .onClick(() => {
                        GradHaptics.tick();
                        this.selectedFilter = label;
                        this.filterVisible();
                      });
                  }, (label: string) => label);
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%');
            }

            if (this.errorMsg.length > 0) {
              Column({ space: 10 }) {
                Text(this.errorMsg)
                  .fontSize(13)
                  .fontColor(GradTheme.DANGER)
                  .width('100%');

                Row({ space: 10 }) {
                  if (this.needRelogin || this.session === undefined || !this.session.isLoggedIn()) {
                    Button('重新登录教务系统')
                      .fontSize(13)
                      .height(38)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Color.White)
                      .backgroundColor(GradTheme.PRIMARY_FILL)
                      .borderRadius(12)
                      .onClick(async () => {
                        try {
                          await webview.WebCookieManager.clearAllCookies();
                        } catch (_) {
                        }
                        void this.getUIContext().getRouter().pushUrl({ url: 'pages/GradLoginPage' });
                      });
                  }
                  if (this.session !== undefined && this.session.isLoggedIn() && !this.session.demoMode) {
                    Button('打开网页通道查看')
                      .fontSize(13)
                      .height(38)
                      .fontColor(GradTheme.PRIMARY)
                      .backgroundColor(GradTheme.SURFACE)
                      .borderRadius(12)
                      .onClick(() => {
                        void this.openWebBridge('正在通过网页通道打开研究生成绩单…');
                      });
                  }
                }
                .width('100%');
              }
              .width('100%')
              .padding(12)
              .backgroundColor(GradTheme.DANGER_BG)
              .borderRadius(10);
            }

            if (this.loading) {
              Row({ space: 10 }) {
                LoadingProgress()
                  .width(20)
                  .height(20)
                  .color(GradTheme.PRIMARY);
                Text('正在从研究生课程系统查询成绩…')
                  .fontSize(13)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .width('100%')
              .padding(14)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(12)
              .justifyContent(FlexAlign.Center);
            }

            if (this.visibleItems.length === 0 && !this.loading && this.errorMsg.length === 0) {
              Column({ space: 10 }) {
                Text('暂无已公布成绩记录')
                  .fontSize(15)
                  .fontColor(GradTheme.TEXT_SECONDARY);
                Text('可点击右上角“刷新”或通过“网页同步”查看研究生系统原始成绩单')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .textAlign(TextAlign.Center);
                if (this.session !== undefined && this.session.isLoggedIn() && !this.session.demoMode) {
                  Button('使用网页通道同步成绩')
                    .fontSize(13)
                    .height(38)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Color.White)
                    .backgroundColor(GradTheme.PRIMARY_FILL)
                    .borderRadius(12)
                    .margin({ top: 4 })
                    .onClick(() => {
                      void this.openWebBridge('正在通过网页通道读取研究生成绩…');
                    });
                }
              }
              .width('100%')
              .padding({ top: 44, bottom: 44, left: 16, right: 16 })
              .alignItems(HorizontalAlign.Center);
            } else {
              ForEach(this.visibleItems, (item: GradGradeItem, idx: number) => {
                Row({ space: 12 }) {
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(item.courseName)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(GradTheme.TEXT)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1);
                      if (this.changeBadgeFor(item) !== undefined) {
                        Text(this.changeBadgeFor(item)!.label)
                          .fontSize(10)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(Color.White)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(6)
                          .backgroundColor(this.changeBadgeFor(item)!.label === '新成绩' ? GradTheme.SUCCESS : GradTheme.WARNING);
                      }
                    }
                    .width('100%');
                    Text([
                      item.termName,
                      item.credit > 0 ? item.credit.toString() + ' 学分' : '',
                      item.courseProperty
                    ].filter((s: string): boolean => s.length > 0).join(' · '))
                      .fontSize(12)
                      .fontColor(GradTheme.TEXT_SECONDARY);
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start);

                  Text(item.scoreText.trim().length > 0 ? item.scoreText : '未出分')
                    .fontSize(item.scoreText.trim().length > 0 ? 18 : 13)
                    .fontWeight(item.scoreText.trim().length > 0 ? FontWeight.Bold : FontWeight.Regular)
                    .fontColor(item.scoreText.trim().length === 0 ? GradTheme.TEXT_MUTED :
                      (item.numericScore >= 85 || item.scoreText === '优秀' || item.scoreText === '合格' || item.scoreText === '免修' ?
                        GradTheme.SUCCESS : GradTheme.PRIMARY));
                }
                .width('100%')
                .padding(14)
                .backgroundColor(GradTheme.SURFACE)
                .borderRadius(12);
              }, (item: GradGradeItem, idx: number) => idx.toString() + '_' + item.courseName + '_' + item.termName + '_' + item.scoreText);
            }

            Blank().height(this.navBarInset + 20);
          }
          .padding(16);
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .scrollBar(BarState.Off);
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }
}
