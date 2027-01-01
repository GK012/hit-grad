/**
 * LiquidTabBar.ets — 融合 bilalgursen/liquid-glass 弹簧透镜物理与 HarmonyOS ImmersiveMaterial 的悬浮液态玻璃底栏。
 *
 * 交互手感（对标 bilalgursen/liquid-glass `glass-tab-bar-motion.ts`）：
 *  - 悬浮胶囊底栏 + 4 边斜向 1px 镜面高光描边 + API 26 原生 ImmersiveMaterial（API 23~25 自动降级实时背景模糊）；
 *  - 选中态是一枚独立的「液态折射透镜」，支持点击按欠阻尼弹簧滑移，也支持手指在底栏上直接左右拖扫（PanGesture）实时跟手切 Tab；
 *  - 按压/拖动时透镜浮起微胀（scale 1.04 x 1.08），拖出左右边界时整条底栏产生果冻弹性拉伸（rubber-band stretch），松手弹簧回位。
 */
import { curves } from '@kit.ArkUI';
import { GradTheme, SafeSystemMaterialModifier } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';

export interface LiquidTabDef {
  icon: Resource;
  activeIcon: Resource;
  label: string;
}

@Component
export struct LiquidTabBar {
  @Prop items: LiquidTabDef[] = [];
  @Prop currentIndex: number = 0;
  @Prop isDark: boolean = false;
  @Prop liquidGlass: boolean = true;
  @Prop navBarInset: number = 24;
  onSelect: (index: number) => void = () => {};

  @State private barWidth: number = 0;
  @State private dragging: boolean = false;
  @State private dragLensX: number = 0;
  @State private hoverIndex: number = -1;
  @State private stretchX: number = 1.0;
  @State private stretchY: number = 1.0;
  @State private pullOffsetX: number = 0;
  private dragStartLensX: number = 0;

  private count(): number {
    return Math.max(1, this.items.length);
  }

  private slotWidth(): number {
    return Math.max(0, (this.barWidth - 10) / this.count());
  }

  private restLensX(idx: number): number {
    const clamped: number = Math.max(0, Math.min(this.count() - 1, idx));
    return clamped * this.slotWidth();
  }

  private activeDisplayIndex(): number {
    return this.dragging && this.hoverIndex >= 0 ? this.hoverIndex : this.currentIndex;
  }

  private effectiveLensX(): number {
    return this.dragging ? this.dragLensX : this.restLensX(this.currentIndex);
  }

  private indexFromLensX(lx: number): number {
    const sw: number = this.slotWidth();
    if (sw <= 1) return this.currentIndex;
    const centerX: number = lx + sw / 2;
    return Math.max(0, Math.min(this.count() - 1, Math.floor(centerX / sw)));
  }

  private rubberBand(overshoot: number, limit: number): number {
    const absO: number = Math.abs(overshoot);
    const pull: number = 1 - 1 / (absO * 0.55 / Math.max(1, limit) + 1);
    return (overshoot >= 0 ? 1 : -1) * limit * pull;
  }

