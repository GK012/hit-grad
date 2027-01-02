/**
 * CampusContactsPage.ets — 哈工大校本部「办事查」全量办事通讯录（24 个校级部门/学院 · 213 条办公窗口 · 6 条紧急热线）。
 *
 * 特点：
 *  - 纯离线内置官方数据（rawfile/campus_contacts_harbin.json），零延迟秒搜；
 *  - 研究生高频场景置顶（研究生院、报销、成绩单、档案证明、师生服务中心、校园网、后勤报修等）；
 *  - 支持按事项、部门、姓名、拼音/首字母、办公地点、电话检索；
 *  - 支持一键呼起系统拨号、复制电话/邮箱、教学楼坐标地图导航及直达官网。
 */
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { call } from '@kit.TelephonyKit';
import { GradAppearanceConfig } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { HitBuildingInfo, HitCampusMap } from '../feature/campus/HitCampusMap';
import {
  CampusContactDirectory,
  CONTACT_CATEGORIES,
  ContactCategoryMeta,
  ContactDepartment,
  ContactEntry,
  ContactHotline,
  ContactSearchHit,
  HitContactsService
} from '../feature/campus/HitContactsService';

@Entry
@Component
struct CampusContactsPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State directory: CampusContactDirectory = new CampusContactDirectory();
  @State loading: boolean = true;
  @State query: string = '';
  @State selectedCategory: string = 'all';
  @State searchHits: ContactSearchHit[] = [];
  @State expandedDeptId: string = '';

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.appearance.themeMode, this.systemIsDark);
  }

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.appearance = await GradStorage.getInstance().loadAppearance();
    this.directory = await HitContactsService.loadDirectory(ctx);
    this.loading = false;

    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      const initQ: string = (rec['query'] ?? rec['initialQuery'] ?? '').trim();
      if (initQ.length > 0) {
        this.query = initQ;
        this.refreshSearch();
      }
    }
  }

  private refreshSearch(): void {
    if (this.query.trim().length === 0) {
      this.searchHits = [];
      return;
    }
    this.searchHits = HitContactsService.search(this.directory, this.query, this.selectedCategory);
  }

  private visibleDepartments(): ContactDepartment[] {
    if (this.selectedCategory === 'all') {
      return this.directory.departments;
    }
    return this.directory.departments.filter((d: ContactDepartment): boolean => d.category === this.selectedCategory);
  }

  private async dialPhone(rawPhone: string): Promise<void> {
    const num: string = HitContactsService.sanitizeDialNumber(rawPhone);
    if (num.length < 3) {
      this.showToast('未识别到有效电话号码');
      return;
    }
    GradHaptics.tick();
    try {
      await call.makeCall(num);
    } catch (_) {
      this.copyText(rawPhone, '当前设备不支持直接拨号，已复制号码：' + rawPhone);
    }
  }

  private copyText(text: string, tip: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      GradHaptics.select();
      this.showToast(tip);
    } catch (_) {
      this.showToast('复制失败，请长按手动复制');
    }
  }

  private async navigateOffice(location: string): Promise<void> {
    const b: HitBuildingInfo | undefined = HitCampusMap.matchBuilding(location);
    if (b === undefined) {
      this.copyText(location, '已复制办公地点：' + location);
      return;
    }
    GradHaptics.tick();
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const opened: boolean = await HitCampusMap.openNativeNavigation(ctx, b, location);
    if (!opened) {
      this.openWeb(b.name + ' · 位置导航', HitCampusMap.buildAmapWebUrl(b, location));
    }
  }

  private openWeb(title: string, url: string): void {
    if (url.trim().length === 0) return;
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/WebBrowserPage',
      params: { 'title': title, 'url': url }
    }).catch(() => {});
  }

  private showToast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg });
    } catch (_) {
    }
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
        .width(38)
        .height(38)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('返回')
        .onClick(() => {
          this.getUIContext().getRouter().back();
        });

        Column({ space: 2 }) {
          Text('校内办事查')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('哈工大校本部 · ' + this.directory.departments.length.toString() + ' 部门全量办公通讯录')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Button('总机')
          .height(32)
          .padding({ left: 12, right: 12 })
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(16)
          .onClick(() => {
            void this.dialPhone(this.directory.switchboard);
          });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE);

      // 搜索框
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(16)
          .fontColor([GradTheme.TEXT_MUTED]);
        TextInput({ placeholder: '搜事项 / 部门 / 老师 / 拼音 / 电话（如：报销、研究生院）', text: this.query })
          .layoutWeight(1)
          .height(38)
          .fontSize(14)
          .fontColor(GradTheme.TEXT)
          .placeholderColor(GradTheme.TEXT_MUTED)
          .backgroundColor(Color.Transparent)
          .onChange((v: string) => {
            this.query = v;
            this.refreshSearch();
          });
        if (this.query.length > 0) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(12)
              .fontColor([GradTheme.TEXT_SECONDARY]);
          }
          .width(26)
          .height(26)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onClick(() => {
            this.query = '';
            this.searchHits = [];
          });
        }
      }
      .padding({ left: 12, right: 10, top: 2, bottom: 2 })
      .margin({ left: 16, right: 16, top: 8, bottom: 6 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: 0.8, color: GradTheme.DIVIDER })
      .borderRadius(14);

      // 分类筛选横条
      Scroll() {
        Row({ space: 8 }) {
          ForEach(CONTACT_CATEGORIES, (cat: ContactCategoryMeta) => {
            Text(cat.label)
              .fontSize(12)
              .fontWeight(this.selectedCategory === cat.key ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedCategory === cat.key ? Color.White : GradTheme.TEXT_SECONDARY)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(14)
              .backgroundColor(this.selectedCategory === cat.key ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE)
              .border({ width: 0.6, color: this.selectedCategory === cat.key ? GradTheme.PRIMARY_FILL : GradTheme.DIVIDER })
              .onClick(() => {
                GradHaptics.tick();
                this.selectedCategory = cat.key;
                this.refreshSearch();
              });
          }, (cat: ContactCategoryMeta) => cat.key);
        }
        .padding({ left: 16, right: 16, top: 4, bottom: 6 });
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%');

      if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32).color(GradTheme.PRIMARY);
          Text('正在加载校本部办事通讯录…')
            .fontSize(13)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .margin({ top: 8 });
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center);
      } else if (this.query.trim().length > 0) {
        // 搜索结果列表
        Scroll() {
          Column({ space: 10 }) {
            Text('找到 ' + this.searchHits.length.toString() + ' 条匹配结果')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .width('100%');

            if (this.searchHits.length === 0) {
              Column({ space: 8 }) {
                Text('未找到相关办事窗口或联系方式')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT);
                Text('可尝试缩短关键词（如「报销」「成绩单」「出国」「医保」），或拨打总机 ' + this.directory.switchboard)
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .width('100%')
              .padding(20)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(16)
              .alignItems(HorizontalAlign.Center);
            } else {
              ForEach(this.searchHits, (hit: ContactSearchHit, idx: number) => {
                this.searchHitCard(hit);
              }, (hit: ContactSearchHit, idx: number) => idx.toString() + '_' + hit.department.id + '_' + (hit.entry?.id ?? 'dept'));
            }
            Blank().height(this.navBarInset + 20);
          }
          .padding({ left: 16, right: 16, top: 6, bottom: 16 });
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off);
      } else {
        // 默认主视图：高频场景 + 紧急热线 + 按分类浏览全部部门
        Scroll() {
          Column({ space: 14 }) {
            // 1. 高频办事场景一键直搜
            Column({ space: 8 }) {
              Text('高频办事直达')
                .fontSize(13.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .width('100%');
              Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 8, unit: 1 }, cross: { value: 8, unit: 1 } } }) {
                ForEach(this.directory.quickScenarios, (sc: string) => {
                  Text(sc)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.PRIMARY)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(14)
                    .backgroundColor(GradTheme.PRIMARY_SOFT)
                    .clickEffect(GradTheme.lightPressFeedback())
                    .onClick(() => {
                      GradHaptics.tick();
                      this.query = sc;
                      this.refreshSearch();
                    });
                }, (sc: string) => sc);
              }
              .width('100%');
            }
            .width('100%')
            .padding(14)
            .backgroundColor(GradTheme.SURFACE)
            .border({ width: 0.6, color: GradTheme.DIVIDER })
            .borderRadius(16);

            // 2. 校园紧急与值班热线
            if (this.selectedCategory === 'all' && this.directory.emergencyHotlines.length > 0) {
              Column({ space: 8 }) {
                Text('校内应急与服务热线')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .width('100%')
                  .padding({ left: 4 });

                Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, space: { cross: { value: 8, unit: 1 } } }) {
                  ForEach(this.directory.emergencyHotlines, (hot: ContactHotline) => {
                    Column({ space: 4 }) {
                      Row({ space: 4 }) {
                        Text(hot.title)
                          .fontSize(13)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(GradTheme.TEXT)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1);
                        if (hot.badge.length > 0) {
                          Text(hot.badge)
                            .fontSize(10)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(hot.badge === '急诊' || hot.badge === '24小时' ? GradTheme.DANGER : GradTheme.PRIMARY)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(5)
                            .backgroundColor(hot.badge === '急诊' || hot.badge === '24小时' ? GradTheme.DANGER_BG : GradTheme.PRIMARY_SOFT);
                        }
                      }
                      .width('100%');

                      Text(hot.phone)
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(GradTheme.PRIMARY);
                      Text(hot.subtitle)
                        .fontSize(11)
                        .fontColor(GradTheme.TEXT_SECONDARY)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis });
                    }
                    .width('48.5%')
                    .padding(11)
                    .backgroundColor(GradTheme.SURFACE)
                    .border({ width: 0.6, color: GradTheme.DIVIDER })
                    .borderRadius(14)
                    .alignItems(HorizontalAlign.Start)
                    .clickEffect(GradTheme.pressFeedback())
                    .onClick(() => {
                      void this.dialPhone(hot.phone);
                    });
                  }, (hot: ContactHotline) => hot.id);
                }
                .width('100%');
              }
              .width('100%');
            }

            // 3. 部门列表（点击展开全部窗口/责任人）
            Column({ space: 10 }) {
              Row() {
                Text('校内机构与办公窗口')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .layoutWeight(1);
                Text(this.visibleDepartments().length.toString() + ' 个机构')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .width('100%')
              .padding({ left: 4, right: 4 });

              ForEach(this.visibleDepartments(), (dept: ContactDepartment) => {
                this.departmentCard(dept);
              }, (dept: ContactDepartment) => dept.id + '_' + (this.expandedDeptId === dept.id ? '1' : '0'));
            }
            .width('100%');

            Blank().height(this.navBarInset + 20);
          }
          .padding({ left: 16, right: 16, top: 6, bottom: 16 });
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .scrollBar(BarState.Off);
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private departmentCard(dept: ContactDepartment) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(dept.name)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1);
            Text(dept.entries.length.toString() + ' 项')
              .fontSize(11)
              .fontColor(GradTheme.TEXT_MUTED);
          }
          .width('100%');

          if (dept.summary.length > 0) {
            Text(dept.summary)
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .maxLines(this.expandedDeptId === dept.id ? 6 : 2)
              .textOverflow({ overflow: TextOverflow.Ellipsis });
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        SymbolGlyph(this.expandedDeptId === dept.id ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .fontSize(14)
          .fontColor([GradTheme.TEXT_MUTED]);
      }
      .width('100%')
      .onClick(() => {
        GradHaptics.tick();
        this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
          this.expandedDeptId = this.expandedDeptId === dept.id ? '' : dept.id;
        });
      });

      // 快捷信息行：办公地点 + 主电话 + 官网
      Row({ space: 8 }) {
        if (dept.mainPhone.length > 0) {
          Text('拨打 ' + dept.mainPhone)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(9)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .onClick(() => { void this.dialPhone(dept.mainPhone); });
        }
        if (dept.officeLocation.length > 0) {
          Text(dept.officeLocation)
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .onClick(() => { void this.navigateOffice(dept.officeLocation); });
        }
        if (dept.sourceURL.length > 0) {
          Text('官网')
            .fontSize(11.5)
            .fontColor(GradTheme.PRIMARY)
            .onClick(() => { this.openWeb(dept.shortName, dept.sourceURL); });
        }
      }
      .width('100%');

      if (this.expandedDeptId === dept.id && dept.entries.length > 0) {
        Column({ space: 0 }) {
          ForEach(dept.entries, (entry: ContactEntry, idx: number) => {
            this.entryRow(entry, idx > 0);
          }, (entry: ContactEntry) => entry.id);
        }
        .width('100%')
        .margin({ top: 4 })
        .padding({ left: 10, right: 10 })
        .borderRadius(12)
        .backgroundColor(GradTheme.SURFACE_ALT);
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private entryRow(entry: ContactEntry, withTopDivider: boolean) {
    Column({ space: 4 }) {
      Row({ space: 6 }) {
        Text([entry.unit, entry.person, entry.role].filter((s: string): boolean => s.length > 0).join(' · '))
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
      }
      .width('100%');

      if (entry.duties.length > 0) {
        Text(entry.duties)
          .fontSize(11.5)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .lineHeight(17);
      }

      Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
        ForEach(entry.phones, (phone: string) => {
          Text('☎ ' + phone)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(8)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .onClick(() => { void this.dialPhone(phone); });
        }, (phone: string) => entry.id + '_p_' + phone);

        if (entry.email.length > 0) {
          Text('✉ ' + entry.email)
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(8)
            .backgroundColor(GradTheme.SURFACE)
            .onClick(() => { this.copyText(entry.email, '已复制邮箱：' + entry.email); });
        }

        if (entry.officeLocation.length > 0) {
          Text('📍 ' + entry.officeLocation)
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(8)
            .backgroundColor(GradTheme.SURFACE)
            .onClick(() => { void this.navigateOffice(entry.officeLocation); });
        }
      }
      .width('100%');
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .border(withTopDivider ? { width: { top: 0.6 }, color: GradTheme.DIVIDER } : { width: 0 })
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private searchHitCard(hit: ContactSearchHit) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(hit.entry !== undefined ?
          ([hit.entry.unit, hit.entry.person, hit.entry.role].filter((s: string): boolean => s.length > 0).join(' · ') || hit.department.name) :
          hit.department.name)
          .fontSize(14.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Text(hit.department.shortName)
          .fontSize(11)
          .fontColor(GradTheme.PRIMARY)
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(8)
          .backgroundColor(GradTheme.PRIMARY_SOFT);
      }
      .width('100%');

      if (hit.matchHint.length > 0) {
        Text(hit.matchHint)
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .lineHeight(18);
      }

      Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
        ForEach(
          hit.entry !== undefined && hit.entry.phones.length > 0 ? hit.entry.phones :
            (hit.department.mainPhone.length > 0 ? [hit.department.mainPhone] : []),
          (phone: string) => {
            Text('☎ ' + phone)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(10)
              .backgroundColor(GradTheme.PRIMARY_FILL)
              .onClick(() => { void this.dialPhone(phone); });
          },
          (phone: string) => 'hit_' + phone
        );

        if ((hit.entry?.officeLocation || hit.department.officeLocation).length > 0) {
          Text('📍 ' + (hit.entry?.officeLocation || hit.department.officeLocation))
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .borderRadius(10)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .onClick(() => {
              void this.navigateOffice(hit.entry?.officeLocation || hit.department.officeLocation);
            });
        }

        if ((hit.entry?.email || hit.department.email).length > 0) {
          Text('✉ 复制邮箱')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .borderRadius(10)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .onClick(() => {
              const mail: string = hit.entry?.email || hit.department.email;
              this.copyText(mail, '已复制邮箱：' + mail);
            });
        }
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start);
  }
}
