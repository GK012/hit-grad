/**
 * Home.ets — 工大研助手 v1.3.0（哈工大本部研究生专属客户端）主界面。
 *
 * v1.3.0 核心升级：
 *  1. 弥散渐变墙纸 + 悬浮毛玻璃胶囊底栏 + 「胶囊玻璃 / 经典网格」双课表风格 + 当周课表分享图；
 *  2. 课程详情 Sheet Pro：课程进度环、哈尔滨本部上下课双时段天气（Open-Meteo）、静态教学楼坐标一键地图导航、课程编辑与改色；
 *  3. Bento Grid 研究生工作台：学分与 GPA 环、考试倒计时、待办与成绩概览、空教室楼栋快捷直达、课表四通道备份（系统日历 / ICS 导入导出 / JSON 安全备份恢复）；
 *  4. 首页与工作台直达「✨ AI / 本地一句话智能速记」（支持粘贴导师/教务通知自动建考试与科研待办）。
 */
import { common } from '@kit.AbilityKit';
import { uiMaterial } from '@kit.ArkUI';
import { hdsEffect } from '@kit.UIDesignKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { webview } from '@kit.ArkWeb';
import { ComplianceContent } from '../common/compliance/ComplianceContent';
import {
  BellPeriod,
  defaultBenbuGradSchedule,
  generateId,
  GradAppearanceConfig,
  GradCourse,
  GradExamItem,
  GradGradeResult,
  GradSession,
  GradTaskItem,
  GradTimetable
} from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import {
  CapsuleColorStyle,
  CourseProgressInfo,
  DATA_REVISION_KEY,
  GradTheme,
  NAV_BAR_KEY,
  STATUS_BAR_KEY,
  WallpaperPreset
} from '../common/theme/GradTheme';
import {
  GradTimeUtils,
  TodayCourseSlot,
  WEEKDAY_FULL,
  WEEKDAY_SHORT
} from '../common/util/GradTimeUtils';
import { GradEasService, GradGradeSummary } from '../feature/eas/GradEasService';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import { GradCalendarService, GradCalendarSyncResult } from '../feature/calendar/GradCalendarService';
import { GradDemoData } from '../feature/demo/GradDemoData';
import { HitBuildingInfo, HitCampusMap } from '../feature/campus/HitCampusMap';
import {
  CampusWeatherForecast,
  ClassWeatherSummary,
  HitWeatherService
} from '../feature/campus/HitWeatherService';
import { MarketIntelTab } from '../components/MarketIntelTab';

const PERIOD_ROW_HEIGHT: number = 58;
const TIME_COL_WIDTH: number = 42;
/** 悬浮底栏高度：内容可以滚到底栏下方（玻璃模糊才有东西可模糊），滚动末尾留出等高空白 */
const NAV_BAR_HEIGHT: number = 62;

/**
 * @Builder 参数对象。
 * ArkUI 中 @Builder 多参数按值传递，状态变化后内部 UI 不会刷新（v1.3.0 初版「胶囊切换点了没反应」
 * 「首页考试/待办计数不更新」都是这个原因）；改为单个对象字面量参数即按引用传递，可响应式刷新。
 */
interface PillParams {
  label: string;
  active: boolean;
  onTap: () => void;
}

interface QuickTileParams {
  badge: string;
  title: string;
  sub: string;
  tint: string;
  onTap: () => void;
}

interface HeroParams {
  badge: string;
  slot: TodayCourseSlot;
}

interface ActionRowParams {
  title: string;
  subtitle: string;
  onTap: () => void;
  divider: boolean;
}

interface BadgeParams {
  circleText: string;
  label: string;
  bg: string;
  onTap: () => void;
}

interface ToggleRowParams {
  label: string;
  checked: boolean;
  onChange: (v: boolean) => void;
}

