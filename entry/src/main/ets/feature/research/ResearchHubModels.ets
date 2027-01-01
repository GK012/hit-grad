/**
 * ResearchHubModels.ets — 哈工大博士 / 工程硕博专项（卓工）/ 异地基地研究生核心模型与纯逻辑引擎。
 *
 * 设计原则：
 *  1. 零 HarmonyOS Kit 依赖，纯 ArkTS/TS 逻辑，可在 Node 单元测试中直接验证；
 *  2. 100% 本地优先，无开发者中转服务器，兼容学硕 / 专硕 / 学术博士 / 工程博士·卓工专项 / 直博；
 *  3. 吸收 GitHub 开源生态最佳实践：
 *     - ccfddl/ccf-deadlines 的「摘要 → 全文 → Rebuttal」三段式截稿模型；
 *     - hithesis / HIT-Thesis-Typst 论文模板与盲审隐名自检清单；
 *     - 哈工大国家卓越工程师学院「多元实践成果认定」与异地研究院/企业双导师实践记录。
 */

export type GradTrackId = 'master_academic' | 'master_prof' | 'phd_academic' | 'phd_nsee' | 'phd_direct';
export type GradBaseId = 'harbin' | 'zhengzhou' | 'chongqing' | 'suzhou' | 'beijing' | 'enterprise';
export type MilestoneStatus = 'todo' | 'doing' | 'done';
export type OutputKind = 'paper' | 'patent' | 'report' | 'prototype';
export type OutputStatus = 'idea' | 'writing' | 'submitted' | 'rebuttal' | 'accepted';
export type ReimbursementStatus = 'pending' | 'processing' | 'paid';

export function generateHubId(prefix: string = 'hub'): string {
  const rand: string = Math.floor(Math.random() * 1000000).toString(36);
  return prefix + '_' + Date.now().toString(36) + '_' + rand;
}

export class TrackOption {
  id: GradTrackId;
  label: string;
  shortLabel: string;
  creditGoal: number;
  talkTarget: number;
  desc: string;

  constructor(id: GradTrackId, label: string, shortLabel: string, creditGoal: number, talkTarget: number, desc: string) {
    this.id = id;
    this.label = label;
    this.shortLabel = shortLabel;
    this.creditGoal = creditGoal;
    this.talkTarget = talkTarget;
    this.desc = desc;
  }
}

export class BaseOption {
  id: GradBaseId;
  label: string;
  shortLabel: string;
  cityKey: string;
  officialUrl: string;
  officialName: string;

  constructor(id: GradBaseId, label: string, shortLabel: string, cityKey: string, officialUrl: string, officialName: string) {
    this.id = id;
    this.label = label;
    this.shortLabel = shortLabel;
    this.cityKey = cityKey;
    this.officialUrl = officialUrl;
    this.officialName = officialName;
  }
}

export const GRAD_TRACK_OPTIONS: TrackOption[] = [
  new TrackOption('master_academic', '学术硕士', '学硕', 32, 6, '校本部课程+科研双轨培养'),
  new TrackOption('master_prof', '专业硕士', '专硕', 32, 6, '课程学习+工程专业实践'),
  new TrackOption('phd_academic', '学术博士', '学博', 14, 10, '学科综合考·开题·中期·盲审全周期'),
  new TrackOption('phd_nsee', '工程博士 / 卓工专项', '卓工专项', 14, 10, '校企双导师·入企实践·多元实践成果'),
  new TrackOption('phd_direct', '直博生', '直博', 38, 12, '硕博贯通学分+博士全周期培养')
];

export const GRAD_BASE_OPTIONS: BaseOption[] = [
  new BaseOption('harbin', '哈尔滨校本部', '哈尔滨本部', 'harbin', 'https://hitgs.hit.edu.cn/', '哈工大研究生院'),
  new BaseOption('zhengzhou', '郑州高等研究院', '郑州高研院', 'zhengzhou', 'https://zri.hit.edu.cn/', '郑州高等研究院官网'),
  new BaseOption('chongqing', '重庆研究院', '重庆研究院', 'chongqing', 'https://cri.hit.edu.cn/', '重庆研究院官网'),
  new BaseOption('suzhou', '苏州高等研究院', '苏州高研院', 'suzhou', 'https://sri.hit.edu.cn/', '苏州高等研究院官网'),
  new BaseOption('beijing', '北京研究院', '北京研究院', 'beijing', 'https://today.hit.edu.cn/taxonomy/term/40662', '北京研究院通知栏'),
  new BaseOption('enterprise', '企业联培基地', '企业基地', 'beijing', 'http://nsee.hit.edu.cn/', '国家卓越工程师学院')
];

export const ENTERPRISE_CITY_KEYS: string[] = ['beijing', 'shanghai', 'shenzhen', 'zhengzhou', 'chongqing', 'suzhou', 'harbin', 'weihai'];
export const ENTERPRISE_CITY_LABELS: string[] = ['北京', '上海', '深圳', '郑州', '重庆', '苏州', '哈尔滨', '威海'];

/** 研究生培养身份与常驻基地画像（纯本地存储）。 */
export class GradProfileConfig {
  track: GradTrackId = 'master_academic';
  baseId: GradBaseId = 'harbin';
  /** 企业联培基地时的天气城市键 */
  enterpriseCityKey: string = 'beijing';
  /** 企业联培基地自定义名称（如“航天五院基地”） */
  customBaseName: string = '';
  /** 学术报告目标次数 */
  talkTarget: number = 10;
  /** 校内导师姓名（可选，用于导出实践月报抬头） */
  schoolAdvisor: string = '';
  /** 企业/基地导师姓名（可选） */
  enterpriseAdvisor: string = '';
  /** 是否由用户显式配置过画像 */
  configured: boolean = false;
}

