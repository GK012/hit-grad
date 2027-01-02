/**
 * ResearchHubPage.ets — 哈工大博士 / 工程硕博专项（卓工）/ 异地基地研究生「培养与科研台账」。
 *
 * 四大子视图（Apple HIG 分段控 + 分组卡片，100% 本地持久化）：
 *  0. 培养轴：内置学博 / 卓工专项 / 硕士培养模板、节点 DDL 倒计时、盲审隐名自检清单、论文模板直达、一键写系统日历；
 *  1. 报告：学术活动听讲进度环、快速打卡、考核清单文本一键导出；
 *  2. 成果DDL：兼容论文 / 发明专利 / 工程报告 / 样机，借鉴 ccfddl 三段式截稿（摘要/正文/Rebuttal）+ 工科/CCF 参考库；
 *  3. 实践报销：入企/基地实践周月记一键导出 Markdown 双导师汇报 + 差旅/测试费/补贴状态账本 + 直达财务门户。
 */
import { common } from '@kit.AbilityKit';
import { uiMaterial } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { LiquidSegmentedControl } from '../components/LiquidSegmentedControl';
import { GradCalendarService, GradCalendarSyncResult } from '../feature/calendar/GradCalendarService';
import { CampusLinkEngine } from '../feature/campus/CampusLinkEngine';
import { GradTaskItem } from '../common/model/GradModels';
import {
  AcademicTalkItem,
  CultivationMilestone,
  CURATED_DEADLINE_PRESETS,
  DeadlinePresetItem,
  generateHubId,
  GradProfileConfig,
  GradTrackId,
  HIT_CWC_URL,
  HIT_THESIS_LATEX_URL,
  HIT_THESIS_TYPST_URL,
  MilestoneCheckItem,
  OutputDeadlineInfo,
  OutputKind,
  OutputStatus,
  PracticeLogEntry,
  ReimbursementItem,
  ReimbursementSummary,
  ResearchHubHelper,
  ResearchHubState,
  ResearchOutputItem
} from '../feature/research/ResearchHubModels';

const OUTPUT_KINDS: OutputKind[] = ['paper', 'patent', 'report', 'prototype'];
const REIMB_CATEGORIES: string[] = ['补贴', '差旅', '测试费', '版面费', '耗材'];

