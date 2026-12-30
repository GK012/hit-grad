/**
 * GradHaptics.ets — 鸿蒙原生线性马达轻触感反馈封装。
 *
 * 原则：
 *  - 克制、清脆、不打扰：仅在切周、切 Tab、勾选待办、下拉刷新吸附、确认删除等关键物理节点触发；
 *  - 全程静默兜底：在无马达设备（如 2in1 PC）或权限不可用时优雅跳过，绝不抛出异常。
 */
import { vibrator } from '@kit.SensorServiceKit';

export class GradHaptics {
  private static triggerPreset(effectId: string, intensity: number = 60): void {
    try {
      const effect: vibrator.VibratePreset = {
        type: 'preset',
        effectId: effectId,
        count: 1,
        intensity: intensity
      };
      const attr: vibrator.VibrateAttribute = {
        id: 0,
        usage: 'touch'
      };
      vibrator.startVibration(effect, attr).catch(() => {
      });
    } catch (_) {
    }
  }

  /** 极轻拨盘刻度感：切换 Tab、Swiper 切周、切换胶囊筛选项 */
  static tick(): void {
    try {
      GradHaptics.triggerPreset(vibrator.HapticFeedback.EFFECT_SOFT, 48);
    } catch (_) {
    }
  }

  /** 清脆确认感：勾选完成待办、下拉刷新触发、切换开关 */
  static select(): void {
    try {
      GradHaptics.triggerPreset(vibrator.HapticFeedback.EFFECT_SHARP, 65);
    } catch (_) {
    }
  }

  /** 正向完成反馈：保存课程/待办、同步成功 */
  static success(): void {
    try {
      GradHaptics.triggerPreset(vibrator.HapticFeedback.EFFECT_NOTICE_SUCCESS, 70);
    } catch (_) {
    }
  }

  /** 警示轻震：删除确认等不可逆操作 */
  static warning(): void {
    try {
      GradHaptics.triggerPreset(vibrator.HapticFeedback.EFFECT_NOTICE_WARNING, 75);
    } catch (_) {
    }
  }
}
