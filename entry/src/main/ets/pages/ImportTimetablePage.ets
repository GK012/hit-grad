/**
 * ImportTimetablePage.ets — 哈工大本部研究生课表导入页面。
 *
 * 双保险同步机制：
 *  1. 优先使用原生 HTTP（已打通的 gcourseCookies + 全量 VPN 网关 Cookie 桥接）直接拉取课表 JSON；
 *  2. 若 VPN 网关要求浏览器验证（GCOURSE_BRIDGE_NEEDED），自动在页面内展开 ArkWeb 桥接通道，
 *     进入 yjsgl/outInterface/grkb -> gcourse 并直接在已认证的浏览器上下文中拉取课表 JSON，
 *     同时刷新 gcourseCookies，彻底告别“明明刚登录却提示教务登录已过期”！
 */
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import {
  BellPeriod,
  defaultBenbuGradSchedule,
  GradCourse,
  GradSession,
  GradTerm,
  GradTimetable
} from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTimeUtils } from '../common/util/GradTimeUtils';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import { GradEasError, GradEasErrorKind, GradEasService } from '../feature/eas/GradEasService';
import { GradHttpClient } from '../feature/eas/GradHttpClient';

@Entry
@Component
struct ImportTimetablePage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  @State session: GradSession | undefined = undefined;
  @State terms: GradTerm[] = [];
  @State selectedTermIdx: number = 0;
  @State startTimeMs: number = 0;
  @State loading: boolean = true;
  @State importing: boolean = false;
  @State statusMsg: string = '';
  @State errorMsg: string = '';
  @State needRelogin: boolean = false;

  /** 网页通道直采状态：当 VPN 要求浏览器验证 gcourse 时自动启用 */
  @State webBridgeActive: boolean = false;
  @State webBridgeHint: string = '正在通过网页通道连接研究生课程系统…';
  private webCtrl: webview.WebviewController = new webview.WebviewController();
  private webFetchDone: boolean = false;
  private schedule: BellPeriod[] = defaultBenbuGradSchedule();
  private hasAppeared: boolean = false;

  async aboutToAppear(): Promise<void> {
    this.configureWebCookies();
    this.hasAppeared = true;
    await this.loadSessionAndTerms();
  }

  onPageShow(): void {
    if (this.hasAppeared && !this.loading && !this.importing && !this.webBridgeActive) {
      void this.loadSessionAndTerms();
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

  private async loadSessionAndTerms(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    this.needRelogin = false;
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    const session: GradSession | undefined = await GradStorage.getInstance().loadSession();
    this.session = session;
    if (session === undefined || !session.isLoggedIn()) {
      this.loading = false;
      this.needRelogin = true;
      this.errorMsg = '尚未登录本部研究生教务系统';
      return;
    }
    try {
      const terms: GradTerm[] = await GradEasService.fetchTerms(session);
      await GradStorage.getInstance().saveSession(session);
      this.terms = terms;
      this.selectedTermIdx = Math.max(0, terms.findIndex((t: GradTerm): boolean => t.isCurrent));
      const cur: GradTerm | undefined = this.selectedTerm();
      this.startTimeMs = cur !== undefined ? GradTimeUtils.defaultTermStartMs(cur.getCode()) :
        GradTimeUtils.mondayMsOf(Date.now());
    } catch (e) {
      if (e instanceof GradEasError && e.kind === GradEasErrorKind.YJSGL_EXPIRED) {
        this.needRelogin = true;
        this.terms = [];
        this.errorMsg = e.message.length > 0 ? e.message : '研究生系统登录已过期，请重新登录后再导入课表';
      } else {
        // 绝不把用户卡死在无按钮红框：自动构造近几个常用学期，同时保留网页通道与重新登录入口
        this.terms = ImportTimetablePage.fallbackTerms();
        this.selectedTermIdx = 0;
        this.startTimeMs = GradTimeUtils.defaultTermStartMs(this.terms[0].getCode());
        if (e instanceof GradEasError && e.kind === GradEasErrorKind.GCOURSE_BRIDGE_NEEDED) {
          this.statusMsg = '已启用默认学期：若直连受 VPN 限制，将自动通过网页通道同步课表';
        } else {
          this.errorMsg = (e instanceof Error ? e.message : '学期加载失败') + '（已提供默认学期，可直接重试、走网页通道或重新登录）';
        }
      }
    } finally {
      this.loading = false;
    }
  }

  private static fallbackTerms(): GradTerm[] {
    const now: Date = new Date();
    const y: number = now.getFullYear();
    const m: number = now.getMonth() + 1;
    const list: GradTerm[] = [];
    const makeTerm = (yearStart: number, code: string, isCurrent: boolean): GradTerm => {
      const t: GradTerm = new GradTerm();
      t.yearCode = yearStart.toString() + '-' + (yearStart + 1).toString();
      t.termCode = code;
      const season: string = code === '1' ? '秋' : (code === '2' ? '春' : '夏');
      t.name = t.yearCode + '学年 ' + season + '季学期';
      t.isCurrent = isCurrent;
      return t;
    };
    if (m >= 8) {
      list.push(makeTerm(y, '1', true));
      list.push(makeTerm(y - 1, '2', false));
      list.push(makeTerm(y - 1, '1', false));
    } else if (m >= 2) {
      list.push(makeTerm(y - 1, '2', true));
      list.push(makeTerm(y - 1, '1', false));
      list.push(makeTerm(y, '1', false));
    } else {
      list.push(makeTerm(y - 1, '1', true));
      list.push(makeTerm(y - 1, '2', false));
      list.push(makeTerm(y - 2, '2', false));
    }
    return list;
  }

  private selectedTerm(): GradTerm | undefined {
    if (this.selectedTermIdx < 0 || this.selectedTermIdx >= this.terms.length) {
      return undefined;
    }
    return this.terms[this.selectedTermIdx];
  }

  private pickTerm(): void {
    if (this.terms.length === 0 || this.importing) {
      return;
    }
    const labels: string[] = this.terms.map((t: GradTerm): string => t.name);
    this.getUIContext().showTextPickerDialog({
      range: labels,
      selected: this.selectedTermIdx,
      canLoop: false,
      onAccept: (res: TextPickerResult) => {
        const idx: number = typeof res.index === 'number' ? res.index : 0;
        if (idx >= 0 && idx < this.terms.length) {
          this.selectedTermIdx = idx;
          this.startTimeMs = GradTimeUtils.defaultTermStartMs(this.terms[idx].getCode());
        }
      }
    });
  }

  private pickStartDate(): void {
    if (this.importing) {
      return;
    }
    this.getUIContext().showDatePickerDialog({
      selected: new Date(this.startTimeMs > 0 ? this.startTimeMs : Date.now()),
      onDateAccept: (date: Date) => {
        this.startTimeMs = GradTimeUtils.mondayMsOf(date.getTime());
      }
    });
  }

  private async startNativeImport(): Promise<void> {
    const term: GradTerm | undefined = this.selectedTerm();
    const session: GradSession | undefined = this.session;
    if (this.importing || term === undefined || session === undefined) {
      return;
    }
    this.importing = true;
    this.errorMsg = '';
    this.statusMsg = '正在从研究生课程系统拉取课表…';
    try {
      const courses: GradCourse[] = await GradEasService.fetchTimetable(session, term);
      await GradStorage.getInstance().saveSession(session);
      await this.saveCoursesAndFinish(term, courses);
    } catch (e) {
      if (e instanceof GradEasError && e.kind === GradEasErrorKind.GCOURSE_BRIDGE_NEEDED) {
        // 关键修复：绝不把 VPN 对 gcourse 的校验误报成“登录已过期”，直接切入网页通道完成同步！
        this.importing = false;
        this.openWebBridge();
        return;
      }
      if (e instanceof GradEasError && e.kind === GradEasErrorKind.YJSGL_EXPIRED) {
        this.needRelogin = true;
        this.errorMsg = '研究生系统登录已过期，请点击下方按钮重新登录';
      } else {
        this.errorMsg = e instanceof Error ? e.message : '导入失败，可尝试下方的“网页通道直接同步”';
      }
    } finally {
      this.importing = false;
    }
  }

  private openWebBridge(): void {
    this.webFetchDone = false;
    this.errorMsg = '';
    this.webBridgeHint = '正在通过校内 VPN 网页通道打通研究生课程系统…';
    this.webBridgeActive = true;
  }

  private async handleWebBridgePageEnd(url: string): Promise<void> {
    if (!this.webBridgeActive || this.webFetchDone) {
      return;
    }
    const host: string = GradEasUrls.hostOf(url);
    const path: string = GradEasUrls.pathOf(url);
    if (path.includes('/authserver/login') || path.includes('/authserver/reauthcheck/')) {
      this.webBridgeHint = 'VPN / 统一认证需要验证，请在下方网页完成登录后自动继续';
      return;
    }
    if (host === GradEasUrls.hostOf(GradEasUrls.GCOURSE_BASE)) {
      if (path.includes('/to-welcome')) {
        this.webBridgeHint = '课程系统返回未登录/无权限页（/to-welcome）：请返回并点击“重新登录教务”；若刚重登仍如此，可能是学校系统正在维护';
        this.needRelogin = true;
        return;
      }
      this.webBridgeHint = '已进入研究生课程系统，正在直接读取个人课表…';
      await this.extractTimetableFromWebView();
    }
  }

  private async extractTimetableFromWebView(): Promise<void> {
    const term: GradTerm | undefined = this.selectedTerm();
    const session: GradSession | undefined = this.session;
    if (term === undefined || session === undefined || this.webFetchDone) {
      return;
    }
    // 1. 刷新 gcourseCookies 供后续原生请求直接使用
    try {
      const ckRaw: string = await webview.WebCookieManager.fetchCookie(
        GradEasUrls.GCOURSE_BASE + GradEasUrls.GCOURSE_TIMETABLE_CURRENT
      );
      const parsedCk: Map<string, string> = GradHttpClient.parseCookieHeader(ckRaw ?? '');
      const gw: Map<string, string> = GradHttpClient.extractGatewayCookies(session.yjsglCookies);
      gw.forEach((v: string, k: string) => {
        if (!parsedCk.has(k)) {
          parsedCk.set(k, v);
        }
      });
      if (parsedCk.size > 0) {
        session.gcourseCookies = parsedCk;
        session.gcourseSyncedAtMs = Date.now();
        await GradStorage.getInstance().saveSession(session);
      }
    } catch (_) {
    }

    // 2. 在已登录的 gcourse 浏览器上下文中直接发起同源 fetch，天然携带全部 HttpOnly / 分区 / VPN Cookie！
    const xh: string = session.studentId;
    const endpoint: string = (term.isCurrent ? GradEasUrls.GCOURSE_TIMETABLE_CURRENT : GradEasUrls.GCOURSE_TIMETABLE_HISTORY) +
      '?xh=' + encodeURIComponent(xh) + '&xnxq=' + encodeURIComponent(term.getCode()) + (term.isCurrent ? '&ys=1' : '');

    const script: string =
      '(function(){' +
      '  var xhr = new XMLHttpRequest();' +
      '  xhr.open("GET", ' + JSON.stringify(endpoint) + ', false);' +
      '  xhr.setRequestHeader("X-Requested-With", "XMLHttpRequest");' +
      '  xhr.setRequestHeader("Accept", "application/json, text/plain, */*");' +
      '  xhr.send(null);' +
      '  return JSON.stringify({ status: xhr.status, body: xhr.responseText || "" });' +
      '})()';

    try {
      const rawResult: string = await this.webCtrl.runJavaScript(script);
      let decoded: Object = JSON.parse(rawResult) as Object;
      if (typeof decoded === 'string') {
        decoded = JSON.parse(decoded as string) as Object;
      }
      const obj: Record<string, Object> = decoded as Record<string, Object>;
      const status: number = Number(obj['status'] ?? 0);
      const body: string = String(obj['body'] ?? '');
      if (status === 200 && body.trim().length > 2) {
        const courses: GradCourse[] = GradEasService.parseTimetableJson(body);
        this.webFetchDone = true;
        this.webBridgeActive = false;
        await this.saveCoursesAndFinish(term, courses);
        return;
      }
      this.webBridgeHint = '课程系统页面加载中，请稍候或点击右上角重试…';
    } catch (_) {
      this.webBridgeHint = '正在等待课程系统会话就绪…';
    }
  }

  private async saveCoursesAndFinish(term: GradTerm, courses: GradCourse[]): Promise<void> {
    if (courses.length === 0) {
      this.errorMsg = '该学期暂未查询到排课记录，请确认学期选择是否正确';
      return;
    }
    let maxWeek: number = GradTimeUtils.defaultTermTotalWeeks(term.getCode());
    for (let i: number = 0; i < courses.length; i++) {
      for (let w: number = 0; w < courses[i].weeks.length; w++) {
        if (courses[i].weeks[w] > maxWeek) {
          maxWeek = courses[i].weeks[w];
        }
      }
    }
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    const existingList: GradTimetable[] = await GradStorage.getInstance().loadTimetables();
    const prevSameTerm: GradTimetable | undefined = existingList.find(
      (item: GradTimetable): boolean => item.termCode === term.getCode()
    );

    const tt: GradTimetable = new GradTimetable();
    if (prevSameTerm !== undefined) {
      tt.id = prevSameTerm.id;
    }
    tt.name = term.name;
    tt.termCode = term.getCode();
    tt.startTimeMs = GradTimeUtils.mondayMsOf(this.startTimeMs);
    tt.totalWeeks = maxWeek;

    // 保留同一学期用户手动添加的组会/自定义课程，并统计教务课表变更摘要
    const preservedManual: GradCourse[] = prevSameTerm !== undefined ?
      prevSameTerm.courses.filter((c: GradCourse): boolean => c.manual) : [];
    const mergedCourses: GradCourse[] = courses.slice();
    for (let i: number = 0; i < preservedManual.length; i++) {
      mergedCourses.push(preservedManual[i]);
    }
    tt.courses = mergedCourses;
    tt.updatedAt = Date.now();

    await GradStorage.getInstance().upsertTimetable(tt, true);
    let toastMsg: string = '已导入 ' + courses.length.toString() + ' 门教务课程';
    if (prevSameTerm !== undefined) {
      const prevEasCount: number = prevSameTerm.courses.filter((c: GradCourse): boolean => !c.manual).length;
      const diff: number = courses.length - prevEasCount;
      const parts: string[] = [];
      if (diff > 0) parts.push('新增 ' + diff.toString() + ' 门');
      else if (diff < 0) parts.push('减少 ' + Math.abs(diff).toString() + ' 门');
      else parts.push('课程数无变化');
      if (preservedManual.length > 0) {
        parts.push('保留 ' + preservedManual.length.toString() + ' 条手动日程');
      }
      toastMsg = '已更新 ' + courses.length.toString() + ' 门教务课程（' + parts.join(' · ') + '）';
    }
    this.getUIContext().getPromptAction().showToast({ message: toastMsg });
    this.getUIContext().getRouter().back();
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
            this.webBridgeActive = false;
          } else {
            this.getUIContext().getRouter().back();
          }
        });

        Text(this.webBridgeActive ? '网页通道同步课表' : '导入本部研究生课表')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);

        if (this.webBridgeActive) {
          Button('立即读取')
            .fontSize(13)
            .height(32)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .onClick(() => {
              void this.extractTimetableFromWebView();
            });
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      if (this.webBridgeActive) {
        Column() {
          Text(this.webBridgeHint)
            .fontSize(13)
            .fontColor(GradTheme.PRIMARY)
            .width('100%')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .backgroundColor(GradTheme.PRIMARY_SOFT);

          Web({ src: GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_TIMETABLE_ENTRY, controller: this.webCtrl })
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .mixedMode(MixedMode.All)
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
            .onPageEnd((event) => {
              void this.handleWebBridgePageEnd(event?.url ?? '');
            })
            .width('100%')
            .layoutWeight(1);
        }
        .width('100%')
        .layoutWeight(1);
      } else if (this.loading) {
        Column({ space: 12 }) {
          LoadingProgress().width(36).height(36).color(GradTheme.PRIMARY);
          Text('正在读取研究生教务学期…')
            .fontSize(14)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center);
      } else {
        Scroll() {
          Column({ space: 14 }) {
            // 会话状态提示卡
            if (this.session !== undefined && this.session.isLoggedIn()) {
              Row({ space: 12 }) {
                Column({ space: 4 }) {
                  Text((this.session.studentName || '本部研究生') + (this.session.studentId ? ' · ' + this.session.studentId : ''))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.TEXT);
                  Text(this.session.hasGcourseSession() ?
                    '研究生系统 + 课程系统双会话均已就绪' :
                    '研究生系统已连接（导入时将自动打通课程系统）')
                    .fontSize(12)
                    .fontColor(GradTheme.SUCCESS);
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start);

                Text(this.session.hasGcourseSession() ? '双通道就绪' : '待桥接')
                  .fontSize(11)
                  .fontColor(GradTheme.SUCCESS)
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                  .borderRadius(12)
                  .backgroundColor(GradTheme.SUCCESS_BG);
              }
              .width('100%')
              .padding(16)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14);
            }

            if (this.terms.length > 0) {
              // 学期选择
              Column({ space: 6 }) {
                Text('选择导入学期')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY);
                Row() {
                  Column({ space: 2 }) {
                    Text(this.selectedTerm()?.name ?? '请选择学期')
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT);
                    Text('学期代码：' + (this.selectedTerm()?.getCode() ?? ''))
                      .fontSize(12)
                      .fontColor(GradTheme.TEXT_MUTED);
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start);
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(16)
                    .fontColor([GradTheme.TEXT_MUTED]);
                }
                .width('100%')
                .onClick(() => this.pickTerm());
              }
              .width('100%')
              .padding(16)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14);

              // 开学日期选择
              Column({ space: 6 }) {
                Text('第一教学周周一（开学日期）')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY);
                Row() {
                  Column({ space: 2 }) {
                    Text(GradTimeUtils.formatFullDateCn(this.startTimeMs))
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT);
                    Text(this.selectedTerm() !== undefined ?
                      GradTimeUtils.resolveHitCalendar(this.selectedTerm()!.getCode()).calendarLabel :
                      '已按哈工大校历自动同步，可点击手动微调')
                      .fontSize(12)
                      .fontColor(GradTheme.PRIMARY);
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start);
                  SymbolGlyph($r('sys.symbol.calendar'))
                    .fontSize(20)
                    .fontColor([GradTheme.PRIMARY]);
                }
                .width('100%')
                .onClick(() => this.pickStartDate());
              }
              .width('100%')
              .padding(16)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14);

              // 导入按钮组
              Button(this.importing ? '正在同步研究生课表…' : '一键导入研究生课表')
                .width('100%')
                .height(48)
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(Color.White)
                .backgroundColor(GradTheme.PRIMARY_FILL)
                .borderRadius(14)
                .enabled(!this.importing)
                .onClick(() => {
                  void this.startNativeImport();
                });

              Button('使用网页通道直接同步（VPN 校验兜底）')
                .width('100%')
                .height(42)
                .fontSize(14)
                .fontColor(GradTheme.PRIMARY)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .borderRadius(12)
                .enabled(!this.importing)
                .onClick(() => {
                  this.openWebBridge();
                });
            }

            if (this.statusMsg.length > 0) {
              Text(this.statusMsg)
                .fontSize(13)
                .fontColor(GradTheme.SUCCESS)
                .width('100%');
            }

            if (this.errorMsg.length > 0) {
              Column({ space: 10 }) {
                Text(this.errorMsg)
                  .fontSize(13)
                  .fontColor(GradTheme.DANGER)
                  .width('100%');
                if (this.needRelogin) {
                  Button('前往重新登录本部研究生教务')
                    .width('100%')
                    .height(44)
                    .fontSize(15)
                    .fontColor(Color.White)
                    .backgroundColor(GradTheme.PRIMARY_FILL)
                    .borderRadius(12)
                    .onClick(() => {
                      this.getUIContext().getRouter().pushUrl({ url: 'pages/GradLoginPage' });
                    });
                } else {
                  Row({ space: 10 }) {
                    Button('重试读取学期')
                      .layoutWeight(1)
                      .height(40)
                      .fontSize(13)
                      .fontColor(GradTheme.PRIMARY)
                      .backgroundColor(GradTheme.PRIMARY_SOFT)
                      .borderRadius(10)
                      .onClick(() => {
                        void this.loadSessionAndTerms();
                      });
                    Button('重新登录教务')
                      .layoutWeight(1)
                      .height(40)
                      .fontSize(13)
                      .fontColor(Color.White)
                      .backgroundColor(GradTheme.PRIMARY_FILL)
                      .borderRadius(10)
                      .onClick(() => {
                        this.getUIContext().getRouter().pushUrl({ url: 'pages/GradLoginPage' });
                      });
                  }
                  .width('100%');
                }
              }
              .width('100%')
              .padding(14)
              .backgroundColor(GradTheme.DANGER_BG)
              .borderRadius(12);
            }

            // 哈工大校本部官方标准作息时间预览
            Column({ space: 8 }) {
              Row() {
                Text('哈工大校本部官方作息时间（12 节）')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT)
                  .layoutWeight(1);
                Text('下午 13:45 / 晚间 18:30')
                  .fontSize(11)
                  .fontColor(GradTheme.PRIMARY);
              }
              .width('100%');
              ForEach(this.schedule, (p: BellPeriod) => {
                Row() {
                  Text((p.index <= 4 ? '上午 ' : (p.index <= 8 ? '下午 ' : '晚间 ')) + '第 ' + p.index.toString() + ' 节')
                    .fontSize(13)
                    .fontColor(GradTheme.TEXT)
                    .layoutWeight(1);
                  Text(p.startLabel() + ' - ' + p.endLabel())
                    .fontSize(13)
                    .fontWeight(p.index === 1 || p.index === 5 || p.index === 9 ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(p.index === 1 || p.index === 5 || p.index === 9 ? GradTheme.PRIMARY : GradTheme.TEXT_SECONDARY);
                }
                .width('100%')
                .padding({ top: 4, bottom: 4 })
                .border(p.index === 5 || p.index === 9 ?
                  { width: { top: 0.8 }, color: GradTheme.DIVIDER } : { width: 0 });
              }, (p: BellPeriod) => p.index.toString());
            }
            .width('100%')
            .padding(16)
            .backgroundColor(GradTheme.SURFACE)
            .borderRadius(14);

            Blank().height(this.navBarInset + 20);
          }
          .padding(16);
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off);
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }
}