@Entry
@Component
struct ResearchHubPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  @State activeTab: number = 0; // 0=培养轴, 1=报告, 2=成果DDL, 3=实践报销
  @State profile: GradProfileConfig = new GradProfileConfig();
  @State hub: ResearchHubState = new ResearchHubState();
  @State themeMode: string = 'system';
  @State liquidGlass: boolean = true;

  // 培养节点详情 / 新增 Sheet
  @State selectedMilestone: CultivationMilestone | undefined = undefined;
  @State msNoteDraft: string = '';
  @State msDateDraft: string = '';
  @State showAddMilestone: boolean = false;
  @State newMsTitle: string = '';
  @State newMsStage: string = '自定义节点';
  @State newMsDate: string = '';
  @State newMsNote: string = '';

  // 学术报告新增 & 目标编辑
  @State showAddTalk: boolean = false;
  @State talkTitleDraft: string = '';
  @State talkDateDraft: string = '';
  @State talkSpeakerDraft: string = '';
  @State talkLocationDraft: string = '';
  @State showTalkTargetEditor: boolean = false;
  @State talkTargetDraft: string = '10';

  // 成果与截稿新增 / 编辑 & CCF/工科参考库 Sheet
  @State showAddOutput: boolean = false;
  @State editingOutputId: string = '';
  @State outKindDraft: OutputKind = 'paper';
  @State outTitleDraft: string = '';
  @State outVenueDraft: string = '';
  @State outRankDraft: string = '';
  @State outAbstractDdl: string = '';
  @State outFullDdl: string = '';
  @State outRebuttalDdl: string = '';
  @State outNoteDraft: string = '';
  @State showPresetPicker: boolean = false;

  // 实践日志 & 报销账本新增 Sheet
  @State showAddPractice: boolean = false;
  @State practicePeriodDraft: string = '';
  @State practiceDateDraft: string = '';
  @State practiceWorkDraft: string = '';
  @State practiceIssueDraft: string = '';
  @State practiceFeedbackDraft: string = '';

  @State showAddReimb: boolean = false;
  @State reimbTitleDraft: string = '';
  @State reimbCatDraft: string = '差旅';
  @State reimbAmountDraft: string = '';
  @State reimbDateDraft: string = '';
  @State reimbVoucherDraft: string = '';
  @State reimbNoteDraft: string = '';

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.themeMode, this.systemIsDark);
  }

  private sheetMaterial(): uiMaterial.ImmersiveMaterial | undefined {
    return GradTheme.safeImmersiveMaterial(
      true, true, this.isDarkTheme(), this.liquidGlass
    );
  }

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    const appCfg = await GradStorage.getInstance().loadAppearance();
    this.themeMode = appCfg.themeMode;
    this.liquidGlass = appCfg.liquidGlass;
    this.profile = await GradStorage.getInstance().loadProfile();
    this.talkTargetDraft = this.profile.talkTarget.toString();
    this.hub = await GradStorage.getInstance().loadResearchHub(this.profile.track);

    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      const t: string = rec['tab'] ?? '';
      if (t === 'talks') this.activeTab = 1;
      else if (t === 'outputs') this.activeTab = 2;
      else if (t === 'practice') this.activeTab = 3;
      else this.activeTab = 0;
    }
  }

  private async persistHub(): Promise<void> {
    // 触发 ArkUI 状态深刷新
    const next: ResearchHubState = new ResearchHubState();
    next.initializedTrack = this.hub.initializedTrack;
    next.milestones = this.hub.milestones.slice();
    next.talks = this.hub.talks.slice();
    next.outputs = this.hub.outputs.slice();
    next.practiceLogs = this.hub.practiceLogs.slice();
    next.reimbursements = this.hub.reimbursements.slice();
    this.hub = next;
    await GradStorage.getInstance().saveResearchHub(next);
  }

  private openWeb(title: string, url: string): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/WebBrowserPage',
      params: { title: title, url: url }
    });
  }

  private copyText(text: string, toastMsg: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.getUIContext().getPromptAction().showToast({ message: toastMsg });
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '复制失败' });
    }
  }

  private async syncDeadlineToCalendar(title: string, ymd: string, desc: string): Promise<void> {
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const res: GradCalendarSyncResult = await GradCalendarService.addSingleDeadlineEvent(ctx, title, ymd, desc);
    this.getUIContext().getPromptAction().showToast({ message: res.message });
  }

  // ==================== 培养时间轴逻辑 ====================

  private doneMilestoneCount(): number {
    return this.hub.milestones.filter((m: CultivationMilestone): boolean => m.status === 'done').length;
  }

  private async cycleMilestoneStatus(id: string): Promise<void> {
    GradHaptics.select();
    for (let i: number = 0; i < this.hub.milestones.length; i++) {
      if (this.hub.milestones[i].id === id) {
        this.hub.milestones[i].status = ResearchHubHelper.nextMilestoneStatus(this.hub.milestones[i].status);
        if (this.selectedMilestone?.id === id) {
          this.selectedMilestone = this.hub.milestones[i];
        }
        break;
      }
    }
    await this.persistHub();
  }

  private openMilestoneDetail(ms: CultivationMilestone): void {
    GradHaptics.tick();
    this.selectedMilestone = ms;
    this.msNoteDraft = ms.note;
    this.msDateDraft = ms.targetDateYmd;
  }

  private async toggleMilestoneCheck(msId: string, chkId: string): Promise<void> {
    GradHaptics.select();
    for (let i: number = 0; i < this.hub.milestones.length; i++) {
      if (this.hub.milestones[i].id === msId) {
        const list: MilestoneCheckItem[] = this.hub.milestones[i].checklist;
        for (let j: number = 0; j < list.length; j++) {
          if (list[j].id === chkId) {
            list[j].done = !list[j].done;
            break;
          }
        }
        this.hub.milestones[i].checklist = list.slice();
        const cloned: CultivationMilestone = new CultivationMilestone();
        cloned.id = this.hub.milestones[i].id;
        cloned.title = this.hub.milestones[i].title;
        cloned.stage = this.hub.milestones[i].stage;
        cloned.status = this.hub.milestones[i].status;
        cloned.targetDateYmd = this.hub.milestones[i].targetDateYmd;
        cloned.note = this.hub.milestones[i].note;
        cloned.templateLabel = this.hub.milestones[i].templateLabel;
        cloned.templateUrl = this.hub.milestones[i].templateUrl;
        cloned.linkedNoticeUrl = this.hub.milestones[i].linkedNoticeUrl;
        cloned.checklist = this.hub.milestones[i].checklist.slice();
        this.selectedMilestone = cloned;
        break;
      }
    }
    await this.persistHub();
  }

  private async saveSelectedMilestoneMeta(): Promise<void> {
    if (this.selectedMilestone === undefined) return;
    const id: string = this.selectedMilestone.id;
    const dateVal: string = this.msDateDraft.trim();
    if (dateVal.length > 0 && ResearchHubHelper.parseYmdMs(dateVal) <= 0) {
      this.getUIContext().getPromptAction().showToast({ message: '日期格式示例：2027-06-15' });
      return;
    }
    for (let i: number = 0; i < this.hub.milestones.length; i++) {
      if (this.hub.milestones[i].id === id) {
        this.hub.milestones[i].targetDateYmd = dateVal;
        this.hub.milestones[i].note = this.msNoteDraft.trim();
        this.selectedMilestone = this.hub.milestones[i];
        break;
      }
    }
    await this.persistHub();
    this.selectedMilestone = undefined;
    this.getUIContext().getPromptAction().showToast({ message: '已保存培养节点设置' });
  }

  private async addCustomMilestone(): Promise<void> {
    const title: string = this.newMsTitle.trim();
    if (title.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入节点名称' });
      return;
    }
    const m: CultivationMilestone = new CultivationMilestone();
    m.id = generateHubId('ms');
    m.title = title;
    m.stage = this.newMsStage.trim() || '自定义节点';
    m.targetDateYmd = this.newMsDate.trim();
    m.note = this.newMsNote.trim();
    m.status = 'doing';
    this.hub.milestones.push(m);
    await this.persistHub();
    this.showAddMilestone = false;
    this.newMsTitle = '';
    this.newMsDate = '';
    this.newMsNote = '';
    this.getUIContext().getPromptAction().showToast({ message: '已添加培养节点' });
  }

  private async deleteMilestone(id: string): Promise<void> {
    this.hub.milestones = this.hub.milestones.filter((m: CultivationMilestone): boolean => m.id !== id);
    this.selectedMilestone = undefined;
    await this.persistHub();
    this.getUIContext().getPromptAction().showToast({ message: '已删除该节点' });
  }

  private promptSwitchTemplate(track: GradTrackId, label: string): void {
    this.getUIContext().showAlertDialog({
      title: '切换为「' + label + '」培养模板',
      message: '将按哈工大' + label + '培养环节重置时间轴（学术报告、成果看板与实践记录不受影响）。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '确认切换',
        action: async () => {
          this.hub.milestones = ResearchHubHelper.createDefaultMilestones(track);
          this.hub.initializedTrack = track;
          await this.persistHub();
          this.getUIContext().getPromptAction().showToast({ message: '已载入「' + label + '」培养时间轴' });
        }
      }
    });
  }

  // ==================== 学术报告逻辑 ====================

  private async addAcademicTalk(): Promise<void> {
    const title: string = this.talkTitleDraft.trim();
    if (title.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入学术报告题目' });
      return;
    }
    const item: AcademicTalkItem = new AcademicTalkItem();
    item.title = title;
    item.dateYmd = this.talkDateDraft.trim() || ResearchHubHelper.todayYmd();
    item.speaker = this.talkSpeakerDraft.trim();
    item.location = this.talkLocationDraft.trim();
    this.hub.talks.unshift(item);
    await this.persistHub();
    this.showAddTalk = false;
    this.talkTitleDraft = '';
    this.talkSpeakerDraft = '';
    this.talkLocationDraft = '';
    this.getUIContext().getPromptAction().showToast({ message: '已打卡 1 次学术报告' });
  }

  private async deleteTalk(id: string): Promise<void> {
    this.hub.talks = this.hub.talks.filter((t: AcademicTalkItem): boolean => t.id !== id);
    await this.persistHub();
  }

  private async saveTalkTarget(): Promise<void> {
    const v: number = Math.round(Number(this.talkTargetDraft));
    if (!Number.isFinite(v) || v < 1 || v > 100) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入 1-100 之间的目标次数' });
      return;
    }
    this.profile.talkTarget = v;
    await GradStorage.getInstance().saveProfile(this.profile);
    this.showTalkTargetEditor = false;
    this.getUIContext().getPromptAction().showToast({ message: '已更新学术报告目标为 ' + v.toString() + ' 次' });
  }

  // ==================== 成果与截稿 DDL 逻辑 ====================

  private openEditOutput(item: ResearchOutputItem): void {
    GradHaptics.tick();
    this.editingOutputId = item.id;
    this.outKindDraft = item.kind;
    this.outTitleDraft = item.title;
    this.outVenueDraft = item.venue;
    this.outRankDraft = item.rankTag;
    this.outAbstractDdl = item.abstractDdlYmd;
    this.outFullDdl = item.fullDdlYmd;
    this.outRebuttalDdl = item.rebuttalDdlYmd;
    this.outNoteDraft = item.note;
    this.showAddOutput = true;
  }

  private async addOutputItem(): Promise<void> {
    const title: string = this.outTitleDraft.trim();
    if (title.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入成果题目或代号' });
      return;
    }
    if (this.editingOutputId.length > 0) {
      for (let i: number = 0; i < this.hub.outputs.length; i++) {
        if (this.hub.outputs[i].id === this.editingOutputId) {
          this.hub.outputs[i].kind = this.outKindDraft;
          this.hub.outputs[i].title = title;
          this.hub.outputs[i].venue = this.outVenueDraft.trim();
          this.hub.outputs[i].rankTag = this.outRankDraft.trim();
          this.hub.outputs[i].abstractDdlYmd = this.outAbstractDdl.trim();
          this.hub.outputs[i].fullDdlYmd = this.outFullDdl.trim();
          this.hub.outputs[i].rebuttalDdlYmd = this.outRebuttalDdl.trim();
          this.hub.outputs[i].note = this.outNoteDraft.trim();
          this.hub.outputs[i].updatedAt = Date.now();
          break;
        }
      }
      this.hub.outputs = this.hub.outputs.slice();
      await this.persistHub();
      this.editingOutputId = '';
      this.showAddOutput = false;
      this.getUIContext().getPromptAction().showToast({ message: '已更新成果与截稿信息' });
      return;
    }
    const item: ResearchOutputItem = new ResearchOutputItem();
    item.kind = this.outKindDraft;
    item.title = title;
    item.venue = this.outVenueDraft.trim();
    item.rankTag = this.outRankDraft.trim();
    item.abstractDdlYmd = this.outAbstractDdl.trim();
    item.fullDdlYmd = this.outFullDdl.trim();
    item.rebuttalDdlYmd = this.outRebuttalDdl.trim();
    item.note = this.outNoteDraft.trim();
    item.status = item.rebuttalDdlYmd.length > 0 ? 'rebuttal' : 'writing';
    this.hub.outputs.unshift(item);
    await this.persistHub();
    this.showAddOutput = false;
    this.outTitleDraft = '';
    this.outVenueDraft = '';
    this.outRankDraft = '';
    this.outAbstractDdl = '';
    this.outFullDdl = '';
    this.outRebuttalDdl = '';
    this.outNoteDraft = '';
    this.getUIContext().getPromptAction().showToast({ message: '已加入成果与截稿看板' });
  }

  private async exportWeeklyMeetingReport(): Promise<void> {
    GradHaptics.tick();
    const tasks: GradTaskItem[] = await GradStorage.getInstance().loadTasks();
    const report: string = CampusLinkEngine.generateWeeklyMeetingReport(this.profile, this.hub, tasks, Date.now());
    this.copyText(report, '已一键生成本周组会周报并复制到剪贴板，可直接发给导师！');
  }

  private async addPresetToOutputs(preset: DeadlinePresetItem): Promise<void> {
    GradHaptics.select();
    const item: ResearchOutputItem = new ResearchOutputItem();
    item.kind = 'paper';
    item.title = preset.title + ' 投稿计划（点击可改题）';
    item.venue = preset.title;
    item.rankTag = preset.rankTag;
    item.status = 'writing';
    item.abstractDdlYmd = preset.defaultAbstractYmd;
    item.fullDdlYmd = preset.defaultFullYmd;
    item.rebuttalDdlYmd = preset.defaultRebuttalYmd;
    item.note = preset.typicalCycle + ' · ' + preset.fullName;
    this.hub.outputs.unshift(item);
    await this.persistHub();
    this.showPresetPicker = false;
    this.getUIContext().getPromptAction().showToast({ message: '已关注 ' + preset.title + ' 截稿节点' });
  }

  private async cycleOutputStatus(id: string): Promise<void> {
    GradHaptics.select();
    for (let i: number = 0; i < this.hub.outputs.length; i++) {
      if (this.hub.outputs[i].id === id) {
        this.hub.outputs[i].status = ResearchHubHelper.nextOutputStatus(this.hub.outputs[i].status);
        this.hub.outputs[i].updatedAt = Date.now();
        break;
      }
    }
    await this.persistHub();
  }

  private async deleteOutput(id: string): Promise<void> {
    this.hub.outputs = this.hub.outputs.filter((o: ResearchOutputItem): boolean => o.id !== id);
    await this.persistHub();
  }

  // ==================== 实践日志与报销账本逻辑 ====================

  private async addPracticeLog(): Promise<void> {
    const work: string = this.practiceWorkDraft.trim();
    if (work.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请填写本周/本月核心工程进展' });
      return;
    }
    const entry: PracticeLogEntry = new PracticeLogEntry();
    entry.dateYmd = this.practiceDateDraft.trim() || ResearchHubHelper.todayYmd();
    entry.periodLabel = this.practicePeriodDraft.trim() || (entry.dateYmd.substring(0, 7) + ' 实践记录');
    entry.workDone = work;
    entry.issues = this.practiceIssueDraft.trim();
    entry.advisorFeedback = this.practiceFeedbackDraft.trim();
    this.hub.practiceLogs.unshift(entry);
    await this.persistHub();
    this.showAddPractice = false;
    this.practicePeriodDraft = '';
    this.practiceWorkDraft = '';
    this.practiceIssueDraft = '';
    this.practiceFeedbackDraft = '';
    this.getUIContext().getPromptAction().showToast({ message: '已记录入企实践进展' });
  }

  private async deletePracticeLog(id: string): Promise<void> {
    this.hub.practiceLogs = this.hub.practiceLogs.filter((p: PracticeLogEntry): boolean => p.id !== id);
    await this.persistHub();
  }

  private async addReimbursement(): Promise<void> {
    const title: string = this.reimbTitleDraft.trim();
    if (title.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请输入费用或补贴说明' });
      return;
    }
    const amt: number = Number(this.reimbAmountDraft.trim() || '0');
    const item: ReimbursementItem = new ReimbursementItem();
    item.title = title;
    item.category = this.reimbCatDraft;
    item.amountYuan = Number.isFinite(amt) && amt >= 0 ? Math.round(amt * 100) / 100 : 0;
    item.dateYmd = this.reimbDateDraft.trim() || ResearchHubHelper.todayYmd();
    item.voucherNo = this.reimbVoucherDraft.trim();
    item.note = this.reimbNoteDraft.trim();
    item.status = 'pending';
    this.hub.reimbursements.unshift(item);
    await this.persistHub();
    this.showAddReimb = false;
    this.reimbTitleDraft = '';
    this.reimbAmountDraft = '';
    this.reimbVoucherDraft = '';
    this.reimbNoteDraft = '';
    this.getUIContext().getPromptAction().showToast({ message: '已记入经费/补贴账本' });
  }

  private async cycleReimbStatus(id: string): Promise<void> {
    GradHaptics.select();
    for (let i: number = 0; i < this.hub.reimbursements.length; i++) {
      if (this.hub.reimbursements[i].id === id) {
        this.hub.reimbursements[i].status = ResearchHubHelper.nextReimbursementStatus(this.hub.reimbursements[i].status);
        break;
      }
    }
    await this.persistHub();
  }

  private async deleteReimb(id: string): Promise<void> {
    this.hub.reimbursements = this.hub.reimbursements.filter((r: ReimbursementItem): boolean => r.id !== id);
    await this.persistHub();
  }

  private onHeaderPlusClick(): void {
    GradHaptics.tick();
    if (this.activeTab === 0) {
      this.showAddMilestone = true;
    } else if (this.activeTab === 1) {
      this.talkDateDraft = ResearchHubHelper.todayYmd();
      this.showAddTalk = true;
    } else if (this.activeTab === 2) {
      this.showAddOutput = true;
    } else {
      this.practiceDateDraft = ResearchHubHelper.todayYmd();
      this.showAddPractice = true;
    }
  }

  private pickDate(initialYmd: string, onPicked: (ymd: string) => void): void {
    const ms: number = ResearchHubHelper.parseYmdMs(initialYmd);
    this.getUIContext().showDatePickerDialog({
      selected: ms > 0 ? new Date(ms) : new Date(),
      onDateAccept: (date: Date) => {
        onPicked(ResearchHubHelper.todayYmd(date.getTime()));
      }
    });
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
            Text('硕博培养与科研台账')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text(ResearchHubHelper.profileBadgeText(this.profile))
              .fontSize(11.5)
              .fontColor(GradTheme.PRIMARY);
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1);

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(18)
              .fontColor([Color.White]);
          }
          .width(38)
          .height(38)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .accessibilityText('新建记录')
          .clickEffect(GradTheme.lightPressFeedback())
          .onClick(() => this.onHeaderPlusClick());
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
        .backgroundColor(GradTheme.SURFACE);

        // 液态玻璃 4 段弹簧透镜控制器（修复 width+margin 横向溢出）
        Column() {
          LiquidSegmentedControl({
            labels: ['培养轴', '报告', '成果DDL', '实践报销'],
            selectedIndex: this.activeTab,
            isDark: this.isDarkTheme(),
            compact: true,
            onSelect: (idx: number) => {
              this.getUIContext().animateTo({ curve: GradTheme.springFast() }, () => {
                this.activeTab = idx;
              });
            }
          });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 6 });

        Scroll() {
          Column({ space: 12 }) {
            if (this.activeTab === 0) {
              this.timelineTabView();
            } else if (this.activeTab === 1) {
              this.talksTabView();
            } else if (this.activeTab === 2) {
              this.outputsTabView();
            } else {
              this.practiceReimbTabView();
            }
            Blank().height(this.navBarInset + 26);
          }
          .padding({ left: 16, right: 16, top: 6, bottom: 16 });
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

      // 挂载原生沉浸半模态 Sheet
      Column().width(0).height(0).bindSheet(this.selectedMilestone !== undefined, this.milestoneDetailSheet(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.selectedMilestone = undefined; }
      });
      Column().width(0).height(0).bindSheet(this.showAddMilestone, this.addMilestoneSheet(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.showAddMilestone = false; }
      });
      Column().width(0).height(0).bindSheet(this.showAddTalk, this.addTalkSheet(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.showAddTalk = false; }
      });
      Column().width(0).height(0).bindSheet(this.showAddOutput, this.addOutputSheet(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.showAddOutput = false; }
      });
      Column().width(0).height(0).bindSheet(this.showPresetPicker, this.presetPickerSheet(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.showPresetPicker = false; }
      });
      Column().width(0).height(0).bindSheet(this.showAddPractice, this.addPracticeSheet(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.showAddPractice = false; }
      });
      Column().width(0).height(0).bindSheet(this.showAddReimb, this.addReimbSheet(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        maskColor: '#33000000',
        systemMaterial: this.sheetMaterial(),
        onDisappear: () => { this.showAddReimb = false; }
      });
    }
    .width('100%')
    .height('100%');
  }

  @Builder
  private tabBtn(idx: number, label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.activeTab === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.activeTab === idx ? GradTheme.TEXT : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(34)
      .layoutWeight(1)
      .borderRadius(9)
      .backgroundColor(this.activeTab === idx ?
        (this.isDarkTheme() ? '#2A374C' : GradTheme.SURFACE) : Color.Transparent)
      .shadow(this.activeTab === idx ?
        { radius: 5, color: this.isDarkTheme() ? '#33000000' : '#140F172A', offsetX: 0, offsetY: 1 } : undefined)
      .onClick(() => {
        if (this.activeTab !== idx) {
          GradHaptics.tick();
        }
        this.activeTab = idx;
      });
  }

  // ==================== View 0: 培养时间轴 ====================

  @Builder
  private timelineTabView() {
    // 顶部总览进度卡 + 模板一键切换
    Column({ space: 12 }) {
      Row({ space: 14 }) {
        Stack() {
          Progress({
            value: this.doneMilestoneCount(),
            total: Math.max(1, this.hub.milestones.length),
            type: ProgressType.Ring
          })
            .width(56)
            .height(56)
            .color(GradTheme.PRIMARY)
            .style({ strokeWidth: 6 });
          Text(this.doneMilestoneCount().toString() + '/' + this.hub.milestones.length.toString())
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
        }
        .width(56)
        .height(56);

        Column({ space: 4 }) {
          Text('培养全周期进度')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('轻点状态徽标快速打卡，点卡片查看盲审自检清单与设 DDL')
            .fontSize(12)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);
      }
      .width('100%');

      Row({ space: 8 }) {
        this.miniActionPill('学博模板', () => this.promptSwitchTemplate('phd_academic', '学术博士'));
        this.miniActionPill('卓工专项模板', () => this.promptSwitchTemplate('phd_nsee', '工程博士·卓工专项'));
        this.miniActionPill('硕士模板', () => this.promptSwitchTemplate('master_academic', '硕士'));
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .borderRadius(18);

    // 论文模板快捷条
    Row({ space: 10 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.doc_text')).fontSize(15).fontColor([GradTheme.PRIMARY]);
        Text('hithesis LaTeX 模板')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY);
      }
      .layoutWeight(1)
      .height(38)
      .justifyContent(FlexAlign.Center)
      .borderRadius(12)
      .backgroundColor(GradTheme.PRIMARY_SOFT)
      .onClick(() => this.openWeb('hithesis 哈工大论文模板', HIT_THESIS_LATEX_URL));

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.doc_text')).fontSize(15).fontColor([GradTheme.SUCCESS]);
        Text('HIT-Thesis Typst')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.SUCCESS);
      }
      .layoutWeight(1)
      .height(38)
      .justifyContent(FlexAlign.Center)
      .borderRadius(12)
      .backgroundColor(GradTheme.SUCCESS_BG)
      .onClick(() => this.openWeb('HIT-Thesis-Typst 模板', HIT_THESIS_TYPST_URL));
    }
    .width('100%');

    // 时间轴节点列表
    ForEach(this.hub.milestones, (ms: CultivationMilestone, idx: number) => {
      Row({ space: 12 }) {
        // 左侧状态指示点（可点击快速切换状态）
        Stack() {
          if (ms.status === 'done') {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(14)
              .fontColor([Color.White]);
          } else {
            Text((idx + 1).toString())
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(ms.status === 'doing' ? Color.White : GradTheme.TEXT_SECONDARY);
          }
        }
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(ms.status === 'done' ? GradTheme.SUCCESS :
          (ms.status === 'doing' ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT))
        .accessibilityText('切换节点状态')
        .onClick(() => { void this.cycleMilestoneStatus(ms.id); });

        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(ms.title)
              .fontSize(14.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(ms.status === 'done' ? GradTheme.TEXT_MUTED : GradTheme.TEXT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1);

            if (ms.targetDateYmd.length > 0 && ms.status !== 'done') {
              Text(ResearchHubHelper.formatDaysLeft(ResearchHubHelper.daysUntilYmd(ms.targetDateYmd)))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor((ResearchHubHelper.daysUntilYmd(ms.targetDateYmd) ?? 99) <= 14 ? GradTheme.DANGER : GradTheme.WARNING)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .borderRadius(8)
                .backgroundColor((ResearchHubHelper.daysUntilYmd(ms.targetDateYmd) ?? 99) <= 14 ? GradTheme.DANGER_BG : GradTheme.WARNING_BG);
            } else {
              Text(ms.status === 'done' ? '已完成' : (ms.status === 'doing' ? '推进中' : ms.stage))
                .fontSize(11)
                .fontColor(ms.status === 'done' ? GradTheme.SUCCESS :
                  (ms.status === 'doing' ? GradTheme.PRIMARY : GradTheme.TEXT_MUTED))
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .borderRadius(8)
                .backgroundColor(ms.status === 'done' ? GradTheme.SUCCESS_BG :
                  (ms.status === 'doing' ? GradTheme.PRIMARY_SOFT : GradTheme.SURFACE_ALT));
            }
          }
          .width('100%');

          if (ms.note.length > 0) {
            Text(ms.note)
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis });
          }

          Row({ space: 8 }) {
            if (ms.targetDateYmd.length > 0) {
              Text('目标：' + ms.targetDateYmd)
                .fontSize(11)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            if (ms.checklist.length > 0) {
              Text('自检清单 ' +
                ms.checklist.filter((c: MilestoneCheckItem): boolean => c.done).length.toString() + '/' +
                ms.checklist.length.toString())
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.PRIMARY);
            }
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
      .onClick(() => this.openMilestoneDetail(ms));
    }, (ms: CultivationMilestone) => ms.id + '_' + ms.status + '_' + ms.targetDateYmd + '_' +
      ms.checklist.filter((c: MilestoneCheckItem): boolean => c.done).length.toString());
  }

  // ==================== View 1: 学术报告打卡 ====================

  @Builder
  private talksTabView() {
    Column({ space: 12 }) {
      Row({ space: 14 }) {
        Stack() {
          Progress({
            value: Math.min(this.profile.talkTarget, this.hub.talks.length),
            total: Math.max(1, this.profile.talkTarget),
            type: ProgressType.Ring
          })
            .width(60)
            .height(60)
            .color(this.hub.talks.length >= this.profile.talkTarget ? GradTheme.SUCCESS : GradTheme.PRIMARY)
            .style({ strokeWidth: 6 });
          Text(this.hub.talks.length.toString() + '/' + this.profile.talkTarget.toString())
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
        }
        .width(60)
        .height(60);

        Column({ space: 4 }) {
          Text(this.hub.talks.length >= this.profile.talkTarget ? '学术活动次数已达标' : '学术报告听讲进度')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('支持从「校内」讲座通知详情页一键导入，免手打')
            .fontSize(12)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);
      }
      .width('100%');

      Row({ space: 8 }) {
        Button('+1 记一次报告')
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(11)
          .onClick(() => {
            this.talkDateDraft = ResearchHubHelper.todayYmd();
            this.showAddTalk = true;
          });
        Button('导出清单')
          .height(38)
          .padding({ left: 14, right: 14 })
          .fontSize(12.5)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(11)
          .onClick(() => {
            this.copyText(
              ResearchHubHelper.exportTalksSummaryText(this.hub.talks, this.profile.talkTarget),
              '已复制学术报告打卡清单到剪贴板'
            );
          });
        Button('设目标')
          .height(38)
          .padding({ left: 12, right: 12 })
          .fontSize(12.5)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(11)
          .onClick(() => {
            this.talkTargetDraft = this.profile.talkTarget.toString();
            this.showTalkTargetEditor = !this.showTalkTargetEditor;
          });
      }
      .width('100%');

      if (this.showTalkTargetEditor) {
        Row({ space: 8 }) {
          TextInput({ placeholder: '要求次数（如 10）', text: this.talkTargetDraft })
            .type(InputType.Number)
            .layoutWeight(1)
            .height(40)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(10)
            .onChange((v: string) => { this.talkTargetDraft = v; });
          Button('保存')
            .height(40)
            .padding({ left: 16, right: 16 })
            .fontSize(13)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(10)
            .onClick(() => { void this.saveTalkTarget(); });
        }
        .width('100%');
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .borderRadius(18);

    if (this.hub.talks.length === 0) {
      Column({ space: 8 }) {
        Text('暂未记录学术报告')
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT);
        Text('点击上方「+1 记一次报告」，或在「校内」看到学术讲座通知时直接点「记入学术报告」')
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
      ForEach(this.hub.talks, (talk: AcademicTalkItem, idx: number) => {
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            Text('#' + (this.hub.talks.length - idx).toString())
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.PRIMARY)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(8)
              .backgroundColor(GradTheme.PRIMARY_SOFT);
            Text(talk.dateYmd || '未设日期')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_MUTED)
              .layoutWeight(1);
            Text('删除')
              .fontSize(12)
              .fontColor(GradTheme.DANGER)
              .onClick(() => { void this.deleteTalk(talk.id); });
          }
          .width('100%');

          Text(talk.title)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);

          if (talk.speaker.length > 0 || talk.location.length > 0) {
            Text([talk.speaker, talk.location].filter((s: string): boolean => s.length > 0).join(' · '))
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY);
          }
          if (talk.sourceUrl.length > 0) {
            Text('查看原讲座通知 >')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.PRIMARY)
              .onClick(() => this.openWeb(talk.title, talk.sourceUrl));
          }
        }
        .width('100%')
        .padding(14)
        .backgroundColor(GradTheme.SURFACE)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .borderRadius(16)
        .alignItems(HorizontalAlign.Start);
      }, (talk: AcademicTalkItem) => talk.id);
    }
  }

  // ==================== View 2: 多元科研成果与截稿 DDL ====================

  @Builder
  private outputsTabView() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          Text('多元成果与三段式截稿看板')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('兼容论文 / 发明专利 / 工程报告 / 样机，支持摘要·正文·Rebuttal 倒计时')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);
      }
      .width('100%');

      Row({ space: 8 }) {
        Button('+ 新增成果')
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(11)
          .onClick(() => { this.showAddOutput = true; });
        Button('工科/CCF 截稿参考库')
          .layoutWeight(1)
          .height(38)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(11)
          .onClick(() => { this.showPresetPicker = true; });
      }
      .width('100%');
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .borderRadius(18);

    if (this.hub.outputs.length === 0) {
      Column({ space: 8 }) {
        Text('看板还没有成果或投稿计划')
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT);
        Text('可从「工科/CCF 截稿参考库」一键关注 ICRA / IEEE CDC / AIAA SciTech / CVPR / 国自然博士生项目，或登记专利与工程技术报告')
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
      ForEach(this.hub.outputs, (item: ResearchOutputItem) => {
        this.outputCard(item);
      }, (item: ResearchOutputItem) => item.id + '_' + item.status + '_' + item.updatedAt.toString());
    }
  }

  @Builder
  private outputCard(item: ResearchOutputItem) {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text(ResearchHubHelper.outputKindLabel(item.kind))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
          .backgroundColor(GradTheme.PRIMARY_SOFT);

        if (item.rankTag.length > 0) {
          Text(item.rankTag)
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .borderRadius(8)
            .backgroundColor(GradTheme.SURFACE_ALT);
        }

        Blank().layoutWeight(1);

        // 点击状态徽标直接流转下一阶段
        Text(ResearchHubHelper.outputStatusLabel(item.status) + ' ↻')
          .fontSize(11.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(item.status === 'accepted' ? GradTheme.SUCCESS :
            (item.status === 'rebuttal' ? GradTheme.DANGER : GradTheme.WARNING))
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .borderRadius(10)
          .backgroundColor(item.status === 'accepted' ? GradTheme.SUCCESS_BG :
            (item.status === 'rebuttal' ? GradTheme.DANGER_BG : GradTheme.WARNING_BG))
          .onClick(() => { void this.cycleOutputStatus(item.id); });
      }
      .width('100%');

      Text(item.title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .onClick(() => { this.openEditOutput(item); });

      if (item.venue.length > 0) {
        Text('投向 / 认定机构：' + item.venue)
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }

      // 三段式 DDL 条
      if (item.abstractDdlYmd.length > 0 || item.fullDdlYmd.length > 0 || item.rebuttalDdlYmd.length > 0) {
        Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
          if (item.abstractDdlYmd.length > 0) {
            this.ddlBadge('摘要', item.abstractDdlYmd);
          }
          if (item.fullDdlYmd.length > 0) {
            this.ddlBadge('正文', item.fullDdlYmd);
          }
          if (item.rebuttalDdlYmd.length > 0) {
            this.ddlBadge('Rebuttal', item.rebuttalDdlYmd);
          }
        }
        .width('100%');
      }

      if (item.note.length > 0) {
        Text(item.note)
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }

      Row({ space: 10 }) {
        if (ResearchHubHelper.activeOutputDeadline(item) !== undefined) {
          Text('写入日历提醒')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .onClick(() => {
              const ddl: OutputDeadlineInfo | undefined = ResearchHubHelper.activeOutputDeadline(item);
              if (ddl !== undefined) {
                void this.syncDeadlineToCalendar(item.title + '（' + ddl.label + '）', ddl.ymd, item.venue + ' ' + item.note);
              }
            });
        }
        Blank().layoutWeight(1);
        Text('编辑')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .onClick(() => { this.openEditOutput(item); });
        Text('删除')
          .fontSize(12)
          .fontColor(GradTheme.DANGER)
          .onClick(() => { void this.deleteOutput(item.id); });
      }
      .width('100%')
      .padding({ top: 4 });
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private ddlBadge(label: string, ymd: string) {
    Text(label + ' ' + ymd + ' · ' + ResearchHubHelper.formatDaysLeft(ResearchHubHelper.daysUntilYmd(ymd)))
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor((ResearchHubHelper.daysUntilYmd(ymd) ?? 99) <= 7 ? GradTheme.DANGER : GradTheme.TEXT_SECONDARY)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .borderRadius(8)
      .backgroundColor((ResearchHubHelper.daysUntilYmd(ymd) ?? 99) <= 7 ? GradTheme.DANGER_BG : GradTheme.SURFACE_ALT);
  }

  // ==================== View 3: 入企实践日志与报销账本 ====================

  @Builder
  private practiceReimbTabView() {
    // 模块 A：入企/基地实践周月记
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('入企 / 基地实践速记')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('常驻：' + ResearchHubHelper.baseLabel(this.profile) +
            (this.profile.enterpriseAdvisor.length > 0 ? ' · 企业导师：' + this.profile.enterpriseAdvisor : ''))
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);
      }
      .width('100%');

      Row({ space: 8 }) {
        Button('+ 记实践进展')
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(11)
          .onClick(() => {
            this.practiceDateDraft = ResearchHubHelper.todayYmd();
            this.showAddPractice = true;
          });
        Button('导出 Markdown 月报')
          .layoutWeight(1)
          .height(38)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(11)
          .onClick(() => {
            this.copyText(
              ResearchHubHelper.exportPracticeReportMarkdown(this.hub.practiceLogs, this.profile),
              '已复制结构化实践月报（Markdown）到剪贴板'
            );
          });
      }
      .width('100%');

      Button('✨ 一键生成周五组会周报（汇总实验进展 · 论文 · 下周计划）')
        .width('100%')
        .height(38)
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(GradTheme.SUCCESS)
        .backgroundColor(GradTheme.SUCCESS_BG)
        .borderRadius(11)
        .onClick(() => {
          void this.exportWeeklyMeetingReport();
        });
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .borderRadius(18);

    if (this.hub.practiceLogs.length === 0) {
      Text('随手记下每周工程攻关与导师反馈，月末一键导出给校企双导师审阅。')
        .fontSize(12.5)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%')
        .padding(14)
        .backgroundColor(GradTheme.SURFACE)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .borderRadius(14);
    } else {
      ForEach(this.hub.practiceLogs, (log: PracticeLogEntry) => {
        Column({ space: 6 }) {
          Row() {
            Text(log.periodLabel || log.dateYmd)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT)
              .layoutWeight(1);
            Text(log.dateYmd)
              .fontSize(11.5)
              .fontColor(GradTheme.TEXT_MUTED)
              .margin({ right: 10 });
            Text('删除')
              .fontSize(12)
              .fontColor(GradTheme.DANGER)
              .onClick(() => { void this.deletePracticeLog(log.id); });
          }
          .width('100%');

          Text('进展：' + log.workDone)
            .fontSize(13)
            .fontColor(GradTheme.TEXT);
          if (log.issues.length > 0) {
            Text('问题：' + log.issues)
              .fontSize(12)
              .fontColor(GradTheme.WARNING);
          }
          if (log.advisorFeedback.length > 0) {
            Text('导师意见：' + log.advisorFeedback)
              .fontSize(12)
              .fontColor(GradTheme.PRIMARY);
          }
        }
        .width('100%')
        .padding(14)
        .backgroundColor(GradTheme.SURFACE)
        .border({ width: 0.6, color: GradTheme.DIVIDER })
        .borderRadius(16)
        .alignItems(HorizontalAlign.Start);
      }, (log: PracticeLogEntry) => log.id);
    }

    // 模块 B：经费与补贴状态账本
    Column({ space: 10 }) {
      Row() {
        Text('补贴与科研报销备忘')
          .fontSize(15.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Text('打开财务处 cwc >')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.PRIMARY)
          .onClick(() => this.openWeb('计划财务处信息门户', HIT_CWC_URL));
      }
      .width('100%');

      this.reimbSummaryStrip(ResearchHubHelper.computeReimbursementSummary(this.hub.reimbursements));

      Button('+ 记一笔补贴 / 差旅 / 测试费')
        .width('100%')
        .height(38)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(GradTheme.PRIMARY)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .borderRadius(11)
        .onClick(() => {
          this.reimbDateDraft = ResearchHubHelper.todayYmd();
          this.showAddReimb = true;
        });
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .borderRadius(18);

    ForEach(this.hub.reimbursements, (item: ReimbursementItem) => {
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(item.category)
              .fontSize(10.5)
              .fontColor(GradTheme.PRIMARY)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(6)
              .backgroundColor(GradTheme.PRIMARY_SOFT);
            Text(item.title)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.TEXT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1);
          }
          .width('100%');

          Text([item.dateYmd, item.voucherNo ? '单号 ' + item.voucherNo : '', item.note]
            .filter((s: string): boolean => s.length > 0).join(' · '))
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        Column({ space: 4 }) {
          Text('¥' + item.amountYuan.toFixed(item.amountYuan % 1 === 0 ? 0 : 2))
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Row({ space: 6 }) {
            Text(ResearchHubHelper.reimbursementStatusLabel(item.status) + ' ↻')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(item.status === 'paid' ? GradTheme.SUCCESS :
                (item.status === 'processing' ? GradTheme.PRIMARY : GradTheme.WARNING))
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(8)
              .backgroundColor(item.status === 'paid' ? GradTheme.SUCCESS_BG :
                (item.status === 'processing' ? GradTheme.PRIMARY_SOFT : GradTheme.WARNING_BG))
              .onClick(() => { void this.cycleReimbStatus(item.id); });
            Text('删')
              .fontSize(11)
              .fontColor(GradTheme.DANGER)
              .onClick(() => { void this.deleteReimb(item.id); });
          }
        }
        .alignItems(HorizontalAlign.End);
      }
      .width('100%')
      .padding(14)
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: 0.6, color: GradTheme.DIVIDER })
      .borderRadius(16);
    }, (item: ReimbursementItem) => item.id + '_' + item.status);
  }

  @Builder
  private reimbSummaryStrip(sum: ReimbursementSummary) {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Text('¥' + sum.pendingTotal.toFixed(0))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.WARNING);
        Text('待报销')
          .fontSize(11)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .layoutWeight(1)
      .padding(10)
      .borderRadius(12)
      .backgroundColor(GradTheme.SURFACE_ALT);

      Column({ space: 2 }) {
        Text('¥' + sum.processingTotal.toFixed(0))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.PRIMARY);
        Text('审批中')
          .fontSize(11)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .layoutWeight(1)
      .padding(10)
      .borderRadius(12)
      .backgroundColor(GradTheme.SURFACE_ALT);

      Column({ space: 2 }) {
        Text('¥' + sum.paidTotal.toFixed(0))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.SUCCESS);
        Text('已到账')
          .fontSize(11)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .layoutWeight(1)
      .padding(10)
      .borderRadius(12)
      .backgroundColor(GradTheme.SURFACE_ALT);
    }
    .width('100%');
  }

  @Builder
  private miniActionPill(label: string, onTap: () => void) {
    Text(label)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(32)
      .layoutWeight(1)
      .borderRadius(10)
      .backgroundColor(GradTheme.SURFACE_ALT)
      .onClick(onTap);
  }

  // ==================== Sheets ====================

  @Builder
  private milestoneDetailSheet() {
    if (this.selectedMilestone !== undefined) {
      this.milestoneDetailBody(this.selectedMilestone as CultivationMilestone);
    }
  }

  @Builder
  private milestoneDetailBody(ms: CultivationMilestone) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(ms.title)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text(ms.stage + ' · 当前状态：' + (ms.status === 'done' ? '已完成' : (ms.status === 'doing' ? '推进中' : '未开始')))
            .fontSize(12)
            .fontColor(GradTheme.PRIMARY);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(14).fontColor([GradTheme.TEXT_SECONDARY]);
        }
        .width(34)
        .height(34)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .onClick(() => { this.selectedMilestone = undefined; });
      }
      .width('100%');

      Scroll() {
        Column({ space: 12 }) {
          // 目标日期 + 写日历
          Row({ space: 8 }) {
            TextInput({ placeholder: '目标日期 YYYY-MM-DD', text: this.msDateDraft })
              .layoutWeight(1)
              .height(40)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .borderRadius(10)
              .onChange((v: string) => { this.msDateDraft = v; });
            Button('选日期')
              .height(40)
              .fontSize(12.5)
              .fontColor(GradTheme.PRIMARY)
              .backgroundColor(GradTheme.PRIMARY_SOFT)
              .borderRadius(10)
              .onClick(() => {
                this.pickDate(this.msDateDraft, (ymd: string) => { this.msDateDraft = ymd; });
              });
          }
          .width('100%');

          TextArea({ placeholder: '节点备注（如学院提交要求、评审专家提醒）', text: this.msNoteDraft })
            .width('100%')
            .height(76)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .borderRadius(12)
            .onChange((v: string) => { this.msNoteDraft = v; });

          if (ms.templateUrl.length > 0) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.doc_text')).fontSize(15).fontColor([GradTheme.PRIMARY]);
              Text(ms.templateLabel || '打开参考模板')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.PRIMARY)
                .layoutWeight(1);
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(13).fontColor([GradTheme.PRIMARY]);
            }
            .width('100%')
            .padding(12)
            .borderRadius(12)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .onClick(() => this.openWeb(ms.templateLabel || '论文模板', ms.templateUrl));
          }

          if (ms.linkedNoticeUrl.length > 0) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.link')).fontSize(15).fontColor([GradTheme.SUCCESS]);
              Text('查看关联的校内官方通知原文')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.SUCCESS)
                .layoutWeight(1);
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(13).fontColor([GradTheme.SUCCESS]);
            }
            .width('100%')
            .padding(12)
            .borderRadius(12)
            .backgroundColor(GradTheme.SUCCESS_BG)
            .onClick(() => this.openWeb(ms.title, ms.linkedNoticeUrl));
          }

          if (ms.checklist.length > 0) {
            Column({ space: 8 }) {
              Text('哈工大专属自检清单（逐项勾选防返工）')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .width('100%');
              ForEach(ms.checklist, (chk: MilestoneCheckItem) => {
                Row({ space: 10 }) {
                  Checkbox({ name: 'chk_' + chk.id })
                    .select(chk.done)
                    .selectedColor(GradTheme.PRIMARY)
                    .onChange(() => { void this.toggleMilestoneCheck(ms.id, chk.id); });
                  Text(chk.text)
                    .fontSize(13)
                    .lineHeight(19)
                    .fontColor(chk.done ? GradTheme.TEXT_MUTED : GradTheme.TEXT)
                    .layoutWeight(1);
                }
                .width('100%')
                .padding(10)
                .borderRadius(12)
                .backgroundColor(GradTheme.SURFACE_ALT);
              }, (chk: MilestoneCheckItem) => chk.id + '_' + (chk.done ? '1' : '0'));
            }
            .width('100%');
          }
        }
        .width('100%');
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off);

      Row({ space: 8 }) {
        Button('写日历')
          .height(42)
          .padding({ left: 14, right: 14 })
          .fontSize(13)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(12)
          .onClick(() => {
            void this.syncDeadlineToCalendar(ms.title, this.msDateDraft.trim(), this.msNoteDraft.trim());
          });
        Button('删除')
          .height(42)
          .padding({ left: 14, right: 14 })
          .fontSize(13)
          .fontColor(GradTheme.DANGER)
          .backgroundColor(GradTheme.DANGER_BG)
          .borderRadius(12)
          .onClick(() => { void this.deleteMilestone(ms.id); });
        Button('保存修改')
          .layoutWeight(1)
          .height(42)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(12)
          .onClick(() => { void this.saveSelectedMilestoneMeta(); });
      }
      .width('100%');
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }

  @Builder
  private addMilestoneSheet() {
    Column({ space: 12 }) {
      Text('新增培养节点')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .width('100%');
      TextInput({ placeholder: '节点名称（如：学院脱密审批 / 奖学金答辩）', text: this.newMsTitle })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10)
        .onChange((v: string) => { this.newMsTitle = v; });
      Row({ space: 8 }) {
        TextInput({ placeholder: '阶段标签', text: this.newMsStage })
          .layoutWeight(1)
          .height(42)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10)
          .onChange((v: string) => { this.newMsStage = v; });
        TextInput({ placeholder: 'YYYY-MM-DD', text: this.newMsDate })
          .layoutWeight(1)
          .height(42)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10)
          .onChange((v: string) => { this.newMsDate = v; });
      }
      .width('100%');
      TextInput({ placeholder: '备注（选填）', text: this.newMsNote })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10)
        .onChange((v: string) => { this.newMsNote = v; });
      Button('添加到培养时间轴')
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY_FILL)
        .borderRadius(12)
        .onClick(() => { void this.addCustomMilestone(); });
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }

  @Builder
  private addTalkSheet() {
    Column({ space: 12 }) {
      Text('学术报告听讲打卡')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .width('100%');
      TextInput({ placeholder: '报告题目（必填）', text: this.talkTitleDraft })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10)
        .onChange((v: string) => { this.talkTitleDraft = v; });
      Row({ space: 8 }) {
        TextInput({ placeholder: '日期 YYYY-MM-DD', text: this.talkDateDraft })
          .layoutWeight(1)
          .height(42)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10)
          .onChange((v: string) => { this.talkDateDraft = v; });
        Button('选日期')
          .height(42)
          .fontSize(12.5)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(10)
          .onClick(() => {
            this.pickDate(this.talkDateDraft, (ymd: string) => { this.talkDateDraft = ymd; });
          });
      }
      .width('100%');
      TextInput({ placeholder: '主讲人 / 举办单位（选填）', text: this.talkSpeakerDraft })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10)
        .onChange((v: string) => { this.talkSpeakerDraft = v; });
      TextInput({ placeholder: '地点 / 线上会议号（选填）', text: this.talkLocationDraft })
        .height(42)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10)
        .onChange((v: string) => { this.talkLocationDraft = v; });
      Button('确认打卡 (+1)')
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY_FILL)
        .borderRadius(12)
        .onClick(() => { void this.addAcademicTalk(); });
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }

  @Builder
  private addOutputSheet() {
    Column({ space: 12 }) {
      Text('登记科研 / 实践成果')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .width('100%');

      Row({ space: 6 }) {
        ForEach(OUTPUT_KINDS, (k: OutputKind) => {
          Text(ResearchHubHelper.outputKindLabel(k))
            .fontSize(12)
            .fontWeight(this.outKindDraft === k ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.outKindDraft === k ? Color.White : GradTheme.TEXT_SECONDARY)
            .textAlign(TextAlign.Center)
            .height(34)
            .layoutWeight(1)
            .borderRadius(10)
            .backgroundColor(this.outKindDraft === k ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
            .onClick(() => { this.outKindDraft = k; });
        }, (k: OutputKind) => k);
      }
      .width('100%');

      Scroll() {
        Column({ space: 10 }) {
          TextInput({ placeholder: '成果题目 / 项目名称（必填）', text: this.outTitleDraft })
            .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
            .onChange((v: string) => { this.outTitleDraft = v; });
          Row({ space: 8 }) {
            TextInput({ placeholder: '目标期刊/会议/认定机构', text: this.outVenueDraft })
              .layoutWeight(1).height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
              .onChange((v: string) => { this.outVenueDraft = v; });
            TextInput({ placeholder: '级别(如SCI一区/CCF-A)', text: this.outRankDraft })
              .layoutWeight(1).height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
              .onChange((v: string) => { this.outRankDraft = v; });
          }.width('100%');
          TextInput({ placeholder: '摘要截稿日期 YYYY-MM-DD（选填）', text: this.outAbstractDdl })
            .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
            .onChange((v: string) => { this.outAbstractDdl = v; });
          TextInput({ placeholder: '正文截稿日期 YYYY-MM-DD（选填）', text: this.outFullDdl })
            .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
            .onChange((v: string) => { this.outFullDdl = v; });
          TextInput({ placeholder: 'Rebuttal / 返修截稿 YYYY-MM-DD（选填）', text: this.outRebuttalDdl })
            .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
            .onChange((v: string) => { this.outRebuttalDdl = v; });
          TextInput({ placeholder: '备注（如审稿意见、专利申请号、脱密状态）', text: this.outNoteDraft })
            .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
            .onChange((v: string) => { this.outNoteDraft = v; });
        }
        .width('100%');
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off);

      Button('加入成果与截稿看板')
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY_FILL)
        .borderRadius(12)
        .onClick(() => { void this.addOutputItem(); });
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }

  @Builder
  private presetPickerSheet() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('工科 / CCF 高频截稿参考库')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('参考 ccfddl 三段式结构，涵盖机器人/控制/航天/AI/国自然博士生项目')
            .fontSize(11.5)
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
        .onClick(() => { this.showPresetPicker = false; });
      }
      .width('100%');

      Scroll() {
        Column({ space: 10 }) {
          ForEach(CURATED_DEADLINE_PRESETS, (preset: DeadlinePresetItem) => {
            Row({ space: 10 }) {
              Column({ space: 3 }) {
                Row({ space: 6 }) {
                  Text(preset.title)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(GradTheme.TEXT);
                  Text(preset.rankTag)
                    .fontSize(10.5)
                    .fontColor(GradTheme.PRIMARY)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(6)
                    .backgroundColor(GradTheme.PRIMARY_SOFT);
                  Text(preset.domain)
                    .fontSize(10.5)
                    .fontColor(GradTheme.TEXT_SECONDARY);
                }
                Text(preset.typicalCycle)
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY);
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start);

              Button('关注')
                .height(34)
                .padding({ left: 12, right: 12 })
                .fontSize(12.5)
                .fontColor(Color.White)
                .backgroundColor(GradTheme.PRIMARY_FILL)
                .borderRadius(10)
                .onClick(() => { void this.addPresetToOutputs(preset); });
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor(GradTheme.SURFACE_ALT);
          }, (preset: DeadlinePresetItem) => preset.id);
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
  private addPracticeSheet() {
    Column({ space: 12 }) {
      Text('记录入企 / 基地实践进展')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .width('100%');
      Row({ space: 8 }) {
        TextInput({ placeholder: '周期（如：12月第4周）', text: this.practicePeriodDraft })
          .layoutWeight(1).height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
          .onChange((v: string) => { this.practicePeriodDraft = v; });
        TextInput({ placeholder: 'YYYY-MM-DD', text: this.practiceDateDraft })
          .layoutWeight(1).height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
          .onChange((v: string) => { this.practiceDateDraft = v; });
      }.width('100%');
      TextArea({ placeholder: '核心工程进展与交付物（必填）', text: this.practiceWorkDraft })
        .width('100%').height(80).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
        .onChange((v: string) => { this.practiceWorkDraft = v; });
      TextInput({ placeholder: '遇到的技术问题 / 阻塞点（选填）', text: this.practiceIssueDraft })
        .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
        .onChange((v: string) => { this.practiceIssueDraft = v; });
      TextInput({ placeholder: '校内/企业导师反馈意见（选填）', text: this.practiceFeedbackDraft })
        .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
        .onChange((v: string) => { this.practiceFeedbackDraft = v; });
      Button('保存实践记录')
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY_FILL)
        .borderRadius(12)
        .onClick(() => { void this.addPracticeLog(); });
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }

  @Builder
  private addReimbSheet() {
    Column({ space: 12 }) {
      Text('记一笔补贴 / 科研报销')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(GradTheme.TEXT)
        .width('100%');
      Row({ space: 6 }) {
        ForEach(REIMB_CATEGORIES, (cat: string) => {
          Text(cat)
            .fontSize(12)
            .fontWeight(this.reimbCatDraft === cat ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.reimbCatDraft === cat ? Color.White : GradTheme.TEXT_SECONDARY)
            .textAlign(TextAlign.Center)
            .height(34)
            .layoutWeight(1)
            .borderRadius(10)
            .backgroundColor(this.reimbCatDraft === cat ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
            .onClick(() => { this.reimbCatDraft = cat; });
        }, (cat: string) => cat);
      }.width('100%');
      TextInput({ placeholder: '事项说明（如：郑州基地12月补贴 / SEM测试费）', text: this.reimbTitleDraft })
        .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
        .onChange((v: string) => { this.reimbTitleDraft = v; });
      Row({ space: 8 }) {
        TextInput({ placeholder: '金额（元）', text: this.reimbAmountDraft })
          .type(InputType.NUMBER_DECIMAL)
          .layoutWeight(1).height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
          .onChange((v: string) => { this.reimbAmountDraft = v; });
        TextInput({ placeholder: '日期 YYYY-MM-DD', text: this.reimbDateDraft })
          .layoutWeight(1).height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
          .onChange((v: string) => { this.reimbDateDraft = v; });
      }.width('100%');
      TextInput({ placeholder: '财务单号 / 备注（选填）', text: this.reimbVoucherDraft })
        .height(42).backgroundColor(GradTheme.SURFACE_ALT).borderRadius(10)
        .onChange((v: string) => { this.reimbVoucherDraft = v; });
      Button('保存到经费备忘')
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY_FILL)
        .borderRadius(12)
        .onClick(() => { void this.addReimbursement(); });
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 });
  }
}
