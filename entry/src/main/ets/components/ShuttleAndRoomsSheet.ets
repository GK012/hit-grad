/**
 * ShuttleAndRoomsSheet.ets — 哈工大本部一二校区/科学园通勤校车实时倒计时 + 空教室快捷查询面板。
 */
import { GradTheme } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { CampusLinkEngine, ShuttleNextStatus } from '../feature/campus/CampusLinkEngine';
import { HitBuildingInfo, HitCampusMap } from '../feature/campus/HitCampusMap';

const STUDY_BUILDINGS: string[] = ['正心楼', '致知楼', '诚意楼', '格物楼', '理学楼', '二校区主楼'];

@Component
export struct ShuttleAndRoomsSheet {
  onClose: () => void = () => {};
  onOpenEmptyClassroomPortal: () => void = () => {};
  onNavigateBuilding: (building: HitBuildingInfo) => void = () => {};

  @State forceWeekend: boolean = false;
  @State statuses: ShuttleNextStatus[] = [];

  aboutToAppear(): void {
    const day: number = new Date().getDay();
    this.forceWeekend = day === 0 || day === 6;
    this.refreshStatuses();
  }

  private refreshStatuses(): void {
    this.statuses = CampusLinkEngine.computeShuttleStatuses(Date.now(), this.forceWeekend);
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('校车倒计时与空教室')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('一二校区通勤参考时刻与本部常用教学楼')
            .fontSize(12)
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
          this.onClose();
        });
      }
      .width('100%');

      Row({ space: 8 }) {
        Text('工作日时刻')
          .fontSize(12.5)
          .fontWeight(!this.forceWeekend ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(!this.forceWeekend ? Color.White : GradTheme.TEXT_SECONDARY)
          .textAlign(TextAlign.Center)
          .height(34)
          .layoutWeight(1)
          .borderRadius(10)
          .backgroundColor(!this.forceWeekend ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
          .onClick(() => {
            GradHaptics.tick();
            this.forceWeekend = false;
            this.refreshStatuses();
          });
        Text('双休日时刻')
          .fontSize(12.5)
          .fontWeight(this.forceWeekend ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.forceWeekend ? Color.White : GradTheme.TEXT_SECONDARY)
          .textAlign(TextAlign.Center)
          .height(34)
          .layoutWeight(1)
          .borderRadius(10)
          .backgroundColor(this.forceWeekend ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
          .onClick(() => {
            GradHaptics.tick();
            this.forceWeekend = true;
            this.refreshStatuses();
          });
      }
      .width('100%');

      Scroll() {
        Column({ space: 10 }) {
          ForEach(this.statuses, (st: ShuttleNextStatus) => {
            Column({ space: 6 }) {
              Row() {
                Text(st.route.name)
                  .fontSize(14.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT)
                  .layoutWeight(1);
                Text(st.statusText)
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(st.minutesUntil >= 0 && st.minutesUntil <= 20 ? GradTheme.SUCCESS : GradTheme.PRIMARY)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(8)
                  .backgroundColor(st.minutesUntil >= 0 && st.minutesUntil <= 20 ? GradTheme.SUCCESS_BG : GradTheme.PRIMARY_SOFT);
              }
              .width('100%');

              Text(st.route.fromStop + ' → ' + st.route.toStop)
                .fontSize(11.5)
                .fontColor(GradTheme.TEXT_SECONDARY);

              if (st.upcomingTimes.length > 0) {
                Row({ space: 6 }) {
                  Text('后续班次：')
                    .fontSize(11)
                    .fontColor(GradTheme.TEXT_MUTED);
                  ForEach(st.upcomingTimes, (tm: string, idx: number) => {
                    Text(tm)
                      .fontSize(11)
                      .fontWeight(idx === 0 ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(idx === 0 ? GradTheme.PRIMARY : GradTheme.TEXT_SECONDARY)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(idx === 0 ? GradTheme.PRIMARY_SOFT : GradTheme.SURFACE);
                  }, (tm: string) => st.route.id + '_' + tm);
                }
                .width('100%');
              }

              Text(st.route.note)
                .fontSize(11)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .alignItems(HorizontalAlign.Start);
          }, (st: ShuttleNextStatus) => st.route.id + '_' + (this.forceWeekend ? 'w' : 'd'));

          // 空教室与教学楼自习导航
          Column({ space: 8 }) {
            Row() {
              Column({ space: 2 }) {
                Text('本部场地课表与自习楼宇')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text('查询实时空闲教室，或一键步行导航到常用自习教学楼')
                  .fontSize(11.5)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start);

              Button('查空教室')
                .height(34)
                .fontSize(12)
                .fontColor(Color.White)
                .backgroundColor(GradTheme.PRIMARY_FILL)
                .borderRadius(10)
                .onClick(() => {
                  GradHaptics.tick();
                  this.onClose();
                  this.onOpenEmptyClassroomPortal();
                });
            }
            .width('100%');

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(STUDY_BUILDINGS, (bName: string) => {
                Text('📍 ' + bName)
                  .fontSize(12.5)
                  .fontColor(GradTheme.TEXT)
                  .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(10)
                  .backgroundColor(GradTheme.SURFACE)
                  .onClick(() => {
                    const b: HitBuildingInfo | undefined = HitCampusMap.matchBuilding(bName);
                    if (b !== undefined) {
                      GradHaptics.tick();
                      this.onClose();
                      this.onNavigateBuilding(b);
                    }
                  });
              }, (bName: string) => bName);
            }
            .width('100%');
          }
          .width('100%')
          .padding(12)
          .borderRadius(14)
          .backgroundColor(GradTheme.SURFACE_ALT);
        }
        .width('100%');
      }
      .width('100%')
      .constraintSize({ maxHeight: 460 })
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }
}
