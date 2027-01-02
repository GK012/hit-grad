/**
 * Home.ets — 工大研助手 v1.3.0（哈工大本部研究生专属客户端）主界面。
 *
 * v1.3.0 核心升级：
 *  1. 弥散渐变墙纸 + 悬浮毛玻璃胶囊底栏 + 「胶囊玻璃 / 经典网格」双课表风格 + 当周课表分享图；
 *  2. 课程详情 Sheet Pro：课程进度环、哈尔滨本部上下课双时段天气（Open-Meteo）、静态教学楼坐标一键地图导航、课程编辑与改色；
 *  3. Bento Grid 研究生工作台：学分与 GPA 环、考试倒计时、待办与成绩概览、空教室楼栋快捷直达、课表四通道备份（系统日历 / ICS 导入导出 / JSON 安全备份恢复）；
 *  4. 首页与工作台直达「✨ AI / 本地一句话智能速记」（支持粘贴导师/教务通知自动建考试与科研待办）。
 */
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { curves, uiMaterial } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { webview } from '@kit.ArkWeb';
import { ComplianceConfig, ComplianceContent } from '../common/compliance/ComplianceContent';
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
  GradTimetable,
  TimetableHistoryEntry
} from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import {
  CapsuleColorStyle,
  CourseProgressInfo,
  DATA_REVISION_KEY,
  FloatingTabsModifier,
  GradTheme,
  NAV_BAR_KEY,
  SafeSystemMaterialModifier,
  STATUS_BAR_KEY,
  SYSTEM_DARK_KEY,
  WIDGET_TARGET_TAB_KEY,
  WINDOW_WIDTH_VP_KEY
} from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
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
import { CardSnapshot, createDemoCardSnapshot } from '../feature/card/BenbuCardService';
import { MarketAiConfig, MarketIntelItem } from '../common/model/MarketModels';
import {
  BaseOption,
  ENTERPRISE_CITY_KEYS,
  ENTERPRISE_CITY_LABELS,
  GRAD_BASE_OPTIONS,
  GRAD_TRACK_OPTIONS,
  GradBaseId,
  GradProfileConfig,
  GradTrackId,
  HIT_CWC_URL,
  ResearchHeroSummary,
  ResearchHubHelper,
  ResearchHubState,
  TrackOption
} from '../feature/research/ResearchHubModels';
import {
  BuildingCourseAlert,
  CampusLinkEngine,
  UnifiedDeadlineItem
} from '../feature/campus/CampusLinkEngine';
import { RainSyncReport } from '../feature/campus/RainClassroomService';
import { WidgetBridge } from '../widget/WidgetBridge';
import { MarketIntelTab } from '../components/MarketIntelTab';
import { LiquidTabBar, LiquidTabDef } from '../components/LiquidTabBar';
import { OnboardingSheet } from '../components/OnboardingSheet';
import { SpotlightSheet } from '../components/SpotlightSheet';
import { ShuttleAndRoomsSheet } from '../components/ShuttleAndRoomsSheet';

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
  icon: Resource;
  value: string;
  title: string;
  sub: string;
  tint: ResourceColor;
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
  activeIcon: Resource;
  label: string;
}
const QUICK_BUILDINGS: string[] = ['正心楼', '诚意楼', '致知楼', '格物楼'];
const WEEK_PRESETS: string[] = ['1-16', '1-8', '9-16', '1,3,5,7,9,11,13,15', '2,4,6,8,10,12,14,16'];
const WEEK_PRESET_LABELS: string[] = ['1-16周', '前8周', '后8周', '单周', '双周'];
const PERSONAL_SCHEDULE_PRESETS: string[] = ['课题组周会', '实验排班', '学术报告', '自习'];
const HOME_TAB_DEFS: LiquidTabDef[] = [
  { icon: $r('sys.symbol.sun_max'), activeIcon: $r('sys.symbol.sun_max_fill'), label: '今日' },
  { icon: $r('sys.symbol.calendar'), activeIcon: $r('sys.symbol.calendar_badge_clock'), label: '课表' },
  { icon: $r('sys.symbol.magnifyingglass'), activeIcon: $r('sys.symbol.magnifyingglass'), label: '校内' },
  { icon: $r('sys.symbol.graduationcap'), activeIcon: $r('sys.symbol.graduationcap_fill'), label: '工作台' },
  { icon: $r('sys.symbol.person'), activeIcon: $r('sys.symbol.person_crop_circle_fill'), label: '我的' }
];

@Entry
@Component
struct Home {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(DATA_REVISION_KEY) @Watch('onDataChanged') dataRevision: number = 0;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;
  @StorageProp(WINDOW_WIDTH_VP_KEY) windowWidthVp: number = 390;
  @StorageProp(WIDGET_TARGET_TAB_KEY) @Watch('onWidgetTabTarget') widgetTargetTab: number = -1;

  @State currentTab: number = 0;
  @State marketItems: MarketIntelItem[] = [];
  @State rainReport: RainSyncReport | undefined = undefined;
  @State buildingAlerts: BuildingCourseAlert[] = [];
  @State unifiedDdls: UnifiedDeadlineItem[] = [];
  @State showOnboarding: boolean = false;
  @State showSpotlight: boolean = false;
  @State showShuttle: boolean = false;
  @State session: GradSession | undefined = undefined;
  @State timetables: GradTimetable[] = [];
  @State activeTimetable: GradTimetable | undefined = undefined;
  @State viewingWeek: number = 1;
  @State todaySlots: TodayCourseSlot[] = [];
  @State tasks: GradTaskItem[] = [];
  @State exams: GradExamItem[] = [];
  @State gradeSummary: GradGradeSummary = new GradGradeSummary();
  @State cardSnapshot: CardSnapshot | undefined = undefined;
  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State profile: GradProfileConfig = new GradProfileConfig();
  @State researchHub: ResearchHubState = new ResearchHubState();
  @State researchHero: ResearchHeroSummary = new ResearchHeroSummary();
  @State campusWeather: CampusWeatherForecast | undefined = undefined;
  @State nowMs: number = Date.now();
  @State calendarSyncing: boolean = false;
  @State privacyLoaded: boolean = false;
  @State privacyAccepted: boolean = false;

  // 课表交互状态：快速选周 Sheet & 晚间课程滚动提示（仅在内容真实超出可视区时显示）
  @State showWeekPicker: boolean = false;
  @State timetableScrolledBottom: boolean = false;
  @State timetableScrollViewportH: number = 0;
  @State showNicknameEditor: boolean = false;
  @State nicknameDraft: string = '';
  @State showAdvisorEditor: boolean = false;
  @State customBaseDraft: string = '';
  @State schoolAdvisorDraft: string = '';
  @State enterpriseAdvisorDraft: string = '';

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

  // 课表视图设置、历史版本回滚 & 当周课表分享图浮层
  @State showTimetableSettings: boolean = false;
  @State showTimetableHistory: boolean = false;
  @State timetableHistory: TimetableHistoryEntry[] = [];
  @State timetableSnapshot: image.PixelMap | undefined = undefined;
  @State showSnapshotPreview: boolean = false;

  // 课表 ICS 导入 / JSON 安全恢复弹窗
  @State showImportTextModal: boolean = false;
  @State importModalMode: string = 'ics'; // 'ics' | 'json'
  @State importTextContent: string = '';

  private periods: BellPeriod[] = defaultBenbuGradSchedule();
  private clockTimer: number = -1;
  private tabsCtrl: TabsController = new TabsController();
  private weekSwiperCtrl: SwiperController = new SwiperController();
  private weekScrollers: Map<number, Scroller> = new Map<number, Scroller>();

  private scrollerForWeek(weekNum: number): Scroller {
    let sc: Scroller | undefined = this.weekScrollers.get(weekNum);
    if (sc === undefined) {
      sc = new Scroller();
      this.weekScrollers.set(weekNum, sc);
    }
    return sc;
  }

  private hasEveningCoursesInWeek(weekNum: number): boolean {
    if (this.activeTimetable === undefined) {
      return false;
    }
    return this.activeTimetable.courses.some((c: GradCourse): boolean =>
      c.weeks.indexOf(weekNum) >= 0 && c.endSection() >= 9
    );
  }

  private shouldShowEveningHint(weekNum: number): boolean {
    if (!this.hasEveningCoursesInWeek(weekNum) || this.timetableScrolledBottom) {
      return false;
    }
    const contentH: number = this.periods.length * PERIOD_ROW_HEIGHT + this.bottomReserve();
    return this.timetableScrollViewportH > 0 && contentH > this.timetableScrollViewportH + 64;
  }

