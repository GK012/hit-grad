/**
 * RainClassroomPage.ets — 长江雨课堂作业与测验聚合同步页。
 */
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { generateId, GradAppearanceConfig, GradSession, GradTaskItem } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { GradCalendarService, GradCalendarSyncResult } from '../feature/calendar/GradCalendarService';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import {
  RainClassroomService,
  RainHomeworkItem,
  RainSyncReport
} from '../feature/campus/RainClassroomService';

@Entry
@Component
struct RainClassroomPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State session: GradSession | undefined = undefined;
  @State report: RainSyncReport | undefined = undefined;
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State showWebLogin: boolean = false;
  @State webProgress: number = 0;
  @State filterKind: string = 'all';
  @State importedTitles: string[] = [];

  private webCtrl: webview.WebviewController = new webview.WebviewController();

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.appearance = await GradStorage.getInstance().loadAppearance();
    this.session = await GradStorage.getInstance().loadSession();
    await this.loadImportedTitles();
    const cachedRep: RainSyncReport | undefined = await GradStorage.getInstance().loadRainReport();
    if (cachedRep !== undefined) {
      this.report = cachedRep;
    }
    if (this.session?.demoMode) {
      await this.syncFromRain();
    } else {
      const cookie: string = await this.readRainCookie();
      if (RainClassroomService.hasValidSessionCookie(cookie)) {
        await this.syncFromRain(cookie);
      }
    }
  }

  private async loadImportedTitles(): Promise<void> {
    const tasks: GradTaskItem[] = await GradStorage.getInstance().loadTasks();
    this.importedTitles = tasks.map((t: GradTaskItem): string => t.title);
  }

  private async readRainCookie(): Promise<string> {
    try {
      const c: string = await webview.WebCookieManager.fetchCookie(RainClassroomService.ORIGIN);
      return (c ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  private async syncFromRain(explicitCookie?: string): Promise<void> {
    if (this.loading) return;
    this.loading = true;
    this.errorMsg = '';
    try {
      const isDemo: boolean = this.session?.demoMode === true;
      const cookie: string = explicitCookie !== undefined ? explicitCookie : (isDemo ? '' : await this.readRainCookie());
      const rep: RainSyncReport = await RainClassroomService.fetchTasks(cookie, isDemo);
      this.report = rep;
      await GradStorage.getInstance().saveRainReport(rep);
      this.showWebLogin = false;
      GradHaptics.success();
    } catch (e) {
      this.errorMsg = e instanceof Error ? e.message : '同步长江雨课堂失败';
    } finally {
      this.loading = false;
    }
  }

  private visibleItems(): RainHomeworkItem[] {
    const all: RainHomeworkItem[] = this.report?.items ?? [];
    if (this.filterKind === 'all') return all;
    return all.filter((it: RainHomeworkItem): boolean => it.kind === this.filterKind);
  }

  private taskTitleFor(it: RainHomeworkItem): string {
    return '[雨课堂] ' + it.courseName + ' · ' + it.title;
  }

  private async importSingleToTasks(it: RainHomeworkItem): Promise<void> {
    const title: string = this.taskTitleFor(it);
    const store: GradStorage = GradStorage.getInstance();
    const existing: GradTaskItem[] = await store.loadTasks();
    if (existing.some((t: GradTaskItem): boolean => t.title === title)) {
      this.showToast('该任务已在科研与学习待办中');
      return;
    }
    const task: GradTaskItem = new GradTaskItem();
    task.id = generateId('task');
    task.title = title;
    task.category = it.kind === 'exam' ? '考试' : '作业';
    task.dueText = it.deadlineText;
    task.note = '来自长江雨课堂';
    task.completed = false;
    task.createdAt = Date.now();
    await store.saveTasks([task, ...existing]);
    await this.loadImportedTitles();
    GradHaptics.success();
    this.showToast('已加入待办清单');
  }

  private async importAllToTasks(): Promise<void> {
    const items: RainHomeworkItem[] = this.visibleItems();
    if (items.length === 0) return;
    const store: GradStorage = GradStorage.getInstance();
    const existing: GradTaskItem[] = await store.loadTasks();
    const existingSet: Set<string> = new Set<string>(existing.map((t: GradTaskItem): string => t.title));
    const added: GradTaskItem[] = [];
    for (let i: number = 0; i < items.length; i++) {
      const it: RainHomeworkItem = items[i];
      const title: string = this.taskTitleFor(it);
      if (existingSet.has(title)) continue;
      const task: GradTaskItem = new GradTaskItem();
      task.id = generateId('task');
      task.title = title;
      task.category = it.kind === 'exam' ? '考试' : '作业';
      task.dueText = it.deadlineText;
      task.note = '来自长江雨课堂';
      task.completed = false;
      task.createdAt = Date.now();
      added.push(task);
      existingSet.add(title);
    }
    if (added.length === 0) {
      this.showToast('当前列表中的任务均已在待办中');
      return;
    }
    await store.saveTasks([...added, ...existing]);
    await this.loadImportedTitles();
    GradHaptics.success();
    this.showToast('已批量导入 ' + added.length.toString() + ' 项待办');
  }

  private async addCalendarReminder(it: RainHomeworkItem): Promise<void> {
    if (it.deadlineMs <= 0) {
      this.showToast('该任务无明确截止日期');
      return;
    }
    const ymd: string = it.deadlineText.substring(0, 10);
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const res: GradCalendarSyncResult = await GradCalendarService.addSingleDeadlineEvent(
      ctx,
      '雨课堂截止：' + it.courseName + ' - ' + it.title,
      ymd,
      '截止时间：' + it.deadlineText
    );
    this.showToast(res.message);
  }

  private showToast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg });
    } catch (_) {
    }
  }

  private kindLabel(kind: string): string {
    if (kind === 'exam') return '考试';
    if (kind === 'quiz') return '测验';
    return '作业';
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
          if (this.showWebLogin) {
            this.showWebLogin = false;
          } else {
            this.getUIContext().getRouter().back();
          }
        });

        Column({ space: 2 }) {
          Text(this.showWebLogin ? '登录长江雨课堂' : '长江雨课堂作业')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text(this.showWebLogin ? '微信扫码或账号登录后点击右上角同步' : '作业 · 单元测验 · 在线考试一站聚合')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        if (this.showWebLogin) {
          Button('完成并同步')
            .height(34)
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(17)
            .onClick(async () => {
              try {
                await webview.WebCookieManager.saveCookieAsync();
              } catch (_) {
              }
              await this.syncFromRain();
            });
        } else {
          Button(this.loading ? '同步中' : '刷新')
            .height(32)
            .fontSize(12.5)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(16)
            .enabled(!this.loading)
            .onClick(() => { void this.syncFromRain(); });
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 0.6 }, color: GradTheme.DIVIDER });

      if (this.showWebLogin) {
        Column() {
          if (this.webProgress > 0 && this.webProgress < 100) {
            Progress({ value: this.webProgress, total: 100, type: ProgressType.Linear })
              .width('100%')
              .height(3)
              .color(GradTheme.PRIMARY);
          }
          Web({ src: RainClassroomService.LOGIN_URL, controller: this.webCtrl })
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .mixedMode(MixedMode.All)
            .onControllerAttached(() => {
              try {
                this.webCtrl.setCustomUserAgent(GradEasUrls.DESKTOP_UA);
              } catch (_) {
              }
            })
            .onProgressChange((e) => {
              this.webProgress = e?.newProgress ?? 0;
            })
            .width('100%')
            .layoutWeight(1);
        }
        .width('100%')
        .layoutWeight(1);
      } else {
        Scroll() {
          Column({ space: 12 }) {
            // 连接状态卡
            Column({ space: 10 }) {
              Row({ space: 10 }) {
                Column({ space: 3 }) {
                  Text(this.report !== undefined ? '已连接长江雨课堂' : '连接长江雨课堂')
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT);
                  Text(this.report !== undefined ? this.report.note :
                    '登录后自动抓取所有课程未交作业、测验与近期考试，凭证仅存本机')
                    .fontSize(12)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start);

                if (this.session?.demoMode !== true) {
                  Button(this.report !== undefined ? '重新登录' : '去登录')
                    .height(36)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Color.White)
                    .backgroundColor(GradTheme.PRIMARY_FILL)
                    .borderRadius(12)
                    .onClick(() => {
                      this.showWebLogin = true;
                    });
                }
              }
              .width('100%');

              if (this.errorMsg.length > 0) {
                Text(this.errorMsg)
                  .fontSize(12)
                  .fontColor(GradTheme.DANGER)
                  .width('100%');
              }

              if ((this.report?.items.length ?? 0) > 0) {
                Row({ space: 8 }) {
                  Button('全部导入待办清单')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Color.White)
                    .backgroundColor(GradTheme.PRIMARY_FILL)
                    .borderRadius(12)
                    .onClick(() => { void this.importAllToTasks(); });
                }
                .width('100%');
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor(GradTheme.SURFACE)
            .border({ width: 0.6, color: GradTheme.DIVIDER })
            .borderRadius(16);

            // 类型筛选
            if (this.report !== undefined) {
              Row({ space: 8 }) {
                ForEach(['all', 'homework', 'quiz', 'exam'], (k: string) => {
                  Text(k === 'all' ? '全部' : (k === 'homework' ? '作业' : (k === 'quiz' ? '测验' : '考试')))
                    .fontSize(12.5)
                    .fontWeight(this.filterKind === k ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.filterKind === k ? Color.White : GradTheme.TEXT_SECONDARY)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(14)
                    .backgroundColor(this.filterKind === k ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE)
                    .onClick(() => {
                      GradHaptics.tick();
                      this.filterKind = k;
                    });
                }, (k: string) => k);
              }
              .width('100%');
            }

            if (this.loading) {
              Column() {
                LoadingProgress().width(32).height(32).color(GradTheme.PRIMARY);
                Text('正在核对各门课程作业与交卷状态…')
                  .fontSize(12.5)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .margin({ top: 8 });
              }
              .width('100%')
              .padding({ top: 36 });
            } else if (this.report !== undefined && this.visibleItems().length === 0) {
              Text('太棒了！当前筛选下没有未提交的雨课堂作业或测验。')
                .fontSize(13.5)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .width('100%')
                .padding(20)
                .backgroundColor(GradTheme.SURFACE)
                .borderRadius(16);
            } else {
              ForEach(this.visibleItems(), (it: RainHomeworkItem) => {
                Column({ space: 8 }) {
                  Row({ space: 6 }) {
                    Text(this.kindLabel(it.kind))
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(it.kind === 'exam' ? GradTheme.DANGER : GradTheme.PRIMARY)
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(7)
                      .backgroundColor(it.kind === 'exam' ? GradTheme.DANGER_BG : GradTheme.PRIMARY_SOFT);
                    Text(it.courseName)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT_SECONDARY)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1);
                    if (this.importedTitles.indexOf(this.taskTitleFor(it)) >= 0) {
                      Text('已入待办')
                        .fontSize(10.5)
                        .fontColor(GradTheme.SUCCESS)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(6)
                        .backgroundColor(GradTheme.SUCCESS_BG);
                    }
                  }
                  .width('100%');

                  Text(it.title)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT);

                  Text('截止：' + it.deadlineText)
                    .fontSize(12)
                    .fontColor(GradTheme.WARNING);

                  Row({ space: 8 }) {
                    Button('加入待办')
                      .height(32)
                      .fontSize(12)
                      .fontColor(Color.White)
                      .backgroundColor(GradTheme.PRIMARY_FILL)
                      .borderRadius(10)
                      .onClick(() => { void this.importSingleToTasks(it); });
                    Button('写日历提醒')
                      .height(32)
                      .fontSize(12)
                      .fontColor(GradTheme.PRIMARY)
                      .backgroundColor(GradTheme.PRIMARY_SOFT)
                      .borderRadius(10)
                      .onClick(() => { void this.addCalendarReminder(it); });
                    Button('打开网页')
                      .height(32)
                      .fontSize(12)
                      .fontColor(GradTheme.TEXT_SECONDARY)
                      .backgroundColor(GradTheme.SURFACE_ALT)
                      .borderRadius(10)
                      .onClick(() => {
                        this.getUIContext().getRouter().pushUrl({
                          url: 'pages/WebBrowserPage',
                          params: { 'title': it.courseName, 'url': it.url }
                        }).catch(() => {});
                      });
                  }
                  .width('100%');
                }
                .width('100%')
                .padding(14)
                .backgroundColor(GradTheme.SURFACE)
                .border({ width: 0.6, color: GradTheme.DIVIDER })
                .borderRadius(16)
                .alignItems(HorizontalAlign.Start);
              }, (it: RainHomeworkItem) => it.id);
            }

            Blank().height(this.navBarInset + 20);
          }
          .padding({ left: 16, right: 16, top: 12, bottom: 16 });
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off);
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }
}
