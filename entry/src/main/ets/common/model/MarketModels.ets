/**
 * MarketModels.ets — 哈工大官方全站检索、校内通知（含全部学部学院与职能部处）与硕博就业数据模型。
 *
 * 设计原则：
 *  1. 100% 聚焦哈尔滨工业大学官方网站（*.hit.edu.cn），彻底剔除无关校外新闻热榜与低质水贴；
 *  2. 兼容「无 API Key 纯官方检索聚合」与「配置 Key 后 AI 读官方原文精准检索/划重点」双模式；
 *  3. 完整内置校级核心、研究生院硕博专项、全校职能部处/异地研究院、全部学部与学院官网，并保留自由筛选与折叠例行水贴权限。
 */
import { generateId } from './GradModels';

export class MarketCategoryMeta {
  code: string = 'campus';
  label: string = '校园综合';
  shortLabel: string = '综合';
  accentColor: string = '#0A4DA2';
  softBgColor: string = '#EBF3FF';
  darkAccentColor: string = '#93C5FD';
  darkSoftBgColor: string = '#172B4D';
  darkFillColor: string = '#2563EB';

  constructor(
    code: string,
    label: string,
    shortLabel: string,
    accentColor: string,
    softBgColor: string,
    darkAccentColor: string = '#93C5FD',
    darkSoftBgColor: string = '#172B4D',
    darkFillColor: string = '#2563EB'
  ) {
    this.code = code;
    this.label = label;
    this.shortLabel = shortLabel;
    this.accentColor = accentColor;
    this.softBgColor = softBgColor;
    this.darkAccentColor = darkAccentColor;
    this.darkSoftBgColor = darkSoftBgColor;
    this.darkFillColor = darkFillColor;
  }
}

export const MARKET_CATEGORIES: MarketCategoryMeta[] = [
  new MarketCategoryMeta('urgent', '封楼/紧急', '紧急', '#DC2626', '#FEF2F2', '#FCA5A5', '#3B181D', '#B91C1C'),
  new MarketCategoryMeta('grad', '硕博培养', '硕博', '#0A4DA2', '#EBF3FF', '#93C5FD', '#172B4D', '#1D4ED8'),
  new MarketCategoryMeta('award', '奖助/学术', '奖助', '#059669', '#ECFDF5', '#6EE7B7', '#11342B', '#047857'),
  new MarketCategoryMeta('college', '学院/院所', '学院', '#7C3AED', '#F5F3FF', '#D8B4FE', '#2C1D4A', '#6D28D9'),
  new MarketCategoryMeta('campus', '校级综合', '校级', '#2563EB', '#EFF6FF', '#93C5FD', '#1A2B45', '#2563EB'),
  new MarketCategoryMeta('routine', '例行/值班', '例行', '#475569', '#F1F5F9', '#CBD5E1', '#222C3C', '#475569')
];

/** 栏一（校内官方通知）主筛选分类（不含默认折叠的 routine，routine 由独立开关控制） */
export const CAMPUS_FILTER_CODES: string[] = ['urgent', 'grad', 'award', 'college', 'campus'];

export function getMarketCategoryMeta(code: string): MarketCategoryMeta {
  for (let i: number = 0; i < MARKET_CATEGORIES.length; i++) {
    if (MARKET_CATEGORIES[i].code === code) {
      return MARKET_CATEGORIES[i];
    }
  }
  return MARKET_CATEGORIES[4];
}

