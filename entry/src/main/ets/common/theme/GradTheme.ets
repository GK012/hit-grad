/**
 * GradTheme.ets — 工大研助手视觉与动效主题：纯净液态玻璃（Liquid Glass + ImmersiveMaterial）、物理弹簧曲线与高对比课程胶囊色板。
 *
 * 设计要点（汲取 GitHub 开源液态玻璃组件库与 HarmonyOS NEXT API 26 ImmersiveMaterial 实践）：
 *  - 底色保持克制高可读的白天/夜间基底 + 极柔和的顶栏环境柔光（绝不花哨抢字）；
 *  - 卡片、悬浮胶囊、顶栏采用原生 uiMaterial.ImmersiveMaterial + backgroundEffect 实时模糊折射 + 1px 镜面斜向高光描边；
 *  - 统一物理弹簧曲线（curves.springMotion）与原生回弹按压反馈（ClickEffectLevel.MIDDLE），实现丝滑跟手交互。
 */
import { curves, uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { GradCourse } from '../model/GradModels';

export const STATUS_BAR_KEY: string = 'grad_status_bar_vp';
export const NAV_BAR_KEY: string = 'grad_nav_bar_vp';
export const DATA_REVISION_KEY: string = 'grad_data_revision';
export const SYSTEM_DARK_KEY: string = 'grad_system_dark';
export const WINDOW_WIDTH_VP_KEY: string = 'grad_window_width_vp';
export const WIDGET_TARGET_TAB_KEY: string = 'grad_widget_target_tab';

export class CapsuleColorStyle {
  bgTop: string = '#E8DCFF';
  bgBottom: string = '#F2E7FF';
  border: string = '#B8A2F7';
  titleColor: string = '#2E1A5F';
  subColor: string = '#5E4B8B';
  accent: string = '#7C3AED';

  constructor(bgTop: string, bgBottom: string, border: string,
    titleColor: string, subColor: string, accent: string) {
    this.bgTop = bgTop;
    this.bgBottom = bgBottom;
    this.border = border;
    this.titleColor = titleColor;
    this.subColor = subColor;
    this.accent = accent;
  }
}

export class CourseProgressInfo {
  current: number = 0;
  total: number = 1;
  percent: number = 0;
  label: string = '0/1';
}

export class GradTheme {
  static readonly BG: Resource = $r('app.color.grad_bg');
  static readonly SURFACE: Resource = $r('app.color.grad_surface');
  static readonly SURFACE_ALT: Resource = $r('app.color.grad_surface_alt');
  static readonly PRIMARY: Resource = $r('app.color.grad_primary');
  /** 专用于主按钮/高亮胶囊白字背景：白天 #0A4DA2 (8.09:1)，夜间 #2563EB (4.93:1)，严格满足 WCAG AA >= 4.5:1 */
  static readonly PRIMARY_FILL: Resource = $r('app.color.grad_primary_fill');
  static readonly PRIMARY_SOFT: Resource = $r('app.color.grad_primary_soft');
  static readonly ACCENT: Resource = $r('app.color.grad_accent');
  static readonly TEXT: Resource = $r('app.color.grad_text');
  static readonly TEXT_SECONDARY: Resource = $r('app.color.grad_text_secondary');
  static readonly TEXT_MUTED: Resource = $r('app.color.grad_text_muted');
  static readonly DIVIDER: Resource = $r('app.color.grad_divider');
  static readonly SUCCESS: Resource = $r('app.color.grad_success');
  static readonly SUCCESS_BG: Resource = $r('app.color.grad_success_bg');
  static readonly WARNING: Resource = $r('app.color.grad_warning');
  static readonly WARNING_BG: Resource = $r('app.color.grad_warning_bg');
  static readonly DANGER: Resource = $r('app.color.grad_danger');
  static readonly DANGER_BG: Resource = $r('app.color.grad_danger_bg');

  /** 液态玻璃材质参数：背景模糊半径 / 饱和度增强 / 亮度（白天与夜间自适应） */
  static readonly GLASS_BLUR: number = 30;
  static readonly GLASS_SATURATION: number = 1.65;
  static readonly GLASS_BRIGHTNESS_LIGHT: number = 1.04;
  static readonly GLASS_BRIGHTNESS_DARK: number = 0.92;
  /** 白天/夜间高可读半透玻璃底色（既能透出滚动内容折射，又保证正文字体清晰锐利） */
  static readonly GLASS_TINT: string = '#B8FFFFFF';
  static readonly GLASS_TINT_DARK: string = '#AD171F2C';
  static readonly GLASS_SHEET_TINT: string = '#D9FFFFFF';
  static readonly GLASS_SHEET_TINT_DARK: string = '#DB161E2B';
  /** 1px 镜面斜向高光描边：左上亮、右下柔，模拟光学玻璃边缘折射 */
  static readonly GLASS_EDGE_TOP: string = '#F2FFFFFF';
  static readonly GLASS_EDGE_LEFT: string = '#B3FFFFFF';
  static readonly GLASS_EDGE_RIGHT: string = '#4DFFFFFF';
  static readonly GLASS_EDGE_BOTTOM: string = '#33FFFFFF';
  static readonly GLASS_EDGE_TOP_DARK: string = '#47FFFFFF';
  static readonly GLASS_EDGE_LEFT_DARK: string = '#2EFFFFFF';
  static readonly GLASS_EDGE_RIGHT_DARK: string = '#17FFFFFF';
  static readonly GLASS_EDGE_BOTTOM_DARK: string = '#12FFFFFF';
  /** 玻璃内部的二级胶囊/小块（玻璃上的薄片玻璃） */
  static readonly GLASS_INNER: string = '#7AFFFFFF';
  static readonly GLASS_INNER_DARK: string = '#52253145';

  /** 全局物理弹簧动效参数与按压回弹效果 */
  static springFast(): ICurve {
    return curves.springMotion(0.28, 0.82);
  }

  static springSmooth(): ICurve {
    return curves.springMotion(0.36, 0.80);
  }

  static springGentle(): ICurve {
    return curves.springMotion(0.45, 0.84);
  }

  static pressFeedback(): ClickEffect {
    return { level: ClickEffectLevel.MIDDLE, scale: 0.965 };
  }

  static lightPressFeedback(): ClickEffect {
    return { level: ClickEffectLevel.MIDDLE, scale: 0.94 };
  }

  /** 解析当前生效的深浅色状态：支持 'system'（跟随系统）| 'light' | 'dark'。 */
  static resolveIsDark(themeMode: string, systemIsDark: boolean): boolean {
    if (themeMode === 'dark') {
      return true;
    }
    if (themeMode === 'system') {
      return systemIsDark;
    }
    return false;
  }

  static themeModeLabel(themeMode: string): string {
    if (themeMode === 'dark') {
      return '夜间模式';
    }
    if (themeMode === 'system') {
      return '跟随系统';
    }
    return '白天模式';
  }

  /** 判断当前设备系统是否达到 HarmonyOS 7.0 (API 26) 且支持原生液态玻璃 API（避免 API 23/24 手机及 PC 启动崩溃）。 */
  static supportsApi26Material(): boolean {
    try {
      return deviceInfo.sdkApiVersion >= 26 && uiMaterial.isImmersiveMaterialSupported();
    } catch (_) {
      return false;
    }
  }

  /**
   * API 23~26 安全版液态玻璃构建：避免低版本鸿蒙设备在调用点直接访问 uiMaterial.ImmersiveStyle 导致崩溃。
   */
  static safeImmersiveMaterial(
    thick: boolean,
    interactive: boolean,
    isDark: boolean = false,
    enabled: boolean = true
  ): uiMaterial.ImmersiveMaterial | undefined {
    if (!enabled || !GradTheme.supportsApi26Material()) {
      return undefined;
    }
    try {
      const style: uiMaterial.ImmersiveStyle = thick ?
        uiMaterial.ImmersiveStyle.THICK : uiMaterial.ImmersiveStyle.THIN;
      return GradTheme.buildImmersiveMaterial(style, interactive, isDark, enabled);
    } catch (_) {
    }
    return undefined;
  }

  /** 创建 HarmonyOS API 26 原生沉浸光感液态玻璃材质（自动按设备支持度优雅降级）。 */
  static buildImmersiveMaterial(
    style: uiMaterial.ImmersiveStyle,
    interactive: boolean,
    isDark: boolean = false,
    enabled: boolean = true
  ): uiMaterial.ImmersiveMaterial | undefined {
    if (!enabled || !GradTheme.supportsApi26Material()) {
      return undefined;
    }
    try {
      const tint: string = isDark ? '#24141C28' : '#26FFFFFF';
      const light: string = isDark ? '#6693C5FD' : '#E6FFFFFF';
      return new uiMaterial.ImmersiveMaterial({
        style: style,
        materialColor: tint,
        colorInvert: false,
        applyShadow: true,
        interactive: interactive,
        lightEffect: { color: light }
      });
    } catch (_) {
    }
    return undefined;
  }

  /** 给 #RRGGBB 加透明度（alphaHex 如 'CC'）；已带透明度的 #AARRGGBB 会替换透明度。 */
  static withAlpha(hex: string, alphaHex: string): string {
    if (hex.length === 7) {
      return '#' + alphaHex + hex.substring(1);
    }
    if (hex.length === 9) {
      return '#' + alphaHex + hex.substring(3);
    }
    return hex;
  }

  /** 经典饱和色板（高对比白字） */
  static readonly COURSE_PALETTE: string[] = [
    '#2563EB', // 工大蓝
    '#0F766E', // 青黛绿
    '#7C3AED', // 学术紫
    '#C2410C', // 暖陶橙
    '#0369A1', // 深海蓝
    '#BE185D', // 绛红
    '#4338CA', // 靛青
    '#15803D', // 松石绿
    '#B45309', // 琥珀棕
    '#0E7490'  // 湖蓝
  ];

  /** 浅色模式课程胶囊色板（清爽柔和底色 + 高对比深墨字，全部 >= 7:1） */
  static readonly CAPSULE_PALETTE: CapsuleColorStyle[] = [
    new CapsuleColorStyle('#E0E7FF', '#EEF2FF', '#A5B4FC', '#1E2A6B', '#374178', '#4F46E5'),
    new CapsuleColorStyle('#D7EEFF', '#E8F6FF', '#93C5FD', '#0C3B6E', '#25537D', '#0284C7'),
    new CapsuleColorStyle('#F0DCFF', '#F7EBFF', '#D8B4FE', '#4A1D6B', '#603580', '#9333EA'),
    new CapsuleColorStyle('#D2F5E8', '#E6FAF2', '#6EE7B7', '#064E3B', '#1F634F', '#059669'),
    new CapsuleColorStyle('#FFE7D4', '#FFF2E8', '#FDBA74', '#7C2D12', '#8C4024', '#EA580C'),
    new CapsuleColorStyle('#FFDCEB', '#FFECF4', '#F9A8D4', '#831843', '#8C2F57', '#DB2777'),
    new CapsuleColorStyle('#E2F5CF', '#EFFAE2', '#A3E635', '#365314', '#4A6826', '#65A30D'),
    new CapsuleColorStyle('#D4F0F5', '#E7F7FA', '#67E8F9', '#164E63', '#2B6275', '#0891B2'),
    new CapsuleColorStyle('#FEF2CA', '#FFF8DF', '#FCD34D', '#78350F', '#87481B', '#D97706'),
    new CapsuleColorStyle('#E5ECF6', '#F1F5F9', '#94A3B8', '#1E293B', '#3D4B5E', '#334155')
  ];

  /** 夜间模式课程胶囊色板（深邃宝石色调 + 高对比浅白标题 #F8FAFC >= 11:1 & 清晰副文 #CBD5E1 >= 7.5:1） */
  static readonly CAPSULE_PALETTE_DARK: CapsuleColorStyle[] = [
    new CapsuleColorStyle('#1E2A4A', '#19233E', '#4F6BD9', '#F8FAFC', '#CBD5E1', '#818CF8'),
    new CapsuleColorStyle('#132E45', '#10263A', '#3888C9', '#F8FAFC', '#CBD5E1', '#38BDF8'),
    new CapsuleColorStyle('#2E1E47', '#26183B', '#8B5CF6', '#F8FAFC', '#D8D4F0', '#C084FC'),
    new CapsuleColorStyle('#12342C', '#0E2A24', '#2EA37B', '#F8FAFC', '#CBE5DC', '#34D399'),
    new CapsuleColorStyle('#3C2418', '#311D13', '#D97336', '#F8FAFC', '#E6D0C3', '#FB923C'),
    new CapsuleColorStyle('#3D1D30', '#321727', '#C94B84', '#F8FAFC', '#E8CCD9', '#F472B6'),
    new CapsuleColorStyle('#233418', '#1C2A13', '#76A832', '#F8FAFC', '#D4E4C8', '#A3E635'),
    new CapsuleColorStyle('#14333D', '#102A33', '#2F95AD', '#F8FAFC', '#C8E1E8', '#22D3EE'),
    new CapsuleColorStyle('#3B2D14', '#302410', '#C99124', '#F8FAFC', '#E6DAC2', '#FBBF24'),
    new CapsuleColorStyle('#222C3C', '#1C2432', '#5B6C85', '#F8FAFC', '#CBD5E1', '#94A3B8')
  ];

  static colorIndexFor(courseName: string, explicitIndex: number = -1, seed: number = 0): number {
    const len: number = GradTheme.COURSE_PALETTE.length;
    if (explicitIndex >= 0 && explicitIndex < len) {
      return (explicitIndex + Math.max(0, seed)) % len;
    }
    let hash: number = 0;
    for (let i: number = 0; i < courseName.length; i++) {
      hash = (hash * 31 + courseName.charCodeAt(i)) & 0x7fffffff;
    }
    return (hash + Math.max(0, seed)) % len;
  }

  static courseColor(courseName: string, colorIndex: number = -1, seed: number = 0): string {
    return GradTheme.COURSE_PALETTE[GradTheme.colorIndexFor(courseName, colorIndex, seed)];
  }

  static capsuleStyle(courseName: string, colorIndex: number = -1, seed: number = 0, isDark: boolean = false): CapsuleColorStyle {
    const idx: number = GradTheme.colorIndexFor(courseName, colorIndex, seed);
    const list: CapsuleColorStyle[] = isDark ? GradTheme.CAPSULE_PALETTE_DARK : GradTheme.CAPSULE_PALETTE;
    return list[idx % list.length];
  }

  /** 计算课程当前授课进度（如第 13/16 次课）。 */
  static courseProgress(course: GradCourse, currentWeek: number): CourseProgressInfo {
    const info: CourseProgressInfo = new CourseProgressInfo();
    if (course.weeks.length === 0) {
      info.current = 0;
      info.total = 1;
      info.percent = 0;
      info.label = '0/0';
      return info;
    }
    const sorted: number[] = course.weeks.slice().sort((a: number, b: number): number => a - b);
    let done: number = 0;
    for (let i: number = 0; i < sorted.length; i++) {
      if (sorted[i] <= currentWeek) {
        done++;
      }
    }
    info.current = done;
    info.total = sorted.length;
    info.percent = Math.round((done / sorted.length) * 100);
    info.label = done.toString() + '/' + sorted.length.toString();
    return info;
  }
}

/**
 * Tabs 底栏跨 API 版本安全修饰器：
 * - HarmonyOS 7.0 (API 26+) 启用原生悬浮液态玻璃底栏 barFloatingStyle；
 * - HarmonyOS 6.1 (API 23~25，含 Mate 60 与 MateBook Pro S PC) 自动降级为原生磨砂底栏，彻底避免 undefined is not callable 启动闪退。
 */
export class FloatingTabsModifier implements AttributeModifier<TabsAttribute> {
  private navBarInset: number;
  private isDark: boolean;
  private liquidGlass: boolean;

  constructor(navBarInset: number, isDark: boolean, liquidGlass: boolean) {
    this.navBarInset = navBarInset;
    this.isDark = isDark;
    this.liquidGlass = liquidGlass;
  }

  applyNormalAttribute(instance: TabsAttribute): void {
    if (GradTheme.supportsApi26Material()) {
      try {
        instance.barFloatingStyle({
          barSideMargin: 18,
          barBottomMargin: Math.max(10, this.navBarInset),
          adaptToHandedness: true,
          systemMaterial: GradTheme.safeImmersiveMaterial(false, true, this.isDark, this.liquidGlass)
        });
        return;
      } catch (_) {
      }
    }
    instance.barBackgroundColor(this.isDark ? '#EB151C28' : '#F2FFFFFF');
    instance.barBackgroundBlurStyle(BlurStyle.COMPONENT_THICK);
  }
}

/**
 * 通用组件 API 26 systemMaterial 安全修饰器：
 * 仅在 API 26+ 且支持 ImmersiveMaterial 时调用 instance.systemMaterial，低版本静默跳过不崩溃。
 */
export class SafeSystemMaterialModifier implements AttributeModifier<CommonAttribute> {
  private thick: boolean;
  private interactive: boolean;
  private isDark: boolean;
  private enabled: boolean;

  constructor(thick: boolean, interactive: boolean, isDark: boolean, enabled: boolean) {
    this.thick = thick;
    this.interactive = interactive;
    this.isDark = isDark;
    this.enabled = enabled;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    if (!this.enabled || !GradTheme.supportsApi26Material()) {
      return;
    }
    try {
      const mat: uiMaterial.ImmersiveMaterial | undefined =
        GradTheme.safeImmersiveMaterial(this.thick, this.interactive, this.isDark, this.enabled);
      if (mat !== undefined) {
        instance.systemMaterial(mat);
      }
    } catch (_) {
    }
  }
}
