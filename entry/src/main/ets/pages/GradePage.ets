/**
 * GradePage.ets — 哈工大本部研究生成绩与加权绩点查询页面。
 */
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { GradGradeItem, GradGradeResult, GradSession } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import { GradEasError, GradEasErrorKind, GradEasService, GradGradeSummary } from '../feature/eas/GradEasService';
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
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State webBridgeActive: boolean = false;
  private webCtrl: webview.WebviewController = new webview.WebviewController();
  private webCaptured: boolean = false;

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.session = await GradStorage.getInstance().loadSession();
    const cached: GradGradeResult | undefined = await GradStorage.getInstance().loadGradesCache();
    if (cached !== undefined && cached.items.length > 0) {
      this.applyItems(cached.items);
    }
    if (this.session !== undefined && this.session.isLoggedIn()) {
      void this.refreshGrades();
    } else if (this.allItems.length === 0) {
      this.errorMsg = '请先登录本部研究生教务系统后查询成绩';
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
    if (this.selectedFilter === '全部学期') {
      this.visibleItems = this.allItems;
    } else {
      this.visibleItems = this.allItems.filter((g: GradGradeItem): boolean => g.termName === this.selectedFilter);
    }
    const summary: GradGradeSummary = GradEasService.computeGradeSummary(this.visibleItems);
    this.avgText = summary.weightedAvg > 0 ? summary.weightedAvg.toFixed(2) : '--';
    this.gpaText = summary.weightedGpa > 0 ? summary.weightedGpa.toFixed(2) : '--';
    this.creditsText = summary.totalCredits.toString();
    this.coursesText = summary.totalCourses.toString();
  }

  private async refreshGrades(): Promise<void> {
    if (this.loading || this.session === undefined || !this.session.isLoggedIn()) {
      return;
    }
    this.loading = true;
    this.errorMsg = '';
    try {
      const res: GradGradeResult = await GradEasService.fetchGrades(this.session);
      await GradStorage.getInstance().saveSession(this.session);
      await GradStorage.getInstance().saveGradesCache(res);
      this.applyItems(res.items);
    } catch (e) {
      if (e instanceof GradEasError && e.kind === GradEasErrorKind.GCOURSE_BRIDGE_NEEDED) {
        this.loading = false;
        this.webCaptured = false;
        this.webBridgeActive = true;
        return;
      }
      this.errorMsg = e instanceof Error ? e.message : '成绩查询失败，请稍后重试';
    } finally {
      this.loading = false;
    }
  }

  private async handleWebPageEnd(url: string): Promise<void> {
    if (!this.webBridgeActive || this.webCaptured || this.session === undefined) {
      return;
    }
    if (GradEasUrls.hostOf(url) !== GradEasUrls.hostOf(GradEasUrls.GCOURSE_BASE)) {
      return;
    }
    try {
      const ck: string = await webview.WebCookieManager.fetchCookie(GradEasUrls.GCOURSE_BASE + '/');
      const parsed: Map<string, string> = GradHttpClient.parseCookieHeader(ck ?? '');
      if (parsed.size > 0) {
        this.session.gcourseCookies = parsed;
        this.session.gcourseSyncedAtMs = Date.now();
        await GradStorage.getInstance().saveSession(this.session);
      }
      const htmlRaw: string = await this.webCtrl.runJavaScript('document.documentElement.outerHTML');
      let html: string = htmlRaw;
      try {
        const unquoted: Object = JSON.parse(htmlRaw) as Object;
        if (typeof unquoted === 'string') {
          html = unquoted as string;
        }
      } catch (_) {
      }
      const items: GradGradeItem[] | undefined = GradEasService.parseGradesHtml(html);
      if (items !== undefined) {
        this.webCaptured = true;
        this.webBridgeActive = false;
        const result: GradGradeResult = new GradGradeResult();
        result.items = items;
        result.includesAllTerms = true;
        result.fetchedAt = Date.now();
        await GradStorage.getInstance().saveGradesCache(result);
        this.applyItems(items);
        this.getUIContext().getPromptAction().showToast({ message: '已同步 ' + items.length.toString() + ' 门课程成绩' });
      }
    } catch (_) {
    }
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

        Text('研究生成绩与绩点')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);

        Button(this.loading ? '刷新中' : '刷新')
          .fontSize(13)
          .height(32)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .enabled(!this.loading)
          .onClick(() => {
            void this.refreshGrades();
          });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      if (this.webBridgeActive && this.session !== undefined) {
        Column() {
          Text('正在通过网页通道读取研究生课程成绩单…')
            .fontSize(13)
            .fontColor(GradTheme.PRIMARY)
            .width('100%')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .backgroundColor(GradTheme.PRIMARY_SOFT);
          Web({
            src: GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_GRADE_ENTRY + '?xh=' + encodeURIComponent(this.session.studentId),
            controller: this.webCtrl
          })
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .mixedMode(MixedMode.All)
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
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(16);

            // 学期筛选条
            if (this.termFilters.length > 1) {
              Scroll() {
                Row({ space: 8 }) {
                  ForEach(this.termFilters, (label: string) => {
                    Text(label)
                      .fontSize(12)
                      .fontColor(this.selectedFilter === label ? Color.White : GradTheme.TEXT_SECONDARY)
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .borderRadius(16)
                      .backgroundColor(this.selectedFilter === label ? GradTheme.PRIMARY : GradTheme.SURFACE)
                      .onClick(() => {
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
              Text(this.errorMsg)
                .fontSize(13)
                .fontColor(GradTheme.DANGER)
                .width('100%')
                .padding(12)
                .backgroundColor(GradTheme.DANGER_BG)
                .borderRadius(10);
            }

            if (this.visibleItems.length === 0 && !this.loading) {
              Column({ space: 8 }) {
                Text('暂无已公布成绩记录')
                  .fontSize(15)
                  .fontColor(GradTheme.TEXT_SECONDARY);
                Text('点击右上角“刷新”从研究生课程系统同步')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .width('100%')
              .padding({ top: 48, bottom: 48 })
              .alignItems(HorizontalAlign.Center);
            } else {
              ForEach(this.visibleItems, (item: GradGradeItem, idx: number) => {
                Row({ space: 12 }) {
                  Column({ space: 4 }) {
                    Text(item.courseName)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT);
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
              }, (item: GradGradeItem, idx: number) => idx.toString() + '_' + item.courseName);
            }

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