export class MilestoneCheckItem {
  id: string = generateHubId('chk');
  text: string = '';
  done: boolean = false;

  constructor(text: string = '', done: boolean = false, id: string = '') {
    this.text = text;
    this.done = done;
    if (id.length > 0) {
      this.id = id;
    }
  }
}

export class CultivationMilestone {
  id: string = generateHubId('ms');
  title: string = '';
  stage: string = '';
  status: MilestoneStatus = 'todo';
  /** 目标日期 YYYY-MM-DD（可选） */
  targetDateYmd: string = '';
  note: string = '';
  checklist: MilestoneCheckItem[] = [];
  templateLabel: string = '';
  templateUrl: string = '';
  linkedNoticeUrl: string = '';
}

export class AcademicTalkItem {
  id: string = generateHubId('talk');
  title: string = '';
  dateYmd: string = '';
  speaker: string = '';
  location: string = '';
  sourceUrl: string = '';
  createdAt: number = Date.now();
}

export class ResearchOutputItem {
  id: string = generateHubId('out');
  kind: OutputKind = 'paper';
  title: string = '';
  venue: string = '';
  rankTag: string = '';
  status: OutputStatus = 'writing';
  abstractDdlYmd: string = '';
  fullDdlYmd: string = '';
  rebuttalDdlYmd: string = '';
  note: string = '';
  updatedAt: number = Date.now();
}

export class DeadlinePresetItem {
  id: string;
  title: string;
  fullName: string;
  domain: string;
  rankTag: string;
  typicalCycle: string;
  defaultAbstractYmd: string;
  defaultFullYmd: string;
  defaultRebuttalYmd: string;
  url: string;

  constructor(id: string, title: string, fullName: string, domain: string, rankTag: string,
    typicalCycle: string, abstractYmd: string, fullYmd: string, rebuttalYmd: string, url: string) {
    this.id = id;
    this.title = title;
    this.fullName = fullName;
    this.domain = domain;
    this.rankTag = rankTag;
    this.typicalCycle = typicalCycle;
    this.defaultAbstractYmd = abstractYmd;
    this.defaultFullYmd = fullYmd;
    this.defaultRebuttalYmd = rebuttalYmd;
    this.url = url;
  }
}

export class PracticeLogEntry {
  id: string = generateHubId('plog');
  dateYmd: string = '';
  periodLabel: string = '';
  workDone: string = '';
  issues: string = '';
  advisorFeedback: string = '';
  createdAt: number = Date.now();
}

export class ReimbursementItem {
  id: string = generateHubId('reimb');
  title: string = '';
  /** 补贴 / 差旅 / 测试费 / 版面费 / 耗材 */
  category: string = '差旅';
  amountYuan: number = 0;
  status: ReimbursementStatus = 'pending';
  dateYmd: string = '';
  voucherNo: string = '';
  note: string = '';
}

export class ResearchHubState {
  initializedTrack: string = '';
  milestones: CultivationMilestone[] = [];
  talks: AcademicTalkItem[] = [];
  outputs: ResearchOutputItem[] = [];
  practiceLogs: PracticeLogEntry[] = [];
  reimbursements: ReimbursementItem[] = [];
}

export class OutputDeadlineInfo {
  label: string = '';
  ymd: string = '';
  days: number = 0;

  constructor(label: string, ymd: string, days: number) {
    this.label = label;
    this.ymd = ymd;
    this.days = days;
  }
}

export class ResearchHeroSummary {
  hasFocus: boolean = false;
  badge: string = '';
  title: string = '';
  subtitle: string = '';
  countdownText: string = '';
  isUrgent: boolean = false;
  targetTab: string = 'timeline';
  doneMilestones: number = 0;
  totalMilestones: number = 0;
}

export class ReimbursementSummary {
  pendingTotal: number = 0;
  processingTotal: number = 0;
  paidTotal: number = 0;
  pendingCount: number = 0;
}

/**
 * 精选工科与计算机高频截稿参考库（借鉴 ccfddl/ccf-deadlines 三段式 DDL 结构，覆盖哈工大优势学科）。
 * 日期为常用年度节点参考，添加到个人看板后可按当年官方 Call for Papers 随时调整。
 */
