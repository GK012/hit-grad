/**
 * SpotlightSheet.ets — 工大研助手 v2.0 全局 Spotlight 万能搜索面板。
 *
 * 一个输入框同时检索：我的课表课程、24 栋哈工大教学楼导航、71 校站官方通知缓存、213 个办事窗口与教师主页直达。
 */
import { common } from '@kit.AbilityKit';
import { GradCourse, GradTimetable } from '../common/model/GradModels';
import { MarketIntelItem } from '../common/model/MarketModels';
import { GradTheme } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { CampusLinkEngine, SpotlightItem } from '../feature/campus/CampusLinkEngine';
import { HitBuildingInfo } from '../feature/campus/HitCampusMap';
import {
  CampusContactDirectory,
  ContactSearchHit,
  HitContactsService
} from '../feature/campus/HitContactsService';

const QUICK_SPOTLIGHT_TAGS: string[] = ['正心楼', '报销', '奖学金', '图书馆', '开题', '二区主楼'];

@Component
export struct SpotlightSheet {
  @Prop timetable: GradTimetable | undefined = undefined;
  @Prop notices: MarketIntelItem[] = [];
  onClose: () => void = () => {};
  onSelectCourse: (course: GradCourse) => void = () => {};
  onSelectBuilding: (building: HitBuildingInfo) => void = () => {};
  onSelectNotice: (notice: MarketIntelItem) => void = () => {};
  onSelectContact: (query: string) => void = () => {};
  onSelectPeople: (query: string) => void = () => {};

  @State query: string = '';
  @State results: SpotlightItem[] = [];
  private directory: CampusContactDirectory | undefined = undefined;

  async aboutToAppear(): Promise<void> {
    try {
      const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
      this.directory = await HitContactsService.loadDirectory(ctx);
    } catch (_) {
    }
  }

  private runQuery(raw: string): void {
    this.query = raw;
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      this.results = [];
      return;
    }
    const contactHits: ContactSearchHit[] = this.directory !== undefined
      ? HitContactsService.search(this.directory, trimmed, 'all')
      : [];
    this.results = CampusLinkEngine.spotlightSearch(
      trimmed,
      this.timetable,
      this.notices,
      contactHits
    );
  }

  private badgeColor(kind: string): Resource {
    if (kind === 'course') return GradTheme.PRIMARY;
    if (kind === 'building') return GradTheme.SUCCESS;
    if (kind === 'notice') return GradTheme.WARNING;
    return GradTheme.ACCENT;
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(16)
            .fontColor([GradTheme.TEXT_MUTED]);
          TextInput({ text: this.query, placeholder: '搜课程 / 教室楼宇 / 校内通知 / 办事窗口 / 导师姓名…' })
            .layoutWeight(1)
            .height(40)
            .fontSize(14)
            .fontColor(GradTheme.TEXT)
            .placeholderColor(GradTheme.TEXT_MUTED)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0 })
            .onChange((val: string) => {
              this.runQuery(val);
            });
          if (this.query.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(16)
              .fontColor([GradTheme.TEXT_MUTED])
              .onClick(() => {
                this.runQuery('');
              });
          }
        }
        .layoutWeight(1)
        .padding({ left: 12, right: 10 })
        .borderRadius(14)
        .backgroundColor(GradTheme.SURFACE_ALT);

        Button('关闭')
          .height(38)
          .fontSize(13)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(12)
          .onClick(() => {
            this.onClose();
          });
      }
      .width('100%');

      if (this.query.trim().length === 0) {
        Column({ space: 10 }) {
          Text('大家常搜')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.TEXT_SECONDARY);
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(QUICK_SPOTLIGHT_TAGS, (tag: string) => {
              Text(tag)
                .fontSize(13)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(12)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .onClick(() => {
                  GradHaptics.tick();
                  this.runQuery(tag);
                });
            }, (tag: string) => tag);
          }
          .width('100%');

          Text('提示：支持一次同时搜索你的课表、24 栋哈工大教学楼导航、71 校站通知、213 个校内办事窗口与导师主页。')
            .fontSize(11.5)
            .lineHeight(17)
            .fontColor(GradTheme.TEXT_MUTED);
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start);
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.results, (item: SpotlightItem, idx: number) => {
              Row({ space: 10 }) {
                Text(item.badge)
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.badgeColor(item.kind))
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(8)
                  .backgroundColor(GradTheme.PRIMARY_SOFT);

                Column({ space: 2 }) {
                  Text(item.title)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.TEXT)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis });
                  if (item.subtitle.length > 0) {
                    Text(item.subtitle)
                      .fontSize(11.5)
                      .fontColor(GradTheme.TEXT_SECONDARY)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis });
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start);

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(14)
                  .fontColor([GradTheme.TEXT_MUTED]);
              }
              .width('100%')
              .padding(12)
              .borderRadius(14)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onClick(() => {
                GradHaptics.tick();
                this.onClose();
                if (item.kind === 'course' && item.courseRef !== undefined) {
                  this.onSelectCourse(item.courseRef);
                } else if (item.kind === 'building' && item.buildingRef !== undefined) {
                  this.onSelectBuilding(item.buildingRef);
                } else if (item.kind === 'notice' && item.noticeRef !== undefined) {
                  this.onSelectNotice(item.noticeRef);
                } else if (item.kind === 'contact') {
                  this.onSelectContact(item.actionPayload);
                } else if (item.kind === 'people') {
                  this.onSelectPeople(item.actionPayload);
                }
              });
            }, (item: SpotlightItem, idx: number) => item.kind + '_' + idx.toString() + '_' + item.title);
          }
          .width('100%');
        }
        .width('100%')
        .constraintSize({ maxHeight: 420 })
        .scrollBar(BarState.Off);
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }
}
