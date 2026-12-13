/**
 * Home.ets — 工大研助手（哈工大本部研究生专属客户端）主界面。
 *
 * 精简聚焦研究生的 5 大核心标签页：
 *  0. 今日：教学周、下一节课倒计时、今日课表时间轴、近期考试与科研待办快捷勾选
 *  1. 课表：本部研究生 12 节周课表网格、周次切换、课程详情/手动加课/删除、一键教务导入
 *  2. 情报：校园集市 AI 情报看板（八卦/二手/福利/婚恋分类总结、网页提取、粘贴归纳、自定义订阅源）
 *  3. 教务：本部研究生双会话状态、导入课表、成绩绩点、考试科研待办、场地课表、校内通知与研究生入口
 *  4. 我的：多课表管理、同步至手机系统日历、导出 ICS 预览、会话诊断与退出登录
 */
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { webview } from '@kit.ArkWeb';
import { ComplianceContent } from '../common/compliance/ComplianceContent';
import {
  BellPeriod,
  defaultBenbuGradSchedule,
  generateId,
  GradCourse,
  GradExamItem,
  GradSession,
  GradTaskItem,
  GradTimetable
} from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import {
  DATA_REVISION_KEY,
  GradTheme,
  NAV_BAR_KEY,
  STATUS_BAR_KEY
} from '../common/theme/GradTheme';
import {
  GradTimeUtils,
  TodayCourseSlot,
  WEEKDAY_FULL,
  WEEKDAY_SHORT
} from '../common/util/GradTimeUtils';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import { GradCalendarService, GradCalendarSyncResult } from '../feature/calendar/GradCalendarService';
import { GradDemoData } from '../feature/demo/GradDemoData';
import { MarketIntelTab } from '../components/MarketIntelTab';

const PERIOD_ROW_HEIGHT: number = 58;
const TIME_COL_WIDTH: number = 42;

@Entry
@Component
struct Home {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(DATA_REVISION_KEY) @Watch('onDataChanged') dataRevision: number = 0;

  @State currentTab: number = 0;
  @State session: GradSession | undefined = undefined;
  @State timetables: GradTimetable[] = [];
  @State activeTimetable: GradTimetable | undefined = undefined;
  @State viewingWeek: number = 1;
  @State todaySlots: TodayCourseSlot[] = [];
  @State tasks: GradTaskItem[] = [];
  @State exams: GradExamItem[] = [];
  @State nowMs: number = Date.now();
  @State calendarSyncing: boolean = false;
  @State privacyLoaded: boolean = false;
  @State privacyAccepted: boolean = false;

  // 课程详情弹窗
  @State selectedCourse: GradCourse | undefined = undefined;
  // 手动添加课程弹层
  @State showAddCourse: boolean = false;
  @State addCourseName: string = '';
  @State addCourseRoom: string = '';
  @State addCourseTeacher: string = '';
  @State addCourseDay: number = 1;
  @State addCourseBegin: number = 1;
  @State addCourseCount: number = 2;
  @State addCourseWeeks: string = '1-16';

