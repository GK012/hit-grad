/**
 * GradTheme.ets — 工大研助手配色与排版系统（HIT 学术蓝 + 清晰课程色板）。
 */

export const STATUS_BAR_KEY: string = 'grad_status_bar_vp';
export const NAV_BAR_KEY: string = 'grad_nav_bar_vp';
export const DATA_REVISION_KEY: string = 'grad_data_revision';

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

  /** 课程卡片色板（柔和饱和度，白字高对比度） */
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

  static courseColor(courseName: string, colorIndex: number = -1): string {
    if (colorIndex >= 0 && colorIndex < GradTheme.COURSE_PALETTE.length) {
      return GradTheme.COURSE_PALETTE[colorIndex];
    }
    let hash: number = 0;
    for (let i: number = 0; i < courseName.length; i++) {
      hash = (hash * 31 + courseName.charCodeAt(i)) & 0x7fffffff;
    }
    return GradTheme.COURSE_PALETTE[hash % GradTheme.COURSE_PALETTE.length];
  }
}
