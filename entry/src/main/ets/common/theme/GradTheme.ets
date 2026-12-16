/**
 * GradTheme.ets — 工大研助手视觉与动效主题：纯净液态玻璃（Liquid Glass + ImmersiveMaterial）、物理弹簧曲线与高对比课程胶囊色板。
 *
 * 设计要点（汲取 GitHub 开源液态玻璃组件库与 HarmonyOS NEXT API 26 ImmersiveMaterial 实践）：
 *  - 底色保持克制高可读的白天/夜间基底 + 极柔和的顶栏环境柔光（绝不花哨抢字）；
 *  - 卡片、悬浮胶囊、顶栏采用原生 uiMaterial.ImmersiveMaterial + backgroundEffect 实时模糊折射 + 1px 镜面斜向高光描边；
 *  - 统一物理弹簧曲线（curves.springMotion）与原生回弹按压反馈（ClickEffectLevel.MIDDLE），实现丝滑跟手交互。
 */
import { curves, uiMaterial } from '@kit.ArkUI';
import { GradCourse } from '../model/GradModels';

export const STATUS_BAR_KEY: string = 'grad_status_bar_vp';
export const NAV_BAR_KEY: string = 'grad_nav_bar_vp';
export const DATA_REVISION_KEY: string = 'grad_data_revision';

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

  /** 创建 HarmonyOS API 26 原生沉浸光感液态玻璃材质（自动按设备支持度优雅降级）。 */
  static buildImmersiveMaterial(
    style: uiMaterial.ImmersiveStyle,
    interactive: boolean,
    isDark: boolean = false,
    enabled: boolean = true
  ): uiMaterial.ImmersiveMaterial | undefined {
    if (!enabled) {
      return undefined;
    }
    try {
      if (uiMaterial.isImmersiveMaterialSupported()) {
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
      }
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
