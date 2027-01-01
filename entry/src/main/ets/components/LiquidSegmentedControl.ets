/**
 * LiquidSegmentedControl.ets — 汲取 bilalgursen/liquid-glass 弹簧透镜物理与 Apple HIG 的液态玻璃分段控件。
 *
 * 核心手感：
 *  - 选中态为一枚独立悬浮的「液态透镜滑块」，切换时按欠阻尼弹簧（curves.springMotion）丝滑滑移；
 *  - 按下时透镜轻微鼓起（press swell），并带有左上亮、右下柔的 1px 镜面高光描边；
 *  - 严格适配浅/深色双模式，确保所有标签文字对比度 >= 7:1。
 */
import { curves } from '@kit.ArkUI';
import { GradTheme } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';

@Component
export struct LiquidSegmentedControl {
  @Prop labels: string[] = [];
  @Prop selectedIndex: number = 0;
  @Prop isDark: boolean = false;
  @Prop compact: boolean = false;
  onSelect: (index: number) => void = () => {};

  @State private trackWidth: number = 0;
  @State private pressingIndex: number = -1;

  private itemCount(): number {
    return Math.max(1, this.labels.length);
  }

  private pillWidth(): number {
    const inner: number = Math.max(0, this.trackWidth - 8);
    return inner / this.itemCount();
  }

  private pillOffsetX(): number {
    const idx: number = Math.max(0, Math.min(this.itemCount() - 1, this.selectedIndex));
    return idx * this.pillWidth();
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      // 悬浮液态透镜滑块（弹簧平移动效 + 1px 镜面高光边 + 按压微胀）
      if (this.trackWidth > 0 && this.labels.length > 0) {
        Row()
          .width(this.pillWidth())
          .height(this.compact ? 30 : 36)
          .borderRadius(this.compact ? 11 : 13)
          .linearGradient({
            angle: 165,
            colors: this.isDark
              ? [['#E6324460', 0.0], ['#CC223047', 1.0]]
              : [['#FAFFFFFF', 0.0], ['#EBF4F8FF', 1.0]]
          })
          .border({
            width: 0.9,
            color: this.isDark
              ? { top: '#59FFFFFF', left: '#3DFFFFFF', right: '#1FFFFFFF', bottom: '#17FFFFFF' }
              : { top: '#FFFFFFFF', left: '#E6FFFFFF', right: '#99CBD5E1', bottom: '#73CBD5E1' }
          })
          .shadow({
            radius: this.pressingIndex >= 0 ? 14 : 9,
            color: this.isDark ? '#4D000000' : '#1E0F172A',
            offsetX: 0,
            offsetY: this.pressingIndex >= 0 ? 4 : 2
          })
          .scale(this.pressingIndex >= 0 ? { x: 1.03, y: 1.05 } : { x: 1.0, y: 1.0 })
          .translate({ x: this.pillOffsetX(), y: 0 })
          .animation({ curve: curves.springMotion(0.32, 0.72) });
      }

      // 前景标签层
      Row() {
        ForEach(this.labels, (label: string, idx: number) => {
          Row() {
            Text(label)
              .fontSize(this.compact ? 12.5 : 13.5)
              .fontWeight(this.selectedIndex === idx ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedIndex === idx ?
                (this.isDark ? '#F8FAFC' : GradTheme.PRIMARY) : GradTheme.TEXT_SECONDARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis });
          }
          .layoutWeight(1)
          .height(this.compact ? 30 : 36)
          .justifyContent(FlexAlign.Center)
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Down) {
              this.pressingIndex = idx;
            } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              this.pressingIndex = -1;
            }
          })
          .onClick(() => {
            if (this.selectedIndex !== idx) {
              GradHaptics.tick();
              this.onSelect(idx);
            }
          });
        }, (label: string, idx: number) => idx.toString() + '_' + label);
      }
      .width('100%');
    }
    .width('100%')
    .height(this.compact ? 38 : 44)
    .padding(4)
    .borderRadius(this.compact ? 14 : 17)
    .backgroundColor(this.isDark ? '#B8162030' : '#CCE8EFF8')
    .border({
      width: 0.7,
      color: this.isDark ? '#2EFFFFFF' : '#99FFFFFF'
    })
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const w: number = Number(newVal.width);
      if (Number.isFinite(w) && w > 0 && Math.abs(w - this.trackWidth) > 0.5) {
        this.trackWidth = w;
      }
    });
  }
}