export class MarketIntelItem {
  id: string = generateId('notice');
  /** campus | jobs */
  channel: string = 'campus';
  /** urgent | grad | award | college | campus | routine */
  category: string = 'campus';
  title: string = '';
  summary: string = '';
  /** 关键提取字段，如：["🏢 正心楼", "⏰ 12月18日 18:00-20日 20:00", "🎓 硕博研究生"] */
  highlights: string[] = [];
  tags: string[] = [];
  /** 所属官方源 ID（用于按来源精细筛选） */
  sourceId: string = '';
  sourceName: string = '今日哈工大';
  /** core | grad | office | college | custom */
  sourceGroup: string = 'core';
  sourceUrl: string = '';
  publishedAt: string = '';
  /** 重要度 0..100（urgent 95, grad 88, award 84, college 80, campus 74, routine 35） */
  heatScore: number = 74;
  favorite: boolean = false;
  /** 是否属于低优先例行通知（心理站值班表、帮扶认购、例行工会等） */
  isRoutine: boolean = false;
  /** 是否经过 AI 读原文提炼 */
  aiSummarized: boolean = false;
  createdAt: number = Date.now();
}

export class MarketFeedMeta {
  digestSummary: string = '';
  updatedAt: number = 0;
  sourceLabel: string = '';
  totalFetched: number = 0;
}

/** 栏二：哈工大研究生就业条目（招聘信息 / 专场宣讲 / 就业公告） */
export class HitJobItem {
  id: string = generateId('job');
  /** recruit | talk | notice */
  kind: string = 'recruit';
  title: string = '';
  company: string = '';
  orgType: string = '';
  industry: string = '';
  location: string = '';
  publishDate: string = '';
  /** 宣讲会专用字段 */
  eventDate: string = '';
  eventTime: string = '';
  venue: string = '';
  campus: string = '';
  url: string = '';
  sourceName: string = '哈工大就业网';
  isDefense: boolean = false;
  isCentralSoe: boolean = false;
  isFortune500: boolean = false;
  matchedMajors: string[] = [];
  summary: string = '';
  favorite: boolean = false;
  createdAt: number = Date.now();
}

/** 精准检索引用条目（对应哈工大官方原文） */
export class OfficialSearchCitation {
  index: number = 1;
  title: string = '';
  sourceName: string = '';
  publishedAt: string = '';
  url: string = '';
  snippet: string = '';
  fullText: string = '';
  /** notice | job */
  itemType: string = 'notice';
}

/** 校内精准检索结果（同时支持纯官方检索与可选 AI 读原文精准问答） */
export class OfficialSearchResult {
  query: string = '';
  usedAi: boolean = false;
  aiAnswer: string = '';
  keyPoints: string[] = [];
  citations: OfficialSearchCitation[] = [];
  matchedNotices: MarketIntelItem[] = [];
  matchedJobs: HitJobItem[] = [];
  searchedAt: number = Date.now();
  statusNote: string = '';
}

/** 单篇官方通知 / 招聘正文与可选 AI 划重点结果 */
export class ArticleDetailDigest {
  url: string = '';
  title: string = '';
  sourceName: string = '';
  publishedAt: string = '';
  plainText: string = '';
  aiSummary: string = '';
  targetAudience: string = '';
  deadlineOrTime: string = '';
  locationOrScope: string = '';
  keyPoints: string[] = [];
  aiGenerated: boolean = false;
}

export class SourceGroupMeta {
  code: string = 'core';
  label: string = '';
  desc: string = '';

  constructor(code: string, label: string, desc: string) {
    this.code = code;
    this.label = label;
    this.desc = desc;
  }
}

export const SOURCE_GROUPS: SourceGroupMeta[] = [
  new SourceGroupMeta('core', '校级核心官方', '今日哈工大（多页）、研究生院总通知、研招网、后勤、图书馆'),
  new SourceGroupMeta('grad', '研究生院硕博专项', '课程考试、培养开题中期、毕业答辩学位、奖助学金、出国与工程博士'),
  new SourceGroupMeta('college', '全部学部与学院官网', '哈工大 32 个学部/学院官网及校内院部频道，按需勾选本学院或全选'),
  new SourceGroupMeta('office', '全校职能部处与异地研究院', '学工、科研院、国际合作、保卫、财务、网信、校医院及郑/渝/苏/京研究院')
];