interface TabItemParams {
  index: number;
  icon: Resource;
  label: string;
}
const QUICK_BUILDINGS: string[] = ['正心楼', '诚意楼', '致知楼', '格物楼'];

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
  @State gradeSummary: GradGradeSummary = new GradGradeSummary();
  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State campusWeather: CampusWeatherForecast | undefined = undefined;
  @State nowMs: number = Date.now();
  @State calendarSyncing: boolean = false;
  @State privacyLoaded: boolean = false;
  @State privacyAccepted: boolean = false;

  // 课程详情 Pro Sheet
  @State selectedCourse: GradCourse | undefined = undefined;
  @State selectedCourseWeather: ClassWeatherSummary = new ClassWeatherSummary();
  @State selectedCourseBuilding: HitBuildingInfo | undefined = undefined;
  @State selectedCourseProgress: CourseProgressInfo = new CourseProgressInfo();

  // 手动添加 / 编辑课程弹层
  @State showAddCourse: boolean = false;
  @State editingCourseId: string = '';
  @State addCourseName: string = '';
  @State addCourseRoom: string = '';
  @State addCourseTeacher: string = '';
  @State addCourseDay: number = 1;
  @State addCourseBegin: number = 1;
  @State addCourseCount: number = 2;
  @State addCourseWeeks: string = '1-16';

  // 课表视图设置 & 当周课表分享图浮层
  @State showTimetableSettings: boolean = false;
  @State timetableSnapshot: image.PixelMap | undefined = undefined;
  @State showSnapshotPreview: boolean = false;

  // 课表 ICS 导入 / JSON 安全恢复弹窗
  @State showImportTextModal: boolean = false;
  @State importModalMode: string = 'ics'; // 'ics' | 'json'
  @State importTextContent: string = '';

  private periods: BellPeriod[] = defaultBenbuGradSchedule();
  private clockTimer: number = -1;
  private heroFlowController: hdsEffect.ShaderEffectController = new hdsEffect.ShaderEffectController();

  /** 鸿蒙 API 26 原生沉浸光感材质：系统级折射/高光/流光/按压光感反馈 */
  private immersiveMaterial(style: uiMaterial.ImmersiveStyle, interactive: boolean,
    materialColor: string = '#1FFFFFFF'): uiMaterial.ImmersiveMaterial | undefined {
    try {
      if (uiMaterial.isImmersiveMaterialSupported()) {
        return new uiMaterial.ImmersiveMaterial({
          style: style,
          materialColor: materialColor,
          colorInvert: false,
          applyShadow: true,
          interactive: interactive,
          lightEffect: { color: '#D9FFFFFF' }
        });
      }
    } catch (e) {
    }
    return undefined;
  }

  /** 液态玻璃卡片材质：超薄模糊透底 + 低白浊着色 + 左上高光描边 + 轻投影 */
  @Styles
  glassCard() {
    .backgroundColor(Color.Transparent)
    .backgroundEffect({
      radius: GradTheme.GLASS_BLUR,
      saturation: GradTheme.GLASS_SATURATION,
      brightness: GradTheme.GLASS_BRIGHTNESS,
      color: GradTheme.GLASS_TINT
    })
    .border({
      width: 0.8,
      color: {
        top: GradTheme.GLASS_EDGE_TOP,
        left: GradTheme.GLASS_EDGE_LEFT,
        right: GradTheme.GLASS_EDGE_RIGHT,
        bottom: GradTheme.GLASS_EDGE_BOTTOM
      }
    })
    .shadow({ radius: 14, color: '#1A0F172A', offsetX: 0, offsetY: 5 })
  }

  /** 玻璃内部的小胶囊（不再叠加模糊，只用半透白 + 高光边） */
  @Styles
  glassInner() {
    .backgroundColor(GradTheme.GLASS_INNER)
    .border({ width: 0.8, color: '#99FFFFFF' })
  }

  /** 弹层（课程详情/设置/导入）的薄透玻璃材质 */
  @Styles
  glassSheet() {
    .backgroundColor(Color.Transparent)
    .backgroundEffect({
      radius: 34,
      saturation: 1.8,
      brightness: 1.06,
      color: GradTheme.GLASS_SHEET_TINT
    })
    .border({
      width: 0.8,
      color: {
        top: GradTheme.GLASS_EDGE_TOP,
        left: GradTheme.GLASS_EDGE_LEFT,
        right: GradTheme.GLASS_EDGE_RIGHT,
        bottom: GradTheme.GLASS_EDGE_BOTTOM
      }
    })
    .shadow({ radius: 28, color: '#2E0F172A', offsetX: 0, offsetY: 10 })
  }

  private bottomReserve(): number {
    return NAV_BAR_HEIGHT + Math.max(10, this.navBarInset) + 16;
  }

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.privacyAccepted = await GradStorage.getInstance().hasAcceptedPrivacy();
    this.privacyLoaded = true;
    await this.reloadAll(true);
    void this.refreshWeather(false);
    this.clockTimer = setInterval(() => {
      this.nowMs = Date.now();
      this.todaySlots = GradTimeUtils.todaySlots(this.activeTimetable, this.nowMs);
    }, 30000);
  }

  private currentWallpaper(): WallpaperPreset {
    return GradTheme.wallpaperById(this.appearance.wallpaperId);
  }

  private async refreshWeather(force: boolean): Promise<void> {
    const demo: boolean = this.session?.demoMode === true;
    const forecast: CampusWeatherForecast | undefined = await HitWeatherService.fetchHarbinCampusWeather(demo, force);
    if (forecast !== undefined) {
      this.campusWeather = forecast;
      if (this.selectedCourse !== undefined) {
        this.refreshSelectedCourseMeta(this.selectedCourse);
      }
    }
  }

  private async acceptPrivacy(): Promise<void> {
    await GradStorage.getInstance().setPrivacyAccepted(true);
    this.privacyAccepted = true;
    void this.refreshWeather(false);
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
    await this.refreshWeather(true);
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
    this.appearance = await store.loadAppearance();
    const gradesCache: GradGradeResult | undefined = await store.loadGradesCache();
    this.gradeSummary = gradesCache !== undefined ?
      GradEasService.computeGradeSummary(gradesCache.items) : new GradGradeSummary();
    this.nowMs = Date.now();
    this.todaySlots = GradTimeUtils.todaySlots(this.activeTimetable, this.nowMs);
    if (resetWeek || (this.activeTimetable !== undefined && this.activeTimetable.id !== prevId)) {
      const curW: number = GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs);
      this.viewingWeek = Math.max(1, Math.min(this.activeTimetable?.totalWeeks ?? 20, curW));
    }
  }

  private async saveAppearanceUpdate(next: GradAppearanceConfig): Promise<void> {
    const copy: GradAppearanceConfig = new GradAppearanceConfig();
    copy.wallpaperId = next.wallpaperId;
    copy.timetableStyle = next.timetableStyle;
    copy.paletteStyle = next.paletteStyle;
    copy.showRoom = next.showRoom;
    copy.showTeacher = next.showTeacher;
    copy.fadePastCourses = next.fadePastCourses;
    copy.colorSeed = next.colorSeed;
    this.appearance = copy;
    await GradStorage.getInstance().saveAppearance(copy);
  }

  private openPage(url: string, params?: Record<string, string>): void {
    this.getUIContext().getRouter().pushUrl({ url: url, params: params });
  }

  private openCourseDetail(course: GradCourse): void {
    this.selectedCourse = course;
    this.refreshSelectedCourseMeta(course);
    if (this.campusWeather === undefined) {
      void this.refreshWeather(false);
    }
  }

  private refreshSelectedCourseMeta(course: GradCourse): void {
    const curW: number = Math.max(1, GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs));
    this.selectedCourseProgress = GradTheme.courseProgress(course, curW);
    this.selectedCourseBuilding = HitCampusMap.matchBuilding(course.classroom);
    const pStart: BellPeriod = this.periods[Math.max(0, Math.min(11, course.beginSection - 1))];
    const pEnd: BellPeriod = this.periods[Math.max(0, Math.min(11, course.endSection() - 1))];
    const targetDate: Date = this.activeTimetable !== undefined && this.activeTimetable.startTimeMs > 0 ?
      GradTimeUtils.dateOf(this.activeTimetable.startTimeMs, this.viewingWeek, course.dayOfWeek) :
      new Date(this.nowMs);
    const ymd: string = GradTimeUtils.formatDateYMD(targetDate.getTime());
    this.selectedCourseWeather = HitWeatherService.buildClassWeather(
      this.campusWeather, ymd, pStart.startHour, pStart.startLabel(), pEnd.endHour, pEnd.endLabel()
    );
  }

  private async navigateToClassroom(classroom: string): Promise<void> {
    const building: HitBuildingInfo | undefined = HitCampusMap.matchBuilding(classroom);
    if (building === undefined) {
      this.getUIContext().getPromptAction().showToast({ message: '暂未匹配到该教室对应的哈工大教学楼坐标' });
      return;
    }
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const openedNative: boolean = await HitCampusMap.openNativeNavigation(ctx, building, classroom);
    if (!openedNative) {
      this.openPage('pages/WebBrowserPage', {
        'title': building.name + ' · 校园定位',
        'url': HitCampusMap.buildAmapWebUrl(building, classroom)
      });
    }
  }

  private openAddCourseModal(courseToEdit?: GradCourse): void {
    if (courseToEdit !== undefined) {
      this.editingCourseId = courseToEdit.id;
      this.addCourseName = courseToEdit.name;
      this.addCourseRoom = courseToEdit.classroom;
      this.addCourseTeacher = courseToEdit.teacher;
      this.addCourseDay = courseToEdit.dayOfWeek;
      this.addCourseBegin = courseToEdit.beginSection;
      this.addCourseCount = courseToEdit.sectionCount;
      this.addCourseWeeks = courseToEdit.weeksText().replace(/周$/, '') || '1-16';
    } else {
      this.editingCourseId = '';
      this.addCourseName = '';
      this.addCourseRoom = '';
      this.addCourseTeacher = '';
      this.addCourseDay = GradTimeUtils.dayOfWeek(this.nowMs);
      this.addCourseBegin = 1;
      this.addCourseCount = 2;
      this.addCourseWeeks = '1-16';
    }
    this.selectedCourse = undefined;
    this.showAddCourse = true;
  }

  private async cycleCourseColor(course: GradCourse): Promise<void> {
    if (this.activeTimetable === undefined) return;
    const curIdx: number = GradTheme.colorIndexFor(course.name, course.colorIndex, this.appearance.colorSeed);
    const nextIdx: number = (curIdx + 1) % GradTheme.COURSE_PALETTE.length;
    for (let i: number = 0; i < this.activeTimetable.courses.length; i++) {
      if (this.activeTimetable.courses[i].id === course.id) {
        this.activeTimetable.courses[i].colorIndex = nextIdx;
        this.selectedCourse = this.activeTimetable.courses[i];
        break;
      }
    }
    await GradStorage.getInstance().upsertTimetable(this.activeTimetable, true);
    await this.reloadAll(false);
    this.getUIContext().getPromptAction().showToast({ message: '已切换课程卡片配色' });
  }

  private async captureTimetableSnapshot(): Promise<void> {
    this.showTimetableSettings = false;
    try {
      const pm: image.PixelMap = await this.getUIContext().getComponentSnapshot().get('timetable_capture_root');
      this.timetableSnapshot = pm;
      this.showSnapshotPreview = true;
    } catch (_) {
      this.copyWeeklyScheduleText();
    }
  }

  private copyWeeklyScheduleText(): void {
    if (this.activeTimetable === undefined) {
      this.getUIContext().getPromptAction().showToast({ message: '暂无课表可分享' });
      return;
    }
    const lines: string[] = ['【工大研助手】' + this.activeTimetable.name + ' · 第 ' + this.viewingWeek.toString() + ' 周'];
    for (let d: number = 1; d <= 7; d++) {
      const dayCourses: GradCourse[] = this.coursesInWeek(d)
        .slice()
        .sort((a: GradCourse, b: GradCourse): number => a.beginSection - b.beginSection);
      if (dayCourses.length === 0) continue;
      lines.push(WEEKDAY_FULL[d - 1] + '：');
      for (let i: number = 0; i < dayCourses.length; i++) {
        const c: GradCourse = dayCourses[i];
        const sLbl: string = this.periods[Math.max(0, c.beginSection - 1)].startLabel();
        const eLbl: string = this.periods[Math.min(11, c.endSection() - 1)].endLabel();
        lines.push('  • ' + sLbl + '-' + eLbl + ' ' + c.name + (c.classroom ? ' @' + c.classroom : ''));
      }
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, lines.join('\n'));
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.getUIContext().getPromptAction().showToast({ message: '已复制本周课表摘要到剪贴板' });
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '复制失败' });
    }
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
    const day: number = Math.max(1, Math.min(7, this.addCourseDay));
    const begin: number = Math.max(1, Math.min(12, this.addCourseBegin));
    const count: number = Math.max(1, Math.min(13 - begin, this.addCourseCount));

    if (this.editingCourseId.length > 0) {
      for (let i: number = 0; i < tt.courses.length; i++) {
        if (tt.courses[i].id === this.editingCourseId) {
          tt.courses[i].name = name;
          tt.courses[i].classroom = this.addCourseRoom.trim();
          tt.courses[i].teacher = this.addCourseTeacher.trim();
          tt.courses[i].dayOfWeek = day;
          tt.courses[i].beginSection = begin;
          tt.courses[i].sectionCount = count;
          tt.courses[i].weeks = weeks;
          break;
        }
      }
    } else {
      const c: GradCourse = new GradCourse();
      c.id = generateId('course');
      c.name = name;
      c.classroom = this.addCourseRoom.trim();
      c.teacher = this.addCourseTeacher.trim();
      c.dayOfWeek = day;
      c.beginSection = begin;
      c.sectionCount = count;
      c.weeks = weeks;
      c.manual = true;
      tt.courses.push(c);
    }
    tt.updatedAt = Date.now();
    await GradStorage.getInstance().upsertTimetable(tt, true);
    const wasEdit: boolean = this.editingCourseId.length > 0;
    this.showAddCourse = false;
    this.editingCourseId = '';
    this.addCourseName = '';
    this.addCourseRoom = '';
    this.addCourseTeacher = '';
    await this.reloadAll(false);
    this.getUIContext().getPromptAction().showToast({ message: (wasEdit ? '已更新课程：' : '已添加课程：') + name });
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

  private async exportSafeJsonBackup(): Promise<void> {
    try {
      const json: string = await GradStorage.getInstance().exportSafeBackupJson();
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, json);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.getUIContext().getPromptAction().showToast({ message: '已复制安全 JSON 备份（不含密码/Cookie/API Key）' });
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '导出 JSON 备份失败' });
    }
  }

  private openImportModal(mode: string): void {
    this.importModalMode = mode;
    this.importTextContent = '';
    this.showImportTextModal = true;
  }

  private pasteIntoImportModal(): void {
    try {
      const data: pasteboard.PasteData = pasteboard.getSystemPasteboard().getDataSync();
      const txt: string = data.getPrimaryText() ?? '';
      if (txt.trim().length > 0) {
        this.importTextContent = txt;
        this.getUIContext().getPromptAction().showToast({ message: '已粘贴剪贴板内容' });
      } else {
        this.getUIContext().getPromptAction().showToast({ message: '剪贴板为空' });
      }
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '请手动粘贴文本到输入框' });
    }
  }

  private async confirmImportText(): Promise<void> {
    const raw: string = this.importTextContent.trim();
    if (raw.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请先粘贴需要导入的内容' });
      return;
    }
    try {
      if (this.importModalMode === 'ics') {
        const tt: GradTimetable = GradTimeUtils.importFromIcs(raw, 'ICS 导入课表');
        if (tt.courses.length === 0) {
          this.getUIContext().getPromptAction().showToast({ message: '未识别到有效的 VEVENT 课程记录' });
          return;
        }
        await GradStorage.getInstance().upsertTimetable(tt, true);
        await this.reloadAll(true);
        this.showImportTextModal = false;
        this.currentTab = 1;
        this.getUIContext().getPromptAction().showToast({
          message: '成功导入 ICS 课表（' + tt.courses.length.toString() + ' 门课程）'
        });
      } else {
        const summary: string = await GradStorage.getInstance().importSafeBackupJson(raw);
        await this.reloadAll(true);
        this.showImportTextModal = false;
        this.getUIContext().getPromptAction().showToast({ message: summary });
      }
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: '解析失败：' + String(e) });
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

  private weekTotalCoursesCount(): number {
    if (this.activeTimetable === undefined) return 0;
    let total: number = 0;
    for (let i: number = 0; i < this.activeTimetable.courses.length; i++) {
      if (this.activeTimetable.courses[i].weeks.indexOf(this.viewingWeek) >= 0) {
        total++;
      }
    }
    return total;
  }

  private isCourseFinishedInView(course: GradCourse): boolean {
    if (!this.appearance.fadePastCourses || this.activeTimetable === undefined) {
      return false;
    }
    const curWeek: number = GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs);
    if (this.viewingWeek < curWeek) return true;
    if (this.viewingWeek > curWeek) return false;
    const todayDow: number = GradTimeUtils.dayOfWeek(this.nowMs);
    if (course.dayOfWeek < todayDow) return true;
    if (course.dayOfWeek > todayDow) return false;
    const now: Date = new Date(this.nowMs);
    const nowMins: number = now.getHours() * 60 + now.getMinutes();
    const pEnd: BellPeriod = this.periods[Math.max(0, Math.min(11, course.endSection() - 1))];
    return nowMins >= pEnd.endMinutes();
  }

  private greetingHeadline(): string {
    const h: number = new Date(this.nowMs).getHours();
    const name: string = this.session?.studentName ? this.session.studentName + '，' : '';
    if (h < 11) return name + '早安，开启高效科研';
    if (h < 14) return name + '中午好，今天吃什么？';
    if (h < 18) return name + '下午好，进度条推进中';
    return name + '晚上好，注意休息保暖';
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 全屏弥散渐变墙纸：底色渐变 + 三团高饱和光斑（玻璃卡片的背景模糊要有色彩变化才看得见）
      Stack() {
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 145,
            colors: [
              [this.currentWallpaper().startColor, 0.0],
              [this.currentWallpaper().midColor, 0.48],
              [this.currentWallpaper().endColor, 1.0]
            ]
          });
        Column()
          .width(420)
          .height(420)
          .position({ x: -150, y: -90 })
          .radialGradient({
            center: [210, 210],
            radius: 210,
            colors: [[GradTheme.withAlpha(this.currentWallpaper().orbA, 'B3'), 0.0],
              [GradTheme.withAlpha(this.currentWallpaper().orbA, '00'), 1.0]]
          });
        Column()
          .width(380)
          .height(380)
          .position({ x: '42%', y: '26%' })
          .radialGradient({
            center: [190, 190],
            radius: 190,
            colors: [[GradTheme.withAlpha(this.currentWallpaper().orbB, '99'), 0.0],
              [GradTheme.withAlpha(this.currentWallpaper().orbB, '00'), 1.0]]
          });
        Column()
          .width(440)
          .height(440)
          .position({ x: -120, y: '58%' })
          .radialGradient({
            center: [220, 220],
            radius: 220,
            colors: [[GradTheme.withAlpha(this.currentWallpaper().orbC, '8C'), 0.0],
              [GradTheme.withAlpha(this.currentWallpaper().orbC, '00'), 1.0]]
          });
      }
      .width('100%')
      .height('100%')
      .clip(true);

      // 鸿蒙原生 Tabs 悬浮沉浸光感底栏：barPosition=End + barOverlap + 系统 ImmersiveMaterial
      // 系统材质自带毛玻璃折射、高光描边、材质流光与按压点光源反馈
      Tabs({ barPosition: BarPosition.End, index: this.currentTab }) {
        TabContent() {
          this.todayTab();
        }
        .tabBar(this.navTabItem({ index: 0, icon: $r('sys.symbol.sun_max'), label: '今日' }));

        TabContent() {
          this.timetableTab();
        }
        .tabBar(this.navTabItem({ index: 1, icon: $r('sys.symbol.calendar'), label: '课表' }));

        TabContent() {
          Column() {
            MarketIntelTab();
          }
          .width('100%')
          .height('100%')
          .padding({ bottom: this.bottomReserve() - 16 });
        }
        .tabBar(this.navTabItem({ index: 2, icon: $r('sys.symbol.magnifyingglass'), label: '校内' }));

        TabContent() {
          this.academicTab();
        }
        .tabBar(this.navTabItem({ index: 3, icon: $r('sys.symbol.graduationcap'), label: '工作台' }));

        TabContent() {
          this.mineTab();
        }
        .tabBar(this.navTabItem({ index: 4, icon: $r('sys.symbol.person'), label: '我的' }));
      }
      .vertical(false)
      .barPosition(BarPosition.End)
      .barOverlap(true)
      .scrollable(false)
      .animationDuration(280)
      .barHeight(NAV_BAR_HEIGHT + 4)
      .barFloatingStyle({
        barSideMargin: 18,
        barBottomMargin: Math.max(10, this.navBarInset),
        adaptToHandedness: true,
        systemMaterial: this.immersiveMaterial(uiMaterial.ImmersiveStyle.THIN, false, '#14FFFFFF')
      })
      .onChange((index: number) => {
        this.currentTab = index;
      })
      .width('100%')
      .height('100%');

      // 鸿蒙原生沉浸光感半模态（bindSheet + systemMaterial）：毛玻璃折射、流光与弹簧转场
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showTimetableSettings, this.timetableSettingsSheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(uiMaterial.ImmersiveStyle.THICK, true, '#14FFFFFF'),
          onDisappear: () => {
            this.showTimetableSettings = false;
          }
        });
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.selectedCourse !== undefined, this.courseDetailSheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(uiMaterial.ImmersiveStyle.THICK, true, '#14FFFFFF'),
          onDisappear: () => {
            this.selectedCourse = undefined;
          }
        });
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showAddCourse, this.addCourseSheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(uiMaterial.ImmersiveStyle.THICK, true, '#14FFFFFF'),
          onDisappear: () => {
            this.showAddCourse = false;
          }
        });
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showImportTextModal, this.importTextSheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(uiMaterial.ImmersiveStyle.THICK, true, '#14FFFFFF'),
          onDisappear: () => {
            this.showImportTextModal = false;
          }
        });

      // 当周课表分享图预览浮层
      if (this.showSnapshotPreview) {
        this.snapshotPreviewOverlay();
      }

      // 首次启动隐私政策同意弹窗（合规必检：未同意前阻断所有操作）
      if (this.privacyLoaded && !this.privacyAccepted) {
        this.privacyConsentOverlay();
      }
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private navTabItem(p: TabItemParams) {
    Column({ space: 2 }) {
      SymbolGlyph(p.icon)
        .fontSize(20)
        .fontColor([this.currentTab === p.index ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED]);
      Text(p.label)
        .fontSize(10)
        .fontWeight(this.currentTab === p.index ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(this.currentTab === p.index ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED);
    }
    .width('100%')
    .height(48)
    .borderRadius(24)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(Color.Transparent)
    .systemMaterial(this.currentTab === p.index ?
      this.immersiveMaterial(uiMaterial.ImmersiveStyle.ULTRA_THIN, true, '#26FFFFFF') : undefined)
    .scale({ x: this.currentTab === p.index ? 1.03 : 1, y: this.currentTab === p.index ? 1.03 : 1 })
    .animation({ duration: 260, curve: Curve.FastOutSlowIn });
  }

  // ==================== Tab 0: 今日 ====================

  @Builder
  private todayTab() {
    Column() {
      // 顶部个性化日期问候 + 实时校园天气胶囊
      Row() {
        Column({ space: 3 }) {
          Text(GradTimeUtils.formatDateCn(this.nowMs) + ' · ' +
            WEEKDAY_FULL[GradTimeUtils.dayOfWeek(this.nowMs) - 1] +
            (this.activeTimetable !== undefined ?
              ' · 第 ' + GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs).toString() + ' 周' : ''))
            .fontSize(12)
            .fontColor(GradTheme.TEXT_SECONDARY);
          Text(this.greetingHeadline())
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        // 哈尔滨本部实时天气胶囊
        Row({ space: 4 }) {
          Text(this.campusWeather !== undefined ?
            this.campusWeather.currentTempC.toString() + '°C ' + this.campusWeather.currentDesc :
            '本部天气')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY);
        }
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(14)
        .glassCard()
        .onClick(() => {
          void this.refreshWeather(true);
          this.getUIContext().getPromptAction().showToast({ message: '正在刷新哈尔滨校区天气…' });
        });
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 12 });

      Scroll() {
        Column({ space: 14 }) {
          // 下一节 / 正在进行的课程 Hero 卡
          this.todayHeroCard();

          // Bento 快捷操作条（借鉴 HITA Aura 首页四宫格微入口）
          Row({ space: 10 }) {
            this.todayQuickTile({
              badge: '✨', title: '智能速记', sub: '粘贴通知录入', tint: '#4F46E5', onTap: () => {
                this.openPage('pages/ExamTaskPage', { 'smart': '1' });
              }
            });
            this.todayQuickTile({
              badge: this.exams.length.toString(), title: '考试安排',
              sub: this.exams.length > 0 ? this.exams[0].courseName : '点击登记', tint: '#EA580C', onTap: () => {
                this.openPage('pages/ExamTaskPage', { 'tab': 'exam' });
              }
            });
            this.todayQuickTile({
              badge: this.tasks.filter((t: GradTaskItem): boolean => !t.completed).length.toString(),
              title: '待办清单', sub: '科研/组会/作业', tint: '#0F766E', onTap: () => {
                this.openPage('pages/ExamTaskPage', { 'tab': 'task' });
              }
            });
          }
          .width('100%');

          // 今日全部课程
          Column({ space: 10 }) {
            Row() {
              Text('今日课程')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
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
                  .borderRadius(12)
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
              .glassCard()
              .borderRadius(18)
              .alignItems(HorizontalAlign.Center);
            } else if (this.todaySlots.length === 0) {
              Text('今天没有排课，祝科研顺利、论文高产！')
                .fontSize(14)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .width('100%')
                .padding(18)
                .glassCard()
                .borderRadius(18);
            } else {
              ForEach(this.todaySlots, (slot: TodayCourseSlot) => {
                Row({ space: 12 }) {
                  Column({ space: 2 }) {
                    Text(slot.startLabel)
                      .fontSize(14)
                      .fontWeight(FontWeight.Bold)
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
                      GradTheme.courseColor(slot.course.name, slot.course.colorIndex, this.appearance.colorSeed));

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
                  } else if (slot.course.classroom.length > 0 &&
                    HitCampusMap.matchBuilding(slot.course.classroom) !== undefined) {
                    Text('📍 导航')
                      .fontSize(11)
                      .fontColor(GradTheme.PRIMARY)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .borderRadius(12)
                      .backgroundColor(GradTheme.PRIMARY_SOFT)
                      .onClick(() => {
                        void this.navigateToClassroom(slot.course.classroom);
                      });
                  }
                }
                .width('100%')
                .padding(14)
                .glassCard()
                .borderRadius(18)
                .onClick(() => {
                  this.openCourseDetail(slot.course);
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
                .fontWeight(FontWeight.Bold)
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
                Text('暂无未完成待办，试试「✨ 智能速记」粘贴群通知')
                  .fontSize(13)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .layoutWeight(1);
                Text('+ 添加')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.PRIMARY);
              }
              .width('100%')
              .padding(14)
              .glassCard()
              .borderRadius(18)
              .onClick(() => this.openPage('pages/ExamTaskPage', { 'smart': '1' }));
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
              .glassCard()
              .borderRadius(18);
            }
          }
          .width('100%');

          Blank().height(this.bottomReserve());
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
  private todayQuickTile(p: QuickTileParams) {
    Column({ space: 4 }) {
      Text(p.badge)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(p.tint);
      Text(p.title)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT);
      Text(p.sub)
        .fontSize(10)
        .fontColor(GradTheme.TEXT_MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .layoutWeight(1)
    .padding({ left: 10, right: 10, top: 12, bottom: 12 })
    .borderRadius(18)
    .glassCard()
    .alignItems(HorizontalAlign.Start)
    .onClick(p.onTap);
  }

  @Builder
  private todayHeroCard() {
    Column({ space: 8 }) {
      if (this.todaySlots.some((s: TodayCourseSlot): boolean => s.status === 'ongoing')) {
        this.heroContent({
          badge: '正在上课',
          slot: this.todaySlots.find((s: TodayCourseSlot): boolean => s.status === 'ongoing') as TodayCourseSlot
        });
      } else if (this.todaySlots.some((s: TodayCourseSlot): boolean => s.status === 'upcoming')) {
        this.heroContent({
          badge: '接下来',
          slot: this.todaySlots.find((s: TodayCourseSlot): boolean => s.status === 'upcoming') as TodayCourseSlot
        });
      } else {
        Row() {
          Text(this.todaySlots.length > 0 ? '今日课程已全部完成' : '今日无排课')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .layoutWeight(1);
          if (this.campusWeather !== undefined) {
            Text(this.campusWeather.campusName + ' ' + this.campusWeather.currentTempC.toString() + '°C')
              .fontSize(11)
              .fontColor(GradTheme.PRIMARY)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(10)
              .glassInner();
          }
        }
        .width('100%');
        Text('专注科研实验、阅读文献或整理课程笔记')
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
    }
    .width('100%')
    .padding(18)
    .borderRadius(24)
    .glassCard()
    .clip(true)
    .visualEffect(new hdsEffect.HdsEffectBuilder()
      .shaderEffect({
        effectType: hdsEffect.EffectType.DUAL_EDGE_FLOW_LIGHT,
        animation: {
          duration: 5200,
          iterations: -1,
          curve: Curve.EaseInOut,
          autoPlay: true,
          expectedFrameRateRange: {
            expected: hdsEffect.FrameRateType.FRAME_RATE_60,
            min: hdsEffect.FrameRateType.FRAME_RATE_30,
            max: hdsEffect.FrameRateType.FRAME_RATE_60
          }
        },
        controller: this.heroFlowController,
        params: {
          firstEdgeFlowLight: { startPos: 0, endPos: 0.55, color: '#E6FFFFFF' },
          secondEdgeFlowLight: { startPos: 0.5, endPos: 1.05, color: '#B3E0F2FF' }
        }
      })
      .buildEffect())
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private heroContent(p: HeroParams) {
    Row() {
      Text(p.badge)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .padding({ left: 9, right: 9, top: 3, bottom: 3 })
        .borderRadius(10)
        .backgroundColor(GradTheme.courseColor(p.slot.course.name, p.slot.course.colorIndex, this.appearance.colorSeed));
      Blank().layoutWeight(1);
      Text(p.slot.status === 'ongoing' ? '至 ' + p.slot.endLabel : GradTimeUtils.formatCountdown(p.slot.startMs - this.nowMs))
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor('#EA580C');
    }
    .width('100%');

    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(p.slot.course.name)
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });

        Text([
          p.slot.startLabel + '-' + p.slot.endLabel,
          '第' + p.slot.course.beginSection.toString() + '-' + p.slot.course.endSection().toString() + '节',
          p.slot.course.teacher
        ].filter((s: string): boolean => s.length > 0).join(' · '))
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);

      if (p.slot.course.classroom.length > 0) {
        Text('📍 ' + p.slot.course.classroom)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 112 })
          .padding({ left: 10, right: 10, top: 7, bottom: 7 })
          .borderRadius(16)
          .glassInner()
          .onClick(() => {
            void this.navigateToClassroom(p.slot.course.classroom);
          });
      }
    }
    .width('100%')
    .onClick(() => {
      this.openCourseDetail(p.slot.course);
    });
  }

  // ==================== Tab 1: 周课表（液态玻璃胶囊） ====================

  @Builder
  private timetableTab() {
    Column() {
      // 周次与视图操作栏
      Row({ space: 6 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('第 ' + this.viewingWeek.toString() + ' 周')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text(this.weekTotalCoursesCount().toString() + ' 门')
              .fontSize(10)
              .fontColor(GradTheme.PRIMARY)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(10)
              .backgroundColor(GradTheme.PRIMARY_SOFT);
            if (this.activeTimetable !== undefined &&
              this.viewingWeek !== GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs)) {
              Text('回本周')
                .fontSize(11)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(10)
                .backgroundColor('#E0ECFF')
                .onClick(() => {
                  const cw: number = GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs);
                  this.viewingWeek = Math.max(1, cw);
                });
            }
          }
          Text(this.activeTimetable?.name || '未导入课表')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Button('<')
          .width(30)
          .height(32)
          .padding(0)
          .fontSize(14)
          .fontColor(GradTheme.TEXT)
          .glassCard()
          .onClick(() => {
            if (this.viewingWeek > 1) this.viewingWeek--;
          });

        Button('>')
          .width(30)
          .height(32)
          .padding(0)
          .fontSize(14)
          .fontColor(GradTheme.TEXT)
          .glassCard()
          .onClick(() => {
            if (this.viewingWeek < (this.activeTimetable?.totalWeeks ?? 24)) this.viewingWeek++;
          });

        Button('样式')
          .height(32)
          .padding({ left: 10, right: 10 })
          .fontSize(12)
          .fontColor(GradTheme.PRIMARY)
          .glassCard()
          .onClick(() => {
            this.showTimetableSettings = true;
          });

        Button('+')
          .width(32)
          .height(32)
          .padding(0)
          .fontSize(17)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => {
            this.openAddCourseModal();
          });
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.statusBarInset + 8, bottom: 8 });

      // 课表截图捕获根容器（含星期表头 + 12 节主体）
      Column() {
        // 星期表头行（胶囊条风格）
        Row() {
          Text('节')
            .fontSize(10)
            .fontColor(GradTheme.TEXT_MUTED)
            .width(TIME_COL_WIDTH)
            .textAlign(TextAlign.Center);

          ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
            Column({ space: 2 }) {
              Text(WEEKDAY_SHORT[day - 1])
                .fontSize(12)
                .fontWeight(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
                  this.viewingWeek === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
                  FontWeight.Bold : FontWeight.Medium)
                .fontColor(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
                  this.viewingWeek === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
                  GradTheme.PRIMARY : GradTheme.TEXT);
              if (this.activeTimetable !== undefined && this.activeTimetable.startTimeMs > 0) {
                Text((GradTimeUtils.dateOf(this.activeTimetable.startTimeMs, this.viewingWeek, day).getMonth() + 1).toString() +
                  '/' + GradTimeUtils.dateOf(this.activeTimetable.startTimeMs, this.viewingWeek, day).getDate().toString())
                  .fontSize(9)
                  .fontColor(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
                    this.viewingWeek === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
                    GradTheme.PRIMARY : GradTheme.TEXT_MUTED);
              }
            }
            .layoutWeight(1)
            .padding({ top: 4, bottom: 4 })
            .borderRadius(12)
            .backgroundColor(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
              this.viewingWeek === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
              '#442563EB' : Color.Transparent)
            .alignItems(HorizontalAlign.Center);
          }, (day: number) => day.toString() + '_' + this.viewingWeek.toString());
        }
        .width('100%')
        .padding({ top: 5, bottom: 5, right: 6 })
        .margin({ left: 8, right: 8, bottom: 4 })
        .borderRadius(16)
        .glassCard();

        // 12 节主体
        Scroll() {
          Row() {
            // 左侧 1..12 节次时间列
            Column() {
              ForEach(this.periods, (p: BellPeriod) => {
                Column({ space: 1 }) {
                  Text(p.index.toString())
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                  Text(p.startLabel())
                    .fontSize(8)
                    .fontColor(GradTheme.TEXT_MUTED);
                }
                .width(TIME_COL_WIDTH)
                .height(PERIOD_ROW_HEIGHT)
                .justifyContent(FlexAlign.Center);
              }, (p: BellPeriod) => p.index.toString());
            }
            .width(TIME_COL_WIDTH);

            // 7 天课程列
            ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
              Stack({ alignContent: Alignment.TopStart }) {
                if (this.appearance.timetableStyle === 'classic') {
                  // 经典网格：节次横线 + 课程实色圆角卡片
                  Column() {
                    ForEach(this.periods, (p: BellPeriod) => {
                      Blank()
                        .width('100%')
                        .height(PERIOD_ROW_HEIGHT)
                        .border({ width: { bottom: 0.5, left: 0.5 }, color: GradTheme.DIVIDER });
                    }, (p: BellPeriod) => 'cgrid_' + day.toString() + '_' + p.index.toString());
                  }
                  .width('100%');

                  ForEach(this.coursesInWeek(day), (course: GradCourse) => {
                    this.classicCourseBlock(course);
                  }, (course: GradCourse) => 'classic_' + course.id + '_w' + this.viewingWeek.toString() +
                    '_' + this.appearance.colorSeed.toString() + '_' + course.colorIndex.toString());
                } else {
                  // 本周当天的课程块（液态玻璃胶囊，直接悬浮在弥散墙纸上）
                  ForEach(this.coursesInWeek(day), (course: GradCourse) => {
                    this.capsuleCourseBlock(course);
                  }, (course: GradCourse) => course.id + '_w' + this.viewingWeek.toString() +
                    '_' + this.appearance.paletteStyle +
                    '_' + this.appearance.colorSeed.toString() + '_' + course.colorIndex.toString());
                }
              }
              .layoutWeight(1)
              .height(this.periods.length * PERIOD_ROW_HEIGHT);
            }, (day: number) => 'col_' + day.toString() + '_w' + this.viewingWeek.toString() +
              '_' + this.appearance.timetableStyle);
          }
          .width('100%')
          .padding({ right: 6, bottom: this.bottomReserve() });
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off);
      }
      .id('timetable_capture_root')
      .width('100%')
      .layoutWeight(1);
    }
    .width('100%')
    .height('100%');
  }

  /** HITA Aura 风格「胶囊玻璃」课程块 */
  @Builder
  private capsuleCourseBlock(course: GradCourse) {
    Column({ space: 3 }) {
      Text(course.name)
        .fontSize(10.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.appearance.paletteStyle === 'pastel' ?
          GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed).titleColor : Color.White)
        .textAlign(TextAlign.Center)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
      if (this.appearance.showRoom && course.classroom.length > 0) {
        Text(course.classroom)
          .fontSize(8.5)
          .fontColor(this.appearance.paletteStyle === 'pastel' ?
            GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed).subColor : '#E8F1FF')
          .textAlign(TextAlign.Center)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      if (this.appearance.showTeacher && course.teacher.length > 0) {
        Text(course.teacher)
          .fontSize(8)
          .fontColor(this.appearance.paletteStyle === 'pastel' ?
            GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed).subColor : '#D8E8FF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
    }
    .width('92%')
    .height(Math.max(40, course.sectionCount * PERIOD_ROW_HEIGHT - 6))
    .margin({ left: '4%', top: (course.beginSection - 1) * PERIOD_ROW_HEIGHT + 3 })
    .padding({ left: 4, right: 4, top: 6, bottom: 6 })
    .borderRadius(18)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .opacity(this.isCourseFinishedInView(course) ? 0.45 : 1.0)
    // 玻璃胶囊：半透明课程色渐变（上亮下深），透出墙纸光斑 + 左上高光描边
    .linearGradient({
      angle: 180,
      colors: this.appearance.paletteStyle === 'pastel' ? [
        [GradTheme.withAlpha(GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed).bgTop, 'D9'), 0.0],
        [GradTheme.withAlpha(GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed).bgBottom, '99'), 1.0]
      ] : [
        [GradTheme.withAlpha(GradTheme.courseColor(course.name, course.colorIndex, this.appearance.colorSeed), 'E6'), 0.0],
        [GradTheme.withAlpha(GradTheme.courseColor(course.name, course.colorIndex, this.appearance.colorSeed), 'B3'), 1.0]
      ]
    })
    .border({
      width: 1,
      color: {
        top: '#E6FFFFFF',
        left: '#99FFFFFF',
        right: '#4DFFFFFF',
        bottom: '#33FFFFFF'
      }
    })
    .shadow({ radius: 8, color: '#140F172A', offsetX: 0, offsetY: 3 })
    .onClick(() => {
      this.openCourseDetail(course);
    });
  }

  /** 经典网格课程块：实色圆角卡片 + 网格线背景 */
  @Builder
  private classicCourseBlock(course: GradCourse) {
    Column({ space: 2 }) {
      Text(course.name)
        .fontSize(10.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
      if (this.appearance.showRoom && course.classroom.length > 0) {
        Text('@' + course.classroom)
          .fontSize(8.5)
          .fontColor('#E6F0FF')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      if (this.appearance.showTeacher && course.teacher.length > 0) {
        Text(course.teacher)
          .fontSize(8)
          .fontColor('#D8E8FF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
    }
    .width('94%')
    .height(Math.max(36, course.sectionCount * PERIOD_ROW_HEIGHT - 4))
    .margin({ left: '3%', top: (course.beginSection - 1) * PERIOD_ROW_HEIGHT + 2 })
    .padding(4)
    .borderRadius(8)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
    .opacity(this.isCourseFinishedInView(course) ? 0.45 : 1.0)
    .backgroundColor(GradTheme.courseColor(course.name, course.colorIndex, this.appearance.colorSeed))
    .onClick(() => {
      this.openCourseDetail(course);
    });
  }

  // ==================== Tab 3: Bento 研究生工作台 ====================

  @Builder
  private academicTab() {
    Column() {
      Row() {
        Text('工作台')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Text('本部研究生')
          .fontSize(11)
          .fontColor(GradTheme.PRIMARY)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(12)
          .glassCard();
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 10 });

      Scroll() {
        Column({ space: 12 }) {
          // 账号与双会话状态卡片
          Column({ space: 10 }) {
            Row({ space: 12 }) {
              Stack() {
                Text(this.session?.studentName ? this.session.studentName.substring(0, 1) : '研')
                  .fontSize(19)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Color.White);
              }
              .width(44)
              .height(44)
              .borderRadius(22)
              .backgroundColor(GradTheme.PRIMARY);

              Column({ space: 2 }) {
                Text(this.session !== undefined && this.session.isLoggedIn() ?
                  (this.session.studentName || '本部研究生') : '未登录本部研究生教务')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text(this.session !== undefined && this.session.isLoggedIn() ?
                  '学号：' + (this.session.studentId || '已连接') + ' · 哈尔滨工业大学（本部）' :
                  '支持统一认证 + VPN 自动桥接研究生课程系统')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start);

              Button(this.session !== undefined && this.session.isLoggedIn() && !this.session.demoMode ? '刷新' : '登录')
                .height(32)
                .fontSize(12)
                .fontColor(Color.White)
                .backgroundColor(GradTheme.PRIMARY)
                .borderRadius(16)
                .onClick(() => this.openPage('pages/GradLoginPage'));
            }
            .width('100%');

            if (this.session !== undefined && this.session.isLoggedIn()) {
              Row({ space: 8 }) {
                if (this.session.demoMode) {
                  Text('本地示例体验模式（离线合成数据）')
                    .fontSize(10.5)
                    .fontColor(GradTheme.PRIMARY)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(8)
                    .backgroundColor(GradTheme.PRIMARY_SOFT);
                } else {
                  Text('yjsgl: 已连接')
                    .fontSize(10.5)
                    .fontColor(GradTheme.SUCCESS)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(8)
                    .backgroundColor(GradTheme.SUCCESS_BG);
                  Text(this.session.hasGcourseSession() ? 'gcourse: 已打通' : 'gcourse: 导入时自动桥接')
                    .fontSize(10.5)
                    .fontColor(this.session.hasGcourseSession() ? GradTheme.SUCCESS : GradTheme.WARNING)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(8)
                    .backgroundColor(this.session.hasGcourseSession() ? GradTheme.SUCCESS_BG : GradTheme.WARNING_BG);
                }
              }
              .width('100%');
            } else {
              Button('无学号？使用本地示例数据体验')
                .width('100%')
                .height(36)
                .fontSize(12.5)
                .fontColor(GradTheme.PRIMARY)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .borderRadius(12)
                .onClick(() => this.promptEnableDemoMode());
            }
          }
          .width('100%')
          .padding(14)
          .glassCard()
          .borderRadius(20);

          // Bento Row 1：左大卡（学分与 GPA 环）+ 右双层（考试 + 待办/成绩微卡）
          Row({ space: 12 }) {
            // 左侧：学分与 GPA 概览大卡
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                Text('学分与 GPA')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT)
                  .layoutWeight(1);
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(12)
                  .fontColor([GradTheme.TEXT_MUTED]);
              }
              .width('100%');

              Row({ space: 10 }) {
                Stack() {
                  Progress({
                    value: Math.min(32, this.gradeSummary.totalCredits),
                    total: 32,
                    type: ProgressType.Ring
                  })
                    .width(56)
                    .height(56)
                    .color(GradTheme.PRIMARY)
                    .style({ strokeWidth: 6 });
                  Text(this.gradeSummary.weightedGpa > 0 ? this.gradeSummary.weightedGpa.toFixed(2) : '--')
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT);
                }
                .width(56)
                .height(56);

                Column({ space: 3 }) {
                  Text(this.gradeSummary.totalCredits.toFixed(1) + ' 学分')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT);
                  Text(this.gradeSummary.weightedAvg > 0 ?
                    '加权 ' + this.gradeSummary.weightedAvg.toFixed(1) : '点击查成绩')
                    .fontSize(11)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1);
              }
              .width('100%')
              .margin({ top: 4 });

              Text(this.gradeSummary.totalCourses > 0 ?
                '已记录 ' + this.gradeSummary.totalCourses.toString() + ' 门成绩' : '同步教务后自动计算 4.0 绩点')
                .fontSize(10.5)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            .layoutWeight(1)
            .height(152)
            .padding(14)
            .borderRadius(20)
            .glassCard()
            .justifyContent(FlexAlign.SpaceBetween)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => this.openPage('pages/GradePage'));

            // 右侧上下堆叠 Bento
            Column({ space: 10 }) {
              // 考试卡片
              Column({ space: 4 }) {
                Row() {
                  Text('考试')
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#C2410C')
                    .layoutWeight(1);
                  Text(this.exams.length.toString() + ' 场')
                    .fontSize(11)
                    .fontColor(GradTheme.TEXT_MUTED);
                }
                .width('100%');
                Text(this.exams.length > 0 ? this.exams[0].courseName : '本学期暂无登记考试')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
                Text(this.exams.length > 0 ?
                  [this.exams[0].dateText, this.exams[0].location].filter((s: string): boolean => s.length > 0).join(' · ') :
                  '支持粘贴通知智能登记')
                  .fontSize(10)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
              }
              .width('100%')
              .height(74)
              .padding(12)
              .borderRadius(18)
              .glassCard()
              .alignItems(HorizontalAlign.Start)
              .onClick(() => this.openPage('pages/ExamTaskPage', { 'tab': 'exam' }));

              // 下方 2 小卡：待办 + 智能速记
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(this.tasks.filter((t: GradTaskItem): boolean => !t.completed).length.toString() + '/' +
                    this.tasks.length.toString())
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#0F766E');
                  Text('待办')
                    .fontSize(11)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                .layoutWeight(1)
                .height(68)
                .borderRadius(18)
                .glassCard()
                .justifyContent(FlexAlign.Center)
                .onClick(() => this.openPage('pages/ExamTaskPage', { 'tab': 'task' }));

                Column({ space: 2 }) {
                  Text('✨')
                    .fontSize(16);
                  Text('智能速记')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#4F46E5');
                }
                .layoutWeight(1)
                .height(68)
                .borderRadius(18)
                .glassCard()
                .justifyContent(FlexAlign.Center)
                .onClick(() => this.openPage('pages/ExamTaskPage', { 'smart': '1' }));
              }
              .width('100%');
            }
            .layoutWeight(1);
          }
          .width('100%');

          // Bento Row 2：空教室通栏卡 + 本部教学楼快捷导航
          Column({ space: 10 }) {
            Row() {
              Text('空教室 & 本部楼宇定位')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text('场地课表 >')
                .fontSize(12)
                .fontColor(GradTheme.PRIMARY)
                .onClick(() => {
                  this.openPage('pages/WebBrowserPage', {
                    'title': '本部场地课表',
                    'url': GradEasUrls.GCOURSE_CLASSROOM_PAGE
                  });
                });
            }
            .width('100%');

            Row({ space: 8 }) {
              ForEach(QUICK_BUILDINGS, (bName: string) => {
                Text('📍 ' + bName)
                  .fontSize(11.5)
                  .fontColor(GradTheme.TEXT)
                  .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .glassInner()
                  .onClick(() => {
                    void this.navigateToClassroom(bName);
                  });
              }, (bName: string) => bName);
            }
            .width('100%');
          }
          .width('100%')
          .padding(14)
          .borderRadius(20)
          .glassCard();

          // Bento Row 3：课表管理与教务导入通栏
          Row({ space: 10 }) {
            this.bentoActionCard('导入教务课表', '同步 yjsgl / gcourse', $r('sys.symbol.repeat_1'), '#0A4DA2', () => {
              if (this.session !== undefined && this.session.isLoggedIn()) {
                this.openPage('pages/ImportTimetablePage');
              } else {
                this.openPage('pages/GradLoginPage');
              }
            });
            this.bentoActionCard('导入 ICS 课表', '粘贴标准 .ics 文本', $r('sys.symbol.calendar'), '#0F766E', () => {
              this.openImportModal('ics');
            });
          }
          .width('100%');

          // 校园资讯与常用入口
          Column() {
            this.actionRow({
              title: '研究生院与校内通知', subtitle: '哈工大研究生院、今日哈工大公告', divider: false, onTap: () => {
                this.openPage('pages/NoticePortalPage', { 'tab': 'notices' });
              }
            });
            this.actionRow({
              title: '研究生常用入口', subtitle: '图书馆、教师主页、邮箱、VPN 等直达', divider: true, onTap: () => {
                this.openPage('pages/NoticePortalPage', { 'tab': 'portals' });
              }
            });
          }
          .width('100%')
          .glassCard()
          .borderRadius(20);

          Blank().height(this.bottomReserve());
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
  private bentoActionCard(title: string, subtitle: string, icon: Resource, tint: string, onTap: () => void) {
    Row({ space: 10 }) {
      Stack() {
        SymbolGlyph(icon)
          .fontSize(18)
          .fontColor([Color.White]);
      }
      .width(36)
      .height(36)
      .borderRadius(12)
      .backgroundColor(tint);

      Column({ space: 2 }) {
        Text(title)
          .fontSize(13.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
        Text(subtitle)
          .fontSize(10.5)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);
    }
    .layoutWeight(1)
    .padding(12)
    .borderRadius(18)
    .glassCard()
    .onClick(onTap);
  }

  // ==================== Tab 4: 我的（外观主题 + 课表四通道备份 + 课表管理） ====================

  @Builder
  private mineTab() {
    Column() {
      Row() {
        Text('我的与个性化')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 10 });

      Scroll() {
        Column({ space: 14 }) {
          // 外观与弥散墙纸设置卡
          Column({ space: 12 }) {
            Row() {
              Text('外观与墙纸')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text(this.currentWallpaper().name)
                .fontSize(12)
                .fontColor(GradTheme.PRIMARY);
            }
            .width('100%');

            // 4 套弥散渐变墙纸预览选择器
            Row({ space: 8 }) {
              ForEach(GradTheme.WALLPAPERS, (wp: WallpaperPreset) => {
                Column({ space: 5 }) {
                  Stack() {
                    Column()
                      .width(44)
                      .height(44)
                      .borderRadius(14)
                      .linearGradient({
                        angle: 135,
                        colors: [[wp.startColor, 0.0], [wp.midColor, 0.5], [wp.endColor, 1.0]]
                      })
                      .border({
                        width: this.appearance.wallpaperId === wp.id ? 2.5 : 1,
                        color: this.appearance.wallpaperId === wp.id ? GradTheme.PRIMARY : '#CCCCCC'
                      });
                    if (this.appearance.wallpaperId === wp.id) {
                      Text('✓')
                        .fontSize(16)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(GradTheme.PRIMARY);
                    }
                  }
                  Text(wp.name)
                    .fontSize(11)
                    .fontWeight(this.appearance.wallpaperId === wp.id ? FontWeight.Bold : FontWeight.Regular)
                    .fontColor(this.appearance.wallpaperId === wp.id ? GradTheme.PRIMARY : GradTheme.TEXT_SECONDARY);
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Center)
                .onClick(() => {
                  const next: GradAppearanceConfig = this.appearance;
                  next.wallpaperId = wp.id;
                  void this.saveAppearanceUpdate(next);
                });
              }, (wp: WallpaperPreset) => wp.id + '_' + this.appearance.wallpaperId);
            }
            .width('100%');

            // 课表样式快捷切换
            Text('课表样式')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .width('100%');
            Row({ space: 8 }) {
              this.pillToggleBtn({
                label: '胶囊玻璃', active: this.appearance.timetableStyle === 'capsule', onTap: () => {
                  const next: GradAppearanceConfig = this.appearance;
                  next.timetableStyle = 'capsule';
                  void this.saveAppearanceUpdate(next);
                }
              });
              this.pillToggleBtn({
                label: '经典网格', active: this.appearance.timetableStyle === 'classic', onTap: () => {
                  const next: GradAppearanceConfig = this.appearance;
                  next.timetableStyle = 'classic';
                  void this.saveAppearanceUpdate(next);
                }
              });
            }
            .width('100%');

            // 课程配色快捷切换
            Row({ space: 8 }) {
              this.pillToggleBtn({
                label: '柔和玻璃色', active: this.appearance.paletteStyle === 'pastel', onTap: () => {
                  const next: GradAppearanceConfig = this.appearance;
                  next.paletteStyle = 'pastel';
                  void this.saveAppearanceUpdate(next);
                }
              });
              this.pillToggleBtn({
                label: '饱和玻璃色', active: this.appearance.paletteStyle === 'vivid', onTap: () => {
                  const next: GradAppearanceConfig = this.appearance;
                  next.paletteStyle = 'vivid';
                  void this.saveAppearanceUpdate(next);
                }
              });
            }
            .width('100%');
          }
          .width('100%')
          .padding(14)
          .glassCard()
          .borderRadius(20);

          // 课表四通道同步与备份
          Column() {
            this.actionRow({
              title: this.calendarSyncing ? '正在同步到手机日历…' : '同步当前课表到手机系统日历',
              subtitle: '写入鸿蒙系统日历并设置课前 15 分钟提醒', divider: false, onTap: () => {
                void this.syncToSystemCalendar();
              }
            });
            this.actionRow({
              title: '导出标准 ICS 日历文本', subtitle: '复制到剪贴板，可导入任意日历应用', divider: true, onTap: () => {
                this.copyIcsToClipboard();
              }
            });
            this.actionRow({
              title: '导入 ICS 课表文本', subtitle: '粘贴标准 .ics 日历文本一键生成课表', divider: true, onTap: () => {
                this.openImportModal('ics');
              }
            });
            this.actionRow({
              title: '导出安全 JSON 备份', subtitle: '备份全部课表/待办/考试/外观（不含账号凭据）', divider: true, onTap: () => {
                void this.exportSafeJsonBackup();
              }
            });
            this.actionRow({
              title: '从 JSON 备份恢复数据', subtitle: '粘贴此前导出的 JSON 备份文本一键还原', divider: true, onTap: () => {
                this.openImportModal('json');
              }
            });
            this.actionRow({
              title: '调整当前课表开学日期',
              subtitle: this.activeTimetable !== undefined ?
                '当前第一周周一：' + GradTimeUtils.formatFullDateCn(this.activeTimetable.startTimeMs) : '暂无课表',
              divider: true,
              onTap: () => {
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
              }
            });
          }
          .width('100%')
          .glassCard()
          .borderRadius(20);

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
                .glassCard()
                .borderRadius(18);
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
              .glassCard()
              .borderRadius(20);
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
              this.actionRow({
                title: '隐私政策与用户协议', subtitle: '查看数据保护说明、撤回同意与清除数据', divider: false, onTap: () => {
                  this.openPage('pages/PrivacyPolicyPage', { 'tab': 'privacy' });
                }
              });
              this.actionRow({
                title: '关于工大研助手', subtitle: 'v1.3.0 · 非官方声明、联系开发者与备案信息', divider: true, onTap: () => {
                  this.openPage('pages/AboutPage');
                }
              });
            }
            .width('100%')
            .glassCard()
            .borderRadius(20);

            if (this.session !== undefined && this.session.isLoggedIn()) {
              Button(this.session.demoMode ? '退出本地示例模式' : '退出当前教务登录')
                .width('100%')
                .height(42)
                .fontSize(14)
                .fontColor(GradTheme.DANGER)
                .backgroundColor(GradTheme.DANGER_BG)
                .borderRadius(14)
                .onClick(() => { void this.logout(); });
            }
          }
          .width('100%');

          Blank().height(this.bottomReserve());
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
  private pillToggleBtn(p: PillParams) {
    Text(p.label)
      .fontSize(12.5)
      .fontWeight(p.active ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(p.active ? Color.White : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(34)
      .layoutWeight(1)
      .borderRadius(17)
      .backgroundColor(p.active ? GradTheme.PRIMARY : GradTheme.GLASS_INNER)
      .border({ width: 0.8, color: p.active ? '#66FFFFFF' : '#99FFFFFF' })
      .animation({ duration: 180, curve: Curve.FastOutSlowIn })
      .onClick(p.onTap);
  }

  @Builder
  private actionRow(p: ActionRowParams) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(p.title)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT);
        Text(p.subtitle)
          .fontSize(11.5)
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
    .border(p.divider ? { width: { top: 1 }, color: '#4DFFFFFF' } : { width: 0 })
    .onClick(p.onTap);
  }

  // ==================== 课程详情 Pro Sheet（进度环 + 上下课天气 + 教学楼导航） ====================

  @Builder
  private courseDetailSheet() {
    if (this.selectedCourse !== undefined) {
      this.courseDetailContent(this.selectedCourse as GradCourse);
    }
  }

  @Builder
  private courseDetailContent(course: GradCourse) {
      Column({ space: 14 }) {
        // 顶部：课程标题 + 节次时间 + 右侧环形课程进度
        Row({ space: 12 }) {
          Column({ space: 4 }) {
            Text(course.name)
              .fontSize(19)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text('第 ' + this.viewingWeek.toString() + ' 周 · 第 ' +
              course.beginSection.toString() + '-' + course.endSection().toString() + ' 节')
              .fontSize(12.5)
              .fontColor(GradTheme.TEXT_SECONDARY);
            Text(this.periods[Math.max(0, course.beginSection - 1)].startLabel() + ' - ' +
              this.periods[Math.min(11, course.endSection() - 1)].endLabel() + ' · ' +
              WEEKDAY_FULL[course.dayOfWeek - 1])
              .fontSize(12)
              .fontColor(GradTheme.TEXT_MUTED);
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start);

          // 课程进度环
          Column({ space: 3 }) {
            Stack() {
              Progress({
                value: this.selectedCourseProgress.current,
                total: Math.max(1, this.selectedCourseProgress.total),
                type: ProgressType.Ring
              })
                .width(52)
                .height(52)
                .color(GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed).accent)
                .style({ strokeWidth: 5 });
              Text(this.selectedCourseProgress.label)
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT);
            }
            .width(52)
            .height(52);
            Text('课程进度')
              .fontSize(10)
              .fontColor(GradTheme.TEXT_MUTED);
          }
          .alignItems(HorizontalAlign.Center);
        }
        .width('100%');

        // 4 个圆形信息徽章（教师 / 教室导航 / 周次 / 性质）
        Row({ space: 8 }) {
          this.detailBadge(
            course.teacher ? course.teacher.substring(0, 1) : '师',
            course.teacher || '教师待定',
            '#9333EA', () => {}
          );
          this.detailBadge(
            course.classroom ? course.classroom.substring(0, 1) : '室',
            course.classroom || '教室待定',
            '#2563EB', () => {
              if (course.classroom.length > 0) {
                void this.navigateToClassroom(course.classroom);
              }
            }
          );
          this.detailBadge(
            '周',
            course.weeksText() || '全学期',
            '#0F766E', () => {}
          );
          this.detailBadge(
            '色',
            '换个配色',
            '#EA580C', () => {
              void this.cycleCourseColor(course);
            }
          );
        }
        .width('100%');

        // 「这节课的天气」上下课双时段预报卡片
        Column({ space: 8 }) {
          Row() {
            Text('这节课的天气')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .layoutWeight(1);
            Text('哈尔滨校区')
              .fontSize(11)
              .fontColor(GradTheme.TEXT_MUTED);
          }
          .width('100%');

          if (this.selectedCourseWeather.available) {
            Row({ space: 10 }) {
              // 上课时间段
              Column({ space: 4 }) {
                Text('上课 ' + this.selectedCourseWeather.startHourLabel)
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_SECONDARY);
                Text(this.selectedCourseWeather.startTempText)
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text(this.selectedCourseWeather.startDesc + ' · ' + this.selectedCourseWeather.startUvText)
                  .fontSize(10.5)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .maxLines(1);
              }
              .layoutWeight(1)
              .padding(10)
              .borderRadius(14)
              .backgroundColor('#B8FFFFFF')
              .alignItems(HorizontalAlign.Center);

              // 下课时间段
              Column({ space: 4 }) {
                Text('下课 ' + this.selectedCourseWeather.endHourLabel)
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_SECONDARY);
                Text(this.selectedCourseWeather.endTempText)
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text(this.selectedCourseWeather.endDesc + ' · ' + this.selectedCourseWeather.endPrecipText)
                  .fontSize(10.5)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .maxLines(1);
              }
              .layoutWeight(1)
              .padding(10)
              .borderRadius(14)
              .backgroundColor('#B8FFFFFF')
              .alignItems(HorizontalAlign.Center);
            }
            .width('100%');

            if (this.selectedCourseWeather.advice.length > 0) {
              Text('💡 ' + this.selectedCourseWeather.advice)
                .fontSize(11.5)
                .fontColor(GradTheme.PRIMARY)
                .width('100%');
            }
          } else {
            Text('正在获取哈尔滨校区逐小时天气…（点击重试）')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_MUTED)
              .onClick(() => {
                void this.refreshWeather(true);
              });
          }
        }
        .width('100%')
        .padding(12)
        .borderRadius(16)
        .backgroundColor('#EEF4FF');

        // 一键教学楼地图导航条
        if (this.selectedCourseBuilding !== undefined) {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text('📍 ' + this.selectedCourseBuilding.name + ' · ' + this.selectedCourseBuilding.campus)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.PRIMARY);
              Text(this.selectedCourseBuilding.category + ' · 一键唤起地图步行导航')
                .fontSize(11)
                .fontColor(GradTheme.TEXT_SECONDARY);
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start);

            Text('去导航 >')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.PRIMARY);
          }
          .width('100%')
          .padding(12)
          .borderRadius(14)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .onClick(() => {
            void this.navigateToClassroom(course.classroom);
          });
        }

        // 底部操作栏：删除 / 编辑 / 关闭
        Row({ space: 8 }) {
          Button('删除')
            .layoutWeight(1)
            .height(40)
            .fontSize(13.5)
            .fontColor(GradTheme.DANGER)
            .backgroundColor(GradTheme.DANGER_BG)
            .borderRadius(12)
            .onClick(() => {
              void this.deleteCourse(course.id);
            });
          Button('编辑')
            .layoutWeight(1)
            .height(40)
            .fontSize(13.5)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(12)
            .onClick(() => {
              this.openAddCourseModal(course);
            });
          Button('关闭')
            .layoutWeight(1)
            .height(40)
            .fontSize(13.5)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(12)
            .onClick(() => {
              this.selectedCourse = undefined;
            });
        }
        .width('100%');
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 26 })
      .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private detailBadge(circleText: string, label: string, bg: string, onTap: () => void) {
    Column({ space: 5 }) {
      Stack() {
        Text(circleText)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White);
      }
      .width(44)
      .height(44)
      .borderRadius(22)
      .backgroundColor(bg);
      Text(label)
        .fontSize(10.5)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .onClick(onTap);
  }

  // ==================== 课表显示设置 & 分享图浮层 ====================

  @Builder
  private timetableSettingsSheet() {
      Column({ space: 12 }) {
        Text('课表显示与分享')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);

        Button('📸 生成当周课表分享图')
          .width('100%')
          .height(42)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY)
          .borderRadius(12)
          .onClick(() => {
            void this.captureTimetableSnapshot();
          });

        Text('课表样式')
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Row({ space: 8 }) {
          this.pillToggleBtn({
            label: '胶囊玻璃',
            active: this.appearance.timetableStyle === 'capsule',
            onTap: () => {
              const next: GradAppearanceConfig = this.appearance;
              next.timetableStyle = 'capsule';
              void this.saveAppearanceUpdate(next);
            }
          });
          this.pillToggleBtn({
            label: '经典网格',
            active: this.appearance.timetableStyle === 'classic',
            onTap: () => {
              const next: GradAppearanceConfig = this.appearance;
              next.timetableStyle = 'classic';
              void this.saveAppearanceUpdate(next);
            }
          });
        }
        .width('100%');

        Text('课程块颜色')
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Row({ space: 8 }) {
          this.pillToggleBtn({
            label: '柔和玻璃色',
            active: this.appearance.paletteStyle === 'pastel',
            onTap: () => {
              const next: GradAppearanceConfig = this.appearance;
              next.paletteStyle = 'pastel';
              void this.saveAppearanceUpdate(next);
            }
          });
          this.pillToggleBtn({
            label: '鲜艳饱和色',
            active: this.appearance.paletteStyle === 'vivid',
            onTap: () => {
              const next: GradAppearanceConfig = this.appearance;
              next.paletteStyle = 'vivid';
              void this.saveAppearanceUpdate(next);
            }
          });
        }
        .width('100%');

        this.settingToggleRow({
          label: '显示上课地点',
          checked: this.appearance.showRoom,
          onChange: (v: boolean) => {
            const next: GradAppearanceConfig = this.appearance;
            next.showRoom = v;
            void this.saveAppearanceUpdate(next);
          }
        });
        this.settingToggleRow({
          label: '显示任课教师',
          checked: this.appearance.showTeacher,
          onChange: (v: boolean) => {
            const next: GradAppearanceConfig = this.appearance;
            next.showTeacher = v;
            void this.saveAppearanceUpdate(next);
          }
        });
        this.settingToggleRow({
          label: '已结束课程浅色显示',
          checked: this.appearance.fadePastCourses,
          onChange: (v: boolean) => {
            const next: GradAppearanceConfig = this.appearance;
            next.fadePastCourses = v;
            void this.saveAppearanceUpdate(next);
          }
        });

        Row({ space: 8 }) {
          Button('换一批课程配色')
            .layoutWeight(1)
            .height(38)
            .fontSize(13)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(10)
            .onClick(() => {
              const next: GradAppearanceConfig = this.appearance;
              next.colorSeed = (next.colorSeed + 1) % 10;
              void this.saveAppearanceUpdate(next);
            });
          Button('完成')
            .layoutWeight(1)
            .height(38)
            .fontSize(13)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(10)
            .onClick(() => {
              this.showTimetableSettings = false;
            });
        }
        .width('100%');
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 26 })
      .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private settingToggleRow(p: ToggleRowParams) {
    Row() {
      Text(p.label)
        .fontSize(14)
        .fontColor(GradTheme.TEXT)
        .layoutWeight(1);
      Toggle({ type: ToggleType.Switch, isOn: p.checked })
        .selectedColor(GradTheme.PRIMARY)
        .onChange(p.onChange);
    }
    .width('100%');
  }

  @Builder
  private snapshotPreviewOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#B3000000')
        .onClick(() => {
          this.showSnapshotPreview = false;
        });

      Column({ space: 12 }) {
        Text('第 ' + this.viewingWeek.toString() + ' 周课表预览图')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);

        if (this.timetableSnapshot !== undefined) {
          Image(this.timetableSnapshot)
            .width('100%')
            .height(440)
            .objectFit(ImageFit.Contain)
            .borderRadius(14)
            .backgroundColor(this.currentWallpaper().midColor);
        }

        Text('提示：可直接系统截屏保存纯净周课表，或一键复制纯文本课表发给同学（零额外相册权限申请）。')
          .fontSize(11)
          .fontColor(GradTheme.TEXT_SECONDARY);

        Row({ space: 10 }) {
          Button('复制本周文本')
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(12)
            .onClick(() => {
              this.copyWeeklyScheduleText();
            });
          Button('关闭')
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(12)
            .onClick(() => {
              this.showSnapshotPreview = false;
            });
        }
        .width('100%');
      }
      .width('90%')
      .padding(16)
      .glassSheet()
      .borderRadius(20);
    }
    .width('100%')
    .height('100%');
  }

  // ==================== ICS / JSON 安全导入浮层 ====================

  @Builder
  private importTextSheet() {
      Column({ space: 10 }) {
        Text(this.importModalMode === 'ics' ? '导入标准 ICS 课表文本' : '从安全 JSON 备份恢复')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
        Text(this.importModalMode === 'ics' ?
          '支持粘贴任意标准 VCALENDAR / VEVENT 格式文本，自动识别课程、教室与周次。' :
          '粘贴此前通过「导出安全 JSON 备份」生成的文本，即可恢复课表、待办、考试与主题。')
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY);

        TextArea({
          placeholder: this.importModalMode === 'ics' ? '在此粘贴 BEGIN:VCALENDAR ... END:VCALENDAR' : '在此粘贴 JSON 备份文本',
          text: this.importTextContent
        })
          .height(160)
          .fontSize(12)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(12)
          .onChange((v: string) => {
            this.importTextContent = v;
          });

        Row({ space: 8 }) {
          PasteButton({ text: PasteDescription.PASTE })
            .height(36)
            .fontSize(12.5)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(10)
            .onClick((event: ClickEvent, result: PasteButtonOnClickResult) => {
              if (result === PasteButtonOnClickResult.SUCCESS) {
                this.pasteIntoImportModal();
              } else {
                this.getUIContext().getPromptAction().showToast({ message: '请长按输入框手动粘贴' });
              }
            });
          Blank().layoutWeight(1);
          Button('取消')
            .height(36)
            .fontSize(12.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(10)
            .onClick(() => { this.showImportTextModal = false; });
          Button('确认导入')
            .height(36)
            .fontSize(12.5)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(10)
            .onClick(() => { void this.confirmImportText(); });
        }
        .width('100%');
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 26 })
      .alignItems(HorizontalAlign.Start);
  }

  // ==================== 手动添加 / 编辑课程弹窗 ====================

  @Builder
  private addCourseSheet() {
      Column({ space: 10 }) {
        Text(this.editingCourseId.length > 0 ? '编辑课程 / 组会' : '手动添加课程 / 组会')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
        TextInput({ placeholder: '课程名称（如：课题组周会 / 矩阵分析）', text: this.addCourseName })
          .onChange((v: string) => { this.addCourseName = v; })
          .height(40)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);
        Row({ space: 8 }) {
          TextInput({ placeholder: '地点（如：正心212）', text: this.addCourseRoom })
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
          Button(this.editingCourseId.length > 0 ? '保存修改' : '添加')
            .layoutWeight(1)
            .height(40)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(10)
            .onClick(() => { void this.saveManualCourse(); });
        }
        .width('100%');
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 26 })
      .alignItems(HorizontalAlign.Start);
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
      .glassSheet()
      .borderRadius(18)
      .alignItems(HorizontalAlign.Start);
    }
    .width('100%')
    .height('100%');
  }
}
