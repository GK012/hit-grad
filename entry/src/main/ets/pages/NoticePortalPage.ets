/**
 * NoticePortalPage.ets — 哈工大本部研究生通知（研究生院 + 今日哈工大）与研究生常用入口。
 */
import { GradNoticeItem, GradPortalItem } from '../common/model/GradModels';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradNoticeService } from '../feature/campus/GradNoticeService';

@Entry
@Component
struct NoticePortalPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  @State activeSegment: number = 0; // 0=校内通知, 1=常用入口
  @State noticeSource: number = 0;  // 0=研究生院, 1=今日哈工大
  @State notices: GradNoticeItem[] = [];
  @State loading: boolean = false;

  async aboutToAppear(): Promise<void> {
    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      if (rec['tab'] === 'portals') {
        this.activeSegment = 1;
      }
    }
    await this.loadNotices();
  }

  private async loadNotices(): Promise<void> {
    this.loading = true;
    try {
      this.notices = this.noticeSource === 0 ?
        await GradNoticeService.fetchGraduateSchoolNotices() :
        await GradNoticeService.fetchTodayHitNotices(0);
    } catch (_) {
      this.notices = [];
    } finally {
      this.loading = false;
    }
  }

  private openWeb(title: string, url: string): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/WebBrowserPage',
      params: { title: title, url: url }
    });
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([GradTheme.TEXT]);
        }
        .width(38)
        .height(38)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .onClick(() => {
          this.getUIContext().getRouter().back();
        });

        Text('通知与研究生常用入口')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE);

      Row({ space: 8 }) {
        this.segmentBtn(0, '校内与研院通知');
        this.segmentBtn(1, '研究生常用入口');
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      if (this.activeSegment === 0) {
        Row({ space: 8 }) {
          Text('研究生院通知')
            .fontSize(12)
            .fontColor(this.noticeSource === 0 ? Color.White : GradTheme.TEXT_SECONDARY)
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .borderRadius(16)
            .backgroundColor(this.noticeSource === 0 ? GradTheme.PRIMARY : GradTheme.SURFACE)
            .onClick(() => {
              this.noticeSource = 0;
              void this.loadNotices();
            });
          Text('今日哈工大')
            .fontSize(12)
            .fontColor(this.noticeSource === 1 ? Color.White : GradTheme.TEXT_SECONDARY)
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .borderRadius(16)
            .backgroundColor(this.noticeSource === 1 ? GradTheme.PRIMARY : GradTheme.SURFACE)
            .onClick(() => {
              this.noticeSource = 1;
              void this.loadNotices();
            });
          Blank().layoutWeight(1);
          Text('刷新')
            .fontSize(12)
            .fontColor(GradTheme.PRIMARY)
            .onClick(() => { void this.loadNotices(); });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 4 });

        if (this.loading) {
          Column() {
            LoadingProgress().width(32).height(32).color(GradTheme.PRIMARY);
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center);
        } else {
          Scroll() {
            Column({ space: 10 }) {
              if (this.notices.length === 0) {
                Text('暂未拉取到通知列表，可直接前往“常用入口”打开官网查看')
                  .fontSize(13)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .padding({ top: 40 });
              } else {
                ForEach(this.notices, (item: GradNoticeItem, idx: number) => {
                  Column({ space: 6 }) {
                    Text(item.title)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis });
                    Row() {
                      Text(item.source)
                        .fontSize(12)
                        .fontColor(GradTheme.PRIMARY)
                        .layoutWeight(1);
                      Text(item.date)
                        .fontSize(12)
                        .fontColor(GradTheme.TEXT_MUTED);
                    }
                    .width('100%');
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(GradTheme.SURFACE)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => this.openWeb(item.title, item.url));
                }, (item: GradNoticeItem, idx: number) => idx.toString() + '_' + item.url);
              }
              Blank().height(this.navBarInset + 20);
            }
            .padding(16);
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off);
        }
      } else {
        Scroll() {
          Column({ space: 14 }) {
            this.portalGroup('研究生教务');
            this.portalGroup('学术科研');
            this.portalGroup('校内服务');
            Blank().height(this.navBarInset + 20);
          }
          .padding(16);
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off);
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private segmentBtn(idx: number, label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.activeSegment === idx ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.activeSegment === idx ? Color.White : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(36)
      .layoutWeight(1)
      .borderRadius(10)
      .backgroundColor(this.activeSegment === idx ? GradTheme.PRIMARY : GradTheme.SURFACE_ALT)
      .onClick(() => {
        this.activeSegment = idx;
      });
  }

  @Builder
  private portalGroup(groupName: string) {
    Column({ space: 8 }) {
      Text(groupName)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%')
        .padding({ left: 4 });

      Column() {
        ForEach(
          GradNoticeService.GRADUATE_PORTALS.filter((p: GradPortalItem): boolean => p.group === groupName),
          (portal: GradPortalItem, idx: number) => {
            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Text(portal.title)
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT);
                Text(portal.subtitle)
                  .fontSize(12)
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
            .padding(14)
            .border(idx > 0 ? { width: { top: 1 }, color: GradTheme.DIVIDER } : { width: 0 })
            .onClick(() => this.openWeb(portal.title, portal.url));
          },
          (portal: GradPortalItem) => portal.title + portal.url
        );
      }
      .width('100%')
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(14);
    }
    .width('100%');
  }
}