export const CURATED_DEADLINE_PRESETS: DeadlinePresetItem[] = [
  new DeadlinePresetItem('icra', 'ICRA', 'IEEE Intl. Conf. on Robotics and Automation', '机器人/机电', '顶会 · Robotics',
    '每年 9 月截稿 · 次年 5 月开会', '', '2027-09-15', '2028-01-20', 'https://www.ieee-ras.org/conferences-workshops/fully-sponsored/icra'),
  new DeadlinePresetItem('iros', 'IROS', 'IEEE/RSJ Intl. Conf. on Intelligent Robots and Systems', '机器人/机电', '顶会 · Robotics',
    '每年 3 月截稿 · 10 月开会', '', '2027-03-01', '2027-06-25', 'https://www.ieee-ras.org/conferences-workshops/financially-co-sponsored/iros'),
  new DeadlinePresetItem('cdc', 'IEEE CDC', 'IEEE Conference on Decision and Control', '控制/航天', '顶会 · Control',
    '每年 3 月截稿 · 12 月开会', '', '2027-03-20', '', 'https://ieeecss.org/conferences/cdc'),
  new DeadlinePresetItem('scitech', 'AIAA SciTech', 'AIAA SciTech Forum (Aerospace)', '航天/力学', '顶会 · Aerospace',
    '每年 5 月摘要 · 11 月全文', '2027-05-20', '2027-11-15', '', 'https://www.aiaa.org/SciTech'),
  new DeadlinePresetItem('cvpr', 'CVPR', 'IEEE/CVF Computer Vision and Pattern Recognition', 'AI/视觉', 'CCF-A',
    '每年 11 月截稿 · 1 月 Rebuttal', '2027-11-08', '2027-11-15', '2028-01-25', 'https://ccfddl.com/'),
  new DeadlinePresetItem('icml', 'ICML', 'International Conference on Machine Learning', 'AI/机器学习', 'CCF-A',
    '每年 1 月底截稿 · 3 月 Rebuttal', '2027-01-25', '2027-02-01', '2027-03-28', 'https://ccfddl.com/'),
  new DeadlinePresetItem('neurips', 'NeurIPS', 'Neural Information Processing Systems', 'AI/机器学习', 'CCF-A',
    '每年 5 月截稿 · 8 月 Rebuttal', '2027-05-12', '2027-05-18', '2027-08-05', 'https://ccfddl.com/'),
  new DeadlinePresetItem('acl', 'ACL / ARR', 'Association for Computational Linguistics', 'NLP/计算', 'CCF-A',
    'ARR 滚动截稿（2/4/6/8/10/12 月）', '', '2027-02-15', '2027-03-25', 'https://ccfddl.com/'),
  new DeadlinePresetItem('ccs', 'ACM CCS', 'Computer and Communications Security', '网安/系统', 'CCF-A',
    '每年 1 月 / 4 月两轮截稿', '2027-01-08', '2027-01-15', '2027-03-10', 'https://ccfddl.com/'),
  new DeadlinePresetItem('nsfc_phd', '国自然博士生项目', '国家自然科学基金青年学生基础研究项目（博士生）', '基金/专项', '国家级基金',
    '校内通常 9-10 月遴选申报', '', '2027-10-15', '', 'https://hitgs.hit.edu.cn/')
];

export const HIT_THESIS_LATEX_URL: string = 'https://github.com/hithesis/hithesis';
export const HIT_THESIS_TYPST_URL: string = 'https://github.com/chosertech/HIT-Thesis-Typst';
export const HIT_CWC_URL: string = 'https://cwc.hit.edu.cn/WFManager/home3.jsp';

export class ResearchHubHelper {
  static trackOption(track: GradTrackId): TrackOption {
    const found: TrackOption | undefined = GRAD_TRACK_OPTIONS.find((t: TrackOption): boolean => t.id === track);
    return found ?? GRAD_TRACK_OPTIONS[0];
  }

  static baseOption(baseId: GradBaseId): BaseOption {
    const found: BaseOption | undefined = GRAD_BASE_OPTIONS.find((b: BaseOption): boolean => b.id === baseId);
    return found ?? GRAD_BASE_OPTIONS[0];
  }

  static trackLabel(track: GradTrackId): string {
    return ResearchHubHelper.trackOption(track).label;
  }

  static trackShortLabel(track: GradTrackId): string {
    return ResearchHubHelper.trackOption(track).shortLabel;
  }

  static baseLabel(profile: GradProfileConfig): string {
    if (profile.baseId === 'enterprise' && profile.customBaseName.trim().length > 0) {
      return profile.customBaseName.trim();
    }
    return ResearchHubHelper.baseOption(profile.baseId).label;
  }

  static baseShortLabel(profile: GradProfileConfig): string {
    if (profile.baseId === 'enterprise' && profile.customBaseName.trim().length > 0) {
      return profile.customBaseName.trim().slice(0, 8);
    }
    return ResearchHubHelper.baseOption(profile.baseId).shortLabel;
  }

  static profileBadgeText(profile: GradProfileConfig): string {
    return ResearchHubHelper.trackShortLabel(profile.track) + ' · ' + ResearchHubHelper.baseShortLabel(profile);
  }

  static effectiveWeatherCityKey(profile: GradProfileConfig): string {
    if (profile.baseId === 'enterprise') {
      return profile.enterpriseCityKey.length > 0 ? profile.enterpriseCityKey : 'beijing';
    }
    return ResearchHubHelper.baseOption(profile.baseId).cityKey;
  }

  static isPhdOrSpecial(track: GradTrackId): boolean {
    return track === 'phd_academic' || track === 'phd_nsee' || track === 'phd_direct';
  }

  static isRemoteBase(baseId: GradBaseId): boolean {
    return baseId !== 'harbin';
  }

  static recommendedCreditGoal(track: GradTrackId): number {
    return ResearchHubHelper.trackOption(track).creditGoal;
  }

  static recommendedTalkTarget(track: GradTrackId): number {
    return ResearchHubHelper.trackOption(track).talkTarget;
  }

