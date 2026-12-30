/**
 * CampusLibraryPage.ets — 哈工大本部图书馆一站式服务页（开放时间、馆藏检索、借阅与座位预约、馆内公告）。
 */
import { common } from '@kit.AbilityKit';
import { GradSession } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { HitLibraryService, LibraryLine, LibraryPortalLink } from '../feature/campus/HitLibraryService';

@Entry
@Component
struct CampusLibraryPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  @State activeTab: number = 0; // 0=服务 1=开放时间 2=馆内公告
  @State keyword: string = '';
  @State hours: LibraryLine[] = [];
  @State notices: LibraryLine[] = [];
  @State loadingHours: boolean = true;
  @State loadingNotices: boolean = true;
  @State isDemo: boolean = false;

  private generation: number = 0;

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    const session: GradSession | undefined = await GradStorage.getInstance().loadSession();
    this.isDemo = session?.demoMode === true;
    this.refresh();
  }

  aboutToDisappear(): void {
    this.generation++;
  }

  private refresh(): void {
    const token: number = ++this.generation;
    if (this.isDemo) {
      this.hours = HitLibraryService.demoHours();
      this.notices = HitLibraryService.demoNotices();
      this.loadingHours = false;
      this.loadingNotices = false;
      return;
    }
    this.loadingHours = true;
    this.loadingNotices = true;
    void this.loadHours(token);
    void this.loadNotices(token);
  }

  private async loadHours(token: number): Promise<void> {
    let rows: LibraryLine[] = [];
    try {
      const html: string = await HitLibraryService.fetchHtml(HitLibraryService.HOURS_URL);
      rows = HitLibraryService.parseBenbuHours(html);
    } catch (_) {
    }
    if (token !== this.generation) {
      return;
    }
    this.hours = rows;
    this.loadingHours = false;
  }

  private async loadNotices(token: number): Promise<void> {
    let rows: LibraryLine[] = [];
    try {
      const html: string = await HitLibraryService.fetchHtml(HitLibraryService.NOTICES_URL);
      rows = HitLibraryService.parseBenbuNotices(html);
    } catch (_) {
    }
    if (token !== this.generation) {
      return;
    }
    this.notices = rows;
    this.loadingNotices = false;
  }

  private openWeb(title: string, url: string): void {
    if (url.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '本地示例公告无外链，登录后可查看官网原文' });
      return;
    }
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/WebBrowserPage',
      params: { title: title, url: url }
    });
  }

  private runSearch(): void {
    const q: string = this.keyword.trim();
    if (q.length === 0) {
      return;
    }
    this.openWeb('馆藏检索 · ' + q, HitLibraryService.buildSearchUrl(q));
  }

  build() {
    Column() {
      // 顶栏
      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([GradTheme.TEXT]);
        }
        .width(40)
        .height(40)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('返回')
        .onClick(() => {
          this.getUIContext().getRouter().back();
        });

        Column({ space: 1 }) {
          Text('本部图书馆')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('HIT LIBRARY · 哈尔滨工业大学')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(18)
            .fontColor([GradTheme.PRIMARY]);
        }
        .width(40)
        .height(40)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .accessibilityText('刷新图书馆信息')
        .onClick(() => {
          GradHaptics.tick();
          this.refresh();
        });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 0.5 }, color: GradTheme.DIVIDER });

      Scroll() {
        Column({ space: 14 }) {
          // 开放时间摘要卡
          Column({ space: 8 }) {
            Row() {
              Text('自习区开放时间 · 春秋学期')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              if (this.activeTab !== 1) {
                Text('全部时段')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.PRIMARY)
                  .padding({ left: 8, top: 4, bottom: 4 })
                  .onClick(() => {
                    GradHaptics.tick();
                    this.activeTab = 1;
                  });
              }
            }
            .width('100%');

            if (this.loadingHours) {
              Text('正在读取图书馆官方开放时间…')
                .fontSize(13)
                .fontColor(GradTheme.TEXT_SECONDARY);
            } else if (this.hours.length === 0) {
              Text('暂未获取到开放时间，可点击下方访问官网查看')
                .fontSize(13)
                .fontColor(GradTheme.TEXT_SECONDARY);
            } else {
              ForEach(this.hours.slice(0, 2), (row: LibraryLine) => {
                Column({ space: 2 }) {
                  Text(row.title)
                    .fontSize(12)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                  Text(row.detail)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.PRIMARY);
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%');
              }, (row: LibraryLine) => row.title + row.detail);
            }

            Text('临时调整及寒暑假安排以馆方通知为准')
              .fontSize(11.5)
              .fontColor(GradTheme.TEXT_MUTED);
          }
          .width('100%')
          .padding(16)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(20)
          .border({ width: 0.6, color: GradTheme.DIVIDER })
          .alignItems(HorizontalAlign.Start);

          // 分段切换
          Row({ space: 6 }) {
            this.segBtn('常用服务', 0);
            this.segBtn('开放时间', 1);
            this.segBtn('馆内公告', 2);
          }
          .width('100%')
          .padding(4)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(14)
          .border({ width: 0.6, color: GradTheme.DIVIDER });

          if (this.activeTab === 0) {
            this.servicesSection();
          } else if (this.activeTab === 1) {
            this.hoursSection();
          } else {
            this.noticesSection();
          }

          Blank().height(this.navBarInset + 20);
        }
        .padding(16);
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private segBtn(label: string, idx: number) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.activeTab === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.activeTab === idx ? Color.White : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(36)
      .layoutWeight(1)
      .borderRadius(10)
      .backgroundColor(this.activeTab === idx ? GradTheme.PRIMARY_FILL : Color.Transparent)
      .onClick(() => {
        GradHaptics.tick();
        this.activeTab = idx;
      });
  }

  @Builder
  private servicesSection() {
    // 馆藏检索栏
    Row({ space: 8 }) {
      TextInput({ text: this.keyword, placeholder: '检索书名、作者或 ISBN' })
        .layoutWeight(1)
        .height(44)
        .fontSize(14)
        .fontColor(GradTheme.TEXT)
        .placeholderColor(GradTheme.TEXT_MUTED)
        .backgroundColor(GradTheme.SURFACE)
        .borderRadius(14)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .enterKeyType(EnterKeyType.Search)
        .maxLength(100)
        .onChange((v: string) => {
          this.keyword = v;
        })
        .onSubmit(() => {
          this.runSearch();
        });

      Button('检索')
        .height(44)
        .padding({ left: 18, right: 18 })
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY_FILL)
        .borderRadius(14)
        .enabled(this.keyword.trim().length > 0)
        .onClick(() => {
          this.runSearch();
        });
    }
    .width('100%');

    // 三宫格高频服务
    Row({ space: 10 }) {
      this.shortcutTile('我的借阅', $r('sys.symbol.book'), '续借与借阅查询', () => {
        this.openWeb('我的图书馆', HitLibraryService.MY_LIBRARY_URL);
      });
      this.shortcutTile('座位与空间', $r('sys.symbol.calendar'), '研讨间与自习位', () => {
        this.openWeb('座位与空间预约', HitLibraryService.SEAT_BOOKING_URL);
      });
      this.shortcutTile('数据库导航', $r('sys.symbol.square_grid_2x2'), '中英文学术文献', () => {
        this.openWeb('数据库导航', HitLibraryService.DATABASES_URL);
      });
    }
    .width('100%');

    Text('提示：座位与空间预约需连接校内网络或校园 VPN。')
      .fontSize(12)
      .fontColor(GradTheme.TEXT_MUTED)
      .width('100%')
      .padding({ left: 2 });

    // 入馆指南列表
    Text('入馆指南与资源')
      .fontSize(14)
      .fontWeight(FontWeight.Bold)
      .fontColor(GradTheme.TEXT)
      .width('100%')
      .padding({ left: 2, top: 4 });

    Column() {
      ForEach(HitLibraryService.GUIDE_LINKS, (link: LibraryPortalLink, idx: number) => {
        Row({ space: 12 }) {
          Column({ space: 3 }) {
            Text(link.title)
              .fontSize(14.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.TEXT);
            Text(link.subtitle)
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY);
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start);

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([GradTheme.TEXT_MUTED]);
        }
        .width('100%')
        .padding(14)
        .border(idx > 0 ? { width: { top: 0.5 }, color: GradTheme.DIVIDER } : { width: 0 })
        .clickEffect(GradTheme.pressFeedback())
        .onClick(() => {
          this.openWeb(link.title, link.url);
        });
      }, (link: LibraryPortalLink) => link.url);
    }
    .width('100%')
    .backgroundColor(GradTheme.SURFACE)
    .borderRadius(18)
    .border({ width: 0.6, color: GradTheme.DIVIDER });
  }

  @Builder
  private shortcutTile(title: string, icon: Resource, sub: string, onTap: () => void) {
    Column({ space: 6 }) {
      Stack() {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([GradTheme.PRIMARY]);
      }
      .width(38)
      .height(38)
      .borderRadius(12)
      .backgroundColor(GradTheme.PRIMARY_SOFT);

      Text(title)
        .fontSize(13.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .maxLines(1);
      Text(sub)
        .fontSize(11)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .layoutWeight(1)
    .padding(12)
    .backgroundColor(GradTheme.SURFACE)
    .borderRadius(16)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .alignItems(HorizontalAlign.Start)
    .clickEffect(GradTheme.pressFeedback())
    .onClick(onTap);
  }

  @Builder
  private hoursSection() {
    if (this.loadingHours) {
      Column() {
        LoadingProgress().width(32).height(32).color(GradTheme.PRIMARY);
      }
      .width('100%')
      .padding(32)
      .alignItems(HorizontalAlign.Center);
    } else if (this.hours.length === 0) {
      Column({ space: 10 }) {
        Text('暂未获取到开放时间列表')
          .fontSize(13.5)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Button('打开图书馆官网查看')
          .height(40)
          .fontSize(13.5)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(12)
          .onClick(() => {
            this.openWeb('开放时间', HitLibraryService.HOURS_URL);
          });
      }
      .width('100%')
      .padding(24)
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(18)
      .alignItems(HorizontalAlign.Center);
    } else {
      Column() {
        ForEach(this.hours, (row: LibraryLine, idx: number) => {
          Column({ space: 4 }) {
            Text(row.title)
              .fontSize(14.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.TEXT);
            Text(row.detail)
              .fontSize(13)
              .fontColor(GradTheme.PRIMARY);
          }
          .width('100%')
          .padding(14)
          .alignItems(HorizontalAlign.Start)
          .border(idx > 0 ? { width: { top: 0.5 }, color: GradTheme.DIVIDER } : { width: 0 });
        }, (row: LibraryLine) => row.title + row.detail);
      }
      .width('100%')
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(18)
      .border({ width: 0.6, color: GradTheme.DIVIDER });

      Button('查看官网完整服务时间')
        .width('100%')
        .height(42)
        .fontSize(13.5)
        .fontColor(GradTheme.PRIMARY)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .borderRadius(12)
        .onClick(() => {
          this.openWeb('服务时间', HitLibraryService.HOURS_URL);
        });
    }
  }

  @Builder
  private noticesSection() {
    if (this.loadingNotices) {
      Column() {
        LoadingProgress().width(32).height(32).color(GradTheme.PRIMARY);
      }
      .width('100%')
      .padding(32)
      .alignItems(HorizontalAlign.Center);
    } else if (this.notices.length === 0) {
      Column({ space: 10 }) {
        Text('暂未拉取到最新馆内公告')
          .fontSize(13.5)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Button('访问馆内公告官网')
          .height(40)
          .fontSize(13.5)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(12)
          .onClick(() => {
            this.openWeb('馆内公告', HitLibraryService.NOTICES_URL);
          });
      }
      .width('100%')
      .padding(24)
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(18)
      .alignItems(HorizontalAlign.Center);
    } else {
      Column() {
        ForEach(this.notices, (row: LibraryLine, idx: number) => {
          Row({ space: 10 }) {
            Column({ space: 4 }) {
              Text(row.title)
                .fontSize(14.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis });
              Text(row.detail)
                .fontSize(11.5)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start);

            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(14)
              .fontColor([GradTheme.TEXT_MUTED]);
          }
          .width('100%')
          .padding(14)
          .border(idx > 0 ? { width: { top: 0.5 }, color: GradTheme.DIVIDER } : { width: 0 })
          .clickEffect(GradTheme.pressFeedback())
          .onClick(() => {
            this.openWeb(row.title, row.url);
          });
        }, (row: LibraryLine) => row.title + row.detail);
      }
      .width('100%')
      .backgroundColor(GradTheme.SURFACE)
      .borderRadius(18)
      .border({ width: 0.6, color: GradTheme.DIVIDER });

      Button('查看全部馆内公告')
        .width('100%')
        .height(42)
        .fontSize(13.5)
        .fontColor(GradTheme.PRIMARY)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .borderRadius(12)
        .onClick(() => {
          this.openWeb('馆内公告', HitLibraryService.NOTICES_URL);
        });
    }
  }
}
