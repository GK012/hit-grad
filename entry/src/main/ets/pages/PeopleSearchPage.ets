/**
 * PeopleSearchPage.ets — 哈工大在校人员（公开教师/导师/研究院学者）检索 + AI 快速总结分析。
 *
 * 特点：
 *  - 直连 https://homepage.hit.edu.cn/ 官方公开主页（免登录，覆盖校本部全部院系 + 郑州/重庆/苏州/北京地方研究院）；
 *  - 支持按姓名、院系/研究院、职称、热度/最近更新组合检索；
 *  - 自动解码主页反爬倒序邮箱，支持一键复制联系信息、一键设为「我的校内导师」；
 *  - 深度集成「AI 快速总结分析」：复用「校内」页已配置的 BYOK 大模型 API Key，严格基于官方主页原文生成
 *    核心定位、研究方向、代表成果、硕博/评审专家适配建议与联系要点（无 Key 时提供零成本本地结构化速览）。
 */
import { common } from '@kit.AbilityKit';
import { uiMaterial } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { GradAppearanceConfig, GradSession } from '../common/model/GradModels';
import { MarketAiConfig } from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import {
  HitAcademicPaper,
  HitAcademicProfile,
  HitAcademicYearCount,
  HitDeptOption,
  HitPeopleService,
  HitPersonAiReport,
  HitPersonCard,
  HitPersonDetail,
  HitPersonWebIntelReport,
  HitPersonWebItem,
  HitProfileSection,
  QUICK_HIT_DEPTS,
  TITLE_FILTERS
} from '../feature/campus/HitPeopleService';
import { GradProfileConfig, ResearchHubHelper } from '../feature/research/ResearchHubModels';

