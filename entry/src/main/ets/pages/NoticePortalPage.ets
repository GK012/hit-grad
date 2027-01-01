/**
 * NoticePortalPage.ets — 哈工大硕博通知与常用官方入口（按画像置顶异地基地/校外直连，标注 VPN 徽标）。
 */
import { common } from '@kit.AbilityKit';
import { GradNoticeItem, GradPortalItem } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { LiquidSegmentedControl } from '../components/LiquidSegmentedControl';
import { GradNoticeService } from '../feature/campus/GradNoticeService';
import { GradProfileConfig, ResearchHubHelper } from '../feature/research/ResearchHubModels';

@Entry
@Component
struct NoticePortalPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  @State activeSegment: number = 1; // 默认直达常用入口（通知已有「校内」Tab）
  @State noticeSource: number = 0;  // 0=研究生院, 1=今日哈工大
  @State notices: GradNoticeItem[] = [];
  @State loading: boolean = false;
  @State profile: GradProfileConfig = new GradProfileConfig();
  @State themeMode: string = 'system';

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.themeMode, this.systemIsDark);
  }

  private portalGroupOrder(): string[] {
    if (ResearchHubHelper.isRemoteBase(this.profile.baseId)) {
      return ['异地基地与校外直连', '财务、奖助与行政', '科研实验与文献', '硕博教务与培养'];
    }
    if (ResearchHubHelper.isPhdOrSpecial(this.profile.track)) {
      return ['科研实验与文献', '硕博教务与培养', '财务、奖助与行政', '异地基地与校外直连'];
    }
    return ['硕博教务与培养', '科研实验与文献', '财务、奖助与行政', '异地基地与校外直连'];
  }

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.profile = await GradStorage.getInstance().loadProfile();
    this.themeMode = (await GradStorage.getInstance().loadAppearance()).themeMode;

    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      if (rec['tab'] === 'notices') {
        this.activeSegment = 0;
      } else if (rec['tab'] === 'portals') {
        this.activeSegment = 1;
      }
    }
    if (this.activeSegment === 0) {
      await this.loadNotices();
    }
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
        .accessibilityText('返回')
        .onClick(() => {
          this.getUIContext().getRouter().back();
        });

        Column({ space: 2 }) {
          Text('官方常用入口与通知')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('已按「' + ResearchHubHelper.profileBadgeText(this.profile) + '」优化排序')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE);

      // 液态玻璃弹簧透镜分段控制器（修复 width+margin 横向溢出）
      Column() {
        LiquidSegmentedControl({
          labels: ['硕博常用入口', '研院与校内速览'],
          selectedIndex: this.activeSegment === 1 ? 0 : 1,
          isDark: this.isDarkTheme(),
          onSelect: (idx: number) => {
            this.activeSegment = idx === 0 ? 1 : 0;
            if (this.activeSegment === 0 && this.notices.length === 0) {
              void this.loadNotices();
            }
          }
        });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 6 });

      if (this.activeSegment === 0) {
        Row({ space: 8 }) {
          Text('研究生院通知')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.noticeSource === 0 ? Color.White : GradTheme.TEXT_SECONDARY)
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .borderRadius(16)
            .backgroundColor(this.noticeSource === 0 ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE)
            .onClick(() => {
              this.noticeSource = 0;
              void this.loadNotices();
            });
          Text('今日哈工大')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.noticeSource === 1 ? Color.White : GradTheme.TEXT_SECONDARY)
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .borderRadius(16)
            .backgroundColor(this.noticeSource === 1 ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE)
            .onClick(() => {
              this.noticeSource = 1;
              void this.loadNotices();
            });
          Blank().layoutWeight(1);
          Text('刷新')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .onClick(() => { void this.loadNotices(); });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 6, bottom: 4 });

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
                Text('暂未拉取到通知列表，可直接切换至“硕博常用入口”打开官网查看')
                  .fontSize(13)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .padding({ top: 40 });
              } else {
                ForEach(this.notices, (item: GradNoticeItem) => {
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
                  .border({ width: 0.6, color: GradTheme.DIVIDER })
                  .borderRadius(14)
                  .alignItems(HorizontalAlign.Start)
                  .clickEffect(GradTheme.pressFeedback())
                  .onClick(() => this.openWeb(item.title, item.url));
                }, (item: GradNoticeItem, idx: number) => idx.toString() + '_' + item.url);
              }
              Blank().height(this.navBarInset + 20);
            }
            .padding({ left: 16, right: 16, top: 8, bottom: 16 });
          }
          .width('100%')
          .layoutWeight(1)
          .align(Alignment.Top)
          .scrollBar(BarState.Off);
        }
      } else {
        Scroll() {
          Column({ space: 16 }) {
            ForEach(this.portalGroupOrder(), (groupName: string) => {
              this.portalGroup(groupName);
            }, (groupName: string) => groupName);
            Blank().height(this.navBarInset + 20);
          }
          .padding({ left: 16, right: 16, top: 8, bottom: 16 });
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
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
      .fontSize(13.5)
      .fontWeight(this.activeSegment === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.activeSegment === idx ? GradTheme.TEXT : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(34)
      .layoutWeight(1)
      .borderRadius(9)
      .backgroundColor(this.activeSegment === idx ?
        (this.isDarkTheme() ? '#2A374C' : GradTheme.SURFACE) : Color.Transparent)
      .shadow(this.activeSegment === idx ?
        { radius: 5, color: this.isDarkTheme() ? '#33000000' : '#140F172A', offsetX: 0, offsetY: 1 } : undefined)
      .onClick(() => {
        GradHaptics.tick();
        this.activeSegment = idx;
        if (idx === 0 && this.notices.length === 0) {
          void this.loadNotices();
        }
      });
  }

  @Builder
  private portalGroup(groupName: string) {
    Column({ space: 8 }) {
      Text(groupName)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%')
        .padding({ left: 4 });

      Column() {
        ForEach(
          GradNoticeService.GRADUATE_PORTALS.filter((p: GradPortalItem): boolean => p.group === groupName),
          (portal: GradPortalItem, idx: number) => {
            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Row({ space: 6 }) {
                  Text(portal.title)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.TEXT)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis });
                  if (portal.requiresVpn) {
                    Text('校外需VPN')
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.WARNING)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(GradTheme.WARNING_BG);
                  }
                }
                Text(portal.subtitle)
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .maxLines(2)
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
            .border(idx > 0 ? { width: { top: 0.6 }, color: GradTheme.DIVIDER } : { width: 0 })
            .clickEffect(GradTheme.pressFeedback())
            .onClick(() => this.openWeb(portal.title, portal.url));
          },
          (portal: GradPortalItem) => portal.title + '_' + portal.url
        );
      }
      .width('100%')
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: 0.6, color: GradTheme.DIVIDER })
      .borderRadius(16);
    }
    .width('100%');
  }
}