  /** 根据培养类别与常驻基地，推荐需要开启的官方情报源 ID（与 MarketModels.ets 对齐）。 */
  static recommendedMarketSourceIds(profile: GradProfileConfig): string[] {
    const out: string[] = [
      'hitgs_notice', 'hitgs_cultivate', 'hitgs_degree', 'hitgs_award'
    ];
    if (ResearchHubHelper.isPhdOrSpecial(profile.track)) {
      out.push('hitgs_academic', 'off_hitcam', 'off_keyan');
    }
    if (profile.track === 'phd_nsee') {
      out.push('col_nsee', 'hitgs_engdoc');
    }
    if (profile.baseId === 'zhengzhou') {
      out.push('off_zz', 'off_cwc');
    } else if (profile.baseId === 'chongqing') {
      out.push('off_cq', 'off_cwc');
    } else if (profile.baseId === 'suzhou') {
      out.push('off_sz', 'off_cwc');
    } else if (profile.baseId === 'beijing') {
      out.push('off_bj', 'off_cwc');
    } else if (profile.baseId === 'enterprise') {
      out.push('col_nsee', 'hitgs_engdoc', 'off_cwc');
    }
    return out;
  }

  /** 根据培养类别与常驻基地，推荐关键词雷达词条。 */
  static recommendedRadarKeywords(profile: GradProfileConfig): string[] {
    const out: string[] = ['开题', '中期', '答辩', '奖学金'];
    if (ResearchHubHelper.isPhdOrSpecial(profile.track)) {
      out.push('盲审', '预答辩', '学术报告', '博士');
    }
    if (profile.track === 'phd_nsee') {
      out.push('卓越工程师', '工程硕博', '入企实践', '实践成果');
    }
    if (ResearchHubHelper.isRemoteBase(profile.baseId)) {
      out.push('补贴', '报销', '离校备案', '请销假');
    }
    return out;
  }