@Entry
@Component
struct PeopleSearchPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State profile: GradProfileConfig = new GradProfileConfig();
  @State aiConfig: MarketAiConfig = new MarketAiConfig();
  @State isDemoMode: boolean = false;

  @State queryText: string = '';
  @State departments: HitDeptOption[] = QUICK_HIT_DEPTS;
  @State selectedDeptId: string = '';
  @State selectedDeptName: string = '全校院系';
  @State selectedTitle: string = '全部职称';
  @State sortByBrowse: boolean = true;
  @State showDeptPicker: boolean = false;
  @State deptSearchDraft: string = '';

  @State results: HitPersonCard[] = [];
  @State searching: boolean = false;
  @State hasSearched: boolean = false;

  // 人物详情 + AI 研报 + 学术画像 + AI 全网检索 Sheet
  @State selectedCard: HitPersonCard | undefined = undefined;
  @State detailSubTab: number = 0; // 0=主页与AI总结, 1=学术画像(Crossref), 2=AI全网背景·风评·动态
  @State detailLoading: boolean = false;
  @State personDetail: HitPersonDetail | undefined = undefined;
  @State aiReport: HitPersonAiReport | undefined = undefined;
  @State aiAnalyzing: boolean = false;
  @State aiError: string = '';
  @State academicProfile: HitAcademicProfile | undefined = undefined;
  @State academicLoading: boolean = false;
  @State webIntelReport: HitPersonWebIntelReport | undefined = undefined;
  @State webIntelLoading: boolean = false;
  @State webIntelError: string = '';

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.appearance.themeMode, this.systemIsDark);
  }

  private sheetMaterial(): uiMaterial.ImmersiveMaterial | undefined {
    return GradTheme.safeImmersiveMaterial(
      true, true, this.isDarkTheme(), this.appearance.liquidGlass
    );
  }

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.appearance = await GradStorage.getInstance().loadAppearance();
    this.profile = await GradStorage.getInstance().loadProfile();
    this.aiConfig = await GradStorage.getInstance().loadMarketConfig();
    const sess: GradSession | undefined = await GradStorage.getInstance().loadSession();
    this.isDemoMode = sess?.demoMode === true;

    // 若从全局 Spotlight 搜索带词进入，直接带入关键词检索
    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      const initQ: string = (rec['initialQuery'] ?? rec['query'] ?? '').trim();
      if (initQ.length > 0) {
        this.queryText = initQ;
      }
    }

    // 若用户常驻郑州/重庆研究院且未携带搜索词，默认切到对应研究院便于直查基地导师
    if (this.queryText.length === 0) {
      if (this.profile.baseId === 'zhengzhou') {
        this.selectedDeptId = '700001';
        this.selectedDeptName = '郑州高等研究院';
      } else if (this.profile.baseId === 'chongqing') {
        this.selectedDeptId = '700002';
        this.selectedDeptName = '重庆研究院';
      }
    }

    void this.loadDepartments();
    void this.runSearch();
  }

  onPageShow(): void {
    void this.refreshAiConfig();
  }

  private async refreshAiConfig(): Promise<void> {
    this.aiConfig = await GradStorage.getInstance().loadMarketConfig();
  }

  private async loadDepartments(): Promise<void> {
    const depts: HitDeptOption[] = await HitPeopleService.fetchDepartments(this.isDemoMode);
    if (depts.length > 0) {
      this.departments = depts;
    }
  }

  private searchReqGen: number = 0;
  private detailReqGen: number = 0;

  private async runSearch(): Promise<void> {
    const reqGen: number = ++this.searchReqGen;
    this.searching = true;
    this.hasSearched = true;
    try {
      const res: HitPersonCard[] = await HitPeopleService.searchPeople(
        this.queryText,
        this.selectedDeptId,
        this.selectedTitle,
        this.sortByBrowse,
        this.isDemoMode
      );
      if (reqGen !== this.searchReqGen) return;
      this.results = res;
    } catch (_) {
      if (reqGen !== this.searchReqGen) return;
      this.results = [];
    } finally {
      if (reqGen === this.searchReqGen) {
        this.searching = false;
      }
    }
  }

  private async openPerson(card: HitPersonCard): Promise<void> {
    GradHaptics.tick();
    const reqGen: number = ++this.detailReqGen;
    this.selectedCard = card;
    this.detailSubTab = 0;
    this.personDetail = undefined;
    this.aiReport = undefined;
    this.aiError = '';
    this.aiAnalyzing = false;
    this.academicProfile = undefined;
    this.academicLoading = false;
    this.webIntelReport = undefined;
    this.webIntelLoading = false;
    this.webIntelError = '';
    this.detailLoading = true;
    try {
      const detail: HitPersonDetail = await HitPeopleService.fetchPersonDetail(card, this.isDemoMode);
      if (reqGen !== this.detailReqGen) return;
      this.personDetail = detail;
      this.aiReport = HitPeopleService.buildLocalSummary(detail);
    } catch (_) {
      if (reqGen !== this.detailReqGen) return;
      const fallback: HitPersonDetail = new HitPersonDetail();
      fallback.card = card;
      this.personDetail = fallback;
      this.aiReport = HitPeopleService.buildLocalSummary(fallback);
    } finally {
      if (reqGen === this.detailReqGen) {
        this.detailLoading = false;
      }
    }
  }

  private async runAiAnalysis(): Promise<void> {
    if (this.personDetail === undefined || this.aiAnalyzing) return;
    if (!this.aiConfig.hasAiReady()) {
      this.getUIContext().getPromptAction().showToast({ message: '请先配置 AI 接口（如 DeepSeek / 通义千问 API Key）' });
      this.selectedCard = undefined;
      this.getUIContext().getRouter().pushUrl({ url: 'pages/MarketSettingsPage' });
      return;
    }
    const reqGen: number = this.detailReqGen;
    GradHaptics.tick();
    this.aiAnalyzing = true;
    this.aiError = '';
    try {
      const report: HitPersonAiReport = await HitPeopleService.analyzePersonWithAi(
        this.personDetail,
        this.aiConfig,
        ResearchHubHelper.profileBadgeText(this.profile)
      );
      if (reqGen !== this.detailReqGen) return;
      this.aiReport = report;
      GradHaptics.select();
    } catch (e) {
      if (reqGen !== this.detailReqGen) return;
      this.aiError = e instanceof Error ? e.message : String(e);
    } finally {
      if (reqGen === this.detailReqGen) {
        this.aiAnalyzing = false;
      }
    }
  }

  private async loadAcademicProfile(card: HitPersonCard): Promise<void> {
    if (this.academicLoading) return;
    const reqGen: number = this.detailReqGen;
    this.academicLoading = true;
    try {
      const prof: HitAcademicProfile = await HitPeopleService.fetchAcademicProfile(
        card,
        this.personDetail,
        this.isDemoMode
      );
      if (reqGen !== this.detailReqGen) return;
      this.academicProfile = prof;
    } catch (_) {
    } finally {
      if (reqGen === this.detailReqGen) {
        this.academicLoading = false;
      }
    }
  }

  private async runWebIntelRetrieval(): Promise<void> {
    if (this.personDetail === undefined || this.webIntelLoading) return;
    const reqGen: number = this.detailReqGen;
    GradHaptics.tick();
    this.detailSubTab = 2;
    this.webIntelLoading = true;
    this.webIntelError = '';
    try {
      const report: HitPersonWebIntelReport = await HitPeopleService.runWebIntelSearchAndAi(
        this.personDetail,
        this.aiConfig,
        ResearchHubHelper.profileBadgeText(this.profile),
        this.isDemoMode
      );
      if (reqGen !== this.detailReqGen) return;
      this.webIntelReport = report;
      GradHaptics.select();
    } catch (e) {
      if (reqGen !== this.detailReqGen) return;
      this.webIntelError = e instanceof Error ? e.message : String(e);
    } finally {
      if (reqGen === this.detailReqGen) {
        this.webIntelLoading = false;
      }
    }
  }

  private openExternalPersonSearch(channel: string, card: HitPersonCard): void {
    const q: string = encodeURIComponent('哈尔滨工业大学 ' + card.name + (channel === 'zhihu' ? ' 导师 评价' : ''));
    if (channel === 'zhihu') {
      this.openHomepageWeb(card.name + ' · 知乎讨论', 'https://www.zhihu.com/search?type=content&q=' + q);
    } else if (channel === 'today') {
      this.openHomepageWeb(card.name + ' · 今日哈工大', 'https://today.hit.edu.cn/search?keys=' + encodeURIComponent(card.name));
    } else {
      this.openHomepageWeb(card.name + ' · 学术检索', 'https://xueshu.baidu.com/s?wd=' + q);
    }
  }

  private copyText(text: string, msg: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.getUIContext().getPromptAction().showToast({ message: msg });
    } catch (_) {
    }
  }

  private async setAsMyAdvisor(name: string): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    const prof: GradProfileConfig = await store.loadProfile();
    prof.schoolAdvisor = name;
    await store.saveProfile(prof);
    this.profile = prof;
    GradHaptics.select();
    this.getUIContext().getPromptAction().showToast({ message: '已将「' + name + '」设为校内导师（月报抬头自动生效）' });
  }

  private openHomepageWeb(title: string, url: string): void {
    this.selectedCard = undefined;
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/WebBrowserPage',
      params: { title: title, url: url }
    });
  }

  private filteredDepartments(): HitDeptOption[] {
    const q: string = this.deptSearchDraft.trim();
    if (q.length === 0) {
      return this.departments;
    }
    return this.departments.filter((d: HitDeptOption): boolean => d.name.includes(q));
  }

  build() {
    Stack() {
      Column() {
        // 顶部导航栏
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
            Text('校内人员与学者检索')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text(this.aiConfig.hasAiReady() ?
              '哈工大公开教师主页 · AI 研报已就绪' : '哈工大公开教师主页 · 支持配置 AI 总结')
              .fontSize(11.5)
              .fontColor(this.aiConfig.hasAiReady() ? GradTheme.PRIMARY : GradTheme.TEXT_SECONDARY);
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1);

          Button(this.aiConfig.hasAiReady() ? 'AI 设置' : '配 AI')
            .height(34)
            .padding({ left: 12, right: 12 })
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(17)
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/MarketSettingsPage' });
            });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
        .backgroundColor(GradTheme.SURFACE);

        // 搜索栏
        Row({ space: 8 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(15)
              .fontColor([GradTheme.TEXT_MUTED]);
            TextInput({
              text: this.queryText,
              placeholder: '输入教师/导师姓名搜索（留空按院系浏览）'
            })
              .layoutWeight(1)
              .height(38)
              .fontSize(13.5)
              .backgroundColor(Color.Transparent)
              .onChange((v: string) => { this.queryText = v; })
              .onSubmit(() => { void this.runSearch(); });

            if (this.queryText.length > 0) {
              Text('清空')
                .fontSize(11.5)
                .fontColor(GradTheme.TEXT_MUTED)
                .padding({ left: 4, right: 6 })
                .onClick(() => {
                  this.queryText = '';
                  void this.runSearch();
                });
            }
          }
          .layoutWeight(1)
          .height(42)
          .padding({ left: 12, right: 8 })
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: 0.6, color: GradTheme.DIVIDER })
          .borderRadius(13);

          Button(this.searching ? '检索中' : '搜索')
            .height(42)
            .padding({ left: 16, right: 16 })
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(13)
            .enabled(!this.searching)
            .onClick(() => {
              GradHaptics.tick();
              void this.runSearch();
            });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 6 });

        // 院系 / 地方研究院快捷筛选条
        Scroll() {
          Row({ space: 6 }) {
            // 更多全部院系弹窗按钮
            Row({ space: 4 }) {
              Text(this.selectedDeptId.length > 0 ? this.selectedDeptName : '全部院系')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(Color.White);
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(11)
                .fontColor([Color.White]);
            }
            .height(30)
            .padding({ left: 10, right: 10 })
            .borderRadius(15)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .onClick(() => {
              GradHaptics.tick();
              this.deptSearchDraft = '';
              this.showDeptPicker = true;
            });

            ForEach(QUICK_HIT_DEPTS, (d: HitDeptOption) => {
              if (d.id !== this.selectedDeptId) {
                Text(d.name)
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(15)
                  .backgroundColor(GradTheme.SURFACE)
                  .border({ width: 0.6, color: GradTheme.DIVIDER })
                  .onClick(() => {
                    GradHaptics.tick();
                    this.selectedDeptId = d.id;
                    this.selectedDeptName = d.name;
                    void this.runSearch();
                  });
              }
            }, (d: HitDeptOption) => d.id + '_' + this.selectedDeptId);
          }
          .padding({ left: 16, right: 16 });
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .padding({ top: 2, bottom: 6 });

        // 职称筛选 + 排序切换条
        Row({ space: 6 }) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(TITLE_FILTERS, (t: string) => {
                Text(t)
                  .fontSize(11.5)
                  .fontWeight(this.selectedTitle === t ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.selectedTitle === t ? GradTheme.PRIMARY : GradTheme.TEXT_SECONDARY)
                  .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                  .borderRadius(12)
                  .backgroundColor(this.selectedTitle === t ? GradTheme.PRIMARY_SOFT : GradTheme.SURFACE_ALT)
                  .onClick(() => {
                    GradHaptics.tick();
                    this.selectedTitle = t;
                    void this.runSearch();
                  });
              }, (t: string) => t + '_' + this.selectedTitle);
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1);

          Text(this.sortByBrowse ? '按热度 ⇅' : '最近更新 ⇅')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .onClick(() => {
              GradHaptics.tick();
              this.sortByBrowse = !this.sortByBrowse;
              void this.runSearch();
            });
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 8 });

        // 检索结果列表
        if (this.searching) {
          Column({ space: 10 }) {
            LoadingProgress().width(32).height(32).color(GradTheme.PRIMARY);
            Text('正在检索哈工大官方教师主页…')
              .fontSize(13)
              .fontColor(GradTheme.TEXT_SECONDARY);
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center);
        } else {
          Scroll() {
            Column({ space: 10 }) {
              if (this.results.length === 0 && this.hasSearched) {
                Column({ space: 8 }) {
                  Text('未找到匹配的在校公开主页')
                    .fontSize(14.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.TEXT);
                  Text('建议缩短姓名关键词、切回「全校院系」，或取消职称筛选后重试')
                    .fontSize(12)
                    .fontColor(GradTheme.TEXT_SECONDARY)
                    .textAlign(TextAlign.Center);
                }
                .width('100%')
                .padding(24)
                .backgroundColor(GradTheme.SURFACE)
                .border({ width: 0.6, color: GradTheme.DIVIDER })
                .borderRadius(16);
              } else {
                Text('共找到 ' + this.results.length.toString() + ' 位公开学者 · 点击查看详情与 AI 总结分析')
                  .fontSize(11.5)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .width('100%')
                  .padding({ left: 4 });

                ForEach(this.results, (person: HitPersonCard) => {
                  Row({ space: 12 }) {
                    Stack() {
                      Text(person.name.substring(0, 1))
                        .fontSize(18)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Color.White);
                    }
                    .width(44)
                    .height(44)
                    .borderRadius(22)
                    .backgroundColor(GradTheme.PRIMARY_FILL);

                    Column({ space: 4 }) {
                      Row({ space: 6 }) {
                        Text(person.name)
                          .fontSize(15.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(GradTheme.TEXT);
                        if (person.englishName.length > 0 && person.englishName !== person.name) {
                          Text(person.englishName)
                            .fontSize(11.5)
                            .fontColor(GradTheme.TEXT_MUTED)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis });
                        }
                        Blank().layoutWeight(1);
                        if (person.browseCount > 0) {
                          Text('访问 ' + person.browseCount.toString())
                            .fontSize(11)
                            .fontColor(GradTheme.TEXT_MUTED);
                        }
                      }
                      .width('100%');

                      Row({ space: 6 }) {
                        Text(person.department || '哈尔滨工业大学')
                          .fontSize(11.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(GradTheme.PRIMARY)
                          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                          .borderRadius(8)
                          .backgroundColor(GradTheme.PRIMARY_SOFT)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis });
                      }

                      if (person.shortDesc.length > 0) {
                        Text(person.shortDesc)
                          .fontSize(12)
                          .fontColor(GradTheme.TEXT_SECONDARY)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis });
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start);

                    SymbolGlyph($r('sys.symbol.chevron_right'))
                      .fontSize(13)
                      .fontColor([GradTheme.TEXT_MUTED]);
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(GradTheme.SURFACE)
                  .border({ width: 0.6, color: GradTheme.DIVIDER })
                  .borderRadius(16)
                  .clickEffect(GradTheme.pressFeedback())
                  .onClick(() => { void this.openPerson(person); });
                }, (person: HitPersonCard) => person.id);
              }

              Text('合规声明：仅检索哈尔滨工业大学官方教师个人主页平台（homepage.hit.edu.cn）主动公开的教职工与学者学术信息。')
                .fontSize(11)
                .fontColor(GradTheme.TEXT_MUTED)
                .width('100%')
                .padding({ left: 4, right: 4, top: 4 });

              Blank().height(this.navBarInset + 24);
            }
            .padding({ left: 16, right: 16, top: 4, bottom: 16 });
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

      // 院系与地方研究院选择器 Sheet
      Column().width(0).height(0).bindSheet(this.showDeptPicker, this.deptPickerSheet(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.showDeptPicker = false; }
      });

      // 人员详情 + AI 快速总结分析 Sheet
      Column().width(0).height(0).bindSheet(this.selectedCard !== undefined, this.personDetailSheet(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.selectedCard = undefined; }
      });
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private deptPickerSheet() {
    Column({ space: 12 }) {
      Row() {
        Text('选择院系或地方研究院')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(14).fontColor([GradTheme.TEXT_SECONDARY]);
        }
        .width(34)
        .height(34)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .onClick(() => { this.showDeptPicker = false; });
      }
      .width('100%');

      TextInput({ placeholder: '筛选院系/研究院名称（如：航天、郑州、计算）', text: this.deptSearchDraft })
        .height(40)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10)
        .onChange((v: string) => { this.deptSearchDraft = v; });

      Scroll() {
        Column({ space: 6 }) {
          ForEach(this.filteredDepartments(), (d: HitDeptOption) => {
            Row({ space: 8 }) {
              Text(d.name)
                .fontSize(14.5)
                .fontWeight(this.selectedDeptId === d.id ? FontWeight.Bold : FontWeight.Regular)
                .fontColor(this.selectedDeptId === d.id ? GradTheme.PRIMARY : GradTheme.TEXT)
                .layoutWeight(1);
              if (d.group === 'institute') {
                Text('地方研究院')
                  .fontSize(10.5)
                  .fontColor(GradTheme.SUCCESS)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(6)
                  .backgroundColor(GradTheme.SUCCESS_BG);
              }
              if (this.selectedDeptId === d.id) {
                SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([GradTheme.PRIMARY]);
              }
            }
            .width('100%')
            .padding(12)
            .borderRadius(12)
            .backgroundColor(this.selectedDeptId === d.id ? GradTheme.PRIMARY_SOFT : GradTheme.SURFACE_ALT)
            .onClick(() => {
              GradHaptics.tick();
              this.selectedDeptId = d.id;
              this.selectedDeptName = d.name;
              this.showDeptPicker = false;
              void this.runSearch();
            });
          }, (d: HitDeptOption) => d.id + '_' + d.name);
        }
        .width('100%');
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }

  @Builder
  private personDetailSheet() {
    if (this.selectedCard !== undefined) {
      this.personDetailBody(this.selectedCard as HitPersonCard);
    }
  }

  @Builder
  private personDetailBody(card: HitPersonCard) {
    Column({ space: 12 }) {
      // 人物头卡
      Row({ space: 12 }) {
        Stack() {
          Text(card.name.substring(0, 1))
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White);
        }
        .width(48)
        .height(48)
        .borderRadius(24)
        .backgroundColor(GradTheme.PRIMARY_FILL);

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(card.name)
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            if (this.personDetail !== undefined && this.personDetail.title.length > 0) {
              Text(this.personDetail.title)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .borderRadius(8)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .maxLines(1);
            }
          }
          Text(card.department || '哈尔滨工业大学')
            .fontSize(12.5)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(14).fontColor([GradTheme.TEXT_SECONDARY]);
        }
        .width(34)
        .height(34)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .onClick(() => { this.selectedCard = undefined; });
      }
      .width('100%');

      if (this.detailLoading) {
        Column({ space: 10 }) {
          LoadingProgress().width(32).height(32).color(GradTheme.PRIMARY);
          Text('正在读取官方主页全文与公开联系信息…')
            .fontSize(13)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center);
      } else {
        // Apple HIG 3-Segment Control：主页与AI总结 | 学术画像(Crossref) | 背景·风评·动态
        Row({ space: 4 }) {
          this.detailSegmentBtn(0, '主页与总结');
          this.detailSegmentBtn(1, '学术画像');
          this.detailSegmentBtn(2, '背景与动态');
        }
        .width('100%')
        .padding(3)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .borderRadius(11);

        Scroll() {
          Column({ space: 12 }) {
            if (this.detailSubTab === 1) {
              this.academicProfileSubView(card);
            } else if (this.detailSubTab === 2) {
              this.webIntelSubView(card);
            } else {
              this.homepageSubView(card);
            }
          }
          .width('100%');
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off);
      }

      // 底部快捷操作栏
      Row({ space: 8 }) {
        Button('设为校内导师')
          .layoutWeight(1)
          .height(42)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(12)
          .onClick(() => { void this.setAsMyAdvisor(card.name); });

        Button('打开官方主页')
          .layoutWeight(1)
          .height(42)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(12)
          .onClick(() => this.openHomepageWeb(card.name + ' · 教师主页', card.homepageUrl));
      }
      .width('100%');
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }

  @Builder
  private academicProfileSubView(card: HitPersonCard) {
    if (this.academicLoading) {
      Column({ space: 10 }) {
        LoadingProgress().width(30).height(30).color(GradTheme.PRIMARY);
        Text('正在检索 Crossref 国际论文库（严格核验哈工大署名）…')
          .fontSize(12.5)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .width('100%')
      .padding({ top: 36, bottom: 36 })
      .alignItems(HorizontalAlign.Center);
    } else if (this.academicProfile === undefined) {
      Column({ space: 10 }) {
        Text('导师真实学术画像（免 API Key）')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT);
        Text('直连 Crossref 公开论文库并严格校验哈工大署名，一键查看近 5 年发文趋势、高频顶刊、核心合作团队与代表作 DOI。')
          .fontSize(12.5)
          .lineHeight(18)
          .fontColor(GradTheme.TEXT_SECONDARY);
        Button('立即生成学术画像')
          .width('100%')
          .height(42)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(12)
          .onClick(() => {
            GradHaptics.tick();
            void this.loadAcademicProfile(card);
          });
      }
      .width('100%')
      .padding(16)
      .borderRadius(16)
      .backgroundColor(GradTheme.SURFACE_ALT)
      .alignItems(HorizontalAlign.Start);
    } else {
      // 摘要 KPI
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(this.academicProfile.matchedPaperCount.toString())
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.PRIMARY);
          Text('核验哈工大论文')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .layoutWeight(1)
        .padding(12)
        .borderRadius(12)
        .backgroundColor(GradTheme.SURFACE_ALT);

        Column({ space: 2 }) {
          Text(this.academicProfile.totalCitations.toString())
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.SUCCESS);
          Text('样本总被引')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .layoutWeight(1)
        .padding(12)
        .borderRadius(12)
        .backgroundColor(GradTheme.SURFACE_ALT);
      }
      .width('100%');

      if (this.academicProfile.statusNote.length > 0) {
        Text(this.academicProfile.statusNote)
          .fontSize(11.5)
          .fontColor(GradTheme.TEXT_MUTED)
          .width('100%');
      }

      // 近 5 年发文趋势柱状图
      if (this.academicProfile.yearlyCounts.length > 0 && this.academicProfile.matchedPaperCount > 0) {
        Column({ space: 8 }) {
          Text('近 6 年发文趋势（样本）')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Row({ space: 6 }) {
            ForEach(this.academicProfile.yearlyCounts, (yc: HitAcademicYearCount) => {
              Column({ space: 4 }) {
                Text(yc.count.toString())
                  .fontSize(10.5)
                  .fontColor(yc.count > 0 ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED);
                Column()
                  .width(18)
                  .height(Math.max(4, Math.min(48, yc.count * 12)))
                  .borderRadius(6)
                  .backgroundColor(yc.count > 0 ? GradTheme.PRIMARY_FILL : GradTheme.DIVIDER);
                Text(yc.year.toString().substring(2))
                  .fontSize(10.5)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Center)
              .justifyContent(FlexAlign.End);
            }, (yc: HitAcademicYearCount) => yc.year.toString());
          }
          .width('100%')
          .height(82)
          .alignItems(VerticalAlign.Bottom);
        }
        .width('100%')
        .padding(12)
        .borderRadius(14)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .alignItems(HorizontalAlign.Start);
      }

      // 常用期刊/顶会 + 合作团队
      if (this.academicProfile.topVenues.length > 0) {
        Column({ space: 6 }) {
          Text('高频发表期刊 / 会议')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          ForEach(this.academicProfile.topVenues, (v: string) => {
            Text('• ' + v)
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis });
          }, (v: string) => v);
        }
        .width('100%')
        .padding(12)
        .borderRadius(14)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .alignItems(HorizontalAlign.Start);
      }

      if (this.academicProfile.coAuthors.length > 0) {
        Column({ space: 6 }) {
          Text('高频合作学者 / 团队成员')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.academicProfile.coAuthors, (co: string) => {
              Text(co)
                .fontSize(11.5)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .margin({ right: 6, bottom: 6 })
                .borderRadius(9)
                .backgroundColor(GradTheme.PRIMARY_SOFT);
            }, (co: string) => co);
          }
          .width('100%');
        }
        .width('100%')
        .padding(12)
        .borderRadius(14)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .alignItems(HorizontalAlign.Start);
      }

      // 代表作论文列表（可点击直达 DOI）
      if (this.academicProfile.papers.length > 0) {
        Column({ space: 8 }) {
          Text('最新与高引代表作（点击打开 DOI）')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          ForEach(this.academicProfile.papers, (paper: HitAcademicPaper, idx: number) => {
            Column({ space: 4 }) {
              Text(paper.title)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT)
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis });
              Text([
                paper.year > 0 ? paper.year.toString() : '',
                paper.venue,
                '被引 ' + paper.citedBy.toString()
              ].filter((s: string): boolean => s.length > 0).join(' · '))
                .fontSize(11.5)
                .fontColor(GradTheme.PRIMARY);
            }
            .width('100%')
            .padding(11)
            .borderRadius(12)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
              if (paper.doiUrl.length > 0) {
                this.openHomepageWeb(paper.title, paper.doiUrl);
              }
            });
          }, (paper: HitAcademicPaper, idx: number) => paper.doi + '_' + idx.toString());
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start);
      }
    }
  }

  @Builder
  private detailSegmentBtn(idx: number, label: string) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(this.detailSubTab === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.detailSubTab === idx ? GradTheme.TEXT : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(32)
      .layoutWeight(1)
      .borderRadius(8)
      .backgroundColor(this.detailSubTab === idx ?
        (this.isDarkTheme() ? '#2A374C' : GradTheme.SURFACE) : Color.Transparent)
      .onClick(() => {
        GradHaptics.tick();
        this.detailSubTab = idx;
        if (idx === 1 && this.academicProfile === undefined && !this.academicLoading && this.selectedCard !== undefined) {
          void this.loadAcademicProfile(this.selectedCard);
        } else if (idx === 2 && this.webIntelReport === undefined && !this.webIntelLoading) {
          void this.runWebIntelRetrieval();
        }
      });
  }

  @Builder
  private homepageSubView(card: HitPersonCard) {
    // 公开联系信息条（已自动解码倒序邮箱）
    if (this.personDetail !== undefined &&
      (this.personDetail.email.length > 0 || this.personDetail.office.length > 0 || this.personDetail.phone.length > 0)) {
      Column({ space: 6 }) {
        if (this.personDetail.email.length > 0) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.envelope')).fontSize(14).fontColor([GradTheme.PRIMARY]);
            Text(this.personDetail.email)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.TEXT)
              .layoutWeight(1);
            Text('复制')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.PRIMARY)
              .onClick(() => {
                if (this.personDetail !== undefined) {
                  this.copyText(this.personDetail.email, '已复制公开邮箱：' + this.personDetail.email);
                }
              });
          }
          .width('100%');
        }
        if (this.personDetail.office.length > 0) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.pin')).fontSize(14).fontColor([GradTheme.TEXT_SECONDARY]);
            Text(this.personDetail.office)
              .fontSize(12.5)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .layoutWeight(1);
          }
          .width('100%');
        }
        if (this.personDetail.phone.length > 0) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.phone')).fontSize(14).fontColor([GradTheme.TEXT_SECONDARY]);
            Text(this.personDetail.phone)
              .fontSize(12.5)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .layoutWeight(1);
          }
          .width('100%');
        }
      }
      .width('100%')
      .padding(12)
      .borderRadius(14)
      .backgroundColor(GradTheme.SURFACE_ALT);
    }

    // AI 快速总结分析卡片 + 直达「AI 背景·风评·动态检索」按钮
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.AI_message'))
          .fontSize(16)
          .fontColor([GradTheme.PRIMARY]);
        Text(this.aiReport?.aiGenerated === true ? 'AI 主页深度总结' : '主页速览 · 支持 AI 深度分析')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.PRIMARY)
          .layoutWeight(1);
        if (this.aiReport?.aiGenerated === true && this.aiReport.modelName.length > 0) {
          Text(this.aiReport.modelName)
            .fontSize(10.5)
            .fontColor(GradTheme.PRIMARY)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(8)
            .backgroundColor(GradTheme.SURFACE);
        }
      }
      .width('100%');

      if (this.aiError.length > 0) {
        Text('AI 分析提示：' + this.aiError)
          .fontSize(12)
          .fontColor(GradTheme.DANGER);
      }

      if (this.aiReport !== undefined) {
        if (this.aiReport.oneLineTag.length > 0) {
          Text(this.aiReport.oneLineTag)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
        }

        if (this.aiReport.researchFocus.length > 0) {
          Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
            ForEach(this.aiReport.researchFocus, (tag: string, idx: number) => {
              Text(tag)
                .fontSize(11.5)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(8)
                .backgroundColor(GradTheme.SURFACE);
            }, (tag: string, idx: number) => idx.toString() + '_' + tag);
          }
          .width('100%');
        }

        if (this.aiReport.highlights.length > 0) {
          Column({ space: 4 }) {
            ForEach(this.aiReport.highlights, (h: string, idx: number) => {
              Text('• ' + h)
                .fontSize(12.5)
                .lineHeight(19)
                .fontColor(GradTheme.TEXT)
                .width('100%');
            }, (h: string, idx: number) => idx.toString() + '_' + h);
          }
          .width('100%');
        }

        if (this.aiReport.advisorFit.length > 0) {
          Text('适配与合作分析：' + this.aiReport.advisorFit)
            .fontSize(12.5)
            .lineHeight(19)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }

        if (this.aiReport.contactAdvice.length > 0) {
          Text('联系要点：' + this.aiReport.contactAdvice)
            .fontSize(12)
            .lineHeight(18)
            .fontColor(GradTheme.TEXT_MUTED);
        }
      }

      Row({ space: 8 }) {
        Button(this.aiAnalyzing ? '总结中…' :
          (this.aiConfig.hasAiReady() ? 'AI 主页总结' : '配置 AI 密钥'))
          .layoutWeight(1)
          .height(38)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(11)
          .enabled(!this.aiAnalyzing)
          .onClick(() => { void this.runAiAnalysis(); });

        Button('AI 查背景·风评·动态')
          .layoutWeight(1)
          .height(38)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(11)
          .onClick(() => { void this.runWebIntelRetrieval(); });
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .backgroundColor(GradTheme.PRIMARY_SOFT)
    .alignItems(HorizontalAlign.Start);

    // 官方主页结构化原文分栏
    if (this.personDetail !== undefined && this.personDetail.sections.length > 0) {
      Text('官方主页公开档案原文')
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%');

      ForEach(this.personDetail.sections, (sec: HitProfileSection, idx: number) => {
        Column({ space: 6 }) {
          Text(sec.title)
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text(sec.content)
            .fontSize(12.5)
            .lineHeight(20)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .width('100%')
        .padding(12)
        .borderRadius(14)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .alignItems(HorizontalAlign.Start);
      }, (sec: HitProfileSection, idx: number) => idx.toString() + '_' + sec.title);
    } else {
      Text('该学者主页内容较精简或采用自定义排版，可点击下方「打开官方主页」或切至「AI 背景·风评·动态」检索更多信息。')
        .fontSize(12.5)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%');
    }
  }

  @Builder
  private webIntelSubView(card: HitPersonCard) {
    if (this.webIntelLoading) {
      Column({ space: 10 }) {
        LoadingProgress().width(32).height(32).color(GradTheme.PRIMARY);
        Text('正在并发检索今日哈工大动态、全网科研报道与公开讨论，并由 AI 综合分析…')
          .fontSize(12.5)
          .lineHeight(19)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .textAlign(TextAlign.Center);
      }
      .width('100%')
      .padding(28)
      .borderRadius(16)
      .backgroundColor(GradTheme.SURFACE_ALT)
      .alignItems(HorizontalAlign.Center);
    } else {
      if (this.webIntelError.length > 0) {
        Text('检索或 AI 分析提示：' + this.webIntelError)
          .fontSize(12)
          .fontColor(GradTheme.DANGER)
          .width('100%');
      }

      if (this.webIntelReport !== undefined) {
        // 状态与刷新栏
        Row({ space: 8 }) {
          Text(this.webIntelReport.statusNote)
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .layoutWeight(1);
          Text('重新检索')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .onClick(() => { void this.runWebIntelRetrieval(); });
        }
        .width('100%');

        // 1. 背景与学术实力
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.person_crop_circle_fill')).fontSize(15).fontColor([GradTheme.PRIMARY]);
            Text('背景情况与学术实力')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
          }
          Text(this.webIntelReport.backgroundSummary || '暂未检索到额外全网背景报道')
            .fontSize(12.5)
            .lineHeight(20)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .width('100%')
        .padding(14)
        .borderRadius(16)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .alignItems(HorizontalAlign.Start);

        // 2. 导学风评与公开口碑
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.star')).fontSize(15).fontColor([GradTheme.WARNING]);
            Text('风评与公开口碑线索')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
          }
          Text(this.webIntelReport.reputationSummary || '暂未检索到明确公开风评，建议私下向课题组在读同学核实')
            .fontSize(12.5)
            .lineHeight(20)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .width('100%')
        .padding(14)
        .borderRadius(16)
        .backgroundColor(GradTheme.WARNING_BG)
        .alignItems(HorizontalAlign.Start);

        // 3. 最新动态
        if (this.webIntelReport.latestUpdates.length > 0) {
          Column({ space: 6 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.clock')).fontSize(15).fontColor([GradTheme.SUCCESS]);
              Text('校内与全网最新动态')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT);
            }
            ForEach(this.webIntelReport.latestUpdates, (u: string, idx: number) => {
              Text('• ' + u)
                .fontSize(12.5)
                .lineHeight(19)
                .fontColor(GradTheme.TEXT)
                .width('100%');
            }, (u: string, idx: number) => idx.toString() + '_' + u);
          }
          .width('100%')
          .padding(14)
          .borderRadius(16)
          .backgroundColor(GradTheme.SUCCESS_BG)
          .alignItems(HorizontalAlign.Start);
        }

        // 4. 综合建议
        if (this.webIntelReport.overallAdvice.length > 0) {
          Column({ space: 4 }) {
            Text('综合核实与接触建议')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.PRIMARY);
            Text(this.webIntelReport.overallAdvice)
              .fontSize(12.5)
              .lineHeight(19)
              .fontColor(GradTheme.TEXT);
          }
          .width('100%')
          .padding(14)
          .borderRadius(16)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .alignItems(HorizontalAlign.Start);
        }

        // 5. 快捷外链深挖（知乎 / 今日哈工大 / 百度学术）
        Row({ space: 8 }) {
          Button('知乎直搜')
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(10)
            .onClick(() => this.openExternalPersonSearch('zhihu', card));
          Button('今日哈工大')
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(10)
            .onClick(() => this.openExternalPersonSearch('today', card));
          Button('百度学术')
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(10)
            .onClick(() => this.openExternalPersonSearch('scholar', card));
        }
        .width('100%');

        // 6. 可点击原文引用证据列表（点击直达网页核对）
        if (this.webIntelReport.citations.length > 0) {
          Text('原始检索来源（点击核对原网页）')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .width('100%');

          ForEach(this.webIntelReport.citations, (cit: HitPersonWebItem, idx: number) => {
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text('[' + (idx + 1).toString() + ']')
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.PRIMARY);
                Text(cit.category === 'campus' ? '校内动态' : (cit.category === 'reputation' ? '风评线索' : '背景报道'))
                  .fontSize(10.5)
                  .fontColor(cit.category === 'campus' ? GradTheme.SUCCESS :
                    (cit.category === 'reputation' ? GradTheme.WARNING : GradTheme.PRIMARY))
                  .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                  .borderRadius(6)
                  .backgroundColor(GradTheme.SURFACE);
                Text(cit.sourceDomain)
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1);
                if (cit.dateText.length > 0) {
                  Text(cit.dateText)
                    .fontSize(10.5)
                    .fontColor(GradTheme.TEXT_MUTED);
                }
              }
              .width('100%');

              Text(cit.title)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis });

              if (cit.snippet.length > 0) {
                Text(cit.snippet)
                  .fontSize(11.5)
                  .lineHeight(17)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
              }
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => this.openHomepageWeb(cit.title, cit.url));
          }, (cit: HitPersonWebItem, idx: number) => idx.toString() + '_' + cit.url);
        }
      } else {
        Button('开始 AI 全网背景·风评·动态检索')
          .width('100%')
          .height(42)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(12)
          .onClick(() => { void this.runWebIntelRetrieval(); });
      }
    }
  }
}