export class PublicSourceDef {
  id: string = '';
  name: string = '';
  /** core | grad | college | office */
  group: string = 'core';
  /** today_category | today_taxonomy | hitgs_list | webplus_site | hit_news */
  kind: string = 'webplus_site';
  /** 主官方 URL */
  url: string = '';
  /** 备选 / 联合抓取的今日哈工大院部频道 URL（提升覆盖率与稳定性） */
  fallbackUrl: string = '';
  defaultCategory: string = 'campus';
  defaultEnabled: boolean = false;

  constructor(id: string, name: string, group: string, kind: string, url: string,
    defaultCategory: string, defaultEnabled: boolean, fallbackUrl: string = '') {
    this.id = id;
    this.name = name;
    this.group = group;
    this.kind = kind;
    this.url = url;
    this.defaultCategory = defaultCategory;
    this.defaultEnabled = defaultEnabled;
    this.fallbackUrl = fallbackUrl;
  }
}

/**
 * 哈工大（本部）全部官方网站与全部学部学院权威清单（实测来自 www.hit.edu.cn 与 today.hit.edu.cn/departments）。
 * 默认仅开启 10 个最高频校级 + 研院硕博核心源以保证 1~2 秒极速加载；其余所有学院与部处均可一键自由勾选。
 */
export const BUILTIN_PUBLIC_SOURCES: PublicSourceDef[] = [
  // ==================== 1. 校级核心官方（7 个） ====================
  new PublicSourceDef('today_hit_notice', '今日哈工大 · 公告公示', 'core', 'today_category',
    'https://today.hit.edu.cn/category/10', 'campus', true),
  new PublicSourceDef('today_hit_news', '今日哈工大 · 新闻快讯', 'core', 'today_category',
    'https://today.hit.edu.cn/category/11', 'campus', true),
  new PublicSourceDef('hitgs_notice', '研究生院 · 通知公告', 'core', 'hitgs_list',
    'https://hitgs.hit.edu.cn/tzgg/list.htm', 'grad', true, 'https://today.hit.edu.cn/taxonomy/term/64'),
  new PublicSourceDef('yzb_notice', '哈工大研招网', 'core', 'webplus_site',
    'https://yzb.hit.edu.cn/', 'grad', true),
  new PublicSourceDef('hqjt_notice', '总务处 / 后勤集团', 'core', 'webplus_site',
    'https://hqjt.hit.edu.cn/', 'campus', true, 'https://today.hit.edu.cn/taxonomy/term/90'),
  new PublicSourceDef('lib_notice', '哈工大图书馆', 'core', 'webplus_site',
    'https://lib.hit.edu.cn/', 'campus', true, 'https://today.hit.edu.cn/taxonomy/term/84'),
  new PublicSourceDef('hit_news', '哈工大新闻网', 'core', 'hit_news',
    'https://news.hit.edu.cn/', 'campus', false),

  // ==================== 2. 研究生院硕博专项分栏（8 个） ====================
  new PublicSourceDef('hitgs_course', '研院 · 课程/考试/成绩', 'grad', 'hitgs_list',
    'https://hitgs.hit.edu.cn/2088/list.htm', 'grad', true),
  new PublicSourceDef('hitgs_cultivate', '研院 · 培养/开题/中期', 'grad', 'hitgs_list',
    'https://hitgs.hit.edu.cn/2089/list.htm', 'grad', true),
  new PublicSourceDef('hitgs_degree', '研院 · 毕业/答辩/学位', 'grad', 'hitgs_list',
    'https://hitgs.hit.edu.cn/2091/list.htm', 'grad', true),
  new PublicSourceDef('hitgs_award', '研院 · 奖助学金/三助', 'grad', 'hitgs_list',
    'https://hitgs.hit.edu.cn/2090/list.htm', 'award', true),
  new PublicSourceDef('hitgs_status', '研院 · 入学/注册/学籍', 'grad', 'hitgs_list',
    'https://hitgs.hit.edu.cn/2087/list.htm', 'grad', false),
  new PublicSourceDef('hitgs_academic', '研院 · 学术交流/活动', 'grad', 'hitgs_list',
    'https://hitgs.hit.edu.cn/2092/list.htm', 'award', false),
  new PublicSourceDef('hitgs_intl', '研院 · 国际交流/出国', 'grad', 'hitgs_list',
    'https://hitgs.hit.edu.cn/2093/list.htm', 'grad', false),
  new PublicSourceDef('hitgs_engdoc', '研院 · 工程博士专项', 'grad', 'hitgs_list',
    'https://hitgs.hit.edu.cn/2108/list.htm', 'grad', false),

  // ==================== 3. 哈工大全部学部与学院官网（32 个） ====================
  new PublicSourceDef('col_sa', '航天学院', 'college', 'webplus_site',
    'http://sa.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/87'),
  new PublicSourceDef('col_sme', '机电工程学院', 'college', 'webplus_site',
    'http://sme.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/50'),
  new PublicSourceDef('col_mse', '材料科学与工程学院', 'college', 'webplus_site',
    'http://mse.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/52'),
  new PublicSourceDef('col_power', '能源科学与工程学院', 'college', 'webplus_site',
    'http://power.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/54'),
  new PublicSourceDef('col_hitee', '电气工程及自动化学院', 'college', 'webplus_site',
    'http://hitee.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/56'),
  new PublicSourceDef('col_seie', '电子与信息工程学院', 'college', 'webplus_site',
    'http://seie.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/111'),
  new PublicSourceDef('col_ise', '仪器科学与工程学院', 'college', 'webplus_site',
    'http://ise.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/25311'),
  new PublicSourceDef('col_computing', '计算学部', 'college', 'webplus_site',
    'http://computing.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/60'),
  new PublicSourceDef('col_sai', '人工智能学院', 'college', 'webplus_site',
    'http://sai.hit.edu.cn/', 'college', false),
  new PublicSourceDef('col_cys', '网络空间安全学院', 'college', 'webplus_site',
    'http://cys.hit.edu.cn/', 'college', false),
  new PublicSourceDef('col_math', '数学学院', 'college', 'webplus_site',
    'http://math.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/58'),
  new PublicSourceDef('col_physics', '物理学院', 'college', 'webplus_site',
    'http://physics.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/25882'),
  new PublicSourceDef('col_chemeng', '化工与化学学院', 'college', 'webplus_site',
    'http://chemeng.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/121'),
  new PublicSourceDef('col_life', '生命科学和医学学部', 'college', 'webplus_site',
    'http://life.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/22966'),
  new PublicSourceDef('col_med', '医学与健康学院', 'college', 'webplus_site',
    'http://med.hit.edu.cn/', 'college', false),
  new PublicSourceDef('col_civil', '土木工程学院', 'college', 'webplus_site',
    'http://civil.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/53'),
  new PublicSourceDef('col_env', '环境学院', 'college', 'webplus_site',
    'http://env.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/22975'),
  new PublicSourceDef('col_arch', '建筑与设计学院', 'college', 'webplus_site',
    'http://arch.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/57'),
  new PublicSourceDef('col_jtxy', '交通科学与工程学院', 'college', 'webplus_site',
    'http://jtxy.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/59'),
  new PublicSourceDef('col_som', '经济与管理学院', 'college', 'webplus_site',
    'http://som.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/49'),
  new PublicSourceDef('col_hbs', '商学院', 'college', 'webplus_site',
    'http://hbs.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/33927'),
  new PublicSourceDef('col_rwsk', '人文社科学部', 'college', 'webplus_site',
    'http://rwskxb.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/35753'),
  new PublicSourceDef('col_marx', '马克思主义学院', 'college', 'webplus_site',
    'http://marx.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/22970'),
  new PublicSourceDef('col_future', '未来技术学院', 'college', 'webplus_site',
    'http://future.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/33139'),
  new PublicSourceDef('col_nsee', '国家卓越工程师学院', 'college', 'webplus_site',
    'http://nsee.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/40344'),
  new PublicSourceDef('col_kt', '空天学院', 'college', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/40485', 'college', false),
  new PublicSourceDef('col_wlg', '未来工学院', 'college', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/33270', 'college', false),
  new PublicSourceDef('col_cie', '国际教育学院', 'college', 'webplus_site',
    'http://cie.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/106'),
  new PublicSourceDef('col_sce', '继续教育学院', 'college', 'webplus_site',
    'http://sce.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/63'),
  new PublicSourceDef('col_sisd', '深圳国际设计学院', 'college', 'webplus_site',
    'http://sisd.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/33313'),
  new PublicSourceDef('col_cxcy', '创新创业学院', 'college', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/40591', 'college', false),
  new PublicSourceDef('col_tyb', '体育部', 'college', 'webplus_site',
    'http://tyb.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/61'),

  // ==================== 4. 全校职能部处与科研/异地研究院（24 个） ====================
  new PublicSourceDef('off_xgb', '学生工作部（处）', 'office', 'webplus_site',
    'https://xgb.hit.edu.cn/', 'campus', false, 'https://today.hit.edu.cn/taxonomy/term/74'),
  new PublicSourceDef('off_keyan', '科学与工业技术研究院', 'office', 'webplus_site',
    'http://keyan.hit.edu.cn/', 'award', false, 'https://today.hit.edu.cn/taxonomy/term/69'),
  new PublicSourceDef('off_intl', '国际合作部（港澳台办）', 'office', 'webplus_site',
    'http://international.hit.edu.cn/', 'grad', false, 'https://today.hit.edu.cn/taxonomy/term/31431'),
  new PublicSourceDef('off_hituc', '本科生院', 'office', 'webplus_site',
    'http://hituc.hit.edu.cn/', 'campus', false, 'https://today.hit.edu.cn/taxonomy/term/70'),
  new PublicSourceDef('off_bwc', '保卫处', 'office', 'webplus_site',
    'http://bwc.hit.edu.cn/', 'urgent', false, 'https://today.hit.edu.cn/taxonomy/term/76'),
  new PublicSourceDef('off_cwc', '计划财务处', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/72', 'campus', false),
  new PublicSourceDef('off_nic', '网络安全和信息化办公室', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/65', 'campus', false),
  new PublicSourceDef('off_xyy', '校医院', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/119', 'campus', false),
  new PublicSourceDef('off_tw', '团委', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/92', 'campus', false),
  new PublicSourceDef('off_hitcam', '分析测试中心', 'office', 'webplus_site',
    'http://hitcam.hit.edu.cn/', 'award', false, 'https://today.hit.edu.cn/taxonomy/term/22974'),
  new PublicSourceDef('off_lab', '实验室与设备管理处', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/25606', 'campus', false),
  new PublicSourceDef('off_gzc', '国有资产与实验室管理部', 'office', 'webplus_site',
    'https://gs.hit.edu.cn/', 'campus', false, 'https://today.hit.edu.cn/taxonomy/term/99'),
  new PublicSourceDef('off_jjc', '基建处', 'office', 'webplus_site',
    'http://cco.hit.edu.cn/', 'urgent', false, 'https://today.hit.edu.cn/taxonomy/term/82'),
  new PublicSourceDef('off_office', '学校办公室', 'office', 'webplus_site',
    'http://office.hit.edu.cn/', 'campus', false, 'https://today.hit.edu.cn/taxonomy/term/73'),
  new PublicSourceDef('off_rsc', '人事处', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/67', 'campus', false),
  new PublicSourceDef('off_dag', '档案馆', 'office', 'webplus_site',
    'http://dag.hit.edu.cn/', 'campus', false, 'https://today.hit.edu.cn/taxonomy/term/78'),
  new PublicSourceDef('off_xxgk', '信息公开网', 'office', 'webplus_site',
    'http://xxgk.hit.edu.cn/', 'campus', false),
  new PublicSourceDef('off_zz', '郑州高等研究院', 'office', 'webplus_site',
    'https://zri.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/37771'),
  new PublicSourceDef('off_cq', '重庆高等研究院', 'office', 'webplus_site',
    'https://cri.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/40409'),
  new PublicSourceDef('off_sz', '苏州高等研究院', 'office', 'webplus_site',
    'https://sri.hit.edu.cn/', 'college', false, 'https://today.hit.edu.cn/taxonomy/term/40571'),
  new PublicSourceDef('off_bj', '北京研究院', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/40662', 'college', false),
  new PublicSourceDef('off_space', '空间环境与物质科学研究院', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/22971', 'college', false),
  new PublicSourceDef('off_aero_inst', '航空研究院', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/31085', 'college', false),
  new PublicSourceDef('off_iat', '先进技术研究院', 'office', 'today_taxonomy',
    'https://today.hit.edu.cn/taxonomy/term/36256', 'college', false)
];

export function getDefaultEnabledSourceIds(): string[] {
  const out: string[] = [];
  for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
    if (BUILTIN_PUBLIC_SOURCES[i].defaultEnabled) {
      out.push(BUILTIN_PUBLIC_SOURCES[i].id);
    }
  }
  return out;
}

export function getSourceIdsByGroup(group: string): string[] {
  const out: string[] = [];
  for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
    if (BUILTIN_PUBLIC_SOURCES[i].group === group) {
      out.push(BUILTIN_PUBLIC_SOURCES[i].id);
    }
  }
  return out;
}

export function findPublicSourceById(id: string): PublicSourceDef | undefined {
  for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
    if (BUILTIN_PUBLIC_SOURCES[i].id === id) {
      return BUILTIN_PUBLIC_SOURCES[i];
    }
  }
  return undefined;
}

/** 清理旧版本遗留的非哈工大源 ID；若有效源为空则自动回退到默认校级+研院核心源 */
export function sanitizeEnabledSourceIds(rawIds: string[]): string[] {
  const validSet: Set<string> = new Set<string>();
  for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
    validSet.add(BUILTIN_PUBLIC_SOURCES[i].id);
  }
  const kept: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i: number = 0; i < rawIds.length; i++) {
    const id: string = rawIds[i].trim();
    if (validSet.has(id) && !seen.has(id)) {
      seen.add(id);
      kept.push(id);
    }
  }
  return kept.length > 0 ? kept : getDefaultEnabledSourceIds();
}

export class MarketAiPreset {
  name: string = '';
  baseUrl: string = '';
  model: string = '';
  hint: string = '';

  constructor(name: string, baseUrl: string, model: string, hint: string) {
    this.name = name;
    this.baseUrl = baseUrl;
    this.model = model;
    this.hint = hint;
  }
}

export const MARKET_AI_PRESETS: MarketAiPreset[] = [
  new MarketAiPreset('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-chat', '性价比高，中文官方公文提炼准确'),
  new MarketAiPreset('通义千问 (百炼)', 'https://dashscope.aliyuncs.com/compatible-mode/v1', 'qwen-plus', '阿里云百炼 OpenAI 兼容接口'),
  new MarketAiPreset('硅基流动', 'https://api.siliconflow.cn/v1', 'Qwen/Qwen2.5-72B-Instruct', '支持多种开源中文大模型'),
  new MarketAiPreset('火山方舟', 'https://ark.cn-beijing.volces.com/api/v3', 'doubao-1-5-pro-32k-250115', '请将 Model ID 替换为你的推理接入点或模型名'),
  new MarketAiPreset('Gemini (兼容)', 'https://generativelanguage.googleapis.com/v1beta/openai', 'gemini-2.5-flash', '需具备对应网络环境'),
  new MarketAiPreset('OpenAI', 'https://api.openai.com/v1', 'gpt-4o-mini', '标准 OpenAI 接口')
];

export class MarketWebPreset {
  label: string = '';
  url: string = '';

  constructor(label: string, url: string) {
    this.label = label;
    this.url = url;
  }
}

export const MARKET_WEB_PRESETS: MarketWebPreset[] = [
  new MarketWebPreset('今日哈工大', 'https://today.hit.edu.cn/category/10'),
  new MarketWebPreset('哈工大研究生院', 'https://hitgs.hit.edu.cn/tzgg/list.htm'),
  new MarketWebPreset('哈工大就业网', 'https://job.hit.edu.cn/'),
  new MarketWebPreset('哈工大研招网', 'https://yzb.hit.edu.cn/'),
  new MarketWebPreset('后勤集团', 'https://hqjt.hit.edu.cn/'),
  new MarketWebPreset('哈工大图书馆', 'https://lib.hit.edu.cn/')
];

/** 快捷一键官方检索词 */
export const QUICK_SEARCH_PRESETS: string[] = [
  '正心楼封楼', '硕博答辩', '奖助学金', '寒假放假', '开题中期', '停水停电'
];

export const DEFAULT_MARKET_WATCH_KEYWORDS: string[] = [
  '封楼', '正心楼', '硕士', '博士', '答辩', '开题', '奖学金', '放假', '招聘', '宣讲'
];

/** 栏二（就业查询）默认关键词（留空表示默认展示全校最新硕博招聘与宣讲，不做专业限制） */
export const DEFAULT_JOB_MAJORS: string[] = [];

export const DEFAULT_MARKET_PROMPT_HINT: string =
  '仅依据哈尔滨工业大学官方原文提炼信息，重点突出涉及硕博研究生、封楼/教室变动、培养答辩、奖助学金及招聘岗位的具体时间、地点、对象与截止日期。';

export class MarketAiConfig {
  baseUrl: string = 'https://api.deepseek.com/v1';
  apiKey: string = '';
  model: string = 'deepseek-chat';
  /** 可选自定义标准 JSON 订阅源 URL */
  feedUrl: string = '';
  /** 可选订阅源鉴权 Header */
  feedAuthHeader: string = '';
  /** 内置官方网页默认打开地址 */
  marketWebUrl: string = 'https://today.hit.edu.cn/category/10';
  /** 关键词雷达（命中后高亮提示） */
  watchKeywords: string[] = DEFAULT_MARKET_WATCH_KEYWORDS.slice();
  /** 自定义 AI 提炼偏好 */
  customPromptHint: string = DEFAULT_MARKET_PROMPT_HINT;
  /** 已启用的哈工大官方源 ID 列表（可从 71 个官方与学院源自由勾选） */
  enabledSourceIds: string[] = getDefaultEnabledSourceIds();
  /** 用户自定义的额外校内/学院网页或 RSS 链接 */
  customRssUrls: string[] = [];
  /** 栏二（就业查询）可选自定义筛选词（默认空，不按专业限制） */
  jobMajorKeywords: string[] = [];
  /** 栏二是否优先筛选硕博研究生岗位 */
  jobMasterOnly: boolean = true;
  /** 是否默认折叠各学院每周例行值班表/心理预约/消费帮扶等低优先水贴 */
  hideRoutineNotices: boolean = true;
  /** 配置了 API Key 时，是否在精准检索后自动运行 AI 读原文问答 */
  enableAiSearch: boolean = true;

  hasAiReady(): boolean {
    return this.baseUrl.trim().length > 0 && this.apiKey.trim().length > 0 && this.model.trim().length > 0;
  }

  hasFeedUrl(): boolean {
    const u: string = this.feedUrl.trim();
    return u.startsWith('http://') || u.startsWith('https://');
  }

  isSourceEnabled(sourceId: string): boolean {
    for (let i: number = 0; i < this.enabledSourceIds.length; i++) {
      if (this.enabledSourceIds[i] === sourceId) {
        return true;
      }
    }
    return false;
  }
}