  private periods: BellPeriod[] = defaultBenbuGradSchedule();
  private clockTimer: number = -1;

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.privacyAccepted = await GradStorage.getInstance().hasAcceptedPrivacy();
    this.privacyLoaded = true;
    await this.reloadAll(true);
    this.clockTimer = setInterval(() => {
      this.nowMs = Date.now();
      this.todaySlots = GradTimeUtils.todaySlots(this.activeTimetable, this.nowMs);
    }, 30000);
  }

  private async acceptPrivacy(): Promise<void> {
    await GradStorage.getInstance().setPrivacyAccepted(true);
    this.privacyAccepted = true;
  }

  private async declinePrivacyAndExit(): Promise<void> {
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await ctx.terminateSelf();
    } catch (_) {
    }
  }

  private promptEnableDemoMode(): void {
    this.getUIContext().showAlertDialog({
      title: '启用本地示例数据体验',
      message: '将在设备本地加载虚构的研究生示例课表、示例成绩、科研待办与考试数据，不连接学校服务器、不收集任何个人信息。随时可在“我的”中退出。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '立即体验',
        action: () => {
          void this.enableDemoMode();
        }
      }
    });
  }

  private async enableDemoMode(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    const demoSession: GradSession = GradDemoData.createDemoSession();
    const demoTimetable: GradTimetable = GradDemoData.createDemoTimetable();
    const demoGrades = GradDemoData.createDemoGrades();
    const demoTasks = GradDemoData.createDemoTasks();
    const demoExams = GradDemoData.createDemoExams();
    await store.saveSession(demoSession);
    await store.upsertTimetable(demoTimetable, true);
    await store.saveGradesCache(demoGrades);
    if ((await store.loadTasks()).length === 0) {
      await store.saveTasks(demoTasks);
    }
    if ((await store.loadExams()).length === 0) {
      await store.saveExams(demoExams);
    }
    if ((await store.loadMarketItems()).length === 0) {
      await store.saveMarketItems(GradDemoData.createDemoMarketItems());
      await store.saveMarketMeta(GradDemoData.createDemoMarketMeta());
    }
    await this.reloadAll(true);
    this.currentTab = 1;
    this.getUIContext().getPromptAction().showToast({ message: '已载入本地示例数据，可完整体验全部功能' });
  }

  onPageShow(): void {
    void this.reloadAll(false);
  }

  aboutToDisappear(): void {
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
      this.clockTimer = -1;
    }
  }

  private onDataChanged(): void {
    void this.reloadAll(false);
  }

  private async reloadAll(resetWeek: boolean): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    this.session = await store.loadSession();
    this.timetables = await store.loadTimetables();
    const prevId: string = this.activeTimetable?.id ?? '';
    this.activeTimetable = await store.loadActiveTimetable();
    this.tasks = await store.loadTasks();
    this.exams = await store.loadExams();
    this.nowMs = Date.now();
    this.todaySlots = GradTimeUtils.todaySlots(this.activeTimetable, this.nowMs);
    if (resetWeek || (this.activeTimetable !== undefined && this.activeTimetable.id !== prevId)) {
      const curW: number = GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs);
      this.viewingWeek = Math.max(1, Math.min(this.activeTimetable?.totalWeeks ?? 20, curW));
    }
  }

  private openPage(url: string, params?: Record<string, string>): void {
    this.getUIContext().getRouter().pushUrl({ url: url, params: params });
  }

  private async toggleTask(id: string): Promise<void> {
    this.tasks = this.tasks.map((t: GradTaskItem): GradTaskItem => {
      if (t.id === id) {
        t.completed = !t.completed;
      }
      return t;
    });
    await GradStorage.getInstance().saveTasks(this.tasks);
  }

  private async saveManualCourse(): Promise<void> {
    const name: string = this.addCourseName.trim();
    if (name.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入课程名称' });
      return;
    }
    const weeks: number[] = this.parseSimpleWeeks(this.addCourseWeeks);
    if (weeks.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '周次格式示例：1-16 或 1,3,5-8' });
      return;
    }
    let tt: GradTimetable | undefined = this.activeTimetable;
    if (tt === undefined) {
      tt = new GradTimetable();
      tt.name = '我的研究生课表';
      tt.startTimeMs = GradTimeUtils.mondayMsOf(Date.now());
      tt.totalWeeks = 20;
    }
    const c: GradCourse = new GradCourse();
    c.id = generateId('course');
    c.name = name;
    c.classroom = this.addCourseRoom.trim();
    c.teacher = this.addCourseTeacher.trim();
    c.dayOfWeek = Math.max(1, Math.min(7, this.addCourseDay));
    c.beginSection = Math.max(1, Math.min(12, this.addCourseBegin));
    c.sectionCount = Math.max(1, Math.min(13 - c.beginSection, this.addCourseCount));
    c.weeks = weeks;
    c.manual = true;
    tt.courses.push(c);
    tt.updatedAt = Date.now();
    await GradStorage.getInstance().upsertTimetable(tt, true);
    this.showAddCourse = false;
    this.addCourseName = '';
    this.addCourseRoom = '';
    this.addCourseTeacher = '';
    await this.reloadAll(false);
    this.getUIContext().getPromptAction().showToast({ message: '已添加课程：' + name });
  }

  private parseSimpleWeeks(raw: string): number[] {
    const set: Set<number> = new Set<number>();
    const segs: string[] = raw.replace(/\s/g, '').split(/[,，、]/);
    for (let i: number = 0; i < segs.length; i++) {
      const m: RegExpExecArray | null = /^(\d{1,2})(?:-(\d{1,2}))?$/.exec(segs[i]);
      if (m !== null) {
        const a: number = Number(m[1]);
        const b: number = m[2] !== undefined ? Number(m[2]) : a;
        for (let w: number = a; w <= b && w <= 30; w++) {
          if (w >= 1) set.add(w);
        }
      }
    }
    return Array.from(set.values()).sort((x: number, y: number): number => x - y);
  }

  private async deleteCourse(courseId: string): Promise<void> {
    if (this.activeTimetable === undefined) {
      return;
    }
    this.activeTimetable.courses = this.activeTimetable.courses.filter((c: GradCourse): boolean => c.id !== courseId);
    await GradStorage.getInstance().upsertTimetable(this.activeTimetable, true);
    this.selectedCourse = undefined;
    await this.reloadAll(false);
    this.getUIContext().getPromptAction().showToast({ message: '已删除该课程' });
  }

  private async syncToSystemCalendar(): Promise<void> {
    if (this.calendarSyncing || this.activeTimetable === undefined) {
      this.getUIContext().getPromptAction().showToast({ message: '请先导入或添加课表' });
      return;
    }
    this.calendarSyncing = true;
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const res: GradCalendarSyncResult = await GradCalendarService.syncTimetable(ctx, this.activeTimetable);
    this.calendarSyncing = false;
    this.getUIContext().getPromptAction().showToast({ message: res.message });
  }

  private copyIcsToClipboard(): void {
    if (this.activeTimetable === undefined) {
      this.getUIContext().getPromptAction().showToast({ message: '请先导入或添加课表' });
      return;
    }
    try {
      const ics: string = GradTimeUtils.exportToIcs(this.activeTimetable);
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, ics);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.getUIContext().getPromptAction().showToast({ message: '已复制 ICS 日历文本到剪贴板' });
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '复制 ICS 失败' });
    }
  }

  private async logout(): Promise<void> {
    const wasDemo: boolean = this.session?.demoMode === true;
    await GradStorage.getInstance().clearSession();
    if (!wasDemo) {
      try {
        await webview.WebCookieManager.clearAllCookies();
      } catch (_) {
      }
    }
    await this.reloadAll(false);
    this.getUIContext().getPromptAction().showToast({ message: wasDemo ? '已退出本地示例模式' : '已退出当前研究生教务账号' });
  }

  private coursesInWeek(dayOfWeek: number): GradCourse[] {
    if (this.activeTimetable === undefined) {
      return [];
    }
    return this.activeTimetable.courses.filter((c: GradCourse): boolean =>
      c.dayOfWeek === dayOfWeek && c.weeks.indexOf(this.viewingWeek) >= 0);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        if (this.currentTab === 0) {
          this.todayTab();
        } else if (this.currentTab === 1) {
          this.timetableTab();
        } else if (this.currentTab === 2) {
          MarketIntelTab();
        } else if (this.currentTab === 3) {
          this.academicTab();
        } else {
          this.mineTab();
        }
      }
      .width('100%')
      .height('100%')
      .padding({ bottom: 64 + this.navBarInset });

      // 底部 5 标签栏
      Row() {
        this.navItem(0, $r('sys.symbol.sun_max'), '今日');
        this.navItem(1, $r('sys.symbol.calendar'), '课表');
        this.navItem(2, $r('sys.symbol.wand_and_stars'), '情报');
        this.navItem(3, $r('sys.symbol.graduationcap'), '教务');
        this.navItem(4, $r('sys.symbol.person'), '我的');
      }
      .width('100%')
      .height(64 + this.navBarInset)
      .padding({ bottom: this.navBarInset, left: 8, right: 8 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { top: 1 }, color: GradTheme.DIVIDER });

      // 课程详情浮层
      if (this.selectedCourse !== undefined) {
        this.courseDetailOverlay(this.selectedCourse);
      }

      // 手动添加课程浮层
      if (this.showAddCourse) {
        this.addCourseOverlay();
      }

      // 首次启动隐私政策同意弹窗（合规必检：未同意前阻断所有操作）
      if (this.privacyLoaded && !this.privacyAccepted) {
        this.privacyConsentOverlay();
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private navItem(index: number, icon: Resource, label: string) {
    Column({ space: 3 }) {
      SymbolGlyph(icon)
        .fontSize(22)
        .fontColor([this.currentTab === index ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED]);
      Text(label)
        .fontSize(11)
        .fontWeight(this.currentTab === index ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.currentTab === index ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED);
    }
    .layoutWeight(1)
    .height(54)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.currentTab = index;
    });
  }

  // ==================== Tab 0: 今日 ====================

  @Builder
  private todayTab() {
    Column() {
      // 顶部标题
      Row() {
        Column({ space: 3 }) {
          Text('工大研助手')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text(GradTimeUtils.formatDateCn(this.nowMs) + ' · ' +
            WEEKDAY_FULL[GradTimeUtils.dayOfWeek(this.nowMs) - 1] +
            (this.activeTimetable !== undefined ?
              ' · 第 ' + GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs).toString() + ' 周' : ''))
            .fontSize(13)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Text('本部研究生')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(12)
          .backgroundColor(GradTheme.PRIMARY_SOFT);
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 12 });

      Scroll() {
        Column({ space: 14 }) {
          // 下一节 / 正在进行的课程 Hero 卡
          this.todayHeroCard();

          // 今日全部课程
          Column({ space: 10 }) {
            Row() {
              Text('今日课程')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text(this.todaySlots.length > 0 ? this.todaySlots.length.toString() + ' 节' : '无课')
                .fontSize(12)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            .width('100%');

            if (this.activeTimetable === undefined) {
              Column({ space: 10 }) {
                Text('还没有导入本部研究生课表')
                  .fontSize(14)
                  .fontColor(GradTheme.TEXT_SECONDARY);
                Button('去教务导入课表')
                  .height(38)
                  .fontSize(14)
                  .fontColor(Color.White)
                  .backgroundColor(GradTheme.PRIMARY)
                  .borderRadius(10)
                  .onClick(() => {
                    if (this.session !== undefined && this.session.isLoggedIn()) {
                      this.openPage('pages/ImportTimetablePage');
                    } else {
                      this.openPage('pages/GradLoginPage');
                    }
                  });
              }
              .width('100%')
              .padding(20)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14)
              .alignItems(HorizontalAlign.Center);
            } else if (this.todaySlots.length === 0) {
              Text('今天没有排课，祝科研顺利、论文高产！')
                .fontSize(14)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .width('100%')
                .padding(18)
                .backgroundColor(GradTheme.SURFACE)
                .borderRadius(14);
            } else {
              ForEach(this.todaySlots, (slot: TodayCourseSlot) => {
                Row({ space: 12 }) {
                  Column({ space: 2 }) {
                    Text(slot.startLabel)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(slot.status === 'past' ? GradTheme.TEXT_MUTED : GradTheme.TEXT);
                    Text(slot.endLabel)
                      .fontSize(11)
                      .fontColor(GradTheme.TEXT_MUTED);
                  }
                  .width(46)
                  .alignItems(HorizontalAlign.End);

                  Blank()
                    .width(4)
                    .height(42)
                    .borderRadius(2)
                    .backgroundColor(slot.status === 'past' ? GradTheme.DIVIDER :
                      GradTheme.courseColor(slot.course.name, slot.course.colorIndex));

                  Column({ space: 3 }) {
                    Text(slot.course.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(slot.status === 'past' ? GradTheme.TEXT_MUTED : GradTheme.TEXT)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis });
                    Text([
                      slot.course.classroom || '教室待定',
                      slot.course.teacher,
                      '第' + slot.course.beginSection.toString() + '-' + slot.course.endSection().toString() + '节'
                    ].filter((s: string): boolean => s.length > 0).join(' · '))
                      .fontSize(12)
                      .fontColor(GradTheme.TEXT_SECONDARY);
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start);

                  if (slot.status === 'ongoing') {
                    Text('上课中')
                      .fontSize(11)
                      .fontColor(GradTheme.SUCCESS)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(10)
                      .backgroundColor(GradTheme.SUCCESS_BG);
                  }
                }
                .width('100%')
                .padding(14)
                .backgroundColor(GradTheme.SURFACE)
                .borderRadius(14)
                .onClick(() => {
                  this.selectedCourse = slot.course;
                });
              }, (slot: TodayCourseSlot) => slot.course.id + '_' + slot.startMs.toString());
            }
          }
          .width('100%');

          // 科研与学习待办速览
          Column({ space: 10 }) {
            Row() {
              Text('科研与学习待办')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text('管理全部 >')
                .fontSize(12)
                .fontColor(GradTheme.PRIMARY)
                .onClick(() => this.openPage('pages/ExamTaskPage'));
            }
            .width('100%');

            if (this.tasks.filter((t: GradTaskItem): boolean => !t.completed).length === 0) {
              Row() {
                Text('暂无未完成待办，点击添加组会/论文/作业提醒')
                  .fontSize(13)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .layoutWeight(1);
                Text('+ 添加')
                  .fontSize(13)
                  .fontColor(GradTheme.PRIMARY);
              }
              .width('100%')
              .padding(14)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14)
              .onClick(() => this.openPage('pages/ExamTaskPage'));
            } else {
              Column() {
                ForEach(
                  this.tasks.filter((t: GradTaskItem): boolean => !t.completed).slice(0, 4),
                  (task: GradTaskItem, idx: number) => {
                    Row({ space: 10 }) {
                      Checkbox({ name: 'home_' + task.id })
                        .select(task.completed)
                        .selectedColor(GradTheme.PRIMARY)
                        .onChange(() => { void this.toggleTask(task.id); });
                      Text(task.category)
                        .fontSize(10)
                        .fontColor(GradTheme.PRIMARY)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(6)
                        .backgroundColor(GradTheme.PRIMARY_SOFT);
                      Text(task.title)
                        .fontSize(14)
                        .fontColor(GradTheme.TEXT)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1);
                      if (task.dueText.length > 0) {
                        Text(task.dueText)
                          .fontSize(11)
                          .fontColor(GradTheme.TEXT_MUTED);
                      }
                    }
                    .width('100%')
                    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                    .border(idx > 0 ? { width: { top: 1 }, color: GradTheme.DIVIDER } : { width: 0 });
                  },
                  (task: GradTaskItem) => task.id
                );
              }
              .width('100%')
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14);
            }
          }
          .width('100%');

          // 近期考试提示
          if (this.exams.length > 0) {
            Column({ space: 8 }) {
              Row() {
                Text('近期考试')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT)
                  .layoutWeight(1);
                Text('查看 >')
                  .fontSize(12)
                  .fontColor(GradTheme.PRIMARY)
                  .onClick(() => this.openPage('pages/ExamTaskPage', { 'tab': 'exam' }));
              }
              .width('100%');
              Row({ space: 10 }) {
                Column({ space: 3 }) {
                  Text(this.exams[0].courseName)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.TEXT);
                  Text([this.exams[0].dateText, this.exams[0].timeText, this.exams[0].location]
                    .filter((s: string): boolean => s.length > 0).join(' · '))
                    .fontSize(12)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start);
              }
              .width('100%')
              .padding(14)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14);
            }
            .width('100%');
          }

          Blank().height(16);
        }
        .padding({ left: 16, right: 16 });
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private todayHeroCard() {
    Column({ space: 8 }) {
      if (this.todaySlots.some((s: TodayCourseSlot): boolean => s.status === 'ongoing')) {
        this.heroContent('正在上课',
          this.todaySlots.find((s: TodayCourseSlot): boolean => s.status === 'ongoing') as TodayCourseSlot);
      } else if (this.todaySlots.some((s: TodayCourseSlot): boolean => s.status === 'upcoming')) {
        this.heroContent('下一节课程',
          this.todaySlots.find((s: TodayCourseSlot): boolean => s.status === 'upcoming') as TodayCourseSlot);
      } else {
        Text(this.todaySlots.length > 0 ? '今日课程已全部完成' : '今日无排课')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White);
        Text('专注科研实验、阅读文献或整理课程笔记')
          .fontSize(13)
          .fontColor('#D4E6FF');
      }
    }
    .width('100%')
    .padding(18)
    .borderRadius(18)
    .backgroundColor(GradTheme.PRIMARY)
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private heroContent(badge: string, slot: TodayCourseSlot) {
    Row() {
      Text(badge)
        .fontSize(11)
        .fontColor(Color.White)
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .borderRadius(10)
        .backgroundColor('#33FFFFFF');
      Blank().layoutWeight(1);
      Text(slot.status === 'ongoing' ? '至 ' + slot.endLabel : GradTimeUtils.formatCountdown(slot.startMs - this.nowMs))
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FDE68A');
    }
    .width('100%');

    Text(slot.course.name)
      .fontSize(20)
      .fontWeight(FontWeight.Bold)
      .fontColor(Color.White)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis });

    Text([
      slot.startLabel + '-' + slot.endLabel,
      slot.course.classroom || '教室待定',
      slot.course.teacher
    ].filter((s: string): boolean => s.length > 0).join(' · '))
      .fontSize(13)
      .fontColor('#D8E8FF');
  }

  // ==================== Tab 1: 周课表 ====================

  @Builder
  private timetableTab() {
    Column() {
      // 周次与操作栏
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('第 ' + this.viewingWeek.toString() + ' 周')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            if (this.activeTimetable !== undefined &&
              this.viewingWeek !== GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs)) {
              Text('回本周')
                .fontSize(11)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(10)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .onClick(() => {
                  const cw: number = GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs);
                  this.viewingWeek = Math.max(1, cw);
                });
            }
          }
          Text(this.activeTimetable?.name || '未导入课表')
            .fontSize(12)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Button('<')
          .width(34)
          .height(34)
          .padding(0)
          .fontSize(15)
          .fontColor(GradTheme.TEXT)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onClick(() => {
            if (this.viewingWeek > 1) this.viewingWeek--;
          });

        Button('>')
          .width(34)
          .height(34)
          .padding(0)
          .fontSize(15)
          .fontColor(GradTheme.TEXT)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onClick(() => {
            if (this.viewingWeek < (this.activeTimetable?.totalWeeks ?? 24)) this.viewingWeek++;
          });

        Button('+')
          .width(34)
          .height(34)
          .padding(0)
          .fontSize(18)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .onClick(() => {
            this.showAddCourse = true;
          });

        Button('导入')
          .height(34)
          .fontSize(13)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => {
            if (this.session !== undefined && this.session.isLoggedIn()) {
              this.openPage('pages/ImportTimetablePage');
            } else {
              this.openPage('pages/GradLoginPage');
            }
          });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE);

      // 星期表头行
      Row() {
        Text('节次')
          .fontSize(10)
          .fontColor(GradTheme.TEXT_MUTED)
          .width(TIME_COL_WIDTH)
          .textAlign(TextAlign.Center);

        ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
          Column({ space: 2 }) {
            Text('周' + WEEKDAY_SHORT[day - 1])
              .fontSize(12)
              .fontWeight(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
                this.viewingWeek === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
                FontWeight.Bold : FontWeight.Regular)
              .fontColor(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
                this.viewingWeek === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
                GradTheme.PRIMARY : GradTheme.TEXT);
            if (this.activeTimetable !== undefined && this.activeTimetable.startTimeMs > 0) {
              Text((GradTimeUtils.dateOf(this.activeTimetable.startTimeMs, this.viewingWeek, day).getMonth() + 1).toString() +
                '/' + GradTimeUtils.dateOf(this.activeTimetable.startTimeMs, this.viewingWeek, day).getDate().toString())
                .fontSize(10)
                .fontColor(GradTheme.TEXT_MUTED);
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center);
        }, (day: number) => day.toString() + '_' + this.viewingWeek.toString());
      }
      .width('100%')
      .padding({ top: 6, bottom: 6, right: 4 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      // 12 节网格主体
      Scroll() {
        Row() {
          // 左侧 1..12 节次时间列
          Column() {
            ForEach(this.periods, (p: BellPeriod) => {
              Column({ space: 2 }) {
                Text(p.index.toString())
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT);
                Text(p.startLabel())
                  .fontSize(9)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .width(TIME_COL_WIDTH)
              .height(PERIOD_ROW_HEIGHT)
              .justifyContent(FlexAlign.Center)
              .border({ width: { bottom: 0.5 }, color: GradTheme.DIVIDER });
            }, (p: BellPeriod) => p.index.toString());
          }
          .width(TIME_COL_WIDTH);

          // 7 天课程列
          ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
            Stack({ alignContent: Alignment.TopStart }) {
              // 网格底线
              Column() {
                ForEach(this.periods, (p: BellPeriod) => {
                  Blank()
                    .width('100%')
                    .height(PERIOD_ROW_HEIGHT)
                    .border({ width: { bottom: 0.5, left: 0.5 }, color: GradTheme.DIVIDER });
                }, (p: BellPeriod) => day.toString() + '_g_' + p.index.toString());
              }
              .width('100%');

              // 本周当天的课程块
              ForEach(this.coursesInWeek(day), (course: GradCourse) => {
                Column({ space: 2 }) {
                  Text(course.name)
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Color.White)
                    .maxLines(3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis });
                  if (course.classroom.length > 0) {
                    Text('@' + course.classroom)
                      .fontSize(9)
                      .fontColor('#E6F0FF')
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis });
                  }
                }
                .width('94%')
                .height(Math.max(36, course.sectionCount * PERIOD_ROW_HEIGHT - 4))
                .margin({ left: '3%', top: (course.beginSection - 1) * PERIOD_ROW_HEIGHT + 2 })
                .padding(4)
                .borderRadius(8)
                .backgroundColor(GradTheme.courseColor(course.name, course.colorIndex))
                .alignItems(HorizontalAlign.Start)
                .onClick(() => {
                  this.selectedCourse = course;
                });
              }, (course: GradCourse) => course.id + '_w' + this.viewingWeek.toString());
            }
            .layoutWeight(1)
            .height(this.periods.length * PERIOD_ROW_HEIGHT);
          }, (day: number) => 'col_' + day.toString() + '_w' + this.viewingWeek.toString());
        }
        .width('100%')
        .padding({ right: 4, bottom: 20 });
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%');
  }

  // ==================== Tab 2: 教务中心 ====================

  @Builder
  private academicTab() {
    Column() {
      Row() {
        Text('研究生教务与校园')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 12 });

      Scroll() {
        Column({ space: 14 }) {
          // 账号与双会话状态卡片
          Column({ space: 12 }) {
            Row({ space: 12 }) {
              Stack() {
                Text(this.session?.studentName ? this.session.studentName.substring(0, 1) : '研')
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Color.White);
              }
              .width(48)
              .height(48)
              .borderRadius(24)
              .backgroundColor(GradTheme.PRIMARY);

              Column({ space: 3 }) {
                Text(this.session !== undefined && this.session.isLoggedIn() ?
                  (this.session.studentName || '本部研究生') : '未登录本部研究生教务')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text(this.session !== undefined && this.session.isLoggedIn() ?
                  '学号：' + (this.session.studentId || '已连接') + ' · 哈尔滨工业大学（本部）' :
                  '支持统一认证 + VPN 自动桥接研究生课程系统')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start);
            }
            .width('100%');

            // 双子系统状态标签
            if (this.session !== undefined && this.session.isLoggedIn()) {
              Row({ space: 8 }) {
                if (this.session.demoMode) {
                  Text('本地示例体验模式（离线合成数据）')
                    .fontSize(11)
                    .fontColor(GradTheme.PRIMARY)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .borderRadius(8)
                    .backgroundColor(GradTheme.PRIMARY_SOFT);
                } else {
                  Text('研究生系统 (yjsgl): 已连接')
                    .fontSize(11)
                    .fontColor(GradTheme.SUCCESS)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .borderRadius(8)
                    .backgroundColor(GradTheme.SUCCESS_BG);
                  Text(this.session.hasGcourseSession() ? '课程系统 (gcourse): 已打通' : '课程系统: 导入时自动桥接')
                    .fontSize(11)
                    .fontColor(this.session.hasGcourseSession() ? GradTheme.SUCCESS : GradTheme.WARNING)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .borderRadius(8)
                    .backgroundColor(this.session.hasGcourseSession() ? GradTheme.SUCCESS_BG : GradTheme.WARNING_BG);
                }
              }
              .width('100%');
            }

            Button(this.session !== undefined && this.session.isLoggedIn() && !this.session.demoMode ?
              '重新登录 / 刷新会话' : '登录本部研究生教务系统')
              .width('100%')
              .height(42)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
              .backgroundColor(GradTheme.PRIMARY)
              .borderRadius(12)
              .onClick(() => this.openPage('pages/GradLoginPage'));

            if (this.session === undefined || !this.session.isLoggedIn()) {
              Button('无学号？使用本地示例数据体验')
                .width('100%')
                .height(38)
                .fontSize(13)
                .fontColor(GradTheme.PRIMARY)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .borderRadius(10)
                .onClick(() => this.promptEnableDemoMode());
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(16);

          // 核心功能 2x2 宫格（仅保留研究生高频刚需）
          Row({ space: 12 }) {
            this.featureCard('导入课表', '同步本部研究生课表', $r('sys.symbol.repeat_1'), '#0A4DA2', () => {
              if (this.session !== undefined && this.session.isLoggedIn()) {
                this.openPage('pages/ImportTimetablePage');
              } else {
                this.openPage('pages/GradLoginPage');
              }
            });
            this.featureCard('成绩与绩点', '查询已公布成绩与 GPA', $r('sys.symbol.doc_plaintext'), '#0F766E', () => {
              this.openPage('pages/GradePage');
            });
          }
          .width('100%');

          Row({ space: 12 }) {
            this.featureCard('科研与考试', '待办清单与考试登记', $r('sys.symbol.checkmark_square'), '#7C3AED', () => {
              this.openPage('pages/ExamTaskPage');
            });
            this.featureCard('场地课表', '查询本部空教室占用', $r('sys.symbol.magnifyingglass'), '#C2410C', () => {
              this.openPage('pages/WebBrowserPage', {
                'title': '本部场地课表',
                'url': GradEasUrls.GCOURSE_CLASSROOM_PAGE
              });
            });
          }
          .width('100%');

          // 校园资讯与常用入口
          Column() {
            this.actionRow('研究生院与校内通知', '哈工大研究生院、今日哈工大公告', () => {
              this.openPage('pages/NoticePortalPage', { 'tab': 'notices' });
            }, false);
            this.actionRow('研究生常用入口', '图书馆、教师主页、邮箱、VPN 等直达', () => {
              this.openPage('pages/NoticePortalPage', { 'tab': 'portals' });
            }, true);
          }
          .width('100%')
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(14);

          Blank().height(16);
        }
        .padding({ left: 16, right: 16 });
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private featureCard(title: string, subtitle: string, icon: Resource, tint: string, onTap: () => void) {
    Column({ space: 8 }) {
      Stack() {
        SymbolGlyph(icon)
          .fontSize(22)
          .fontColor([Color.White]);
      }
      .width(40)
      .height(40)
      .borderRadius(12)
      .backgroundColor(tint);

      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT);
      Text(subtitle)
        .fontSize(12)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .layoutWeight(1)
    .padding(16)
    .backgroundColor(GradTheme.SURFACE)
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
    .onClick(onTap);
  }

  // ==================== Tab 3: 我的与工具 ====================

  @Builder
  private mineTab() {
    Column() {
      Row() {
        Text('我的与课表管理')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 12 });

      Scroll() {
        Column({ space: 14 }) {
          // 课表工具
          Column() {
            this.actionRow(this.calendarSyncing ? '正在同步到手机日历…' : '同步当前课表到手机系统日历',
              '写入鸿蒙系统日历并设置课前 15 分钟提醒', () => {
                void this.syncToSystemCalendar();
              }, false);
            this.actionRow('复制标准 ICS 日历文本', '可导入其他日历应用或电脑端', () => {
              this.copyIcsToClipboard();
            }, true);
            this.actionRow('调整当前课表开学日期',
              this.activeTimetable !== undefined ?
                '当前第一周周一：' + GradTimeUtils.formatFullDateCn(this.activeTimetable.startTimeMs) : '暂无课表',
              () => {
                if (this.activeTimetable === undefined) {
                  this.getUIContext().getPromptAction().showToast({ message: '暂无课表' });
                  return;
                }
                this.getUIContext().showDatePickerDialog({
                  selected: new Date(this.activeTimetable.startTimeMs),
                  onDateAccept: async (date: Date) => {
                    if (this.activeTimetable !== undefined) {
                      this.activeTimetable.startTimeMs = GradTimeUtils.mondayMsOf(date.getTime());
                      await GradStorage.getInstance().upsertTimetable(this.activeTimetable, true);
                      await this.reloadAll(true);
                    }
                  }
                });
              }, true);
          }
          .width('100%')
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(14);

          // 已保存的课表列表
          Column({ space: 8 }) {
            Text('已保存课表（' + this.timetables.length.toString() + '）')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .width('100%')
              .padding({ left: 4 });

            if (this.timetables.length === 0) {
              Text('暂无本地课表')
                .fontSize(13)
                .fontColor(GradTheme.TEXT_MUTED)
                .width('100%')
                .padding(16)
                .backgroundColor(GradTheme.SURFACE)
                .borderRadius(14);
            } else {
              Column() {
                ForEach(this.timetables, (tt: GradTimetable, idx: number) => {
                  Row({ space: 10 }) {
                    Column({ space: 3 }) {
                      Row({ space: 6 }) {
                        Text(tt.name)
                          .fontSize(15)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(GradTheme.TEXT);
                        if (this.activeTimetable?.id === tt.id) {
                          Text('当前')
                            .fontSize(10)
                            .fontColor(GradTheme.PRIMARY)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .borderRadius(6)
                            .backgroundColor(GradTheme.PRIMARY_SOFT);
                        }
                      }
                      Text(tt.courses.length.toString() + ' 条课程 · 开学 ' + GradTimeUtils.formatDateYMD(tt.startTimeMs))
                        .fontSize(12)
                        .fontColor(GradTheme.TEXT_SECONDARY);
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    .onClick(async () => {
                      await GradStorage.getInstance().saveActiveTimetableId(tt.id);
                      await this.reloadAll(true);
                      this.getUIContext().getPromptAction().showToast({ message: '已切换至：' + tt.name });
                    });

                    Button('删除')
                      .fontSize(12)
                      .height(28)
                      .fontColor(GradTheme.DANGER)
                      .backgroundColor(Color.Transparent)
                      .onClick(async () => {
                        await GradStorage.getInstance().deleteTimetable(tt.id);
                        await this.reloadAll(true);
                      });
                  }
                  .width('100%')
                  .padding(14)
                  .border(idx > 0 ? { width: { top: 1 }, color: GradTheme.DIVIDER } : { width: 0 });
                }, (tt: GradTimetable) => tt.id + '_' + tt.courses.length.toString());
              }
              .width('100%')
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14);
            }
          }
          .width('100%');

          // 合规与关于
          Column({ space: 8 }) {
            Text('合规与关于')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .width('100%')
              .padding({ left: 4 });
            Column() {
              this.actionRow('隐私政策与用户协议', '查看数据保护说明、撤回同意与清除数据', () => {
                this.openPage('pages/PrivacyPolicyPage', { 'tab': 'privacy' });
              }, false);
              this.actionRow('关于工大研助手', '非官方声明、版本号、联系开发者与备案信息', () => {
                this.openPage('pages/AboutPage');
              }, true);
            }
            .width('100%')
            .backgroundColor(GradTheme.SURFACE)
            .borderRadius(14);

            if (this.session !== undefined && this.session.isLoggedIn()) {
              Button(this.session.demoMode ? '退出本地示例模式' : '退出当前教务登录')
                .width('100%')
                .height(42)
                .fontSize(14)
                .fontColor(GradTheme.DANGER)
                .backgroundColor(GradTheme.DANGER_BG)
                .borderRadius(12)
                .onClick(() => { void this.logout(); });
            }
          }
          .width('100%');

          Blank().height(16);
        }
        .padding({ left: 16, right: 16 });
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private actionRow(title: string, subtitle: string, onTap: () => void, divider: boolean) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT);
        Text(subtitle)
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(14)
        .fontColor([GradTheme.TEXT_MUTED]);
    }
    .width('100%')
    .padding(14)
    .border(divider ? { width: { top: 1 }, color: GradTheme.DIVIDER } : { width: 0 })
    .onClick(onTap);
  }

  // ==================== 课程详情弹窗 ====================

  @Builder
  private courseDetailOverlay(course: GradCourse) {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.selectedCourse = undefined;
        });

      Column({ space: 10 }) {
        Text(course.name)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
        Text('时间：' + WEEKDAY_FULL[course.dayOfWeek - 1] + ' 第 ' +
          course.beginSection.toString() + '-' + course.endSection().toString() + ' 节 (' +
          this.periods[Math.max(0, course.beginSection - 1)].startLabel() + ' - ' +
          this.periods[Math.min(11, course.endSection() - 1)].endLabel() + ')')
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Text('周次：' + course.weeksText())
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Text('教室：' + (course.classroom || '未注明'))
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Text('教师：' + (course.teacher || '未注明'))
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY);
        if (course.courseProperty.length > 0) {
          Text('性质：' + course.courseProperty)
            .fontSize(13)
            .fontColor(GradTheme.PRIMARY);
        }

        Row({ space: 10 }) {
          Button('删除课程')
            .layoutWeight(1)
            .height(40)
            .fontColor(GradTheme.DANGER)
            .backgroundColor(GradTheme.DANGER_BG)
            .borderRadius(10)
            .onClick(() => {
              void this.deleteCourse(course.id);
            });
          Button('关闭')
            .layoutWeight(1)
            .height(40)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(10)
            .onClick(() => {
              this.selectedCourse = undefined;
            });
        }
        .width('100%')
        .margin({ top: 6 });
      }
      .width('86%')
      .padding(20)
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(18)
      .alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .height('100%');
  }

  // ==================== 手动添加课程弹窗 ====================

  @Builder
  private addCourseOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.showAddCourse = false;
        });

      Column({ space: 10 }) {
        Text('手动添加课程 / 组会')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
        TextInput({ placeholder: '课程名称（如：课题组周会 / 矩阵分析）', text: this.addCourseName })
          .onChange((v: string) => { this.addCourseName = v; })
          .height(40)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);
        Row({ space: 8 }) {
          TextInput({ placeholder: '地点', text: this.addCourseRoom })
            .onChange((v: string) => { this.addCourseRoom = v; })
            .height(40)
            .layoutWeight(1)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(10);
          TextInput({ placeholder: '教师', text: this.addCourseTeacher })
            .onChange((v: string) => { this.addCourseTeacher = v; })
            .height(40)
            .layoutWeight(1)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(10);
        }
        .width('100%');

        Row({ space: 8 }) {
          Text('星期(1-7):').fontSize(12).fontColor(GradTheme.TEXT_SECONDARY);
          TextInput({ text: this.addCourseDay.toString() })
            .type(InputType.Number)
            .onChange((v: string) => { this.addCourseDay = Number(v) || 1; })
            .width(46).height(36).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(8);
          Text('起始节:').fontSize(12).fontColor(GradTheme.TEXT_SECONDARY);
          TextInput({ text: this.addCourseBegin.toString() })
            .type(InputType.Number)
            .onChange((v: string) => { this.addCourseBegin = Number(v) || 1; })
            .width(46).height(36).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(8);
          Text('节数:').fontSize(12).fontColor(GradTheme.TEXT_SECONDARY);
          TextInput({ text: this.addCourseCount.toString() })
            .type(InputType.Number)
            .onChange((v: string) => { this.addCourseCount = Number(v) || 2; })
            .width(46).height(36).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(8);
        }
        .width('100%');

        TextInput({ placeholder: '上课周次（如 1-16 或 1,3,5-10）', text: this.addCourseWeeks })
          .onChange((v: string) => { this.addCourseWeeks = v; })
          .height(40)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);

        Row({ space: 10 }) {
          Button('取消')
            .layoutWeight(1)
            .height(40)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(10)
            .onClick(() => { this.showAddCourse = false; });
          Button('添加')
            .layoutWeight(1)
            .height(40)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(10)
            .onClick(() => { void this.saveManualCourse(); });
        }
        .width('100%');
      }
      .width('88%')
      .padding(20)
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(18)
      .alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .height('100%');
  }

  // ==================== 首次启动隐私政策同意弹窗 ====================

  @Builder
  private privacyConsentOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#88000000');

      Column({ space: 12 }) {
        Text('隐私保护与用户协议提示')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);

        Scroll() {
          Text(ComplianceContent.CONSENT_SUMMARY)
            .fontSize(13)
            .lineHeight(21)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .width('100%');
        }
        .constraintSize({ maxHeight: 240 })
        .scrollBar(BarState.Off);

        Row({ space: 12 }) {
          Text('阅读《隐私政策》')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .onClick(() => this.openPage('pages/PrivacyPolicyPage', { 'tab': 'privacy' }));
          Text('阅读《用户协议》')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .onClick(() => this.openPage('pages/PrivacyPolicyPage', { 'tab': 'agreement' }));
        }
        .width('100%');

        Button('同意并继续')
          .width('100%')
          .height(44)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY)
          .borderRadius(12)
          .onClick(() => {
            void this.acceptPrivacy();
          });

        Button('不同意并退出')
          .width('100%')
          .height(38)
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10)
          .onClick(() => {
            void this.declinePrivacyAndExit();
          });
      }
      .width('86%')
      .padding(20)
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(18)
      .alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .height('100%');
  }
}
