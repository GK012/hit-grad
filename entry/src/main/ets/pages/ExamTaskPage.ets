/**
 * ExamTaskPage.ets — 研究生科研/课程待办与考试安排管理页面。
 */
import { common } from '@kit.AbilityKit';
import { generateId, GradExamItem, GradTaskItem } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';

const TASK_CATEGORIES: string[] = ['科研', '组会', '论文', '作业', '考试'];

@Entry
@Component
struct ExamTaskPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  @State activeSegment: number = 0; // 0=科研待办, 1=考试安排
  @State tasks: GradTaskItem[] = [];
  @State exams: GradExamItem[] = [];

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

  async aboutToAppear(): Promise<void> {
    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      if (rec['tab'] === 'exam') {
        this.activeSegment = 1;
      }
    }
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    await this.reload();
  }

  private async reload(): Promise<void> {
    this.tasks = await GradStorage.getInstance().loadTasks();
    this.exams = await GradStorage.getInstance().loadExams();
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
    this.newTaskTitle = '';
    this.newTaskDue = '';
    this.newTaskNote = '';
    this.showAddTask = false;
  }

  private async toggleTask(id: string): Promise<void> {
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
    this.tasks = this.tasks.filter((t: GradTaskItem): boolean => t.id !== id);
    await GradStorage.getInstance().saveTasks(this.tasks);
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
    const parsedTs: number = Date.parse(item.dateText);
    item.timestampMs = Number.isFinite(parsedTs) ? parsedTs : Date.now();
    const next: GradExamItem[] = [item, ...this.exams];
    this.exams = next;
    await GradStorage.getInstance().saveExams(next);
    this.newExamName = '';
    this.newExamDate = '';
    this.newExamTime = '';
    this.newExamLocation = '';
    this.newExamSeat = '';
    this.showAddExam = false;
  }

  private async deleteExam(id: string): Promise<void> {
    this.exams = this.exams.filter((e: GradExamItem): boolean => e.id !== id);
    await GradStorage.getInstance().saveExams(this.exams);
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
        .onClick(() => {
          this.getUIContext().getRouter().back();
        });

        Text('科研待办与考试')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);

        Button(this.activeSegment === 0 ? '+ 新建待办' : '+ 添加考试')
          .fontSize(13)
          .height(32)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => {
            if (this.activeSegment === 0) {
              this.showAddTask = !this.showAddTask;
            } else {
              this.showAddExam = !this.showAddExam;
            }
          });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE);

      // 分段切换
      Row({ space: 8 }) {
        this.segmentBtn(0, '科研与学习待办 (' + this.tasks.filter((t: GradTaskItem): boolean => !t.completed).length.toString() + ')');
        this.segmentBtn(1, '考试安排 (' + this.exams.length.toString() + ')');
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      Scroll() {
        Column({ space: 12 }) {
          if (this.activeSegment === 0) {
            if (this.showAddTask) {
              this.addTaskForm();
            }
            if (this.tasks.length === 0) {
              this.emptyTip('暂无待办事项', '可记录论文截稿、组会汇报、仿真实验与课程作业');
            } else {
              ForEach(this.tasks, (task: GradTaskItem) => {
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

                  Button('删除')
                    .fontSize(12)
                    .height(28)
                    .fontColor(GradTheme.DANGER)
                    .backgroundColor(Color.Transparent)
                    .onClick(() => {
                      void this.deleteTask(task.id);
                    });
                }
                .width('100%')
                .padding(14)
                .backgroundColor(GradTheme.SURFACE)
                .borderRadius(12);
              }, (task: GradTaskItem) => task.id + '_' + String(task.completed));
            }
          } else {
            Text('提示：本部研究生个人考试由研究生院或所在学院另行通知，可在此手动登记并倒计时提醒。')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .width('100%')
              .padding(12)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .borderRadius(10);

            if (this.showAddExam) {
              this.addExamForm();
            }

            if (this.exams.length === 0) {
              this.emptyTip('暂无登记考试', '点击右上角“+ 添加考试”记录课程期末考或资格考试');
            } else {
              ForEach(this.exams, (exam: GradExamItem) => {
                Row({ space: 12 }) {
                  Column({ space: 4 }) {
                    Text(exam.courseName)
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(GradTheme.TEXT);
                    Text([exam.dateText, exam.timeText].filter((s: string): boolean => s.length > 0).join(' '))
                      .fontSize(13)
                      .fontColor(GradTheme.PRIMARY);
                    if (exam.location.length > 0 || exam.seat.length > 0) {
                      Text([exam.location, exam.seat ? '座位：' + exam.seat : '']
                        .filter((s: string): boolean => s.length > 0).join(' · '))
                        .fontSize(12)
                        .fontColor(GradTheme.TEXT_SECONDARY);
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start);

                  Button('删除')
                    .fontSize(12)
                    .height(28)
                    .fontColor(GradTheme.DANGER)
                    .backgroundColor(Color.Transparent)
                    .onClick(() => {
                      void this.deleteExam(exam.id);
                    });
                }
                .width('100%')
                .padding(14)
                .backgroundColor(GradTheme.SURFACE)
                .borderRadius(12);
              }, (exam: GradExamItem) => exam.id);
            }
          }

          Blank().height(this.navBarInset + 20);
        }
        .padding(16);
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off);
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
  private addTaskForm() {
    Column({ space: 10 }) {
      Text('新增科研 / 学习待办')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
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

      TextInput({ placeholder: '截止日期（选填，例如：12-20 18:00）', text: this.newTaskDue })
        .onChange((v: string) => { this.newTaskDue = v; })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10);

      TextInput({ placeholder: '备注（选填）', text: this.newTaskNote })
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
    .borderRadius(14);
  }

  @Builder
  private addExamForm() {
    Column({ space: 10 }) {
      Text('登记研究生考试')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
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
          .width(120)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);
      }
      .width('100%');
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
    .borderRadius(14);
  }

  @Builder
  private emptyTip(title: string, subtitle: string) {
    Column({ space: 6 }) {
      Text(title).fontSize(15).fontColor(GradTheme.TEXT_SECONDARY);
      Text(subtitle).fontSize(12).fontColor(GradTheme.TEXT_MUTED);
    }
    .width('100%')
    .padding({ top: 48, bottom: 48 })
    .alignItems(HorizontalAlign.Center);
  }
}
