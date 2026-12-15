/**
 * GradTheme.ets — 工大研助手 v1.3.0 视觉主题、弥散渐变墙纸、胶囊玻璃配色与课程进度计算。
 */
import { GradCourse } from '../model/GradModels';

export const STATUS_BAR_KEY: string = 'grad_status_bar_vp';
export const NAV_BAR_KEY: string = 'grad_nav_bar_vp';
export const DATA_REVISION_KEY: string = 'grad_data_revision';

export class WallpaperPreset {
  id: string = 'aurora';
  name: string = '极光蓝紫';
  subtitle: string = '通透弥散玻璃感';
  startColor: string = '#DCE8FF';
  midColor: string = '#EEF0FF';
  endColor: string = '#FCE8F3';
  glassCardBg: string = '#CCFFFFFF';
  glassBarBg: string = '#E6FFFFFF';
  previewDot: string = '#6366F1';
  /** 墙纸上的三团弥散光斑（液态玻璃需要有色彩变化的背景，模糊才看得出来） */
  orbA: string = '#A78BFA';
  orbB: string = '#60A5FA';
  orbC: string = '#F472B6';
  /** 玻璃材质着色（叠加在背景模糊之上） */
  glassTint: string = '#47FFFFFF';

  constructor(id: string, name: string, subtitle: string,
    startColor: string, midColor: string, endColor: string,
    glassCardBg: string, glassBarBg: string, previewDot: string,
    orbA: string = '#A78BFA', orbB: string = '#60A5FA', orbC: string = '#F472B6',
    glassTint: string = '#47FFFFFF') {
    this.id = id;
    this.name = name;
    this.subtitle = subtitle;
    this.startColor = startColor;
    this.midColor = midColor;
    this.endColor = endColor;
    this.glassCardBg = glassCardBg;
    this.glassBarBg = glassBarBg;
    this.previewDot = previewDot;
    this.orbA = orbA;
    this.orbB = orbB;
    this.orbC = orbC;
    this.glassTint = glassTint;
  }
}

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

  /** 液态玻璃材质参数：背景模糊半径 / 饱和度增强 / 亮度 */
  static readonly GLASS_BLUR: number = 24;
  static readonly GLASS_SATURATION: number = 1.85;
  static readonly GLASS_BRIGHTNESS: number = 1.06;
  /** 卡片玻璃着色（固定常量，避免在 @Styles 中读取组件状态） */
  static readonly GLASS_TINT: string = '#1FFFFFFF';
  static readonly GLASS_SHEET_TINT: string = '#59FFFFFF';
  /** 玻璃高光描边：上/左亮，右/下暗，模拟光从左上方打到玻璃边缘 */
  static readonly GLASS_EDGE_TOP: string = '#F2FFFFFF';
  static readonly GLASS_EDGE_LEFT: string = '#99FFFFFF';
  static readonly GLASS_EDGE_RIGHT: string = '#40FFFFFF';
  static readonly GLASS_EDGE_BOTTOM: string = '#26FFFFFF';
  /** 玻璃内部的二级胶囊/小块（玻璃上的玻璃） */
  static readonly GLASS_INNER: string = '#26FFFFFF';

  /** 弥散渐变墙纸预设：底色渐变 + 三团高饱和光斑，保证玻璃模糊有可见的色彩流动 */
  static readonly WALLPAPERS: WallpaperPreset[] = [
    new WallpaperPreset('aurora', '极光蓝紫', '蓝紫粉弥散光斑', '#A5B4FC', '#C4B5FD', '#F9A8D4',
      '#1FFFFFFF', '#1AFFFFFF', '#6366F1', '#7C3AED', '#2563EB', '#EC4899', '#1FFFFFFF'),
    new WallpaperPreset('iceblue', '冰雪哈工', '冰川蓝青光斑', '#93C5FD', '#7DD3FC', '#99F6E4',
      '#1FFFFFFF', '#1AFFFFFF', '#0A4DA2', '#2563EB', '#0891B2', '#6366F1', '#1FFFFFFF'),
    new WallpaperPreset('warm', '暖霞流光', '桃杏暖紫光斑', '#FDBA74', '#FDA4AF', '#D8B4FE',
      '#1FFFFFFF', '#1AFFFFFF', '#EA580C', '#F43F5E', '#EC4899', '#9333EA', '#1FFFFFFF'),
    new WallpaperPreset('minimal', '极简雾白', '低干扰灰蓝光斑', '#CBD5E1', '#E2E8F0', '#C7D2FE',
      '#59FFFFFF', '#4DFFFFFF', '#64748B', '#94A3B8', '#818CF8', '#CBD5E1', '#59FFFFFF')
  ];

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

  /** 胶囊玻璃柔和色板（半透明马卡龙磨砂，深墨色标题） */
  static readonly CAPSULE_PALETTE: CapsuleColorStyle[] = [
    new CapsuleColorStyle('#D8D9FF', '#E6DBFF', '#A5B4FC', '#1E2A6B', '#4B558E', '#4F46E5'),
    new CapsuleColorStyle('#CCE9FF', '#DCF4FF', '#93C5FD', '#0C3B6E', '#3B6691', '#0284C7'),
    new CapsuleColorStyle('#EED6FF', '#F9DEFF', '#D8B4FE', '#4A1D6B', '#734B91', '#9333EA'),
    new CapsuleColorStyle('#CCF5E7', '#DEF9F0', '#6EE7B7', '#064E3B', '#2E725E', '#059669'),
    new CapsuleColorStyle('#FFE2CC', '#FFEEE0', '#FDBA74', '#7C2D12', '#9A5438', '#EA580C'),
    new CapsuleColorStyle('#FFD6E7', '#FFE5F0', '#F9A8D4', '#831843', '#9D466A', '#DB2777'),
    new CapsuleColorStyle('#DCF4C6', '#ECFAD9', '#A3E635', '#365314', '#567332', '#65A30D'),
    new CapsuleColorStyle('#CCEBF0', '#DFF5F8', '#67E8F9', '#164E63', '#3D7184', '#0891B2'),
    new CapsuleColorStyle('#FEF0C3', '#FFF6D8', '#FCD34D', '#78350F', '#965A2B', '#D97706'),
    new CapsuleColorStyle('#E2E8F8', '#EEF2FF', '#94A3B8', '#1E293B', '#475569', '#334155')
  ];

  static wallpaperById(id: string): WallpaperPreset {
    for (let i: number = 0; i < GradTheme.WALLPAPERS.length; i++) {
      if (GradTheme.WALLPAPERS[i].id === id) {
        return GradTheme.WALLPAPERS[i];
      }
    }
    return GradTheme.WALLPAPERS[0];
  }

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

  static capsuleStyle(courseName: string, colorIndex: number = -1, seed: number = 0): CapsuleColorStyle {
    const idx: number = GradTheme.colorIndexFor(courseName, colorIndex, seed);
    return GradTheme.CAPSULE_PALETTE[idx % GradTheme.CAPSULE_PALETTE.length];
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