  private scrollCurrentWeekToEvening(): void {
    GradHaptics.tick();
    const sc: Scroller = this.scrollerForWeek(this.viewingWeek);
    try {
      sc.scrollEdge(Edge.Bottom);
    } catch (_) {
    }
    this.timetableScrolledBottom = true;
  }

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.appearance.themeMode, this.systemIsDark);
  }

  /** 切换应用级外观模式：支持跟随系统 / 白天 / 夜间 */
  private applyThemeMode(mode: string): void {
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const targetMode: ConfigurationConstant.ColorMode = mode === 'dark'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : (mode === 'system'
          ? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
          : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      ctx.getApplicationContext().setColorMode(targetMode);
    } catch (_) {
    }
  }

  /** 鸿蒙 API 26 原生沉浸光感液态玻璃材质：兼容 API 23~26 安全降级 */
  private immersiveMaterial(thick: boolean, interactive: boolean): uiMaterial.ImmersiveMaterial | undefined {
    return GradTheme.safeImmersiveMaterial(
      thick,
      interactive,
      this.isDarkTheme(),
      this.appearance.liquidGlass
    );
  }

  private maxTimetableWeeks(): number {
    return Math.max(18, Math.min(28, this.activeTimetable?.totalWeeks ?? 20));
  }

  private weekNumbers(): number[] {
    const total: number = this.maxTimetableWeeks();
    const arr: number[] = [];
    for (let i: number = 1; i <= total; i++) {
      arr.push(i);
    }
    return arr;
  }

  /** 跳转到指定教学周（由原生 Swiper 物理曲线丝滑切换并触发轻触感反馈） */
  private jumpToWeek(targetWeek: number, animated: boolean = true): void {
    const maxW: number = this.maxTimetableWeeks();
    const clamped: number = Math.max(1, Math.min(maxW, targetWeek));
    if (clamped === this.viewingWeek) {
      return;
    }
    this.viewingWeek = clamped;
    GradHaptics.tick();
    try {
      this.weekSwiperCtrl.changeIndex(clamped - 1, animated);
    } catch (_) {
    }
  }

  /** 按步长切换教学周 */
  private switchViewingWeek(delta: number): void {
    this.jumpToWeek(this.viewingWeek + delta, true);
  }

  /**
   * Apple HIG 双层规范：内容层卡片使用纯净实色分层表面 + 细腻 0.6px 边框 + 轻柔阴影，
   * 杜绝在内容卡片上堆叠 Liquid Glass 造成层次混乱与文字可读性下降；
   * 液态玻璃与 ImmersiveMaterial 专注保留给悬浮功能层（底栏、半模态、浮动胶囊）。
   */
  @Styles
  glassCard() {
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .shadow({ radius: 12, color: this.isDarkTheme() ? '#26000000' : '#0A0F172A', offsetX: 0, offsetY: 3 })
  }

  /** 卡片内部的二级信息块（纯净实色分层，避免玻璃叠玻璃） */
  @Styles
  glassInner() {
    .backgroundColor(GradTheme.SURFACE_ALT)
    .border({ width: 0.5, color: GradTheme.DIVIDER })
  }

  /** 浮层 / 弹层内的厚液态玻璃卡片 */
  @Styles
  glassSheet() {
    .backgroundColor(this.appearance.liquidGlass ? Color.Transparent : GradTheme.SURFACE)
    .backgroundEffect(this.appearance.liquidGlass ? {
      radius: 44,
      saturation: 1.5,
      brightness: this.isDarkTheme() ? 0.94 : 1.04,
      color: this.isDarkTheme() ? GradTheme.GLASS_SHEET_TINT_DARK : GradTheme.GLASS_SHEET_TINT
    } : undefined)
    .border({
      width: 0.8,
      color: this.appearance.liquidGlass
        ? (this.isDarkTheme() ? GradTheme.GLASS_EDGE_TOP_DARK : GradTheme.GLASS_EDGE_TOP)
        : GradTheme.DIVIDER
    })
    .shadow({ radius: 24, color: '#28000000', offsetX: 0, offsetY: 8 })
  }

  private isWideScreen(): boolean {
    return this.windowWidthVp >= 600;
  }

  private bottomReserve(): number {
    return this.isWideScreen() ? 24 : (NAV_BAR_HEIGHT + Math.max(10, this.navBarInset) + 16);
  }

  onWidgetTabTarget(): void {
    if (this.widgetTargetTab >= 0 && this.widgetTargetTab <= 4) {
      const target: number = this.widgetTargetTab;
      AppStorage.setOrCreate(WIDGET_TARGET_TAB_KEY, -1);
      this.currentTab = target;
      try {
        this.tabsCtrl.changeIndex(target);
      } catch (_) {
      }
    }
  }

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.privacyAccepted = await GradStorage.getInstance().hasAcceptedPrivacy();
    this.privacyLoaded = true;
    await this.reloadAll(true);
    this.applyThemeMode(this.appearance.themeMode);
    this.onWidgetTabTarget();
    // 严格遵守应用市场隐私合规：未同意隐私政策前绝不发起任何网络请求
    if (this.privacyAccepted) {
      void this.refreshWeather(false);
      if (!this.profile.configured && !(this.session !== undefined && this.session.isLoggedIn())) {
        this.showOnboarding = true;
      }
    }
    this.clockTimer = setInterval(() => {
      this.nowMs = Date.now();
      this.todaySlots = GradTimeUtils.todaySlots(this.activeTimetable, this.nowMs);
    }, 30000);
  }

  private async refreshWeather(force: boolean): Promise<void> {
    const demo: boolean = this.session?.demoMode === true;
    const cityKey: string = ResearchHubHelper.effectiveWeatherCityKey(this.profile);
    const forecast: CampusWeatherForecast | undefined = await HitWeatherService.fetchCityWeather(cityKey, demo, force);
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
    if (!this.profile.configured && !(this.session !== undefined && this.session.isLoggedIn())) {
      this.showOnboarding = true;
    }
  }

  private async applyOnboardingProfile(track: GradTrackId, baseId: GradBaseId): Promise<void> {
    const next: GradProfileConfig = new GradProfileConfig();
    next.track = track;
    next.baseId = baseId;
    next.enterpriseCityKey = this.profile.enterpriseCityKey;
    next.customBaseName = this.profile.customBaseName;
    next.schoolAdvisor = this.profile.schoolAdvisor;
    next.enterpriseAdvisor = this.profile.enterpriseAdvisor;
    next.configured = true;
    await this.saveProfileUpdate(next, true);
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
    const existingHub: ResearchHubState = await store.loadResearchHub(this.profile.track);
    if (existingHub.talks.length === 0 && existingHub.outputs.length === 0) {
      await store.saveResearchHub(ResearchHubHelper.createDemoHubState(
        ResearchHubHelper.isPhdOrSpecial(this.profile.track) ? this.profile.track : 'phd_nsee'
      ));
    }
    await this.reloadAll(true);
    await this.refreshWeather(true);
    this.currentTab = 1;
    this.getUIContext().getPromptAction().showToast({ message: '已载入本地示例数据，可完整体验全部功能' });
  }

  onPageShow(): void {
    void this.reloadAll(false);
  }

  private releaseTimetableSnapshot(): void {
    if (this.timetableSnapshot !== undefined) {
      try {
        this.timetableSnapshot.release();
      } catch (_) {
      }
      this.timetableSnapshot = undefined;
    }
  }

  aboutToDisappear(): void {
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
      this.clockTimer = -1;
    }
    this.releaseTimetableSnapshot();
  }

  private reloadTimer: number = -1;

  private onDataChanged(): void {
    // 合并高频存储写入触发的重载风暴，避免连续 5~7 次并发读取覆盖输入框草稿
    if (this.reloadTimer !== -1) {
      clearTimeout(this.reloadTimer);
    }
    this.reloadTimer = setTimeout(() => {
      this.reloadTimer = -1;
      void this.reloadAll(false);
    }, 80);
  }

  private async reloadAll(resetWeek: boolean): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    this.session = await store.loadSession();
    this.timetables = await store.loadTimetables();
    this.timetableHistory = await store.loadTimetableHistory();
    const prevId: string = this.activeTimetable?.id ?? '';
    this.activeTimetable = await store.loadActiveTimetable();
    this.tasks = await store.loadTasks();
    const rawExams: GradExamItem[] = await store.loadExams();
    const nowStart: number = new Date().setHours(0, 0, 0, 0);
    this.exams = rawExams.slice().sort((a: GradExamItem, b: GradExamItem): number => {
      const aPast: boolean = a.timestampMs > 0 && a.timestampMs < nowStart;
      const bPast: boolean = b.timestampMs > 0 && b.timestampMs < nowStart;
      if (aPast !== bPast) return aPast ? 1 : -1;
      return (a.timestampMs || 0) - (b.timestampMs || 0);
    });
    this.appearance = await store.loadAppearance();
    if (!this.showNicknameEditor) {
      this.nicknameDraft = this.appearance.nickname;
    }
    this.profile = await store.loadProfile();
    if (!this.showAdvisorEditor) {
      this.customBaseDraft = this.profile.customBaseName;
      this.schoolAdvisorDraft = this.profile.schoolAdvisor;
      this.enterpriseAdvisorDraft = this.profile.enterpriseAdvisor;
    }
    this.researchHub = await store.loadResearchHub(this.profile.track);
    const gradesCache: GradGradeResult | undefined = await store.loadGradesCache();
    this.gradeSummary = gradesCache !== undefined ?
      GradEasService.computeGradeSummary(gradesCache.items) : new GradGradeSummary();
    this.cardSnapshot = this.session?.demoMode === true ?
      createDemoCardSnapshot(Date.now()) : await store.loadCardSnapshot();
    this.marketItems = await store.loadMarketItems();
    this.rainReport = await store.loadRainReport();
    this.nowMs = Date.now();
    this.todaySlots = GradTimeUtils.todaySlots(this.activeTimetable, this.nowMs);
    this.researchHero = ResearchHubHelper.buildHeroSummary(this.researchHub, this.profile, this.nowMs);
    const todayCoursesRaw: GradCourse[] = this.todaySlots.map((s: TodayCourseSlot): GradCourse => s.course);
    this.buildingAlerts = CampusLinkEngine.matchBuildingAlerts(
      todayCoursesRaw.length > 0 ? todayCoursesRaw : (this.activeTimetable?.courses ?? []),
      this.marketItems,
      this.nowMs
    );
    this.unifiedDdls = CampusLinkEngine.collectUnifiedDeadlines(
      this.exams,
      this.tasks,
      this.rainReport,
      this.researchHub,
      this.nowMs,
      30
    );
    try {
      const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
      void WidgetBridge.syncFromStorage(ctx);
    } catch (_) {
    }
    if (resetWeek || (this.activeTimetable !== undefined && this.activeTimetable.id !== prevId)) {
      const curW: number = GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs);
      const targetW: number = Math.max(1, Math.min(this.maxTimetableWeeks(), curW));
      this.viewingWeek = targetW;
      try {
        this.weekSwiperCtrl.changeIndex(targetW - 1, false);
      } catch (_) {
      }
    }
  }

  private async saveAppearanceUpdate(next: GradAppearanceConfig): Promise<void> {
    const copy: GradAppearanceConfig = new GradAppearanceConfig();
    copy.themeMode = next.themeMode;
    copy.liquidGlass = next.liquidGlass;
    copy.timetableStyle = next.timetableStyle;
    copy.paletteStyle = next.paletteStyle;
    copy.showRoom = next.showRoom;
    copy.showTeacher = next.showTeacher;
    copy.fadePastCourses = next.fadePastCourses;
    copy.colorSeed = next.colorSeed;
    copy.creditGoal = next.creditGoal;
    copy.nickname = next.nickname;
    this.getUIContext().animateTo({ curve: GradTheme.springSmooth() }, () => {
      this.appearance = copy;
    });
    this.applyThemeMode(copy.themeMode);
    await GradStorage.getInstance().saveAppearance(copy);
  }

  /** 保存培养身份与常驻基地画像；可选一键同步学分目标、基地情报源、关键词雷达与对应培养模板。 */
  private async saveProfileUpdate(next: GradProfileConfig, syncEcosystem: boolean = false): Promise<void> {
    const copy: GradProfileConfig = new GradProfileConfig();
    copy.track = next.track;
    copy.baseId = next.baseId;
    copy.enterpriseCityKey = next.enterpriseCityKey;
    copy.customBaseName = next.customBaseName.trim();
    copy.talkTarget = next.talkTarget;
    copy.schoolAdvisor = next.schoolAdvisor.trim();
    copy.enterpriseAdvisor = next.enterpriseAdvisor.trim();
    copy.configured = true;
    this.profile = copy;
    const store: GradStorage = GradStorage.getInstance();
    await store.saveProfile(copy);

    if (syncEcosystem) {
      // 1. 同步推荐学分目标与学术报告目标
      const recCredit: number = ResearchHubHelper.recommendedCreditGoal(copy.track);
      const nextApp: GradAppearanceConfig = this.appearance;
      nextApp.creditGoal = recCredit;
      await this.saveAppearanceUpdate(nextApp);

      copy.talkTarget = ResearchHubHelper.recommendedTalkTarget(copy.track);
      this.profile = copy;
      await store.saveProfile(copy);

      // 2. 合并推荐官方源与关键词雷达（不清空用户已有订阅）
      const marketCfg: MarketAiConfig = await store.loadMarketConfig();
      const recSources: string[] = ResearchHubHelper.recommendedMarketSourceIds(copy);
      const srcSet: Set<string> = new Set<string>(marketCfg.enabledSourceIds);
      for (let i: number = 0; i < recSources.length; i++) {
        srcSet.add(recSources[i]);
      }
      marketCfg.enabledSourceIds = Array.from(srcSet.values());

      const recKw: string[] = ResearchHubHelper.recommendedRadarKeywords(copy);
      const kwSet: Set<string> = new Set<string>(marketCfg.watchKeywords);
      for (let i: number = 0; i < recKw.length; i++) {
        kwSet.add(recKw[i]);
      }
      marketCfg.watchKeywords = Array.from(kwSet.values());
      await store.saveMarketConfig(marketCfg);

      // 3. 若用户尚未勾选任何培养进度，自动对齐新培养类别时间轴模板
      const hasProgress: boolean = this.researchHub.milestones.some(
        (m): boolean => m.status !== 'todo' || m.targetDateYmd.length > 0
      );
      if (!hasProgress) {
        this.researchHub.milestones = ResearchHubHelper.createDefaultMilestones(copy.track);
        this.researchHub.initializedTrack = copy.track;
        await store.saveResearchHub(this.researchHub);
      }

      this.researchHero = ResearchHubHelper.buildHeroSummary(this.researchHub, copy, Date.now());
      void this.refreshWeather(true);
      this.getUIContext().getPromptAction().showToast({
        message: '已同步「' + ResearchHubHelper.profileBadgeText(copy) + '」学分目标(' + recCredit.toString() + ')、基地情报源与天气'
      });
    } else {
      this.researchHero = ResearchHubHelper.buildHeroSummary(this.researchHub, copy, Date.now());
      void this.refreshWeather(true);
    }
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

  private openAddCourseModal(courseToEdit?: GradCourse, prefillDay?: number, prefillBegin?: number,
    prefillCount?: number, prefillWeeks?: string): void {
    const wasDetailOpen: boolean = this.selectedCourse !== undefined;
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
      this.addCourseDay = prefillDay !== undefined ? prefillDay : GradTimeUtils.dayOfWeek(this.nowMs);
      this.addCourseBegin = prefillBegin !== undefined ? prefillBegin : 1;
      this.addCourseCount = prefillCount !== undefined ? prefillCount : 2;
      this.addCourseWeeks = prefillWeeks !== undefined ? prefillWeeks : '1-16';
    }
    this.selectedCourse = undefined;
    if (wasDetailOpen) {
      // 避开同帧 dismiss + present bindSheet 竞态，确保编辑弹层稳定拉起
      setTimeout(() => {
        this.showAddCourse = true;
      }, 120);
    } else {
      this.showAddCourse = true;
    }
  }

  /** 长按课表空白格快速建课/个人日程（自动计算连续可用空节数，不与已有课冲突）。 */
  private onLongPressEmptySlot(weekNum: number, day: number, section: number): void {
    GradHaptics.select();
    const dayCourses: GradCourse[] = this.coursesInWeekAt(weekNum, day);
    const occupied = (sec: number): boolean => dayCourses.some(
      (c: GradCourse): boolean => sec >= c.beginSection && sec <= c.endSection()
    );
    if (occupied(section)) return;
    let count: number = 1;
    if (section < 12 && !occupied(section + 1)) {
      count = 2;
    }
    this.openAddCourseModal(undefined, day, section, count, weekNum.toString());
  }

  private async restoreHistoryVersion(entry: TimetableHistoryEntry): Promise<void> {
    GradHaptics.select();
    const restored: GradTimetable | undefined = await GradStorage.getInstance().restoreTimetableHistory(entry.id);
    if (restored !== undefined) {
      this.showTimetableHistory = false;
      await this.reloadAll(true);
      this.getUIContext().getPromptAction().showToast({ message: '已恢复历史课表：' + restored.name });
    }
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
    await GradStorage.getInstance().upsertTimetable(this.activeTimetable, true, '调整课程配色前备份', false);
    await this.reloadAll(false);
    this.getUIContext().getPromptAction().showToast({ message: '已切换课程卡片配色' });
  }

  private async captureTimetableSnapshot(): Promise<void> {
    this.showTimetableSettings = false;
    try {
      const pm: image.PixelMap = await this.getUIContext().getComponentSnapshot().get('timetable_capture_root');
      this.releaseTimetableSnapshot();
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
      const dayCourses: GradCourse[] = this.coursesInWeekAt(this.viewingWeek, d)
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
    GradHaptics.select();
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
    await GradStorage.getInstance().upsertTimetable(tt, true,
      this.editingCourseId.length > 0 ? '编辑课程前自动备份' : '手动添课前自动备份', false);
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
      const seg: string = segs[i].replace(/周$/, '');
      const odd: boolean = seg.endsWith('单');
      const even: boolean = seg.endsWith('双');
      const clean: string = seg.replace(/[单双]$/, '');
      const m: RegExpExecArray | null = /^(\d{1,2})(?:-(\d{1,2}))?$/.exec(clean);
      if (m !== null) {
        const a: number = Number(m[1]);
        const b: number = m[2] !== undefined ? Number(m[2]) : a;
        for (let w: number = a; w <= b && w <= 30; w++) {
          if (w < 1) continue;
          if (odd && w % 2 === 0) continue;
          if (even && w % 2 !== 0) continue;
          set.add(w);
        }
      }
    }
    return Array.from(set.values()).sort((x: number, y: number): number => x - y);
  }

  private confirmDeleteCourse(course: GradCourse): void {
    GradHaptics.warning();
    this.getUIContext().showAlertDialog({
      title: '删除课程',
      message: '确定从当前课表中移除「' + course.name + '」吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '删除',
        fontColor: GradTheme.DANGER,
        action: () => {
          void this.deleteCourse(course.id);
        }
      }
    });
  }

  private confirmDeleteTimetable(tt: GradTimetable): void {
    GradHaptics.warning();
    this.getUIContext().showAlertDialog({
      title: '删除课表',
      message: '确定删除「' + tt.name + '」（含 ' + tt.courses.length.toString() + ' 门课程）吗？删除后无法恢复。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '确认删除',
        fontColor: GradTheme.DANGER,
        action: async () => {
          await GradStorage.getInstance().deleteTimetable(tt.id);
          await this.reloadAll(true);
          this.getUIContext().getPromptAction().showToast({ message: '已删除课表：' + tt.name });
        }
      }
    });
  }

  private async deleteCourse(courseId: string): Promise<void> {
    if (this.activeTimetable === undefined) {
      return;
    }
    this.activeTimetable.courses = this.activeTimetable.courses.filter((c: GradCourse): boolean => c.id !== courseId);
    await GradStorage.getInstance().upsertTimetable(this.activeTimetable, true, '删除课程前自动备份', false);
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
    if (wasDemo) {
      await GradStorage.getInstance().exitDemoModeCleanly();
    } else {
      await GradStorage.getInstance().clearSession();
    }
    if (!wasDemo) {
      try {
        await webview.WebCookieManager.clearAllCookies();
      } catch (_) {
      }
    }
    await this.reloadAll(false);
    this.getUIContext().getPromptAction().showToast({ message: wasDemo ? '已退出本地示例模式' : '已退出当前研究生教务账号' });
  }

  private coursesInWeekAt(week: number, dayOfWeek: number): GradCourse[] {
    if (this.activeTimetable === undefined) {
      return [];
    }
    return this.activeTimetable.courses.filter((c: GradCourse): boolean =>
      c.dayOfWeek === dayOfWeek && c.weeks.indexOf(week) >= 0);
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

  private isCourseFinishedAt(course: GradCourse, week: number): boolean {
    if (!this.appearance.fadePastCourses || this.activeTimetable === undefined) {
      return false;
    }
    const curWeek: number = GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs);
    if (week < curWeek) return true;
    if (week > curWeek) return false;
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
    const preferred: string = this.appearance.nickname.trim() || this.session?.studentName?.trim() || '';
    const name: string = preferred.length > 0 ? preferred + '，' : '';
    if (h < 11) return name + '早安';
    if (h < 14) return name + '中午好';
    if (h < 18) return name + '下午好';
    return name + '晚上好';
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 响应式布局：平板/折叠屏/2in1（≥600vp）自动切换左侧边导航栏，手机端保持液态玻璃悬浮底栏
      Row() {
        if (this.isWideScreen()) {
          Column({ space: 8 }) {
            Text('工大研')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.PRIMARY)
              .margin({ top: this.statusBarInset + 10, bottom: 12 });
            ForEach(HOME_TAB_DEFS, (item: LiquidTabDef, idx: number) => {
              Column({ space: 3 }) {
                SymbolGlyph(this.currentTab === idx ? item.activeIcon : item.icon)
                  .fontSize(20)
                  .fontColor([this.currentTab === idx ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED]);
                Text(item.label)
                  .fontSize(11)
                  .fontWeight(this.currentTab === idx ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.currentTab === idx ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED);
              }
              .width(64)
              .height(54)
              .borderRadius(16)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.currentTab === idx ? GradTheme.PRIMARY_SOFT : Color.Transparent)
              .onClick(() => {
                GradHaptics.tick();
                this.currentTab = idx;
                try {
                  this.tabsCtrl.changeIndex(idx);
                } catch (_) {
                }
              });
            }, (item: LiquidTabDef) => item.label);
            Blank();
          }
          .width(82)
          .height('100%')
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: { right: 0.6 }, color: GradTheme.DIVIDER });
        }

        // 主内容 5 Tab 容器
        Tabs({ barPosition: BarPosition.End, index: this.currentTab, controller: this.tabsCtrl }) {
          TabContent() {
            this.todayTab();
          }

          TabContent() {
            this.timetableTab();
          }

          TabContent() {
            MarketIntelTab();
          }

          TabContent() {
            this.academicTab();
          }

          TabContent() {
            this.mineTab();
          }
        }
        .vertical(false)
        .barPosition(BarPosition.End)
        .barHeight(0)
        .scrollable(false)
        .animationCurve(GradTheme.springSmooth())
        .onChange((index: number) => {
          if (this.currentTab !== index) {
            GradHaptics.tick();
          }
          this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
            this.currentTab = index;
          });
        })
        .layoutWeight(1)
        .height('100%');
      }
      .width('100%')
      .height('100%');

      // 手机端：悬浮液态玻璃透镜底栏
      if (!this.isWideScreen()) {
        LiquidTabBar({
          items: HOME_TAB_DEFS,
          currentIndex: this.currentTab,
          isDark: this.isDarkTheme(),
          liquidGlass: this.appearance.liquidGlass,
          navBarInset: this.navBarInset,
          onSelect: (index: number) => {
            this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
              this.currentTab = index;
            });
            try {
              this.tabsCtrl.changeIndex(index);
            } catch (_) {
            }
          }
        });
      }

      // 课表历史版本与一键恢复半模态
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showTimetableHistory, this.timetableHistorySheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(true, true),
          onDisappear: () => {
            this.showTimetableHistory = false;
          }
        });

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
          systemMaterial: this.immersiveMaterial(true, true),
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
          systemMaterial: this.immersiveMaterial(true, true),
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
          systemMaterial: this.immersiveMaterial(true, true),
          onDisappear: () => {
            this.showAddCourse = false;
          }
        });
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showWeekPicker, this.weekPickerSheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(true, true),
          onDisappear: () => {
            this.showWeekPicker = false;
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
          systemMaterial: this.immersiveMaterial(true, true),
          onDisappear: () => {
            this.showImportTextModal = false;
          }
        });

      // v2.0 首次启动 2 步新手引导向导
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showOnboarding, this.onboardingSheetHost(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(true, true),
          onDisappear: () => {
            this.showOnboarding = false;
          }
        });

      // v2.0 全局 Spotlight 万能搜索面板
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showSpotlight, this.spotlightSheetHost(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(true, true),
          onDisappear: () => {
            this.showSpotlight = false;
          }
        });

      // v2.0 一二校区校车实时倒计时 + 空教室面板
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showShuttle, this.shuttleSheetHost(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          enableFloatingDragBar: true,
          maskColor: '#33000000',
          systemMaterial: this.immersiveMaterial(true, true),
          onDisappear: () => {
            this.showShuttle = false;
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
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private navTabItem(p: TabItemParams) {
    Column({ space: 2 }) {
      SymbolGlyph(this.currentTab === p.index ? p.activeIcon : p.icon)
        .fontSize(20)
        .fontWeight(this.currentTab === p.index ? FontWeight.Bold : FontWeight.Regular)
        .fontColor([this.currentTab === p.index ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED]);
      Text(p.label)
        .fontSize(11)
        .fontWeight(this.currentTab === p.index ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(this.currentTab === p.index ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED);
    }
    .width('100%')
    .height(50)
    .borderRadius(24)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.currentTab === p.index ? GradTheme.PRIMARY_SOFT : Color.Transparent)
    .animation({ curve: GradTheme.springFast() });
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

        // 顶部快捷动作：全局 Spotlight 搜索 + 校车 + 天气
        Row({ space: 6 }) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(15)
              .fontColor([GradTheme.PRIMARY]);
          }
          .width(34)
          .height(34)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .accessibilityText('全局搜索课程、楼宇、通知与导师')
          .onClick(() => {
            GradHaptics.tick();
            this.showSpotlight = true;
          });

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.sun_max'))
              .fontSize(13)
              .fontColor([GradTheme.PRIMARY]);
            Text(this.campusWeather !== undefined ?
              this.campusWeather.campusName.replace(/校区|高研院|研究院|基地/g, '') + ' ' +
                this.campusWeather.currentTempC.toString() + '°C ' + this.campusWeather.currentDesc :
              '基地天气')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.PRIMARY);
          }
          .height(34)
          .padding({ left: 10, right: 10 })
          .borderRadius(17)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .clickEffect(GradTheme.lightPressFeedback())
          .accessibilityText('刷新当前常驻校区或基地天气')
          .onClick(() => {
            void this.refreshWeather(true);
            this.getUIContext().getPromptAction().showToast({
              message: '正在刷新' + (this.campusWeather?.campusName ?? '校区') + '天气…'
            });
          });
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 12 });

      Scroll() {
        Column({ space: 14 }) {
          // 示例模式清晰状态条（避免新手混淆示例与真实数据）
          if (this.session?.demoMode === true) {
            Row({ space: 8 }) {
              Text('当前处于离线示例体验模式（模拟课表与数据）')
                .fontSize(12)
                .fontColor(GradTheme.PRIMARY)
                .layoutWeight(1);
              Text('退出示例')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(8)
                .backgroundColor(GradTheme.SURFACE)
                .onClick(() => {
                  void this.logout();
                });
            }
            .width('100%')
            .padding({ left: 14, right: 10, top: 9, bottom: 9 })
            .borderRadius(14)
            .backgroundColor(GradTheme.PRIMARY_SOFT);
          }

          // 封楼 / 教学楼变动跨模块自动预警横幅
          if (this.buildingAlerts.length > 0) {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
                .fontSize(18)
                .fontColor([GradTheme.WARNING]);
              Column({ space: 2 }) {
                Text('教学楼变动预警 · ' + this.buildingAlerts[0].buildingName)
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.WARNING);
                Text(this.buildingAlerts[0].noticeTitle)
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start);
              Text('查看 ›')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.WARNING);
            }
            .width('100%')
            .padding(13)
            .borderRadius(16)
            .backgroundColor(GradTheme.WARNING_BG)
            .border({ width: 0.8, color: GradTheme.WARNING })
            .onClick(() => {
              const u: string = this.buildingAlerts[0].noticeUrl;
              if (u.startsWith('http://') || u.startsWith('https://')) {
                this.openPage('pages/WebBrowserPage', { 'title': this.buildingAlerts[0].noticeTitle, 'url': u });
              } else {
                this.currentTab = 2;
                try { this.tabsCtrl.changeIndex(2); } catch (_) {}
              }
            });
          }

          // 下一节 / 正在进行的课程 Hero 卡（仅在已有课表或开启科研焦点时展示，避免空课表双空态）
          if (this.activeTimetable !== undefined || this.researchHub.outputs.length > 0) {
            this.todayHeroCard();
          }

          // 统一动态 DDL 雷达（自动聚合：考试 + 雨课堂作业 + 科研截稿/里程碑 + 带日期待办）
          if (this.unifiedDdls.length > 0) {
            Column({ space: 8 }) {
              Row() {
                Text('近期 DDL 雷达')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT)
                  .layoutWeight(1);
                Text('自动聚合考试 · 雨课堂 · 科研')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .width('100%');

              Column() {
                ForEach(this.unifiedDdls.slice(0, 4), (ddl: UnifiedDeadlineItem, idx: number) => {
                  Row({ space: 10 }) {
                    Text(ddl.sourceBadge)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(ddl.urgent ? GradTheme.DANGER : GradTheme.PRIMARY)
                      .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                      .borderRadius(8)
                      .backgroundColor(ddl.urgent ? GradTheme.DANGER_BG : GradTheme.PRIMARY_SOFT);

                    Column({ space: 2 }) {
                      Text(ddl.title)
                        .fontSize(13.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(GradTheme.TEXT)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis });
                      if (ddl.subtitle.length > 0 || ddl.dueText.length > 0) {
                        Text([ddl.subtitle, ddl.dueText].filter((s: string): boolean => s.length > 0).join(' · '))
                          .fontSize(11.5)
                          .fontColor(GradTheme.TEXT_SECONDARY)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis });
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start);

                    Text(ddl.daysLeft <= 0 ? '今天' : (ddl.daysLeft.toString() + '天'))
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(ddl.urgent ? GradTheme.DANGER : GradTheme.PRIMARY);
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                  .border(idx > 0 ? { width: { top: 0.5 }, color: GradTheme.DIVIDER } : { width: 0 })
                  .onClick(() => {
                    GradHaptics.tick();
                    if (ddl.source === 'rain') {
                      this.openPage('pages/RainClassroomPage');
                    } else if (ddl.source === 'output' || ddl.source === 'milestone') {
                      this.openPage('pages/ResearchHubPage', { 'tab': ddl.source === 'output' ? 'outputs' : 'timeline' });
                    } else if (ddl.source === 'exam') {
                      this.openPage('pages/ExamTaskPage', { 'tab': 'exam' });
                    } else {
                      this.openPage('pages/ExamTaskPage', { 'tab': 'task' });
                    }
                  });
                }, (ddl: UnifiedDeadlineItem) => ddl.id);
              }
              .width('100%')
              .glassCard()
              .borderRadius(18);
            }
            .width('100%');
          }

          // 高频状态三联卡：本部显示校园卡，异地基地自动切换为科研台账进度
          Row({ space: 10 }) {
            if (ResearchHubHelper.isRemoteBase(this.profile.baseId)) {
              this.todayQuickTile({
                icon: $r('sys.symbol.graduationcap'),
                value: this.researchHero.doneMilestones.toString() + '/' + this.researchHero.totalMilestones.toString(),
                title: '科研台账',
                sub: '报告 ' + this.researchHub.talks.length.toString() + '/' + this.profile.talkTarget.toString() + ' 次',
                tint: GradTheme.PRIMARY,
                onTap: () => {
                  this.openPage('pages/ResearchHubPage', { 'tab': 'timeline' });
                }
              });
            } else {
              this.todayQuickTile({
                icon: $r('sys.symbol.creditcard'),
                value: this.cardSnapshot !== undefined && this.cardSnapshot.balance.amount.length > 0 ?
                  '¥' + this.cardSnapshot.balance.amount : '查询',
                title: '校园卡',
                sub: this.cardSnapshot?.spending !== undefined ?
                  '今日 ¥' + this.cardSnapshot.spending.today : '余额与流水',
                tint: GradTheme.PRIMARY,
                onTap: () => {
                  this.openPage('pages/CampusCardPage');
                }
              });
            }
            this.todayQuickTile({
              icon: $r('sys.symbol.clock'),
              value: this.exams.length.toString() + ' 场',
              title: '考试安排',
              sub: this.exams.length > 0 ? this.exams[0].courseName : '点击登记',
              tint: GradTheme.WARNING,
              onTap: () => {
                this.openPage('pages/ExamTaskPage', { 'tab': 'exam' });
              }
            });
            this.todayQuickTile({
              icon: $r('sys.symbol.checkmark_square'),
              value: this.tasks.filter((t: GradTaskItem): boolean => !t.completed).length.toString() + ' 项',
              title: '待办清单',
              sub: '科研/组会/作业',
              tint: GradTheme.SUCCESS,
              onTap: () => {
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
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text('登录后 10 秒同步个人课表；也可以先载入示例课表体验完整功能')
                  .fontSize(12.5)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .textAlign(TextAlign.Center);
                Row({ space: 10 }) {
                  Button('去教务导入课表')
                    .layoutWeight(1)
                    .height(42)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Color.White)
                    .backgroundColor(GradTheme.PRIMARY_FILL)
                    .borderRadius(12)
                    .onClick(() => {
                      if (this.session !== undefined && this.session.isLoggedIn()) {
                        this.openPage('pages/ImportTimetablePage');
                      } else {
                        this.openPage('pages/GradLoginPage');
                      }
                    });
                  Button('体验示例课表')
                    .height(42)
                    .fontSize(13.5)
                    .fontColor(GradTheme.PRIMARY)
                    .backgroundColor(GradTheme.PRIMARY_SOFT)
                    .borderRadius(12)
                    .padding({ left: 14, right: 14 })
                    .onClick(() => {
                      this.promptEnableDemoMode();
                    });
                }
                .width('100%');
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
                    Row({ space: 3 }) {
                      SymbolGlyph($r('sys.symbol.pin'))
                        .fontSize(12)
                        .fontColor([GradTheme.PRIMARY]);
                      Text('导航')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(GradTheme.PRIMARY);
                    }
                    .height(30)
                    .padding({ left: 9, right: 10 })
                    .borderRadius(15)
                    .backgroundColor(GradTheme.PRIMARY_SOFT)
                    .accessibilityText('步行导航至' + slot.course.classroom)
                    .onClick(() => {
                      void this.navigateToClassroom(slot.course.classroom);
                    });
                  }
                }
                .width('100%')
                .padding(14)
                .glassCard()
                .borderRadius(18)
                .clickEffect(GradTheme.pressFeedback())
                .onClick(() => {
                  this.openCourseDetail(slot.course);
                });
              }, (slot: TodayCourseSlot) => slot.course.id + '_' + slot.startMs.toString());
            }
          }
          .width('100%');

          // 科研与学习待办速览
          Column({ space: 10 }) {
            Row({ space: 10 }) {
              Text('科研与学习待办')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text('智能速记')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(10)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .onClick(() => this.openPage('pages/ExamTaskPage', { 'smart': '1' }));
              Text('全部')
                .fontSize(12.5)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .padding({ left: 4, top: 4, bottom: 4 })
                .onClick(() => this.openPage('pages/ExamTaskPage'));
            }
            .width('100%');

            if (this.tasks.filter((t: GradTaskItem): boolean => !t.completed).length === 0) {
              Row() {
                Text('暂无未完成待办，点击「智能速记」可粘贴群通知自动创建')
                  .fontSize(13)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .layoutWeight(1);
                Text('添加')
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
                        .onChange((checked: boolean) => {
                          if (checked !== task.completed) {
                            void this.toggleTask(task.id);
                          }
                        });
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
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private todayQuickTile(p: QuickTileParams) {
    Column({ space: 4 }) {
      Row({ space: 4 }) {
        SymbolGlyph(p.icon)
          .fontSize(15)
          .fontColor([p.tint]);
        Text(p.title)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(1);
      }
      .width('100%');

      Text(p.value)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
      Text(p.sub)
        .fontSize(11)
        .fontColor(GradTheme.TEXT_MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .layoutWeight(1)
    .padding({ left: 11, right: 11, top: 12, bottom: 12 })
    .borderRadius(18)
    .glassCard()
    .clickEffect(GradTheme.pressFeedback())
    .alignItems(HorizontalAlign.Start)
    .onClick(p.onTap);
  }

  @Builder
  private todayHeroCard() {
    if (this.todaySlots.some((s: TodayCourseSlot): boolean => s.status === 'ongoing')) {
      this.heroCardInteractive(
        '正在上课',
        this.todaySlots.find((s: TodayCourseSlot): boolean => s.status === 'ongoing') as TodayCourseSlot
      );
    } else if (this.todaySlots.some((s: TodayCourseSlot): boolean => s.status === 'upcoming')) {
      this.heroCardInteractive(
        '接下来',
        this.todaySlots.find((s: TodayCourseSlot): boolean => s.status === 'upcoming') as TodayCourseSlot
      );
    } else if (this.researchHero.hasFocus && (
      ResearchHubHelper.isPhdOrSpecial(this.profile.track) ||
      ResearchHubHelper.isRemoteBase(this.profile.baseId) ||
      this.researchHub.outputs.length > 0
    )) {
      // 博士 / 卓工专项 / 异地基地无课智能降级：首屏自动切为培养里程碑 / 返修与投稿 DDL 焦点卡
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text(this.researchHero.badge)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .padding({ left: 9, right: 9, top: 3, bottom: 3 })
            .borderRadius(10)
            .backgroundColor(this.researchHero.isUrgent ? GradTheme.DANGER : GradTheme.PRIMARY_FILL);
          Blank().layoutWeight(1);
          Text(this.researchHero.countdownText)
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.researchHero.isUrgent ? GradTheme.DANGER : GradTheme.WARNING);
        }
        .width('100%');

        Text(this.researchHero.title)
          .fontSize(18.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });

        Row() {
          Text(this.researchHero.subtitle)
            .fontSize(12.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1);
          Row({ space: 2 }) {
            Text('进入台账')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.PRIMARY);
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([GradTheme.PRIMARY]);
          }
        }
        .width('100%');
      }
      .width('100%')
      .padding(18)
      .borderRadius(22)
      .glassCard()
      .clickEffect(GradTheme.pressFeedback())
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        GradHaptics.tick();
        this.openPage('pages/ResearchHubPage', { 'tab': this.researchHero.targetTab });
      });
    } else {
      Column({ space: 8 }) {
        Row() {
          Text(this.todaySlots.length > 0 ? '今日课程已全部完成' : '今日无排课')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .layoutWeight(1);
          if (this.campusWeather !== undefined) {
            Text(this.campusWeather.campusName + ' ' + this.campusWeather.currentTempC.toString() + '°C')
              .fontSize(11.5)
              .fontColor(GradTheme.PRIMARY)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(10)
              .glassInner();
          }
        }
        .width('100%');
        Text(GradTimeUtils.currentPeriodBanner(this.nowMs) + ' · 专注科研实验与文献阅读')
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .width('100%')
      .padding(18)
      .borderRadius(22)
      .glassCard()
      .alignItems(HorizontalAlign.Start);
    }
  }

  @Builder
  private heroCardInteractive(badge: string, slot: TodayCourseSlot) {
    Column({ space: 8 }) {
      this.heroContent({ badge: badge, slot: slot });
    }
    .width('100%')
    .padding(18)
    .borderRadius(22)
    .glassCard()
    .clickEffect(GradTheme.pressFeedback())
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      GradHaptics.tick();
      this.openCourseDetail(slot.course);
    });
  }

  @Builder
  private heroContent(p: HeroParams) {
    Row() {
      Text(p.badge)
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .padding({ left: 9, right: 9, top: 3, bottom: 3 })
        .borderRadius(10)
        .backgroundColor(GradTheme.courseColor(p.slot.course.name, p.slot.course.colorIndex, this.appearance.colorSeed));
      Blank().layoutWeight(1);
      Text(p.slot.status === 'ongoing' ? '至 ' + p.slot.endLabel : GradTimeUtils.formatCountdown(p.slot.startMs - this.nowMs))
        .fontSize(12.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.WARNING);
    }
    .width('100%');

    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(p.slot.course.name)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });

        Text([
          p.slot.startLabel + '-' + p.slot.endLabel,
          '第' + p.slot.course.beginSection.toString() + '-' + p.slot.course.endSection().toString() + '节',
          p.slot.course.teacher
        ].filter((s: string): boolean => s.length > 0).join(' · '))
          .fontSize(12.5)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);

      if (p.slot.course.classroom.length > 0) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.pin'))
            .fontSize(12)
            .fontColor([GradTheme.PRIMARY]);
          Text(p.slot.course.classroom)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 96 });
        }
        .height(34)
        .padding({ left: 10, right: 10 })
        .borderRadius(16)
        .glassInner()
        .clickEffect(GradTheme.lightPressFeedback())
        .accessibilityText('导航至' + p.slot.course.classroom)
        .onClick(() => {
          GradHaptics.tick();
          void this.navigateToClassroom(p.slot.course.classroom);
        });
      }
    }
    .width('100%');
  }

  // ==================== Tab 1: 周课表 ====================

  @Builder
  private timetableTab() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        // 周次与视图操作栏（Apple HIG 导航栏节奏：左侧周次+状态，右侧连体切周胶囊 + 设置 + 添加）
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Row({ space: 3 }) {
                Text('第 ' + this.viewingWeek.toString() + ' 周')
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(13)
                  .fontColor([GradTheme.TEXT_SECONDARY]);
              }
              .padding({ top: 2, bottom: 2, right: 4 })
              .accessibilityText('选择教学周，当前第' + this.viewingWeek.toString() + '周')
              .onClick(() => {
                GradHaptics.tick();
                this.showWeekPicker = true;
              });

              if (this.activeTimetable !== undefined &&
                this.viewingWeek !== GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs)) {
                Text('回本周')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.PRIMARY)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(10)
                  .backgroundColor(GradTheme.PRIMARY_SOFT)
                  .onClick(() => {
                    const cw: number = GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs);
                    this.jumpToWeek(Math.max(1, cw), true);
                  });
              }
            }
            Text((this.activeTimetable?.name || '未导入课表') + ' · ' + this.weekTotalCoursesCount().toString() + ' 门课')
              .fontSize(11.5)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis });
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1);

          // 连体周次步进胶囊（减少碎圆圈干扰，符合 Apple HIG Toolbar 视觉分组）
          Row() {
            Button({ type: ButtonType.Normal }) {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(15)
                .fontColor([GradTheme.TEXT]);
            }
            .width(36)
            .height(36)
            .backgroundColor(Color.Transparent)
            .borderRadius({ topLeft: 18, bottomLeft: 18 })
            .clickEffect(GradTheme.lightPressFeedback())
            .accessibilityText('上一周')
            .onClick(() => {
              this.switchViewingWeek(-1);
            });

            Blank().width(0.6).height(16).backgroundColor(GradTheme.DIVIDER);

            Button({ type: ButtonType.Normal }) {
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(15)
                .fontColor([GradTheme.TEXT]);
            }
            .width(36)
            .height(36)
            .backgroundColor(Color.Transparent)
            .borderRadius({ topRight: 18, bottomRight: 18 })
            .clickEffect(GradTheme.lightPressFeedback())
            .accessibilityText('下一周')
            .onClick(() => {
              this.switchViewingWeek(1);
            });
          }
          .height(36)
          .borderRadius(18)
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: 0.6, color: GradTheme.DIVIDER });

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
              .fontSize(16)
              .fontColor([GradTheme.TEXT]);
          }
          .width(36)
          .height(36)
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: 0.6, color: GradTheme.DIVIDER })
          .clickEffect(GradTheme.lightPressFeedback())
          .accessibilityText('课表显示设置与好友课表')
          .onClick(() => {
            this.showTimetableSettings = true;
          });

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(17)
              .fontColor([Color.White]);
          }
          .width(36)
          .height(36)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .clickEffect(GradTheme.lightPressFeedback())
          .accessibilityText('手动添加课程或组会')
          .onClick(() => {
            this.openAddCourseModal();
          });
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: this.statusBarInset + 8, bottom: 8 });

        // 无课表时显示清晰新手引导卡，替代大面积空白网格
        if (this.activeTimetable === undefined) {
          Column({ space: 12 }) {
            SymbolGlyph($r('sys.symbol.calendar'))
              .fontSize(44)
              .fontColor([GradTheme.PRIMARY]);
            Text('还没有导入你的课表')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text('登录哈工大统一认证即可一键导入本部研究生课表；也可以手动添加课程/组会，或先体验示例课表。')
              .fontSize(13)
              .lineHeight(19)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .textAlign(TextAlign.Center);
            Button('一键登录教务并导入课表')
              .width('100%')
              .height(44)
              .fontSize(14.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
              .backgroundColor(GradTheme.PRIMARY_FILL)
              .borderRadius(13)
              .onClick(() => {
                if (this.session !== undefined && this.session.isLoggedIn()) {
                  this.openPage('pages/ImportTimetablePage');
                } else {
                  this.openPage('pages/GradLoginPage');
                }
              });
            Row({ space: 10 }) {
              Button('先体验示例课表')
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .fontColor(GradTheme.PRIMARY)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .borderRadius(12)
                .onClick(() => {
                  this.promptEnableDemoMode();
                });
              Button('手动添加一节课')
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .fontColor(GradTheme.TEXT)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .borderRadius(12)
                .onClick(() => {
                  this.openAddCourseModal();
                });
            }
            .width('100%');
          }
          .width('100%')
          .padding(24)
          .margin({ left: 16, right: 16, top: 24 })
          .glassCard()
          .borderRadius(22)
          .alignItems(HorizontalAlign.Center);
        } else {
        // 鸿蒙原生跟手 Swiper：手指 1:1 拖拽切换教学周
        Swiper(this.weekSwiperCtrl) {
          ForEach(this.weekNumbers(), (weekNum: number) => {
            this.timetableWeekPage(weekNum);
          }, (weekNum: number) => 'week_page_' + weekNum.toString() + '_' +
            (this.activeTimetable?.id ?? 'none') + '_' +
            (this.activeTimetable?.updatedAt ?? 0).toString() + '_' +
            this.appearance.timetableStyle + '_' +
            this.appearance.paletteStyle + '_' +
            this.appearance.colorSeed.toString() + '_' +
            (this.appearance.showRoom ? '1' : '0') +
            (this.appearance.showTeacher ? '1' : '0') +
            (this.appearance.fadePastCourses ? '1' : '0') + '_' +
            (this.isDarkTheme() ? 'd' : 'l'))
        }
        .id('timetable_capture_root')
        .index(Math.max(0, this.viewingWeek - 1))
        .loop(false)
        .indicator(false)
        .cachedCount(1)
        .curve(GradTheme.springSmooth())
        .effectMode(EdgeEffect.Spring)
        .onChange((idx: number) => {
          const nextWeek: number = idx + 1;
          if (this.viewingWeek !== nextWeek) {
            this.viewingWeek = nextWeek;
            this.timetableScrolledBottom = false;
            GradHaptics.tick();
          }
        })
        .width('100%')
        .layoutWeight(1);
        }
      }
      .width('100%')
      .height('100%');

      // 浮动液态玻璃晚间课程提示胶囊（仅当晚课确实在可视区下方时出现，避免遮挡已可见的第 12 节）
      if (this.shouldShowEveningHint(this.viewingWeek)) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(13)
            .fontColor([GradTheme.PRIMARY]);
          Text('晚间有课')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY);
        }
        .height(36)
        .padding({ left: 12, right: 12 })
        .margin({ right: 16, bottom: this.bottomReserve() + 4 })
        .borderRadius(18)
        .backgroundColor(this.appearance.liquidGlass ?
          (this.isDarkTheme() ? GradTheme.GLASS_TINT_DARK : GradTheme.GLASS_TINT) : GradTheme.SURFACE)
        .border({ width: 0.8, color: GradTheme.DIVIDER })
        .attributeModifier(new SafeSystemMaterialModifier(
          false, true, this.isDarkTheme(), this.appearance.liquidGlass
        ))
        .shadow({ radius: 14, color: '#220F172A', offsetX: 0, offsetY: 4 })
        .clickEffect(GradTheme.lightPressFeedback())
        .accessibilityText('滚动查看本周晚间课程')
        .onClick(() => {
          this.scrollCurrentWeekToEvening();
        });
      }
    }
    .width('100%')
    .height('100%');
  }

  /** 单教学周完整页面（供原生 Swiper 1:1 跟手滑切） */
  @Builder
  private timetableWeekPage(weekNum: number) {
    Column() {
      // 星期表头行（使用外层 padding 替代 width('100%')+margin，修复横向溢出并与下方 7 列对齐）
      Column() {
        Row() {
          Text('节')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED)
            .width(TIME_COL_WIDTH)
            .textAlign(TextAlign.Center);

          ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
            Column({ space: 2 }) {
              Text(WEEKDAY_SHORT[day - 1])
                .fontSize(12)
                .fontWeight(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
                  weekNum === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
                  FontWeight.Bold : FontWeight.Medium)
                .fontColor(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
                  weekNum === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
                  GradTheme.PRIMARY : GradTheme.TEXT);
              if (this.activeTimetable !== undefined && this.activeTimetable.startTimeMs > 0) {
                Text((GradTimeUtils.dateOf(this.activeTimetable.startTimeMs, weekNum, day).getMonth() + 1).toString() +
                  '/' + GradTimeUtils.dateOf(this.activeTimetable.startTimeMs, weekNum, day).getDate().toString())
                  .fontSize(10.5)
                  .fontColor(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
                    weekNum === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
                    GradTheme.PRIMARY : GradTheme.TEXT_MUTED);
              }
            }
            .layoutWeight(1)
            .padding({ top: 4, bottom: 4 })
            .borderRadius(12)
            .backgroundColor(day === GradTimeUtils.dayOfWeek(this.nowMs) &&
              weekNum === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs) ?
              GradTheme.PRIMARY_SOFT : Color.Transparent)
            .alignItems(HorizontalAlign.Center);
          }, (day: number) => day.toString() + '_w' + weekNum.toString());
        }
        .width('100%')
        .padding({ top: 5, bottom: 5, right: 6 })
        .borderRadius(16)
        .glassCard();
      }
      .width('100%')
      .padding({ left: 8, right: 8, bottom: 4 });

      // 12 节主体（纵向原生弹簧滚动，横向手势自动交由外层 Swiper 接管）
      Scroll(this.scrollerForWeek(weekNum)) {
        Row() {
          // 左侧 1..12 节次时间列（清爽双行，消除 7.5vp 蚂蚁字，第5节 13:45、第9节 18:30 高亮分隔）
          Column() {
            ForEach(this.periods, (p: BellPeriod) => {
              Column({ space: 2 }) {
                Text(p.index.toString())
                  .fontSize(11.5)
                  .fontWeight(p.index === 1 || p.index === 5 || p.index === 9 ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(p.index === 1 || p.index === 5 || p.index === 9 ? GradTheme.PRIMARY : GradTheme.TEXT_SECONDARY);
                Text(p.startLabel())
                  .fontSize(9.5)
                  .fontWeight(p.index === 5 || p.index === 9 ? FontWeight.Medium : FontWeight.Regular)
                  .fontColor(p.index === 5 || p.index === 9 ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED);
              }
              .width(TIME_COL_WIDTH)
              .height(PERIOD_ROW_HEIGHT)
              .justifyContent(FlexAlign.Center)
              .border(p.index === 5 || p.index === 9 ?
                { width: { top: 0.8 }, color: GradTheme.DIVIDER } : { width: 0 });
            }, (p: BellPeriod) => p.index.toString());
          }
          .width(TIME_COL_WIDTH);

          // 7 天课程列（支持长按任意空白课格直接添课或添加组会/个人日程）
          ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
            Stack({ alignContent: Alignment.TopStart }) {
              Column() {
                ForEach(this.periods, (p: BellPeriod) => {
                  Blank()
                    .width('100%')
                    .height(PERIOD_ROW_HEIGHT)
                    .border(this.appearance.timetableStyle === 'classic' ?
                      { width: { bottom: 0.5, left: 0.5 }, color: GradTheme.DIVIDER } : { width: 0 })
                    .gesture(
                      LongPressGesture({ repeat: false, duration: 380 })
                        .onAction(() => {
                          this.onLongPressEmptySlot(weekNum, day, p.index);
                        })
                    );
                }, (p: BellPeriod) => 'slot_' + day.toString() + '_' + p.index.toString());
              }
              .width('100%');

              if (this.appearance.timetableStyle === 'classic') {
                ForEach(this.coursesInWeekAt(weekNum, day), (course: GradCourse) => {
                  this.classicCourseBlock(course, weekNum);
                }, (course: GradCourse) => 'classic_' + course.id + '_w' + weekNum.toString() +
                  '_' + this.appearance.colorSeed.toString() + '_' + course.colorIndex.toString());
              } else {
                ForEach(this.coursesInWeekAt(weekNum, day), (course: GradCourse) => {
                  this.capsuleCourseBlock(course, weekNum);
                }, (course: GradCourse) => course.id + '_w' + weekNum.toString() +
                  '_' + this.appearance.paletteStyle +
                  '_' + this.appearance.colorSeed.toString() + '_' + course.colorIndex.toString());
              }
            }
            .layoutWeight(1)
            .height(this.periods.length * PERIOD_ROW_HEIGHT);
          }, (day: number) => 'col_' + day.toString() + '_w' + weekNum.toString() +
            '_' + this.appearance.timetableStyle);
        }
        .width('100%')
        .padding({ right: 6, bottom: this.bottomReserve() });
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .scrollBar(BarState.Off)
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const h: number = Number(newVal.height);
        if (Number.isFinite(h) && h > 0 && weekNum === this.viewingWeek) {
          this.timetableScrollViewportH = h;
        }
      })
      .onDidScroll(() => {
        if (weekNum === this.viewingWeek) {
          const offsetY: number = this.scrollerForWeek(weekNum).currentOffset().yOffset;
          this.timetableScrolledBottom = offsetY > 120;
        }
      });
    }
    .width('100%')
    .height('100%');
  }

  /** Apple Calendar 风格高对比课程卡片（浅/深色独立色板，告别夜间暗紫黑字与过圆裁字） */
  @Builder
  private capsuleCourseBlock(course: GradCourse, weekNum: number) {
    Row({ space: 0 }) {
      // 左侧 3vp 课程主题色标条（Apple Calendar 签名元素）
      Column()
        .width(3)
        .height('100%')
        .backgroundColor(this.appearance.paletteStyle === 'pastel' ?
          GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed, this.isDarkTheme()).accent :
          '#CCFFFFFF');

      Column({ space: 3 }) {
        Text(course.name)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.appearance.paletteStyle === 'pastel' ?
            GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed, this.isDarkTheme()).titleColor :
            Color.White)
          .textAlign(TextAlign.Start)
          .lineHeight(14)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%');
        if (this.appearance.showRoom && course.classroom.length > 0) {
          Text(course.classroom)
            .fontSize(9.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.appearance.paletteStyle === 'pastel' ?
              GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed, this.isDarkTheme()).subColor :
              '#F0F6FF')
            .textAlign(TextAlign.Start)
            .lineHeight(12)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%');
        }
        if (this.appearance.showTeacher && course.teacher.length > 0) {
          Text(course.teacher)
            .fontSize(9)
            .fontColor(this.appearance.paletteStyle === 'pastel' ?
              GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed, this.isDarkTheme()).subColor :
              '#DCEBFF')
            .textAlign(TextAlign.Start)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%');
        }
      }
      .layoutWeight(1)
      .height('100%')
      .padding({ left: 5, right: 4, top: 5, bottom: 5 })
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start);
    }
    .width('94%')
    .height(Math.max(40, course.sectionCount * PERIOD_ROW_HEIGHT - 5))
    .margin({ left: '3%', top: (course.beginSection - 1) * PERIOD_ROW_HEIGHT + 2.5 })
    .borderRadius(11)
    .clip(true)
    .opacity(this.isCourseFinishedAt(course, weekNum) ? 0.78 : 1.0)
    .linearGradient({
      angle: 180,
      colors: this.appearance.paletteStyle === 'pastel' ? [
        [GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed, this.isDarkTheme()).bgTop, 0.0],
        [GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed, this.isDarkTheme()).bgBottom, 1.0]
      ] : [
        [GradTheme.courseColor(course.name, course.colorIndex, this.appearance.colorSeed), 0.0],
        [GradTheme.withAlpha(GradTheme.courseColor(course.name, course.colorIndex, this.appearance.colorSeed), 'D9'), 1.0]
      ]
    })
    .border({
      width: 0.7,
      color: this.appearance.paletteStyle === 'pastel' ?
        GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed, this.isDarkTheme()).border :
        '#33FFFFFF'
    })
    .shadow({ radius: 6, color: this.isDarkTheme() ? '#28000000' : '#100F172A', offsetX: 0, offsetY: 2 })
    .clickEffect(GradTheme.lightPressFeedback())
    .onClick(() => {
      GradHaptics.tick();
      this.openCourseDetail(course);
    });
  }

  /** 经典网格课程块：实色圆角卡片 + 网格线背景 */
  @Builder
  private classicCourseBlock(course: GradCourse, weekNum: number) {
    Column({ space: 2 }) {
      Text(course.name)
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
      if (this.appearance.showRoom && course.classroom.length > 0) {
        Text('@' + course.classroom)
          .fontSize(9.5)
          .fontColor('#F0F6FF')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      if (this.appearance.showTeacher && course.teacher.length > 0) {
        Text(course.teacher)
          .fontSize(9)
          .fontColor('#DCEBFF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
    }
    .width('94%')
    .height(Math.max(36, course.sectionCount * PERIOD_ROW_HEIGHT - 4))
    .margin({ left: '3%', top: (course.beginSection - 1) * PERIOD_ROW_HEIGHT + 2 })
    .padding(5)
    .borderRadius(9)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
    .opacity(this.isCourseFinishedAt(course, weekNum) ? 0.78 : 1.0)
    .backgroundColor(GradTheme.courseColor(course.name, course.colorIndex, this.appearance.colorSeed))
    .clickEffect(GradTheme.lightPressFeedback())
    .onClick(() => {
      GradHaptics.tick();
      this.openCourseDetail(course);
    });
  }

  // ==================== Tab 3: Bento 研究生工作台（校园生活 + 学术与教务） ====================

  @Builder
  private academicTab() {
    Column() {
      Row() {
        Text('工作台')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Row({ space: 4 }) {
          Text(ResearchHubHelper.profileBadgeText(this.profile))
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY);
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(11)
            .fontColor([GradTheme.PRIMARY]);
        }
        .padding({ left: 10, right: 8, top: 5, bottom: 5 })
        .borderRadius(12)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .onClick(() => {
          GradHaptics.tick();
          this.currentTab = 4;
          try {
            this.tabsCtrl.changeIndex(4);
          } catch (_) {
          }
        });
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: this.statusBarInset + 10, bottom: 10 });

      Scroll() {
        Column({ space: 12 }) {
          // 账号与双会话状态卡片
          Column({ space: 10 }) {
            Row({ space: 12 }) {
              Stack() {
                Text((this.appearance.nickname.trim() || this.session?.studentName || '研').substring(0, 1))
                  .fontSize(19)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Color.White);
              }
              .width(44)
              .height(44)
              .borderRadius(22)
              .backgroundColor(GradTheme.PRIMARY_FILL);

              Column({ space: 2 }) {
                Text(this.session !== undefined && this.session.isLoggedIn() ?
                  (this.appearance.nickname.trim() || this.session.studentName || '本部研究生') : '未登录本部研究生教务')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text(this.session !== undefined && this.session.isLoggedIn() ?
                  '学号：' + (this.session.studentId || '已连接') + ' · 哈尔滨工业大学（本部）' :
                  '使用哈工大统一身份认证一键同步课表与成绩')
                  .fontSize(11.5)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start);

              Button(this.session !== undefined && this.session.isLoggedIn() && !this.session.demoMode ? '刷新' : '登录')
                .height(36)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(Color.White)
                .backgroundColor(GradTheme.PRIMARY_FILL)
                .borderRadius(18)
                .onClick(() => this.openPage('pages/GradLoginPage'));
            }
            .width('100%');

            if (this.session !== undefined && this.session.isLoggedIn()) {
              Row({ space: 8 }) {
                if (this.session.demoMode) {
                  Text('本地示例体验模式（离线模拟数据）')
                    .fontSize(11)
                    .fontColor(GradTheme.PRIMARY)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(8)
                    .backgroundColor(GradTheme.PRIMARY_SOFT);
                } else {
                  Text('研究生系统已连接')
                    .fontSize(11)
                    .fontColor(GradTheme.SUCCESS)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(8)
                    .backgroundColor(GradTheme.SUCCESS_BG);
                  Text(this.session.hasGcourseSession() ? '课表成绩通道已就绪' : '导课表时自动连接')
                    .fontSize(11)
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
                .height(38)
                .fontSize(13)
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

          // v2.0 快捷工具条：全局 Spotlight 搜索 + 一二校区校车与空教室
          Row({ space: 10 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(17)
                .fontColor([GradTheme.PRIMARY]);
              Column({ space: 1 }) {
                Text('全局速搜')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text('课程/通知/办事/导师')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .alignItems(HorizontalAlign.Start);
            }
            .layoutWeight(1)
            .padding(12)
            .glassCard()
            .borderRadius(16)
            .onClick(() => {
              GradHaptics.tick();
              this.showSpotlight = true;
            });

            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.car'))
                .fontSize(17)
                .fontColor([GradTheme.SUCCESS]);
              Column({ space: 1 }) {
                Text('校车与空教室')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text('一二校区倒计时')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .alignItems(HorizontalAlign.Start);
            }
            .layoutWeight(1)
            .padding(12)
            .glassCard()
            .borderRadius(16)
            .onClick(() => {
              GradHaptics.tick();
              this.showShuttle = true;
            });
          }
          .width('100%');

          // 硕博培养与科研台账 Featured Bento 卡（全人群可用，博士/专项/异地基地置顶强调）
          this.researchHubWorkbenchCard();

          // 若用户常驻异地研究院/企业联培基地，自动把「异地基地与科研直达」提到最前面
          if (ResearchHubHelper.isRemoteBase(this.profile.baseId)) {
            this.remoteBaseQuickCard();
          }

          // 分区一：校园生活（异地基地用户依然可随时回本部使用校园卡/图书馆/好友课表）
          Text(ResearchHubHelper.isRemoteBase(this.profile.baseId) ? '本部校园与文献服务' : '校园生活')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .width('100%')
            .padding({ left: 4, top: 2 });

          // 本部校园卡大卡（余额与今日消费直览）
          Row({ space: 12 }) {
            Stack() {
              SymbolGlyph($r('sys.symbol.creditcard'))
                .fontSize(22)
                .fontColor([Color.White]);
            }
            .width(44)
            .height(44)
            .borderRadius(14)
            .backgroundColor(GradTheme.PRIMARY_FILL);

            Column({ space: 3 }) {
              Text('本部校园卡')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT);
              Text(this.cardSnapshot?.spending !== undefined ?
                '今日 ¥ ' + this.cardSnapshot.spending.today + ' · 本月 ¥ ' + this.cardSnapshot.spending.month :
                '余额、七日消费趋势与本地持久化账本')
                .fontSize(11.5)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis });
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start);

            Column({ space: 2 }) {
              Text(this.cardSnapshot !== undefined && this.cardSnapshot.balance.amount.length > 0 ?
                '¥ ' + this.cardSnapshot.balance.amount : '查余额')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.PRIMARY);
              Text('进入账本')
                .fontSize(11)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            .alignItems(HorizontalAlign.End);
          }
          .width('100%')
          .padding(14)
          .borderRadius(20)
          .glassCard()
          .clickEffect(GradTheme.pressFeedback())
          .onClick(() => this.openPage('pages/CampusCardPage'));

          // 图书馆 + 好友课表双卡
          Row({ space: 10 }) {
            this.bentoActionCard('本部图书馆', '开放时间·检索·借阅', $r('sys.symbol.book'), '#0F766E', () => {
              this.openPage('pages/CampusLibraryPage');
            });
            this.bentoActionCard('好友课表', 'HITA1 共同空闲', $r('sys.symbol.person_2_fill'), '#6D28D9', () => {
              this.openPage('pages/FriendTimetablePage');
            });
          }
          .width('100%');

          // v1.5.0 新增：校内办事查（213 条本部窗口/电话）+ 长江雨课堂作业双卡
          Row({ space: 10 }) {
            this.bentoActionCard('校内办事查', '24部门·213窗口秒拨', $r('sys.symbol.phone_fill'), '#0284C7', () => {
              this.openPage('pages/CampusContactsPage');
            });
            this.bentoActionCard('长江雨课堂', '作业·测验·考试聚合', $r('sys.symbol.doc_plaintext'), '#B45309', () => {
              this.openPage('pages/RainClassroomPage');
            });
          }
          .width('100%');

          // 空教室与教学楼定位
          Column({ space: 10 }) {
            Row() {
              Text('空教室 & 本部楼宇定位')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Row({ space: 2 }) {
                Text('场地课表')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.PRIMARY);
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(12)
                  .fontColor([GradTheme.PRIMARY]);
              }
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
                Row({ space: 3 }) {
                  SymbolGlyph($r('sys.symbol.pin'))
                    .fontSize(12)
                    .fontColor([GradTheme.PRIMARY]);
                  Text(bName)
                    .fontSize(12)
                    .fontColor(GradTheme.TEXT);
                }
                .height(34)
                .layoutWeight(1)
                .justifyContent(FlexAlign.Center)
                .borderRadius(12)
                .glassInner()
                .clickEffect(GradTheme.lightPressFeedback())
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

          // 分区二：学术与教务
          Text('学术与教务')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .width('100%')
            .padding({ left: 4, top: 4 });

          // Bento Row 1：左大卡（学分与 GPA 环，动态使用自定义硕博毕业目标）+ 右双层（考试 + 待办/智能速记）
          Row({ space: 12 }) {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                Text('成绩与学分')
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
                    value: Math.min(this.appearance.creditGoal, this.gradeSummary.totalCredits),
                    total: Math.max(1, this.appearance.creditGoal),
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
                  Text(this.gradeSummary.totalCredits.toFixed(1) + '/' + this.appearance.creditGoal.toString())
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT);
                  Text(this.gradeSummary.weightedAvg > 0 ?
                    '加权 ' + this.gradeSummary.weightedAvg.toFixed(1) : '点击查成绩')
                    .fontSize(11.5)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1);
              }
              .width('100%')
              .margin({ top: 4 });

              Text(this.gradeSummary.totalCourses > 0 ?
                '已录 ' + this.gradeSummary.totalCourses.toString() + ' 门 · 支持自定义硕博目标' : '支持分类学分与 4.0 绩点')
                .fontSize(11)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            .layoutWeight(1)
            .height(152)
            .padding(14)
            .borderRadius(20)
            .glassCard()
            .clickEffect(GradTheme.pressFeedback())
            .justifyContent(FlexAlign.SpaceBetween)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => this.openPage('pages/GradePage'));

            // 右侧上下堆叠 Bento
            Column({ space: 10 }) {
              Column({ space: 4 }) {
                Row() {
                  Text('考试安排')
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.WARNING)
                    .layoutWeight(1);
                  Text(this.exams.length.toString() + ' 场')
                    .fontSize(11.5)
                    .fontColor(GradTheme.TEXT_MUTED);
                }
                .width('100%');
                Text(this.exams.length > 0 ? this.exams[0].courseName : '本学期暂无登记考试')
                  .fontSize(12.5)
                  .fontColor(GradTheme.TEXT)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
                Text(this.exams.length > 0 ?
                  [this.exams[0].dateText, this.exams[0].location].filter((s: string): boolean => s.length > 0).join(' · ') :
                  '支持粘贴通知智能登记')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
              }
              .width('100%')
              .height(74)
              .padding(12)
              .borderRadius(18)
              .glassCard()
              .clickEffect(GradTheme.pressFeedback())
              .alignItems(HorizontalAlign.Start)
              .onClick(() => this.openPage('pages/ExamTaskPage', { 'tab': 'exam' }));

              Row({ space: 8 }) {
                Column({ space: 3 }) {
                  Text(this.tasks.filter((t: GradTaskItem): boolean => !t.completed).length.toString() + '/' +
                    this.tasks.length.toString())
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.SUCCESS);
                  Text('待办')
                    .fontSize(11.5)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                .layoutWeight(1)
                .height(68)
                .borderRadius(18)
                .glassCard()
                .clickEffect(GradTheme.pressFeedback())
                .justifyContent(FlexAlign.Center)
                .onClick(() => this.openPage('pages/ExamTaskPage', { 'tab': 'task' }));

                Column({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.AI_message'))
                    .fontSize(18)
                    .fontColor([GradTheme.PRIMARY]);
                  Text('智能速记')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.PRIMARY);
                }
                .layoutWeight(1)
                .height(68)
                .borderRadius(18)
                .glassCard()
                .clickEffect(GradTheme.pressFeedback())
                .justifyContent(FlexAlign.Center)
                .onClick(() => this.openPage('pages/ExamTaskPage', { 'smart': '1' }));
              }
              .width('100%');
            }
            .layoutWeight(1);
          }
          .width('100%');

          // 课表管理与教务导入通栏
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

          // 研究生常用站点与校内人员 AI 检索（移除与「校内」Tab 重复的旧版通知入口）
          Column() {
            this.actionRow({
              title: '校内人员与导师检索（AI 总结分析）',
              subtitle: '检索全校学院与地方研究院公开学者主页，一键解码邮箱并生成 AI 研报',
              divider: false,
              onTap: () => {
                this.openPage('pages/PeopleSearchPage');
              }
            });
            this.actionRow({
              title: '研究生常用官方入口',
              subtitle: '财务门户 cwc、深信服 ivpn、校园卡服务大厅、分析测试中心与基地官网直达',
              divider: true,
              onTap: () => {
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
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private researchHubWorkbenchCard() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Stack() {
          Progress({
            value: this.researchHero.doneMilestones,
            total: Math.max(1, this.researchHero.totalMilestones),
            type: ProgressType.Ring
          })
            .width(48)
            .height(48)
            .color(GradTheme.PRIMARY)
            .style({ strokeWidth: 5 });
          Text(this.researchHero.doneMilestones.toString() + '/' + this.researchHero.totalMilestones.toString())
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
        }
        .width(48)
        .height(48);

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text('硕博培养与科研台账')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            if (this.researchHero.isUrgent && this.researchHero.countdownText.length > 0) {
              Text(this.researchHero.countdownText)
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.DANGER)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(7)
                .backgroundColor(GradTheme.DANGER_BG);
            }
          }
          Text('学术报告 ' + this.researchHub.talks.length.toString() + '/' + this.profile.talkTarget.toString() +
            ' 次 · 成果/截稿 ' + this.researchHub.outputs.length.toString() + ' 项 · 实践记录 ' +
            this.researchHub.practiceLogs.length.toString() + ' 条')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([GradTheme.TEXT_MUTED]);
      }
      .width('100%')
      .onClick(() => {
        GradHaptics.tick();
        this.openPage('pages/ResearchHubPage', { 'tab': 'timeline' });
      });

      Row({ space: 6 }) {
        this.hubShortcutChip('培养轴', () => this.openPage('pages/ResearchHubPage', { 'tab': 'timeline' }));
        this.hubShortcutChip('报告打卡', () => this.openPage('pages/ResearchHubPage', { 'tab': 'talks' }));
        this.hubShortcutChip('成果DDL', () => this.openPage('pages/ResearchHubPage', { 'tab': 'outputs' }));
        this.hubShortcutChip('实践报销', () => this.openPage('pages/ResearchHubPage', { 'tab': 'practice' }));
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .borderRadius(20)
    .glassCard();
  }

  @Builder
  private hubShortcutChip(label: string, onTap: () => void) {
    Text(label)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(GradTheme.PRIMARY)
      .textAlign(TextAlign.Center)
      .height(32)
      .layoutWeight(1)
      .borderRadius(10)
      .backgroundColor(GradTheme.PRIMARY_SOFT)
      .clickEffect(GradTheme.lightPressFeedback())
      .onClick(() => {
        GradHaptics.tick();
        onTap();
      });
  }

  @Builder
  private remoteBaseQuickCard() {
    Column({ space: 10 }) {
      Row() {
        Text('异地基地与科研直连')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Text(ResearchHubHelper.baseShortLabel(this.profile))
          .fontSize(11.5)
          .fontColor(GradTheme.PRIMARY);
      }
      .width('100%');

      Row({ space: 8 }) {
        this.hubShortcutChip('深信服 ivpn', () => {
          this.openPage('pages/WebBrowserPage', { 'title': '深信服 WebVPN', 'url': 'https://ivpn.hit.edu.cn/' });
        });
        this.hubShortcutChip('财务查补贴', () => {
          this.openPage('pages/WebBrowserPage', { 'title': '计划财务处信息门户', 'url': HIT_CWC_URL });
        });
        this.hubShortcutChip('分析测试', () => {
          this.openPage('pages/WebBrowserPage', { 'title': '分析测试中心', 'url': 'http://hitcam.hit.edu.cn/' });
        });
        this.hubShortcutChip('基地官网', () => {
          const bOpt: BaseOption = ResearchHubHelper.baseOption(this.profile.baseId);
          this.openPage('pages/WebBrowserPage', { 'title': bOpt.officialName, 'url': bOpt.officialUrl });
        });
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .borderRadius(20)
    .glassCard();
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
          .fontSize(11)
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
    .clickEffect(GradTheme.pressFeedback())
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
          // 培养身份与常驻基地画像卡片（驱动学分目标、多地天气、校内专项源、今日无课焦点与工作台排序）
          this.profileSettingsCard();

          // 外观主题：跟随系统 / 白天 / 夜间模式
          Column({ space: 12 }) {
            Row() {
              Text('外观主题')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text(GradTheme.themeModeLabel(this.appearance.themeMode))
                .fontSize(12)
                .fontColor(GradTheme.PRIMARY);
            }
            .width('100%');

            Row({ space: 8 }) {
              this.pillToggleBtn({
                label: '跟随系统', active: this.appearance.themeMode === 'system', onTap: () => {
                  GradHaptics.tick();
                  const next: GradAppearanceConfig = this.appearance;
                  next.themeMode = 'system';
                  void this.saveAppearanceUpdate(next);
                }
              });
              this.pillToggleBtn({
                label: '白天', active: this.appearance.themeMode === 'light', onTap: () => {
                  GradHaptics.tick();
                  const next: GradAppearanceConfig = this.appearance;
                  next.themeMode = 'light';
                  void this.saveAppearanceUpdate(next);
                }
              });
              this.pillToggleBtn({
                label: '夜间', active: this.appearance.themeMode === 'dark', onTap: () => {
                  GradHaptics.tick();
                  const next: GradAppearanceConfig = this.appearance;
                  next.themeMode = 'dark';
                  void this.saveAppearanceUpdate(next);
                }
              });
            }
            .width('100%');

            // 液态玻璃沉浸光感开关（严格作用于悬浮底栏与半模态功能层）
            this.settingToggleRow({
              label: '悬浮底栏与弹层液态玻璃',
              checked: this.appearance.liquidGlass,
              onChange: (v: boolean) => {
                const next: GradAppearanceConfig = this.appearance;
                next.liquidGlass = v;
                void this.saveAppearanceUpdate(next);
              }
            });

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

            // 本地自定义称呼（用于首页问候与好友课表分享）
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text('自定义称呼')
                  .fontSize(14)
                  .fontColor(GradTheme.TEXT);
                Text(this.appearance.nickname.trim().length > 0 ?
                  '当前：' + this.appearance.nickname.trim() : '未设置（默认使用教务姓名）')
                  .fontSize(11.5)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start);

              Button(this.showNicknameEditor ? '收起' : '设置')
                .height(34)
                .padding({ left: 12, right: 12 })
                .fontSize(12.5)
                .fontColor(GradTheme.PRIMARY)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .borderRadius(12)
                .onClick(() => {
                  this.nicknameDraft = this.appearance.nickname;
                  this.showNicknameEditor = !this.showNicknameEditor;
                });
            }
            .width('100%');

            if (this.showNicknameEditor) {
              Row({ space: 8 }) {
                TextInput({ placeholder: '输入称呼（如：小王同学）', text: this.nicknameDraft })
                  .height(40)
                  .layoutWeight(1)
                  .maxLength(24)
                  .backgroundColor(GradTheme.SURFACE_ALT)
                  .borderRadius(10)
                  .onChange((v: string) => { this.nicknameDraft = v; });
                Button('保存')
                  .height(40)
                  .padding({ left: 16, right: 16 })
                  .fontSize(13)
                  .fontColor(Color.White)
                  .backgroundColor(GradTheme.PRIMARY_FILL)
                  .borderRadius(10)
                  .onClick(() => {
                    const next: GradAppearanceConfig = this.appearance;
                    next.nickname = this.nicknameDraft.trim().slice(0, 24);
                    void this.saveAppearanceUpdate(next);
                    this.showNicknameEditor = false;
                    this.getUIContext().getPromptAction().showToast({ message: '已保存称呼设置' });
                  });
              }
              .width('100%');
            }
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
              title: '课表历史版本与一键恢复',
              subtitle: this.timetableHistory.length > 0 ?
                '已自动存档 ' + this.timetableHistory.length.toString() + ' 个历史快照，防止误改或同步覆盖' :
                '每次教务同步或改课前自动备份最近 20 个版本',
              divider: true,
              onTap: () => {
                GradHaptics.tick();
                this.showTimetableHistory = true;
              }
            });
            if (this.activeTimetable !== undefined && this.activeTimetable.termCode.length > 0) {
              this.actionRow({
                title: '按哈工大官方校历一键校准当前课表',
                subtitle: GradTimeUtils.resolveHitCalendar(this.activeTimetable.termCode).calendarLabel,
                divider: true,
                onTap: async () => {
                  if (this.activeTimetable === undefined) return;
                  const info = GradTimeUtils.resolveHitCalendar(this.activeTimetable.termCode);
                  this.activeTimetable.startTimeMs = GradTimeUtils.defaultTermStartMs(this.activeTimetable.termCode);
                  if (this.activeTimetable.totalWeeks < info.totalWeeks) {
                    this.activeTimetable.totalWeeks = info.totalWeeks;
                  }
                  await GradStorage.getInstance().upsertTimetable(this.activeTimetable, true);
                  await this.reloadAll(true);
                  this.getUIContext().getPromptAction().showToast({
                    message: '已对齐哈工大校历：第一周周一 ' + info.startDateYmd
                  });
                }
              });
            }
            this.actionRow({
              title: '调整当前课表开学日期',
              subtitle: this.activeTimetable !== undefined ?
                '当前第一周周一：' + GradTimeUtils.formatFullDateCn(this.activeTimetable.startTimeMs) + ' · 作息已对齐下午13:45/晚18:30' : '暂无课表',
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
                      .fontSize(12.5)
                      .height(36)
                      .padding({ left: 12, right: 12 })
                      .fontColor(GradTheme.DANGER)
                      .backgroundColor(GradTheme.DANGER_BG)
                      .borderRadius(10)
                      .onClick(() => {
                        this.confirmDeleteTimetable(tt);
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
                title: '鸿蒙桌面万能卡片',
                subtitle: '长按桌面空白处 → 添加服务卡片 → 搜索「工大研助手」（支持 2×2 / 2×4）',
                divider: false,
                onTap: () => {
                  try {
                    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
                    void WidgetBridge.syncFromStorage(ctx);
                  } catch (_) {
                  }
                  this.getUIContext().getPromptAction().showToast({
                    message: '已刷新桌面卡片快照！可在手机桌面双指捏合 → 服务卡片添加「工大研今日日程」'
                  });
                }
              });
              this.actionRow({
                title: '隐私政策与用户协议', subtitle: '查看数据保护说明、撤回同意与清除数据', divider: true, onTap: () => {
                  this.openPage('pages/PrivacyPolicyPage', { 'tab': 'privacy' });
                }
              });
              this.actionRow({
                title: '关于工大研助手', subtitle: 'v' + ComplianceConfig.APP_VERSION + ' · 非官方声明、联系开发者与备案信息', divider: true, onTap: () => {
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
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private profileSettingsCard() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('培养身份与常驻基地')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('自动联动学分目标、当地天气、基地情报源与首页焦点')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Text(ResearchHubHelper.profileBadgeText(this.profile))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(10)
          .backgroundColor(GradTheme.PRIMARY_SOFT);
      }
      .width('100%');

      Text('培养类别')
        .fontSize(12)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%');

      Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
        ForEach(GRAD_TRACK_OPTIONS, (opt: TrackOption) => {
          Text(opt.shortLabel)
            .fontSize(12.5)
            .fontWeight(this.profile.track === opt.id ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.profile.track === opt.id ? Color.White : GradTheme.TEXT_SECONDARY)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(14)
            .backgroundColor(this.profile.track === opt.id ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
            .onClick(() => {
              GradHaptics.tick();
              const next: GradProfileConfig = this.profile;
              next.track = opt.id;
              void this.saveProfileUpdate(next, false);
            });
        }, (opt: TrackOption) => opt.id);
      }
      .width('100%');

      Text('常驻校区 / 异地基地')
        .fontSize(12)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%');

      Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
        ForEach(GRAD_BASE_OPTIONS, (opt: BaseOption) => {
          Text(opt.shortLabel)
            .fontSize(12.5)
            .fontWeight(this.profile.baseId === opt.id ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.profile.baseId === opt.id ? Color.White : GradTheme.TEXT_SECONDARY)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(14)
            .backgroundColor(this.profile.baseId === opt.id ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
            .onClick(() => {
              GradHaptics.tick();
              const next: GradProfileConfig = this.profile;
              next.baseId = opt.id;
              void this.saveProfileUpdate(next, false);
            });
        }, (opt: BaseOption) => opt.id);
      }
      .width('100%');

      if (this.profile.baseId === 'enterprise') {
        Column({ space: 8 }) {
          Text('企业基地所在城市（免定位获取当地天气）')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .width('100%');
          Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
            ForEach(ENTERPRISE_CITY_KEYS, (cityKey: string, idx: number) => {
              Text(ENTERPRISE_CITY_LABELS[idx])
                .fontSize(12)
                .fontColor(this.profile.enterpriseCityKey === cityKey ? Color.White : GradTheme.TEXT_SECONDARY)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(10)
                .backgroundColor(this.profile.enterpriseCityKey === cityKey ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
                .onClick(() => {
                  const next: GradProfileConfig = this.profile;
                  next.enterpriseCityKey = cityKey;
                  void this.saveProfileUpdate(next, false);
                });
            }, (cityKey: string) => cityKey);
          }
          .width('100%');

          TextInput({ placeholder: '自定义企业/基地简称（如：航天五院基地）', text: this.customBaseDraft })
            .height(38)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(10)
            .onChange((v: string) => { this.customBaseDraft = v; });
        }
        .width('100%');
      }

      // 校企双导师信息（折叠收纳，供导出 Markdown 实践月报自动填充抬头）
      Row() {
        Text('校内 / 企业双导师姓名（月报抬头）')
          .fontSize(12.5)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .layoutWeight(1);
        Text(this.showAdvisorEditor ? '收起' : '填写')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .onClick(() => { this.showAdvisorEditor = !this.showAdvisorEditor; });
      }
      .width('100%');

      if (this.showAdvisorEditor) {
        Row({ space: 8 }) {
          TextInput({ placeholder: '校内导师', text: this.schoolAdvisorDraft })
            .layoutWeight(1).height(38).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
            .onChange((v: string) => { this.schoolAdvisorDraft = v; });
          TextInput({ placeholder: '企业/基地导师', text: this.enterpriseAdvisorDraft })
            .layoutWeight(1).height(38).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
            .onChange((v: string) => { this.enterpriseAdvisorDraft = v; });
        }
        .width('100%');
      }

      Button('一键同步学分目标、基地情报源与天气')
        .width('100%')
        .height(40)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY_FILL)
        .borderRadius(12)
        .clickEffect(GradTheme.lightPressFeedback())
        .onClick(() => {
          const next: GradProfileConfig = this.profile;
          next.customBaseName = this.customBaseDraft.trim();
          next.schoolAdvisor = this.schoolAdvisorDraft.trim();
          next.enterpriseAdvisor = this.enterpriseAdvisorDraft.trim();
          void this.saveProfileUpdate(next, true);
        });
    }
    .width('100%')
    .padding(14)
    .glassCard()
    .borderRadius(20);
  }

  @Builder
  private pillToggleBtn(p: PillParams) {
    Text(p.label)
      .fontSize(13)
      .fontWeight(p.active ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(p.active ? Color.White : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(38)
      .layoutWeight(1)
      .borderRadius(19)
      .backgroundColor(p.active ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
      .border({ width: 0.6, color: p.active ? Color.Transparent : GradTheme.DIVIDER })
      .scale({ x: p.active ? 1.0 : 0.985, y: p.active ? 1.0 : 0.985 })
      .clickEffect(GradTheme.lightPressFeedback())
      .animation({ curve: GradTheme.springFast() })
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
    .border(p.divider ? { width: { top: 1 }, color: GradTheme.DIVIDER } : { width: 0 })
    .clickEffect(GradTheme.pressFeedback())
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
        // 顶部：课程标题 + 节次时间 + 右侧环形课程进度 + 显式关闭按钮（符合 Apple HIG Sheets & Mobility 规范）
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
                .color(GradTheme.capsuleStyle(course.name, course.colorIndex, this.appearance.colorSeed, this.isDarkTheme()).accent)
                .style({ strokeWidth: 5 });
              Text(this.selectedCourseProgress.label)
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT);
            }
            .width(52)
            .height(52);
            Text('课程进度')
              .fontSize(11)
              .fontColor(GradTheme.TEXT_MUTED);
          }
          .alignItems(HorizontalAlign.Center);

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([GradTheme.TEXT_SECONDARY]);
          }
          .width(34)
          .height(34)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .accessibilityText('关闭课程详情')
          .onClick(() => {
            this.selectedCourse = undefined;
          });
        }
        .width('100%')
        .alignItems(VerticalAlign.Top);

        // 清晰区分“纯展示信息”与“可点击动作”，用原生 SymbolGlyph 替代 Emoji
        Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 8, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.person')).fontSize(12).fontColor([GradTheme.TEXT_SECONDARY]);
            Text(course.teacher || '教师待定').fontSize(12).fontColor(GradTheme.TEXT_SECONDARY);
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(10)
          .backgroundColor(GradTheme.SURFACE_ALT);

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.pin')).fontSize(12).fontColor([GradTheme.TEXT_SECONDARY]);
            Text(course.classroom || '教室待定').fontSize(12).fontColor(GradTheme.TEXT_SECONDARY);
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(10)
          .backgroundColor(GradTheme.SURFACE_ALT);

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.calendar')).fontSize(12).fontColor([GradTheme.TEXT_SECONDARY]);
            Text(course.weeksText() || '全学期').fontSize(12).fontColor(GradTheme.TEXT_SECONDARY);
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(10)
          .backgroundColor(GradTheme.SURFACE_ALT);

          if (course.courseProperty.length > 0) {
            Text(course.courseProperty)
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT);
          }
        }
        .width('100%');

        // 明确的可操作快捷条：教学楼导航 + 课程配色切换
        Row({ space: 10 }) {
          if (this.selectedCourseBuilding !== undefined) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.pin'))
                .fontSize(15)
                .fontColor([GradTheme.PRIMARY]);
              Column({ space: 2 }) {
                Text(this.selectedCourseBuilding.name + ' · 步行导航')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.PRIMARY)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
                Text(this.selectedCourseBuilding.campus + ' · ' + this.selectedCourseBuilding.category)
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start);

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(13)
                .fontColor([GradTheme.PRIMARY]);
            }
            .layoutWeight(1)
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(14)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .clickEffect(GradTheme.lightPressFeedback())
            .onClick(() => {
              GradHaptics.tick();
              void this.navigateToClassroom(course.classroom);
            });
          }

          Row({ space: 6 }) {
            Blank()
              .width(12)
              .height(12)
              .borderRadius(6)
              .backgroundColor(GradTheme.courseColor(course.name, course.colorIndex, this.appearance.colorSeed));
            Text('换配色')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.TEXT);
          }
          .height(this.selectedCourseBuilding !== undefined ? 50 : 42)
          .padding({ left: 14, right: 14 })
          .borderRadius(14)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .clickEffect(GradTheme.lightPressFeedback())
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            GradHaptics.tick();
            void this.cycleCourseColor(course);
          });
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
            Text(this.campusWeather?.campusName ?? '哈尔滨校区')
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
              .backgroundColor(GradTheme.SURFACE_ALT)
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
              .backgroundColor(GradTheme.SURFACE_ALT)
              .alignItems(HorizontalAlign.Center);
            }
            .width('100%');

            if (this.selectedCourseWeather.advice.length > 0) {
              Text('出行建议：' + this.selectedCourseWeather.advice)
                .fontSize(12)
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
        .backgroundColor(GradTheme.SURFACE_ALT);

        // 底部双操作栏
        Row({ space: 10 }) {
          Button('删除课程')
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .fontColor(GradTheme.DANGER)
            .backgroundColor(GradTheme.DANGER_BG)
            .borderRadius(12)
            .clickEffect(GradTheme.lightPressFeedback())
            .onClick(() => {
              this.confirmDeleteCourse(course);
            });
          Button('编辑课程')
            .layoutWeight(2)
            .height(44)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
            .clickEffect(GradTheme.lightPressFeedback())
            .onClick(() => {
              this.openAddCourseModal(course);
            });
        }
        .width('100%');
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 26 })
      .alignItems(HorizontalAlign.Start);
  }

  // ==================== 快速周次选择 Sheet ====================

  @Builder
  private weekPickerSheet() {
    Column({ space: 14 }) {
      Row() {
        Text('快速切换教学周')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([GradTheme.TEXT_SECONDARY]);
        }
        .width(34)
        .height(34)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('关闭周次选择')
        .onClick(() => {
          this.showWeekPicker = false;
        });
      }
      .width('100%');

      Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 8, unit: 1 }, cross: { value: 8, unit: 1 } } }) {
        ForEach(this.weekNumbers(), (w: number) => {
          Column({ space: 2 }) {
            Text('第' + w.toString() + '周')
              .fontSize(13)
              .fontWeight(w === this.viewingWeek ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(w === this.viewingWeek ? Color.White : GradTheme.TEXT);
            if (this.activeTimetable !== undefined && w === GradTimeUtils.currentWeek(this.activeTimetable, this.nowMs)) {
              Text('本周')
                .fontSize(10.5)
                .fontColor(w === this.viewingWeek ? '#E6FFFFFF' : GradTheme.PRIMARY);
            }
          }
          .width('22.5%')
          .height(48)
          .borderRadius(12)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(w === this.viewingWeek ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
          .onClick(() => {
            this.jumpToWeek(w, true);
            this.timetableScrolledBottom = false;
            this.showWeekPicker = false;
          });
        }, (w: number) => 'wp_' + w.toString());
      }
      .width('100%');
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
    .alignItems(HorizontalAlign.Start);
  }

  // ==================== 课表显示设置 & 分享图浮层 ====================

  @Builder
  private timetableSettingsSheet() {
      Column({ space: 12 }) {
        Row() {
          Text('课表显示与协作')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .layoutWeight(1);
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([GradTheme.TEXT_SECONDARY]);
          }
          .width(34)
          .height(34)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .accessibilityText('关闭课表设置')
          .onClick(() => {
            this.showTimetableSettings = false;
          });
        }
        .width('100%');

        Row({ space: 8 }) {
          Button('生成当周课表图')
            .layoutWeight(1)
            .height(42)
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
            .onClick(() => {
              void this.captureTimetableSnapshot();
            });
          Button('历史版本 (' + this.timetableHistory.length.toString() + ')')
            .layoutWeight(1)
            .height(42)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.TEXT)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(12)
            .onClick(() => {
              this.showTimetableSettings = false;
              setTimeout(() => {
                this.showTimetableHistory = true;
              }, 120);
            });
          Button('好友共同空闲')
            .layoutWeight(1)
            .height(42)
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(12)
            .onClick(() => {
              this.showTimetableSettings = false;
              this.openPage('pages/FriendTimetablePage');
            });
        }
        .width('100%');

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
            .height(40)
            .fontSize(13.5)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(12)
            .onClick(() => {
              const next: GradAppearanceConfig = this.appearance;
              next.colorSeed = (next.colorSeed + 1) % 10;
              void this.saveAppearanceUpdate(next);
            });
          Button('完成')
            .layoutWeight(1)
            .height(40)
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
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
          this.releaseTimetableSnapshot();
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
            .backgroundColor(GradTheme.SURFACE_ALT);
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
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
            .onClick(() => {
              this.showSnapshotPreview = false;
              this.releaseTimetableSnapshot();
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
            .height(38)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(10)
            .onClick(() => { void this.confirmImportText(); });
        }
        .width('100%');
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 26 })
      .alignItems(HorizontalAlign.Start);
  }

  // ==================== 手动添加 / 编辑课程弹窗（Apple HIG 选择器优先于数字手输） ====================

  @Builder
  private addCourseSheet() {
      Column({ space: 12 }) {
        Row() {
          Text(this.editingCourseId.length > 0 ? '编辑课程 / 组会' : '添加课程 / 组会')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .layoutWeight(1);
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([GradTheme.TEXT_SECONDARY]);
          }
          .width(34)
          .height(34)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .accessibilityText('关闭课程编辑')
          .onClick(() => {
            this.showAddCourse = false;
          });
        }
        .width('100%');

        TextInput({ placeholder: '课程或日程名称（如：课题组周会 / 矩阵分析）', text: this.addCourseName })
          .onChange((v: string) => { this.addCourseName = v; })
          .height(42)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(12);

        if (this.editingCourseId.length === 0) {
          Row({ space: 6 }) {
            ForEach(PERSONAL_SCHEDULE_PRESETS, (preset: string) => {
              Text(preset)
                .fontSize(11.5)
                .fontColor(this.addCourseName === preset ? Color.White : GradTheme.PRIMARY)
                .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                .borderRadius(10)
                .backgroundColor(this.addCourseName === preset ? GradTheme.PRIMARY_FILL : GradTheme.PRIMARY_SOFT)
                .onClick(() => {
                  GradHaptics.tick();
                  this.addCourseName = preset;
                });
            }, (preset: string) => preset);
          }
          .width('100%');
        }

        Row({ space: 8 }) {
          TextInput({ placeholder: '地点（如：正心212）', text: this.addCourseRoom })
            .onChange((v: string) => { this.addCourseRoom = v; })
            .height(42)
            .layoutWeight(1)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(12);
          TextInput({ placeholder: '教师 / 主持', text: this.addCourseTeacher })
            .onChange((v: string) => { this.addCourseTeacher = v; })
            .height(42)
            .layoutWeight(1)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(12);
        }
        .width('100%');

        // 星期横向选择器（取代手输 1-7 数字）
        Column({ space: 6 }) {
          Text('上课星期')
            .fontSize(12)
            .fontColor(GradTheme.TEXT_SECONDARY);
          Row({ space: 6 }) {
            ForEach([1, 2, 3, 4, 5, 6, 7], (d: number) => {
              Text(WEEKDAY_SHORT[d - 1])
                .fontSize(12.5)
                .fontWeight(this.addCourseDay === d ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.addCourseDay === d ? Color.White : GradTheme.TEXT_SECONDARY)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(36)
                .borderRadius(10)
                .backgroundColor(this.addCourseDay === d ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
                .onClick(() => {
                  GradHaptics.tick();
                  this.addCourseDay = d;
                });
            }, (d: number) => 'add_day_' + d.toString());
          }
          .width('100%');
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start);

        // 节次与时长步进器（附带实时时间预览）
        Row({ space: 10 }) {
          Column({ space: 4 }) {
            Text('起始节次')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY);
            Row({ space: 6 }) {
              Button('-')
                .width(34).height(34).padding(0).fontSize(16)
                .fontColor(GradTheme.TEXT).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
                .onClick(() => {
                  if (this.addCourseBegin > 1) {
                    GradHaptics.tick();
                    this.addCourseBegin--;
                  }
                });
              Text('第 ' + this.addCourseBegin.toString() + ' 节')
                .fontSize(13.5).fontWeight(FontWeight.Bold).fontColor(GradTheme.TEXT)
                .layoutWeight(1).textAlign(TextAlign.Center);
              Button('+')
                .width(34).height(34).padding(0).fontSize(16)
                .fontColor(GradTheme.TEXT).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
                .onClick(() => {
                  if (this.addCourseBegin < 12) {
                    GradHaptics.tick();
                    this.addCourseBegin++;
                    if (this.addCourseBegin + this.addCourseCount - 1 > 12) {
                      this.addCourseCount = 13 - this.addCourseBegin;
                    }
                  }
                });
            }
            .width('100%');
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start);

          Column({ space: 4 }) {
            Text('连续节数')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY);
            Row({ space: 6 }) {
              Button('-')
                .width(34).height(34).padding(0).fontSize(16)
                .fontColor(GradTheme.TEXT).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
                .onClick(() => {
                  if (this.addCourseCount > 1) {
                    GradHaptics.tick();
                    this.addCourseCount--;
                  }
                });
              Text(this.addCourseCount.toString() + ' 节')
                .fontSize(13.5).fontWeight(FontWeight.Bold).fontColor(GradTheme.TEXT)
                .layoutWeight(1).textAlign(TextAlign.Center);
              Button('+')
                .width(34).height(34).padding(0).fontSize(16)
                .fontColor(GradTheme.TEXT).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
                .onClick(() => {
                  if (this.addCourseBegin + this.addCourseCount <= 12 && this.addCourseCount < 6) {
                    GradHaptics.tick();
                    this.addCourseCount++;
                  }
                });
            }
            .width('100%');
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start);
        }
        .width('100%');

        Text('时间预览：' +
          this.periods[Math.max(0, Math.min(11, this.addCourseBegin - 1))].startLabel() + ' – ' +
          this.periods[Math.max(0, Math.min(11, this.addCourseBegin + this.addCourseCount - 2))].endLabel())
          .fontSize(12)
          .fontColor(GradTheme.PRIMARY);

        // 常用周次快捷胶囊 + 自定义输入
        Row({ space: 6 }) {
          ForEach(WEEK_PRESETS, (preset: string, idx: number) => {
            Text(WEEK_PRESET_LABELS[idx])
              .fontSize(11.5)
              .fontColor(this.addCourseWeeks === preset ? Color.White : GradTheme.PRIMARY)
              .padding({ left: 9, right: 9, top: 5, bottom: 5 })
              .borderRadius(10)
              .backgroundColor(this.addCourseWeeks === preset ? GradTheme.PRIMARY_FILL : GradTheme.PRIMARY_SOFT)
              .onClick(() => {
                GradHaptics.tick();
                this.addCourseWeeks = preset;
              });
          }, (preset: string) => preset);
        }
        .width('100%');

        TextInput({ placeholder: '上课周次（如 1-16 或 1,3,5-10）', text: this.addCourseWeeks })
          .onChange((v: string) => { this.addCourseWeeks = v; })
          .height(42)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(12);

        Row({ space: 10 }) {
          Button('取消')
            .layoutWeight(1)
            .height(42)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(12)
            .onClick(() => { this.showAddCourse = false; });
          Button(this.editingCourseId.length > 0 ? '保存修改' : '添加课程')
            .layoutWeight(1)
            .height(42)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
            .onClick(() => { void this.saveManualCourse(); });
        }
        .width('100%');
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 26 })
      .alignItems(HorizontalAlign.Start);
  }

  // ==================== 课表历史版本与恢复 Sheet ====================

  @Builder
  private timetableHistorySheet() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('课表历史版本恢复')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('每次教务同步或手改课表前自动存档（最多保留 20 版）')
            .fontSize(11.5)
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
        .onClick(() => {
          this.showTimetableHistory = false;
        });
      }
      .width('100%');

      if (this.timetableHistory.length === 0) {
        Text('暂无历史快照。当你下次重新同步教务课表或修改/删除课程时，系统会自动保存一份回滚快照。')
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .width('100%')
          .padding(16)
          .borderRadius(14)
          .backgroundColor(GradTheme.SURFACE_ALT);
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.timetableHistory, (entry: TimetableHistoryEntry) => {
              Row({ space: 10 }) {
                Column({ space: 3 }) {
                  Text(entry.timetableName + '（' + entry.snapshot.courses.length.toString() + ' 门课）')
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis });
                  Text(entry.reason + ' · ' + GradTimeUtils.formatDateYMD(entry.savedAt))
                    .fontSize(11.5)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start);

                Button('恢复')
                  .height(32)
                  .padding({ left: 12, right: 12 })
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Color.White)
                  .backgroundColor(GradTheme.PRIMARY_FILL)
                  .borderRadius(10)
                  .onClick(() => {
                    void this.restoreHistoryVersion(entry);
                  });
              }
              .width('100%')
              .padding(12)
              .borderRadius(14)
              .backgroundColor(GradTheme.SURFACE_ALT);
            }, (entry: TimetableHistoryEntry) => entry.id);
          }
        }
        .constraintSize({ maxHeight: 360 })
        .scrollBar(BarState.Off);
      }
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
          .backgroundColor(GradTheme.PRIMARY_FILL)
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

  @Builder
  private onboardingSheetHost() {
    OnboardingSheet({
      initialTrack: this.profile.track,
      initialBase: this.profile.baseId,
      onFinishLogin: (track: GradTrackId, baseId: GradBaseId) => {
        this.showOnboarding = false;
        void this.applyOnboardingProfile(track, baseId).then(() => {
          this.openPage('pages/GradLoginPage');
        });
      },
      onFinishDemo: (track: GradTrackId, baseId: GradBaseId) => {
        this.showOnboarding = false;
        void this.applyOnboardingProfile(track, baseId).then(() => {
          void this.enableDemoMode();
        });
      },
      onFinishSkip: (track: GradTrackId, baseId: GradBaseId) => {
        this.showOnboarding = false;
        void this.applyOnboardingProfile(track, baseId);
      }
    });
  }

  @Builder
  private spotlightSheetHost() {
    SpotlightSheet({
      timetable: this.activeTimetable,
      notices: this.marketItems,
      onClose: () => {
        this.showSpotlight = false;
      },
      onSelectCourse: (course: GradCourse) => {
        this.openCourseDetail(course);
      },
      onSelectBuilding: (building: HitBuildingInfo) => {
        void this.navigateToClassroom(building.name);
      },
      onSelectNotice: (notice: MarketIntelItem) => {
        if (notice.sourceUrl.startsWith('http://') || notice.sourceUrl.startsWith('https://')) {
          this.openPage('pages/WebBrowserPage', { 'title': notice.title, 'url': notice.sourceUrl });
        } else {
          this.currentTab = 2;
          try { this.tabsCtrl.changeIndex(2); } catch (_) {}
        }
      },
      onSelectContact: (q: string) => {
        this.openPage('pages/CampusContactsPage', { 'initialQuery': q });
      },
      onSelectPeople: (q: string) => {
        this.openPage('pages/PeopleSearchPage', { 'initialQuery': q });
      }
    });
  }

  @Builder
  private shuttleSheetHost() {
    ShuttleAndRoomsSheet({
      onClose: () => {
        this.showShuttle = false;
      },
      onOpenEmptyClassroomPortal: () => {
        this.openPage('pages/WebBrowserPage', {
          'title': '本部场地课表（空教室）',
          'url': GradEasUrls.GCOURSE_CLASSROOM_PAGE
        });
      },
      onNavigateBuilding: (building: HitBuildingInfo) => {
        void this.navigateToClassroom(building.name);
      }
    });
  }
}
