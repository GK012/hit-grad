/**
 * ExamTaskPage.ets — 研究生科研/课程待办与考试安排管理页面（v1.3.0 新增「✨ 一句话 / 粘贴通知智能录入」）。
 *
 * 特点：
 *  - 空白态与顶栏均提供「✨ 智能录入」入口（对标 HITA Aura Agent 动作化录入体验）；
 *  - 粘贴导师/学院/课程群通知后，已配 BYOK API Key 时走大模型精准提炼，未配 Key 时零延迟走本地规则引擎；
 *  - 考试地点自动识别哈工大本部教学楼，支持一键唤起地图定位导航。
 */
import { common } from '@kit.AbilityKit';
import { uiMaterial } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  generateId,
  GradAppearanceConfig,
  GradExamItem,
  GradTaskItem
} from '../common/model/GradModels';
import { MarketAiConfig } from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import {
  GradTheme,
  NAV_BAR_KEY,
  STATUS_BAR_KEY,
  SYSTEM_DARK_KEY
} from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { HitBuildingInfo, HitCampusMap } from '../feature/campus/HitCampusMap';
import { SmartScheduleDraft, SmartScheduleParser } from '../feature/campus/SmartScheduleParser';

const TASK_CATEGORIES: string[] = ['科研', '组会', '论文', '作业', '考试'];
const SMART_EXAMPLES: string[] = [
  '下周三晚 18:30-20:15 诚意208 非线性振动闭卷考，座位18号，可带计算器',
  '本周五 13:45 格物504 课题组组会汇报仿真结果，准备PPT'
];