  build() {
    Row() {
      Stack({ alignContent: Alignment.Start }) {
        // 液态折射滑动透镜（唯一共享滑块，拖动/切换时物理滑移 + 按压鼓起）
        if (this.barWidth > 0 && this.items.length > 0) {
          Row()
            .width(this.slotWidth())
            .height(50)
            .borderRadius(25)
            .linearGradient({
              angle: 160,
              colors: this.isDark
                ? [['#D930486E', 0.0], ['#B81E304D', 1.0]]
                : [['#F5FFFFFF', 0.0], ['#DBE3F0FF', 1.0]]
            })
            .border({
              width: 1.0,
              color: this.isDark
                ? { top: '#6693C5FD', left: '#40FFFFFF', right: '#1FFFFFFF', bottom: '#17FFFFFF' }
                : { top: '#FFFFFFFF', left: '#E6FFFFFF', right: '#99BFDBFE', bottom: '#80BFDBFE' }
            })
            .shadow({
              radius: this.dragging ? 18 : 10,
              color: this.isDark ? '#55000000' : '#240A4DA2',
              offsetX: 0,
              offsetY: this.dragging ? 5 : 2
            })
            .scale(this.dragging ? { x: 1.05, y: 1.08 } : { x: 1.0, y: 1.0 })
            .translate({ x: this.effectiveLensX(), y: 0 })
            .animation(this.dragging ? { duration: 40, curve: Curve.Linear } :
              { curve: curves.springMotion(0.32, 0.72) });
        }

        // 前景图标与文字层
        Row() {
          ForEach(this.items, (item: LiquidTabDef, idx: number) => {
            Column({ space: 2 }) {
              SymbolGlyph(this.activeDisplayIndex() === idx ? item.activeIcon : item.icon)
                .fontSize(20)
                .fontWeight(this.activeDisplayIndex() === idx ? FontWeight.Bold : FontWeight.Regular)
                .fontColor([this.activeDisplayIndex() === idx ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED])
                .scale(this.activeDisplayIndex() === idx ? { x: 1.06, y: 1.06 } : { x: 1.0, y: 1.0 })
                .animation({ curve: curves.springMotion(0.28, 0.75) });
              Text(item.label)
                .fontSize(10.5)
                .fontWeight(this.activeDisplayIndex() === idx ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.activeDisplayIndex() === idx ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED)
                .maxLines(1);
            }
            .layoutWeight(1)
            .height(50)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              if (this.currentIndex !== idx) {
                GradHaptics.tick();
                this.onSelect(idx);
              }
            });
          }, (item: LiquidTabDef, idx: number) => idx.toString() + '_' + item.label);
        }
        .width('100%');
      }
      .width('100%')
      .height(60)
      .padding(5)
      .borderRadius(30)
      .backgroundColor(this.liquidGlass ?
        (this.isDark ? '#BD151E2C' : '#D9FFFFFF') :
        (this.isDark ? '#F0171E29' : '#F8FFFFFF'))
      .backgroundEffect(this.liquidGlass ? {
        radius: 34,
        saturation: 1.75,
        brightness: this.isDark ? 0.90 : 1.05,
        color: this.isDark ? '#66121A26' : '#66FFFFFF'
      } : undefined)
      .attributeModifier(new SafeSystemMaterialModifier(false, true, this.isDark, this.liquidGlass))
      .border({
        width: 0.9,
        color: this.isDark
          ? { top: '#4DFFFFFF', left: '#30FFFFFF', right: '#1AFFFFFF', bottom: '#14FFFFFF' }
          : { top: '#FFFFFFFF', left: '#CCFFFFFF', right: '#66CBD5E1', bottom: '#4DCBD5E1' }
      })
      .shadow({
        radius: 24,
        color: this.isDark ? '#66000000' : '#240F172A',
        offsetX: 0,
        offsetY: 8
      })
      .scale({ x: this.stretchX, y: this.stretchY })
      .translate({ x: this.pullOffsetX, y: 0 })
      .animation(this.dragging ? { duration: 40, curve: Curve.Linear } :
        { curve: curves.springMotion(0.38, 0.65) })
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        if (Number.isFinite(w) && w > 0 && Math.abs(w - this.barWidth) > 0.5) {
          this.barWidth = w;
        }
      })
      .gesture(
        PanGesture({ direction: PanDirection.Horizontal, distance: 6 })
          .onActionStart(() => {
            this.dragging = true;
            this.dragStartLensX = this.restLensX(this.currentIndex);
            this.dragLensX = this.dragStartLensX;
            this.hoverIndex = this.currentIndex;
            GradHaptics.tick();
          })
          .onActionUpdate((ev: GestureEvent) => {
            const maxX: number = Math.max(0, (this.count() - 1) * this.slotWidth());
            const rawX: number = this.dragStartLensX + ev.offsetX;
            if (rawX < 0) {
              const rb: number = this.rubberBand(rawX, 14);
              this.dragLensX = 0;
              this.pullOffsetX = rb;
              const strain: number = Math.min(0.055, Math.abs(rb) / 260);
              this.stretchX = 1 + strain;
              this.stretchY = 1 - strain * 0.6;
            } else if (rawX > maxX) {
              const rb: number = this.rubberBand(rawX - maxX, 14);
              this.dragLensX = maxX;
              this.pullOffsetX = rb;
              const strain: number = Math.min(0.055, Math.abs(rb) / 260);
              this.stretchX = 1 + strain;
              this.stretchY = 1 - strain * 0.6;
            } else {
              this.dragLensX = rawX;
              this.pullOffsetX = 0;
              this.stretchX = 1.015;
              this.stretchY = 0.99;
            }
            const nextHover: number = this.indexFromLensX(this.dragLensX);
            if (nextHover !== this.hoverIndex) {
              this.hoverIndex = nextHover;
              GradHaptics.tick();
            }
          })
          .onActionEnd(() => {
            const target: number = this.hoverIndex >= 0 ? this.hoverIndex : this.currentIndex;
            this.dragging = false;
            this.hoverIndex = -1;
            this.pullOffsetX = 0;
            this.stretchX = 1.0;
            this.stretchY = 1.0;
            if (target !== this.currentIndex) {
              this.onSelect(target);
            }
          })
          .onActionCancel(() => {
            this.dragging = false;
            this.hoverIndex = -1;
            this.pullOffsetX = 0;
            this.stretchX = 1.0;
            this.stretchY = 1.0;
          })
      );
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: Math.max(10, this.navBarInset) })
    .hitTestBehavior(HitTestMode.Transparent);
  }
}