  /** 解析 YYYY-MM-DD 为当日 00:00:00 的时间戳，无效返回 0。 */
  static parseYmdMs(ymd: string): number {
    const m: RegExpExecArray | null = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(ymd.trim());
    if (m === null) {
      return 0;
    }
    const y: number = Number(m[1]);
    const mo: number = Number(m[2]);
    const d: number = Number(m[3]);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) {
      return 0;
    }
    return new Date(y, mo - 1, d, 0, 0, 0, 0).getTime();
  }

  /** 计算今天距目标 YYYY-MM-DD 还有几天（0=今天，负数=已过期）。 */
  static daysUntilYmd(ymd: string, nowMs: number = Date.now()): number | undefined {
    const targetMs: number = ResearchHubHelper.parseYmdMs(ymd);
    if (targetMs <= 0) {
      return undefined;
    }
    const nowDate: Date = new Date(nowMs);
    const todayZero: number = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate(), 0, 0, 0, 0).getTime();
    return Math.round((targetMs - todayZero) / 86400000);
  }

  static formatDaysLeft(days: number | undefined): string {
    if (days === undefined) {
      return '未设日期';
    }
    if (days < 0) {
      return '已过 ' + Math.abs(days).toString() + ' 天';
    }
    if (days === 0) {
      return '就是今天';
    }
    if (days === 1) {
      return '明天截止';
    }
    return '剩 ' + days.toString() + ' 天';
  }

  static todayYmd(nowMs: number = Date.now()): string {
    const d: Date = new Date(nowMs);
    return d.getFullYear().toString() + '-' +
      (d.getMonth() + 1).toString().padStart(2, '0') + '-' +
      d.getDate().toString().padStart(2, '0');
  }

  static blindReviewChecklist(): MilestoneCheckItem[] {
    return [
      new MilestoneCheckItem('封面与扉页已去除作者姓名、学号及导师姓名', false, 'br_1'),
      new MilestoneCheckItem('页眉/页脚与正文已去除“本人导师”“XX教授课题组”等可识别信息', false, 'br_2'),
      new MilestoneCheckItem('已去除资助项目基金号（如国家自然科学基金号、企业横向编号）', false, 'br_3'),
      new MilestoneCheckItem('攻读学位期间发表论文列表已隐去作者姓名（仅保留第几作者）', false, 'br_4'),
      new MilestoneCheckItem('盲审版已删去致谢页、个人简历及独创性声明签名页', false, 'br_5'),
      new MilestoneCheckItem('已清理 PDF 文档属性中的作者/单位元数据并核查查重报告', false, 'br_6')
    ];
  }

  static createDefaultMilestones(track: GradTrackId): CultivationMilestone[] {
    if (track === 'phd_nsee') {
      return ResearchHubHelper.createNseeSpecialMilestones();
    }
    if (track === 'phd_academic' || track === 'phd_direct') {
      return ResearchHubHelper.createPhdAcademicMilestones(track === 'phd_direct');
    }
    return ResearchHubHelper.createMasterMilestones(track === 'master_prof');
  }

  static createPhdAcademicMilestones(isDirect: boolean = false): CultivationMilestone[] {
    const mk = (id: string, title: string, stage: string, note: string,
      checks: MilestoneCheckItem[] = [], tplLabel: string = '', tplUrl: string = ''): CultivationMilestone => {
      const m: CultivationMilestone = new CultivationMilestone();
      m.id = id;
      m.title = title;
      m.stage = stage;
      m.note = note;
      m.checklist = checks;
      m.templateLabel = tplLabel;
      m.templateUrl = tplUrl;
      return m;
    };
    return [
      mk('phd_plan', '制定个人培养计划', '第1学期', '与导师确认学位课与跨学科选修课清单，在 yjsgl 提交审核'),
      mk('phd_credit', isDirect ? '修满直博学分（参考 38 学分）' : '修满博士学分（参考 14 学分）', '第1-2学年',
        '核对公共必修、学科基础与专业课学分是否达标'),
      mk('phd_qualify', '学科综合考试 / 资格考核', '第2-3学期', '完成学科笔试/口试考核，记录考核成绩与专家意见', [
        new MilestoneCheckItem('确认学院综合考试大纲与时间表', false, 'q_1'),
        new MilestoneCheckItem('整理近 3 年核心领域文献综述笔记', false, 'q_2')
      ]),
      mk('phd_proposal', '博士学位论文开题报告', '第2学年末前', '选题需明确创新点与可行性，在系统提交开题报告并组织专家评审', [
        new MilestoneCheckItem('完成国内外研究现状调研与技术路线图', false, 'p_1'),
        new MilestoneCheckItem('导师审阅签字并在研究生管理系统提交申请', false, 'p_2'),
        new MilestoneCheckItem('完成开题答辩并按专家意见修订归档', false, 'p_3')
      ], 'hithesis 哈工大官方 LaTeX 模板', HIT_THESIS_LATEX_URL),
      mk('phd_midterm', '博士中期检查与年度进展', '第3学年', '汇报阶段性科研成果、论文发表进度及后续攻关计划', [
        new MilestoneCheckItem('整理已发表/在投论文及实验数据支撑', false, 'm_1'),
        new MilestoneCheckItem('准备中期考核 PPT 并提交年度进展报告', false, 'm_2')
      ]),
      mk('phd_talks', '学术活动与前沿报告达标', '全周期', '在「学术报告」页累计打卡并按学院要求提交考核记录'),
      mk('phd_predef', '博士学位论文预答辩', '答辩前3-6个月', '邀请本学科专家全面把关论文结构、创新点与图表规范', [
        new MilestoneCheckItem('论文初稿完整成文并通过导师审阅', false, 'pd_1'),
        new MilestoneCheckItem('逐条记录预答辩专家修改意见并形成修改对照表', false, 'pd_2')
      ], 'HIT-Thesis-Typst 现代排版模板', HIT_THESIS_TYPST_URL),
      mk('phd_blind', '查重与双盲送审（隐名自检）', '答辩前2-3个月', '通过系统查重与双盲评审，务必逐项核对下方隐名自检清单',
        ResearchHubHelper.blindReviewChecklist(), 'hithesis 盲审配置参考', HIT_THESIS_LATEX_URL),
      mk('phd_defense', '正式答辩、学位申请与离校归档', '毕业季', '完成正式答辩、最终版论文图书馆提交与离校审批')
    ];
  }

  static createNseeSpecialMilestones(): CultivationMilestone[] {
    const mk = (id: string, title: string, stage: string, note: string,
      checks: MilestoneCheckItem[] = [], tplLabel: string = '', tplUrl: string = ''): CultivationMilestone => {
      const m: CultivationMilestone = new CultivationMilestone();
      m.id = id;
      m.title = title;
      m.stage = stage;
      m.note = note;
      m.checklist = checks;
      m.templateLabel = tplLabel;
      m.templateUrl = tplUrl;
      return m;
    };
    return [
      mk('nsee_advisors', '校企双导师确认与联合培养协议', '第1学期', '明确校内导师与企业/基地导师分工，同步签署保密与联培协议', [
        new MilestoneCheckItem('确认校内导师与企业/基地导师联系方式', false, 'na_1'),
        new MilestoneCheckItem('完成国家卓越工程师学院培养计划录入', false, 'na_2')
      ]),
      mk('nsee_credit', '校内课程学分达标（参考 14 学分）', '第1学年', '集中完成学位课与工程前沿课程，为入企实践做好准备'),
      mk('nsee_enter', '入企/入基地专业实践报到', '第2学年起', '完成学工离校备案、基地报到、安全保密培训与工位对接', [
        new MilestoneCheckItem('在学工平台完成离校/入企实践备案', false, 'ne_1'),
        new MilestoneCheckItem('对接基地/企业补贴发放银行卡与财务报销流程', false, 'ne_2')
      ]),
      mk('nsee_proposal', '工程实践选题与开题报告', '入企后半年内', '选题须源自企业重大工程/卡脖子技术难题，评审专家组须含企业专家', [
        new MilestoneCheckItem('校企双导师共同签字确认工程选题来源', false, 'np_1'),
        new MilestoneCheckItem('邀请企业行业专家参与开题评审', false, 'np_2'),
        new MilestoneCheckItem('提交开题报告并完成涉密/脱密审查', false, 'np_3')
      ], 'hithesis 哈工大论文模板', HIT_THESIS_LATEX_URL),
      mk('nsee_midterm', '中期检查与入企实践阶段考核', '第3学年', '提交入企实践月报汇总、企业导师鉴定意见与工程阶段成果', [
        new MilestoneCheckItem('导出「实践与报销」中的阶段实践报告给双导师审阅', false, 'nm_1'),
        new MilestoneCheckItem('整理专利、技术报告、系统样机等阶段证据链', false, 'nm_2')
      ]),
      mk('nsee_talks', '学术交流与工程前沿讲座达标', '全周期', '累计完成规定次数的校内/基地前沿报告打卡'),
      mk('nsee_practice_out', '多元实践成果认定 / 论文定稿', '答辩前半年', '支持以高水平工程技术报告、发明专利、核心系统/样机或行业标准申请学位'),
      mk('nsee_predef', '预答辩与脱密审查', '答辩前3-6个月', '完成校企联合预答辩，确保公开发表与送审材料已完成企业脱密审批'),
      mk('nsee_blind', '查重与双盲送审（隐名自检）', '答辩前2-3个月', '逐项核对隐名盲审规范，特别注意去除企业内部项目编号与署名',
        ResearchHubHelper.blindReviewChecklist(), 'HIT-Thesis-Typst 排版模板', HIT_THESIS_TYPST_URL),
      mk('nsee_defense', '正式答辩、基地结项与学位授予', '毕业季', '完成企业实践考核归档、正式答辩与离校手续')
    ];
  }

  static createMasterMilestones(isProf: boolean = false): CultivationMilestone[] {
    const mk = (id: string, title: string, stage: string, note: string,
      checks: MilestoneCheckItem[] = [], tplLabel: string = '', tplUrl: string = ''): CultivationMilestone => {
      const m: CultivationMilestone = new CultivationMilestone();
      m.id = id;
      m.title = title;
      m.stage = stage;
      m.note = note;
      m.checklist = checks;
      m.templateLabel = tplLabel;
      m.templateUrl = tplUrl;
      return m;
    };
    return [
      mk('ms_plan', '培养计划与选课确认', '研一上', '核对学位课与选修课，确保学分结构满足毕业要求'),
      mk('ms_credit', '修满硕士课程学分（参考 32 学分）', '研一', '在成绩页核对分类学分与加权成绩'),
      mk('ms_proposal', '硕士学位论文开题报告', '研一下/研二上', '完成文献调研、实验设计并在系统提交开题材料', [
        new MilestoneCheckItem('完成文献综述与研究方案', false, 'mp_1'),
        new MilestoneCheckItem('导师审阅并在研究生管理系统提交', false, 'mp_2')
      ], 'hithesis 哈工大论文模板', HIT_THESIS_LATEX_URL),
      mk('ms_midterm', isProf ? '中期检查与专业实践考核' : '硕士中期检查', '研二',
        isProf ? '提交专业实践总结、实践单位考核表及论文进展' : '汇报实验进展与论文撰写计划'),
      mk('ms_blind', '查重与双盲送审（隐名自检）', '毕业学期初', '对照盲审隐名自检清单逐项排查后上传送审 PDF',
        ResearchHubHelper.blindReviewChecklist(), 'HIT-Thesis-Typst 排版模板', HIT_THESIS_TYPST_URL),
      mk('ms_defense', '硕士正式答辩与毕业归档', '毕业季', '完成论文终稿修订、图书馆归档与离校手续')
    ];
  }

  static ensureInitialized(state: ResearchHubState, track: GradTrackId): ResearchHubState {
    if (state.milestones.length === 0) {
      state.milestones = ResearchHubHelper.createDefaultMilestones(track);
      state.initializedTrack = track;
    }
    return state;
  }

  static outputKindLabel(kind: OutputKind): string {
    if (kind === 'patent') return '发明专利';
    if (kind === 'report') return '工程报告/标准';
    if (kind === 'prototype') return '系统/样机';
    return '学术论文';
  }

  static outputStatusLabel(status: OutputStatus): string {
    if (status === 'idea') return '构思/实验';
    if (status === 'writing') return '撰写中';
    if (status === 'submitted') return '在投/实审';
    if (status === 'rebuttal') return '返修中';
    return '已录用/授权';
  }

  static nextOutputStatus(status: OutputStatus): OutputStatus {
    if (status === 'idea') return 'writing';
    if (status === 'writing') return 'submitted';
    if (status === 'submitted') return 'rebuttal';
    if (status === 'rebuttal') return 'accepted';
    return 'idea';
  }

  static nextMilestoneStatus(status: MilestoneStatus): MilestoneStatus {
    if (status === 'todo') return 'doing';
    if (status === 'doing') return 'done';
    return 'todo';
  }

  static nextReimbursementStatus(status: ReimbursementStatus): ReimbursementStatus {
    if (status === 'pending') return 'processing';
    if (status === 'processing') return 'paid';
    return 'pending';
  }

  static reimbursementStatusLabel(status: ReimbursementStatus): string {
    if (status === 'processing') return '审批中';
    if (status === 'paid') return '已到账';
    return '待报销';
  }

  /** 为某项科研成果选取当前最紧迫的有效截稿日期（Rebuttal > 全文 > 摘要）。 */
  static activeOutputDeadline(item: ResearchOutputItem, nowMs: number = Date.now()): OutputDeadlineInfo | undefined {
    if (item.status === 'accepted') {
      return undefined;
    }
    const labels: string[] = ['Rebuttal', '正文截稿', '摘要截稿'];
    const ymds: string[] = [item.rebuttalDdlYmd, item.fullDdlYmd, item.abstractDdlYmd];
    let best: OutputDeadlineInfo | undefined = undefined;
    for (let i: number = 0; i < labels.length; i++) {
      const ymd: string = ymds[i];
      if (ymd.trim().length === 0) continue;
      const d: number | undefined = ResearchHubHelper.daysUntilYmd(ymd, nowMs);
      if (d === undefined || d < -3) continue;
      if (best === undefined || d < best.days) {
        best = new OutputDeadlineInfo(labels[i], ymd, d);
      }
    }
    return best;
  }

  /** 为「今日」页生成无课智能降级后的科研/培养焦点卡片摘要。 */
  static buildHeroSummary(state: ResearchHubState, profile: GradProfileConfig, nowMs: number = Date.now()): ResearchHeroSummary {
    const out: ResearchHeroSummary = new ResearchHeroSummary();
    out.totalMilestones = state.milestones.length;
    out.doneMilestones = state.milestones.filter((m: CultivationMilestone): boolean => m.status === 'done').length;

    // 1. 优先检查 45 天内的论文返修 / 截稿 DDL
    let bestOutput: ResearchOutputItem | undefined = undefined;
    let bestOutDdl: OutputDeadlineInfo | undefined = undefined;
    for (let i: number = 0; i < state.outputs.length; i++) {
      const item: ResearchOutputItem = state.outputs[i];
      const ddl: OutputDeadlineInfo | undefined = ResearchHubHelper.activeOutputDeadline(item, nowMs);
      if (ddl !== undefined && ddl.days <= 45) {
        if (bestOutDdl === undefined || ddl.days < bestOutDdl.days) {
          bestOutDdl = ddl;
          bestOutput = item;
        }
      }
    }
    if (bestOutput !== undefined && bestOutDdl !== undefined) {
      out.hasFocus = true;
      out.badge = bestOutDdl.label + ' · ' + (bestOutput.venue || ResearchHubHelper.outputKindLabel(bestOutput.kind));
      out.title = bestOutput.title;
      out.subtitle = bestOutDdl.ymd + ' · ' + ResearchHubHelper.outputStatusLabel(bestOutput.status) +
        ' · 培养进度 ' + out.doneMilestones.toString() + '/' + out.totalMilestones.toString();
      out.countdownText = ResearchHubHelper.formatDaysLeft(bestOutDdl.days);
      out.isUrgent = bestOutDdl.days <= 7;
      out.targetTab = 'outputs';
      return out;
    }

    // 2. 其次检查带日期的最近未完成培养节点
    let bestMs: CultivationMilestone | undefined = undefined;
    let bestMsDays: number | undefined = undefined;
    for (let i: number = 0; i < state.milestones.length; i++) {
      const m: CultivationMilestone = state.milestones[i];
      if (m.status === 'done') continue;
      const d: number | undefined = ResearchHubHelper.daysUntilYmd(m.targetDateYmd, nowMs);
      if (d !== undefined && (bestMsDays === undefined || d < bestMsDays)) {
        bestMsDays = d;
        bestMs = m;
      }
    }
    if (bestMs !== undefined && bestMsDays !== undefined) {
      out.hasFocus = true;
      out.badge = '培养里程碑 · ' + bestMs.stage;
      out.title = bestMs.title;
      out.subtitle = bestMs.targetDateYmd + ' · 已完成 ' + out.doneMilestones.toString() + '/' +
        out.totalMilestones.toString() + ' 个环节 · 学术报告 ' + state.talks.length.toString() + '/' + profile.talkTarget.toString();
      out.countdownText = ResearchHubHelper.formatDaysLeft(bestMsDays);
      out.isUrgent = bestMsDays <= 14;
      out.targetTab = 'timeline';
      return out;
    }

    // 3. 兜底展示当前进行中/下一个培养节点
    const activeMs: CultivationMilestone | undefined =
      state.milestones.find((m: CultivationMilestone): boolean => m.status === 'doing') ??
      state.milestones.find((m: CultivationMilestone): boolean => m.status !== 'done');
    if (activeMs !== undefined) {
      out.hasFocus = true;
      out.badge = ResearchHubHelper.profileBadgeText(profile);
      out.title = '下一培养节点：' + activeMs.title;
      out.subtitle = activeMs.stage + ' · 进度 ' + out.doneMilestones.toString() + '/' +
        out.totalMilestones.toString() + ' · 学术报告 ' + state.talks.length.toString() + '/' + profile.talkTarget.toString();
      out.countdownText = activeMs.status === 'doing' ? '推进中' : '去设置DDL';
      out.isUrgent = false;
      out.targetTab = 'timeline';
    }
    return out;
  }

  static computeReimbursementSummary(items: ReimbursementItem[]): ReimbursementSummary {
    const out: ReimbursementSummary = new ReimbursementSummary();
    for (let i: number = 0; i < items.length; i++) {
      const it: ReimbursementItem = items[i];
      const amt: number = Number.isFinite(it.amountYuan) ? it.amountYuan : 0;
      if (it.status === 'pending') {
        out.pendingTotal += amt;
        out.pendingCount++;
      } else if (it.status === 'processing') {
        out.processingTotal += amt;
      } else {
        out.paidTotal += amt;
      }
    }
    out.pendingTotal = Math.round(out.pendingTotal * 100) / 100;
    out.processingTotal = Math.round(out.processingTotal * 100) / 100;
    out.paidTotal = Math.round(out.paidTotal * 100) / 100;
    return out;
  }

  /** 将实践日志导出为结构化 Markdown 月报/双导师汇报草稿。 */
  static exportPracticeReportMarkdown(logs: PracticeLogEntry[], profile: GradProfileConfig): string {
    const lines: string[] = [
      '# 入企/基地专业实践阶段汇报',
      '',
      '- **培养类别**：' + ResearchHubHelper.trackLabel(profile.track),
      '- **实践基地**：' + ResearchHubHelper.baseLabel(profile),
      '- **校内导师**：' + (profile.schoolAdvisor.trim() || '（待填写）'),
      '- **企业/基地导师**：' + (profile.enterpriseAdvisor.trim() || '（待填写）'),
      '- **导出日期**：' + ResearchHubHelper.todayYmd(),
      ''
    ];
    if (logs.length === 0) {
      lines.push('> 暂无实践记录，可在「硕博科研台账 → 实践报销」中随手记录每周进展。');
      return lines.join('\n');
    }
    for (let i: number = 0; i < logs.length; i++) {
      const log: PracticeLogEntry = logs[i];
      lines.push('## ' + (log.periodLabel || log.dateYmd || ('阶段记录 ' + (i + 1).toString())));
      if (log.dateYmd.length > 0) {
        lines.push('- **日期**：' + log.dateYmd);
      }
      if (log.workDone.trim().length > 0) {
        lines.push('- **核心工程进展**：' + log.workDone.trim());
      }
      if (log.issues.trim().length > 0) {
        lines.push('- **存在问题与攻关点**：' + log.issues.trim());
      }
      if (log.advisorFeedback.trim().length > 0) {
        lines.push('- **导师指导意见**：' + log.advisorFeedback.trim());
      }
      lines.push('');
    }
    return lines.join('\n');
  }

  /** 导出学术报告打卡清单文本（方便填报学院考核表）。 */
  static exportTalksSummaryText(talks: AcademicTalkItem[], target: number): string {
    const lines: string[] = [
      '【哈工大研究生学术报告听讲记录】已累计 ' + talks.length.toString() + ' / 目标 ' + target.toString() + ' 次',
      ''
    ];
    for (let i: number = 0; i < talks.length; i++) {
      const t: AcademicTalkItem = talks[i];
      lines.push((i + 1).toString() + '. [' + (t.dateYmd || '日期待补') + '] ' + t.title +
        (t.speaker.length > 0 ? ' · 主讲：' + t.speaker : '') +
        (t.location.length > 0 ? ' · 地点：' + t.location : ''));
    }
    return lines.join('\n');
  }

  /** 示例模式下的本地演示科研台账（零外网请求）。 */
  static createDemoHubState(track: GradTrackId = 'phd_nsee', nowMs: number = Date.now()): ResearchHubState {
    const st: ResearchHubState = new ResearchHubState();
    st.initializedTrack = track;
    st.milestones = ResearchHubHelper.createDefaultMilestones(track);
    if (st.milestones.length >= 4) {
      st.milestones[0].status = 'done';
      st.milestones[1].status = 'done';
      st.milestones[2].status = 'doing';
      st.milestones[2].targetDateYmd = ResearchHubHelper.todayYmd(nowMs + 18 * 86400000);
      st.milestones[3].targetDateYmd = ResearchHubHelper.todayYmd(nowMs + 65 * 86400000);
    }

    const t1: AcademicTalkItem = new AcademicTalkItem();
    t1.title = '深空探测自主导航与智能控制前沿进展';
    t1.dateYmd = ResearchHubHelper.todayYmd(nowMs - 12 * 86400000);
    t1.speaker = '航天学院学术委员会特邀报告';
    t1.location = '科学园 2H 栋学术报告厅';
    const t2: AcademicTalkItem = new AcademicTalkItem();
    t2.title = '国家卓越工程师学院：复杂装备数字孪生工程实践';
    t2.dateYmd = ResearchHubHelper.todayYmd(nowMs - 4 * 86400000);
    t2.speaker = '联培企业首席总师';
    t2.location = '线上腾讯会议 / 基地报告厅';
    st.talks = [t2, t1];

    const o1: ResearchOutputItem = new ResearchOutputItem();
    o1.kind = 'paper';
    o1.title = 'Physics-Informed Adaptive Vibration Control for Flexible Spacecraft';
    o1.venue = 'IEEE TCST / ICRA';
    o1.rankTag = 'SCI 一区';
    o1.status = 'rebuttal';
    o1.rebuttalDdlYmd = ResearchHubHelper.todayYmd(nowMs + 9 * 86400000);
    o1.note = '补一组高频扰动消融实验并回应审稿人2号鲁棒性问题';

    const o2: ResearchOutputItem = new ResearchOutputItem();
    o2.kind = 'patent';
    o2.title = '一种面向大型薄壁结构的在线模态识别与主动抑振系统';
    o2.venue = '国家知识产权局（发明专利）';
    o2.rankTag = '发明专利';
    o2.status = 'submitted';
    o2.note = '已进入实质审查阶段，可计入卓工实践成果';
    st.outputs = [o1, o2];

    const p1: PracticeLogEntry = new PracticeLogEntry();
    p1.dateYmd = ResearchHubHelper.todayYmd(nowMs - 3 * 86400000);
    p1.periodLabel = '本月实践周报';
    p1.workDone = '完成基地台架半实物仿真联调，闭环稳态误差降低 18.4%，整理接口文档交付产线组。';
    p1.issues = '高采样率下 CAN 通信偶发丢帧，拟改用 DMA 环形缓冲优化。';
    p1.advisorFeedback = '企业导师建议补充高低温工况标定曲线，下周评审。';
    st.practiceLogs = [p1];

    const r1: ReimbursementItem = new ReimbursementItem();
    r1.title = '郑州/本部往返学术调研高铁票';
    r1.category = '差旅';
    r1.amountYuan = 786;
    r1.status = 'pending';
    r1.dateYmd = ResearchHubHelper.todayYmd(nowMs - 5 * 86400000);
    r1.note = '电子客票与出差审批单已齐，待提交财务门户';

    const r2: ReimbursementItem = new ReimbursementItem();
    r2.title = '分析测试中心 SEM 电镜表征测试费';
    r2.category = '测试费';
    r2.amountYuan = 1200;
    r2.status = 'processing';
    r2.dateYmd = ResearchHubHelper.todayYmd(nowMs - 11 * 86400000);
    r2.voucherNo = 'CWC-2026-8841';
    st.reimbursements = [r1, r2];
    return st;
  }
}