@Entry
@Component
struct ExamTaskPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  @State activeSegment: number = 0; // 0=科研待办, 1=考试安排
  @State tasks: GradTaskItem[] = [];
  @State exams: GradExamItem[] = [];
  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State aiConfig: MarketAiConfig = new MarketAiConfig();

  // 一句话 / 粘贴通知智能录入
  @State showSmartPanel: boolean = false;
  @State smartInputText: string = '';
  @State smartParsing: boolean = false;
  @State smartStatusTip: string = '';
  @State smartUsedAi: boolean = false;

  // 新增待办表单
  @State showAddTask: boolean = false;
  @State newTaskTitle: string = '';
  @State newTaskCategory: string = '科研';
  @State newTaskDue: string = '';
  @State newTaskNote: string = '';

  // 新增考试表单
  @State showAddExam: boolean = false;
  @State newExamName: string = '';
  @State newExamDate: string = '';
  @State newExamTime: string = '';
  @State newExamLocation: string = '';
  @State newExamSeat: string = '';
  @State newExamNote: string = '';

  async aboutToAppear(): Promise<void> {
    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      if (rec['tab'] === 'exam') {
        this.activeSegment = 1;
      }
      if (rec['smart'] === '1') {
        this.showSmartPanel = true;
      }
    }
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    await this.reload();
  }

  private async reload(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    this.tasks = await store.loadTasks();
    this.exams = await store.loadExams();
    this.appearance = await store.loadAppearance();
    this.aiConfig = await store.loadMarketConfig();
  }

  private pasteSmartText(): void {
    try {
      const data: pasteboard.PasteData = pasteboard.getSystemPasteboard().getDataSync();
      const txt: string = data.getPrimaryText() ?? '';
      if (txt.trim().length > 0) {
        this.smartInputText = txt.trim();
        this.getUIContext().getPromptAction().showToast({ message: '已粘贴剪贴板文本' });
      } else {
        this.getUIContext().getPromptAction().showToast({ message: '剪贴板为空' });
      }
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '请手动粘贴文本到输入框' });
    }
  }

  private async runSmartParse(): Promise<void> {
    const raw: string = this.smartInputText.trim();
    if (raw.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请先输入或粘贴一段通知文字' });
      return;
    }
    if (this.smartParsing) return;
    this.smartParsing = true;
    this.smartStatusTip = this.aiConfig.hasAiReady() ? '正在调用 BYOK AI 解析…' : '正在本地智能解析…';
    try {
      const draft: SmartScheduleDraft = await SmartScheduleParser.parseWithAiOrLocal(
        raw, this.aiConfig, Date.now(), ''
      );
      this.smartUsedAi = draft.usedAi;
      this.smartStatusTip = draft.summaryTip;

      this.getUIContext().animateTo({ curve: GradTheme.springSmooth() }, () => {
        if (draft.kind === 'exam') {
          this.activeSegment = 1;
          this.newExamName = draft.title;
          this.newExamDate = draft.dateText;
          this.newExamTime = draft.timeText;
          this.newExamLocation = draft.location;
          this.newExamSeat = draft.seat;
          this.newExamNote = draft.note;
          this.showAddExam = true;
          this.showAddTask = false;
        } else {
          this.activeSegment = 0;
          this.newTaskTitle = draft.title;
          this.newTaskCategory = draft.category;
          this.newTaskDue = [draft.dateText, draft.timeText].filter((s: string): boolean => s.length > 0).join(' ');
          this.newTaskNote = [draft.location, draft.note].filter((s: string): boolean => s.length > 0).join(' · ');
          this.showAddTask = true;
          this.showAddExam = false;
        }
      });
      this.getUIContext().getPromptAction().showToast({
        message: (draft.usedAi ? 'AI 已解析' : '本地已解析') + '并自动填入下方表单'
      });
    } finally {
      this.smartParsing = false;
    }
  }

  private async navigateExamLocation(location: string): Promise<void> {
    const building: HitBuildingInfo | undefined = HitCampusMap.matchBuilding(location);
    if (building === undefined) {
      this.getUIContext().getPromptAction().showToast({ message: '未匹配到对应的哈工大教学楼坐标' });
      return;
    }
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const opened: boolean = await HitCampusMap.openNativeNavigation(ctx, building, location);
    if (!opened) {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/WebBrowserPage',
        params: {
          'title': building.name + ' · 考场定位',
          'url': HitCampusMap.buildAmapWebUrl(building, location)
        }
      });
    }
  }

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.appearance.themeMode, this.systemIsDark);
  }

  private async addTask(): Promise<void> {
    const title: string = this.newTaskTitle.trim();
    if (title.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入待办事项标题' });
      return;
    }
    const item: GradTaskItem = new GradTaskItem();
    item.id = generateId('task');
    item.title = title;
    item.category = this.newTaskCategory;
    item.dueText = this.newTaskDue.trim();
    item.note = this.newTaskNote.trim();
    item.completed = false;
    item.createdAt = Date.now();
    const next: GradTaskItem[] = [item, ...this.tasks];
    this.tasks = next;
    await GradStorage.getInstance().saveTasks(next);
    GradHaptics.success();
    this.newTaskTitle = '';
    this.newTaskDue = '';
    this.newTaskNote = '';
    this.showAddTask = false;
    this.showSmartPanel = false;
    this.smartInputText = '';
    this.smartStatusTip = '';
  }

  private async toggleTask(id: string): Promise<void> {
    GradHaptics.select();
    const next: GradTaskItem[] = this.tasks.map((t: GradTaskItem): GradTaskItem => {
      if (t.id === id) {
        t.completed = !t.completed;
      }
      return t;
    });
    this.tasks = next.slice();
    await GradStorage.getInstance().saveTasks(this.tasks);
  }

  private async deleteTask(id: string): Promise<void> {
    GradHaptics.warning();
    this.tasks = this.tasks.filter((t: GradTaskItem): boolean => t.id !== id);
    await GradStorage.getInstance().saveTasks(this.tasks);
    this.getUIContext().getPromptAction().showToast({ message: '已删除待办' });
  }

  private async addExam(): Promise<void> {
    const name: string = this.newExamName.trim();
    if (name.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入考试科目名称' });
      return;
    }
    const item: GradExamItem = new GradExamItem();
    item.id = generateId('exam');
    item.courseName = name;
    item.dateText = this.newExamDate.trim();
    item.timeText = this.newExamTime.trim();
    item.location = this.newExamLocation.trim();
    item.seat = this.newExamSeat.trim();
    item.note = this.newExamNote.trim();
    const parsedTs: number = Date.parse(item.dateText);
    item.timestampMs = Number.isFinite(parsedTs) ? parsedTs : Date.now();
    const next: GradExamItem[] = [item, ...this.exams];
    this.exams = next;
    await GradStorage.getInstance().saveExams(next);
    GradHaptics.success();
    this.newExamName = '';
    this.newExamDate = '';
    this.newExamTime = '';
    this.newExamLocation = '';
    this.newExamSeat = '';
    this.newExamNote = '';
    this.showAddExam = false;
    this.showSmartPanel = false;
    this.smartInputText = '';
    this.smartStatusTip = '';
  }

  private confirmDeleteExam(exam: GradExamItem): void {
    GradHaptics.warning();
    this.getUIContext().showAlertDialog({
      title: '删除考试安排',
      message: '确定删除「' + exam.courseName + '」的考试记录吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '删除',
        fontColor: GradTheme.DANGER,
        action: () => {
          void this.deleteExam(exam.id);
        }
      }
    });
  }

  private async deleteExam(id: string): Promise<void> {
    this.exams = this.exams.filter((e: GradExamItem): boolean => e.id !== id);
    await GradStorage.getInstance().saveExams(this.exams);
    this.getUIContext().getPromptAction().showToast({ message: '已删除考试记录' });
  }

  @Builder
  private taskSwipeActions(task: GradTaskItem) {
    Row({ space: 8 }) {
      Button(task.completed ? '重开' : '完成')
        .height('100%')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.SUCCESS)
        .borderRadius(14)
        .onClick(() => {
          void this.toggleTask(task.id);
        });
      Button('删除')
        .height('100%')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.DANGER)
        .borderRadius(14)
        .onClick(() => {
          void this.deleteTask(task.id);
        });
    }
    .padding({ left: 8 })
    .height('100%');
  }

  @Builder
  private examSwipeActions(exam: GradExamItem) {
    Row() {
      Button('删除')
        .height('100%')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.DANGER)
        .borderRadius(14)
        .onClick(() => {
          this.confirmDeleteExam(exam);
        });
    }
    .padding({ left: 8 })
    .height('100%');
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(GradTheme.BG);

      Column() {
        // 顶栏
        Row({ space: 8 }) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(20)
              .fontColor([GradTheme.TEXT]);
          }
          .width(36)
          .height(36)
          .backgroundColor(GradTheme.SURFACE)
          .systemMaterial(GradTheme.buildImmersiveMaterial(
            uiMaterial.ImmersiveStyle.ULTRA_THIN, true, this.isDarkTheme(), this.appearance.liquidGlass
          ))
          .clickEffect(GradTheme.lightPressFeedback())
          .onClick(() => {
            this.getUIContext().getRouter().back();
          });

          Text('科研待办与考试')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT)
            .layoutWeight(1);

          Button('✨ 智能录入')
            .fontSize(12)
            .height(32)
            .padding({ left: 10, right: 10 })
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(16)
            .clickEffect(GradTheme.lightPressFeedback())
            .onClick(() => {
              this.getUIContext().animateTo({ curve: GradTheme.springSmooth() }, () => {
                this.showSmartPanel = !this.showSmartPanel;
              });
            });

          Button(this.activeSegment === 0 ? '+ 待办' : '+ 考试')
            .fontSize(12)
            .height(32)
            .padding({ left: 10, right: 10 })
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY)
            .borderRadius(16)
            .clickEffect(GradTheme.lightPressFeedback())
            .onClick(() => {
              this.getUIContext().animateTo({ curve: GradTheme.springSmooth() }, () => {
                if (this.activeSegment === 0) {
                  this.showAddTask = !this.showAddTask;
                } else {
                  this.showAddExam = !this.showAddExam;
                }
              });
            });
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: this.statusBarInset + 8, bottom: 10 });

        // 分段切换胶囊条
        Row({ space: 8 }) {
          this.segmentBtn(0, '科研与学习待办 (' + this.tasks.filter((t: GradTaskItem): boolean => !t.completed).length.toString() + ')');
          this.segmentBtn(1, '考试安排 (' + this.exams.length.toString() + ')');
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 });

        List({ space: 10 }) {
          if (this.showSmartPanel) {
            ListItem() {
              this.smartInputCard();
            }
          }

          if (this.activeSegment === 0) {
            if (this.showAddTask) {
              ListItem() {
                this.addTaskForm();
              }
            }
            if (this.tasks.length === 0) {
              ListItem() {
                this.emptyActionCard('还没有待办事项', '支持直接粘贴导师/课程群消息，自动提取截止时间与地点');
              }
            } else {
              ForEach(this.tasks, (task: GradTaskItem) => {
                ListItem() {
                  Row({ space: 12 }) {
                    Checkbox({ name: task.id })
                      .select(task.completed)
                      .selectedColor(GradTheme.PRIMARY)
                      .onChange(() => {
                        void this.toggleTask(task.id);
                      });

                    Column({ space: 4 }) {
                      Row({ space: 6 }) {
                        Text(task.category)
                          .fontSize(10)
                          .fontColor(GradTheme.PRIMARY)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(6)
                          .backgroundColor(GradTheme.PRIMARY_SOFT);
                        Text(task.title)
                          .fontSize(15)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(task.completed ? GradTheme.TEXT_MUTED : GradTheme.TEXT)
                          .decoration({ type: task.completed ? TextDecorationType.LineThrough : TextDecorationType.None })
                          .layoutWeight(1);
                      }
                      .width('100%');

                      if (task.dueText.length > 0 || task.note.length > 0) {
                        Text([task.dueText ? '截止：' + task.dueText : '', task.note]
                          .filter((s: string): boolean => s.length > 0).join(' · '))
                          .fontSize(12)
                          .fontColor(GradTheme.TEXT_SECONDARY);
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start);
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(GradTheme.SURFACE)
                  .border({ width: 0.8, color: GradTheme.DIVIDER })
                  .borderRadius(16);
                }
                .swipeAction({ end: { builder: () => { this.taskSwipeActions(task); } } });
              }, (task: GradTaskItem) => task.id + '_' + String(task.completed));
              ListItem() {
                Text('向左滑动条目可快捷完成或删除')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 4 });
              }
            }
          } else {
            if (this.showAddExam) {
              ListItem() {
                this.addExamForm();
              }
            }

            if (this.exams.length === 0) {
              ListItem() {
                this.emptyActionCard('暂无登记考试', '可一键粘贴学院或课程群的考试通知，自动填入科目、考场与座位号');
              }
            } else {
              ForEach(this.exams, (exam: GradExamItem) => {
                ListItem() {
                  Row({ space: 12 }) {
                    Column({ space: 4 }) {
                      Text(exam.courseName)
                        .fontSize(16)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(GradTheme.TEXT);
                      Text([exam.dateText, exam.timeText].filter((s: string): boolean => s.length > 0).join(' '))
                        .fontSize(13)
                        .fontColor(GradTheme.PRIMARY);
                      if (exam.location.length > 0 || exam.seat.length > 0 || exam.note.length > 0) {
                        Text([
                          exam.location,
                          exam.seat ? '座位：' + exam.seat : '',
                          exam.note
                        ].filter((s: string): boolean => s.length > 0).join(' · '))
                          .fontSize(12)
                          .fontColor(GradTheme.TEXT_SECONDARY);
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start);

                    if (exam.location.length > 0 && HitCampusMap.matchBuilding(exam.location) !== undefined) {
                      Text('📍 导航')
                        .fontSize(11)
                        .fontColor(GradTheme.PRIMARY)
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .borderRadius(12)
                        .backgroundColor(GradTheme.PRIMARY_SOFT)
                        .clickEffect(GradTheme.lightPressFeedback())
                        .onClick(() => {
                          GradHaptics.tick();
                          void this.navigateExamLocation(exam.location);
                        });
                    }
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(GradTheme.SURFACE)
                  .border({ width: 0.8, color: GradTheme.DIVIDER })
                  .borderRadius(16);
                }
                .swipeAction({ end: { builder: () => { this.examSwipeActions(exam); } } });
              }, (exam: GradExamItem) => exam.id);
              ListItem() {
                Text('向左滑动考试条目可删除')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 4 });
              }
            }
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16 })
        .contentStartOffset(4)
        .contentEndOffset(this.navBarInset + 20)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%');
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private smartInputCard() {
    Column({ space: 10 }) {
      Row() {
        Text('✨ 一句话智能录入')
          .fontSize(14.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);
        Text(this.aiConfig.hasAiReady() ? 'BYOK AI + 本地双引擎' : '零 Key 本地规则引擎')
          .fontSize(10.5)
          .fontColor(GradTheme.PRIMARY)
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(10)
          .backgroundColor(GradTheme.PRIMARY_SOFT);
      }
      .width('100%');

      TextArea({
        placeholder: '粘贴导师/课程群考试或组会通知（例如：下周三晚 18:30 诚意208 非线性振动闭卷考，座位18号）',
        text: this.smartInputText
      })
        .height(84)
        .fontSize(13)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(12)
        .onChange((v: string) => {
          this.smartInputText = v;
        });

      // 示例快捷填充
      Column({ space: 6 }) {
        ForEach(SMART_EXAMPLES, (ex: string) => {
          Text('试一试：' + ex)
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(10)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .onClick(() => {
              this.smartInputText = ex;
            });
        }, (ex: string) => ex);
      }
      .width('100%');

      if (this.smartStatusTip.length > 0) {
        Text((this.smartUsedAi ? '🤖 ' : '⚡ ') + this.smartStatusTip)
          .fontSize(11.5)
          .fontColor(GradTheme.PRIMARY);
      }

      Row({ space: 8 }) {
        PasteButton({ text: PasteDescription.PASTE })
          .height(38)
          .fontSize(12.5)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(12)
          .onClick((event: ClickEvent, result: PasteButtonOnClickResult) => {
            if (result === PasteButtonOnClickResult.SUCCESS) {
              this.pasteSmartText();
            } else {
              this.getUIContext().getPromptAction().showToast({ message: '请长按输入框手动粘贴' });
            }
          });

        Button(this.smartParsing ? '解析中…' : '✨ 智能解析并填充')
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY)
          .borderRadius(12)
          .enabled(!this.smartParsing)
          .onClick(() => {
            void this.runSmartParse();
          });
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .borderRadius(18)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.8, color: GradTheme.DIVIDER });
  }

  @Builder
  private emptyActionCard(title: string, subtitle: string) {
    Column({ space: 12 }) {
      Text(title)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT);
      Text(subtitle)
        .fontSize(12.5)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .textAlign(TextAlign.Center);

      Button('✨ 使用智能识别粘贴添加')
        .width('100%')
        .height(42)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY)
        .borderRadius(21)
        .onClick(() => {
          this.showSmartPanel = true;
        });

      Button('直接手动填写')
        .width('100%')
        .height(40)
        .fontSize(13.5)
        .fontColor(GradTheme.TEXT)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(20)
        .onClick(() => {
          if (this.activeSegment === 0) {
            this.showAddTask = true;
          } else {
            this.showAddExam = true;
          }
        });
    }
    .width('100%')
    .padding(22)
    .margin({ top: 12 })
    .borderRadius(20)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.8, color: GradTheme.DIVIDER })
    .alignItems(HorizontalAlign.Center);
  }

  @Builder
  private segmentBtn(idx: number, label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.activeSegment === idx ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.activeSegment === idx ? Color.White : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(36)
      .layoutWeight(1)
      .borderRadius(18)
      .backgroundColor(this.activeSegment === idx ? GradTheme.PRIMARY : GradTheme.SURFACE)
      .clickEffect(GradTheme.lightPressFeedback())
      .animation({ curve: GradTheme.springFast() })
      .onClick(() => {
        if (this.activeSegment !== idx) {
          GradHaptics.tick();
        }
        this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
          this.activeSegment = idx;
        });
      });
  }

  @Builder
  private addTaskForm() {
    Column({ space: 10 }) {
      Text('新增科研 / 学习待办')
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT);
      Row({ space: 6 }) {
        ForEach(TASK_CATEGORIES, (cat: string) => {
          Text(cat)
            .fontSize(12)
            .fontColor(this.newTaskCategory === cat ? Color.White : GradTheme.TEXT_SECONDARY)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(12)
            .backgroundColor(this.newTaskCategory === cat ? GradTheme.PRIMARY : GradTheme.SURFACE_ALT)
            .onClick(() => {
              this.newTaskCategory = cat;
            });
        }, (cat: string) => cat);
      }
      .width('100%');

      TextInput({ placeholder: '标题（例如：非线性振动大作业 / 组会 PPT）', text: this.newTaskTitle })
        .onChange((v: string) => { this.newTaskTitle = v; })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10);

      TextInput({ placeholder: '截止日期（选填，例如：2026-12-20 18:00）', text: this.newTaskDue })
        .onChange((v: string) => { this.newTaskDue = v; })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10);

      TextInput({ placeholder: '备注 / 地点（选填）', text: this.newTaskNote })
        .onChange((v: string) => { this.newTaskNote = v; })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10);

      Row({ space: 10 }) {
        Button('取消')
          .layoutWeight(1)
          .height(40)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onClick(() => { this.showAddTask = false; });
        Button('保存待办')
          .layoutWeight(1)
          .height(40)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => { void this.addTask(); });
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.8, color: GradTheme.DIVIDER })
    .borderRadius(18);
  }

  @Builder
  private addExamForm() {
    Column({ space: 10 }) {
      Text('登记研究生考试')
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT);
      TextInput({ placeholder: '科目名称（例如：高等结构动力学）', text: this.newExamName })
        .onChange((v: string) => { this.newExamName = v; })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10);
      Row({ space: 8 }) {
        TextInput({ placeholder: '日期 2026-12-25', text: this.newExamDate })
          .onChange((v: string) => { this.newExamDate = v; })
          .height(42)
          .layoutWeight(1)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);
        TextInput({ placeholder: '时间 08:30-10:30', text: this.newExamTime })
          .onChange((v: string) => { this.newExamTime = v; })
          .height(42)
          .layoutWeight(1)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);
      }
      .width('100%');
      Row({ space: 8 }) {
        TextInput({ placeholder: '地点（如：正心212）', text: this.newExamLocation })
          .onChange((v: string) => { this.newExamLocation = v; })
          .height(42)
          .layoutWeight(1)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);
        TextInput({ placeholder: '座位号（选填）', text: this.newExamSeat })
          .onChange((v: string) => { this.newExamSeat = v; })
          .height(42)
          .width(116)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);
      }
      .width('100%');
      TextInput({ placeholder: '备注（如：闭卷，可带计算器）', text: this.newExamNote })
        .onChange((v: string) => { this.newExamNote = v; })
        .height(40)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10);
      Row({ space: 10 }) {
        Button('取消')
          .layoutWeight(1)
          .height(40)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onClick(() => { this.showAddExam = false; });
        Button('保存考试')
          .layoutWeight(1)
          .height(40)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => { void this.addExam(); });
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.8, color: GradTheme.DIVIDER })
    .borderRadius(18);
  }
}
