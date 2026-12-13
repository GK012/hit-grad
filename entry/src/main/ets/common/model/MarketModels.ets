/**
 * MarketModels.ets — 「情报」三专栏（AI 实时信息 / 哈工大就业 / 校园吃瓜）数据模型与本地配置。
 *
 * 严格遵循纯本机配置与公开合规数据原则：
 *  - 所有 AI API Key、Model ID、自定义订阅源与专业关键词仅保存在用户设备本地；
 *  - 全部内置抓取源均为免登录公开网页、官方公开 JSON 接口或标准 RSS/Atom 订阅源。
 */
import { generateId } from './GradModels';

export class MarketCategoryMeta {
  code: string = 'other';
  label: string = '综合情报';
  shortLabel: string = '综合';
  accentColor: string = '#2563EB';
  softBgColor: string = '#EFF6FF';

  constructor(code: string, label: string, shortLabel: string, accentColor: string, softBgColor: string) {
    this.code = code;
    this.label = label;
    this.shortLabel = shortLabel;
    this.accentColor = accentColor;
    this.softBgColor = softBgColor;
  }
}

export const MARKET_CATEGORIES: MarketCategoryMeta[] = [
  new MarketCategoryMeta('campus', '校内动态', '校内', '#0A4DA2', '#EBF3FF'),
  new MarketCategoryMeta('hot', '全网热议', '热议', '#DC2626', '#FEF2F2'),
  new MarketCategoryMeta('tech', '科技AI', '科技', '#2563EB', '#EFF6FF'),
  new MarketCategoryMeta('perk', '福利工具', '福利', '#059669', '#ECFDF5'),
  new MarketCategoryMeta('gossip', '吐槽吃瓜', '吃瓜', '#DB2777', '#FDF2F8'),
  new MarketCategoryMeta('lianpei', '研究院/联培', '联培', '#7C3AED', '#F5F3FF'),
  new MarketCategoryMeta('avoid', '避雷/实习', '避雷', '#EA580C', '#FFF7ED'),
  new MarketCategoryMeta('mentor', '导师/科研', '导师', '#4F46E5', '#EEF2FF'),
  new MarketCategoryMeta('trade', '二手生活', '生活', '#D97706', '#FFFBEB'),
  new MarketCategoryMeta('dating', '交友搭子', '交友', '#9333EA', '#FAF5FF'),
  new MarketCategoryMeta('other', '综合情报', '综合', '#475569', '#F1F5F9')
];

/** 专栏 1（AI 实时信息）主筛选分类 */
export const REALTIME_FILTER_CODES: string[] = ['campus', 'hot', 'tech', 'perk', 'gossip', 'other'];

/** 专栏 3（校园吃瓜）主筛选分类 */
export const GOSSIP_FILTER_CODES: string[] = ['lianpei', 'gossip', 'mentor', 'avoid', 'trade'];

export function getMarketCategoryMeta(code: string): MarketCategoryMeta {
  for (let i: number = 0; i < MARKET_CATEGORIES.length; i++) {
    if (MARKET_CATEGORIES[i].code === code) {
      return MARKET_CATEGORIES[i];
    }
  }
  return MARKET_CATEGORIES[MARKET_CATEGORIES.length - 1];
}

export class MarketIntelItem {
  id: string = generateId('intel');
  /** realtime | jobs | gossip */
  channel: string = 'realtime';
  /** campus | hot | tech | perk | gossip | lianpei | avoid | mentor | trade | dating | other */
  category: string = 'other';
  title: string = '';
  summary: string = '';
  /** 关键提取字段，如：["📍 二校区", "⏰ 本周五截止", "🏛 国防重点"] */
  highlights: string[] = [];
  tags: string[] = [];
  sourceName: string = '公开情报源';
  sourceUrl: string = '';
  publishedAt: string = '';
  /** 热度/重要度 0..100 */
  heatScore: number = 65;
  favorite: boolean = false;
  /** 是否经过 AI 深度提炼（false 表示实时原始抓取流） */
  aiSummarized: boolean = false;
  createdAt: number = Date.now();
}

export class MarketFeedMeta {
  digestSummary: string = '';
  updatedAt: number = 0;
  sourceLabel: string = '';
  totalFetched: number = 0;
}

/** 专栏 2：哈工大研究生就业条目（招聘信息 / 专场宣讲 / 就业公告） */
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

export class PublicSourceDef {
  id: string = '';
  name: string = '';
  /** campus | hot | tech */
  group: string = 'tech';
  /** campus_html | json_api | rss */
  kind: string = 'rss';
  url: string = '';
  defaultCategory: string = 'tech';
  defaultEnabled: boolean = true;

  constructor(id: string, name: string, group: string, kind: string, url: string,
    defaultCategory: string, defaultEnabled: boolean) {
    this.id = id;
    this.name = name;
    this.group = group;
    this.kind = kind;
    this.url = url;
    this.defaultCategory = defaultCategory;
    this.defaultEnabled = defaultEnabled;
  }
}

/** 实测国内免登录直连的公开情报源池（校内 + 校外热榜 + 科技社区） */
export const BUILTIN_PUBLIC_SOURCES: PublicSourceDef[] = [
  // 校内公开源
  new PublicSourceDef('today_hit_notice', '今日哈工大 · 公告', 'campus', 'campus_html',
    'https://today.hit.edu.cn/category/10', 'campus', true),
  new PublicSourceDef('today_hit_news', '今日哈工大 · 快讯', 'campus', 'campus_html',
    'https://today.hit.edu.cn/category/11', 'campus', true),
  new PublicSourceDef('hitgs_notice', '哈工大研究生院', 'campus', 'campus_html',
    'https://hitgs.hit.edu.cn/tzgg/list.htm', 'campus', true),
  new PublicSourceDef('hit_news', '哈工大新闻网', 'campus', 'campus_html',
    'https://news.hit.edu.cn/', 'campus', true),

  // 校外全网实时热点
  new PublicSourceDef('bilibili_hot', 'B站热门榜', 'hot', 'json_api',
    'https://api.bilibili.com/x/web-interface/popular?ps=15&pn=1', 'hot', true),
  new PublicSourceDef('baidu_hot', '百度实时热搜', 'hot', 'json_api',
    'https://top.baidu.com/api/board?platform=wise&tab=realtime', 'hot', true),
  new PublicSourceDef('toutiao_hot', '今日头条热榜', 'hot', 'json_api',
    'https://www.toutiao.com/hot-event/hot-board/?origin=toutiao_pc', 'hot', true),
  new PublicSourceDef('thepaper_hot', '澎湃热榜', 'hot', 'json_api',
    'https://cache.thepaper.cn/contentapi/wwwIndex/rightSidebar', 'hot', true),
  new PublicSourceDef('zhihu_daily', '知乎日报', 'hot', 'json_api',
    'https://news-at.zhihu.com/api/4/news/latest', 'hot', true),

  // 校外科技 / AI / 社区论坛 / 福利工具 RSS
  new PublicSourceDef('ithome_rss', 'IT之家', 'tech', 'rss',
    'https://www.ithome.com/rss/', 'tech', true),
  new PublicSourceDef('qbitai_rss', '量子位 AI', 'tech', 'rss',
    'https://www.qbitai.com/feed', 'tech', true),
  new PublicSourceDef('sspai_rss', '少数派', 'tech', 'rss',
    'https://sspai.com/feed', 'perk', true),
  new PublicSourceDef('juejin_rss', '稀土掘金', 'tech', 'rss',
    'https://juejin.cn/rss', 'tech', true),
  new PublicSourceDef('oschina_rss', 'OSCHINA 社区', 'tech', 'rss',
    'https://www.oschina.net/news/rss', 'tech', true),
  new PublicSourceDef('appinn_rss', '小众软件福利', 'tech', 'rss',
    'https://www.appinn.com/feed/', 'perk', true),
  new PublicSourceDef('ifanr_rss', '爱范儿', 'tech', 'rss',
    'https://www.ifanr.com/feed', 'tech', false),
  new PublicSourceDef('cnblogs_rss', '博客园', 'tech', 'rss',
    'https://feed.cnblogs.com/blog/sitehome/rss', 'tech', false),
  new PublicSourceDef('ruanyifeng_rss', '阮一峰周刊', 'tech', 'rss',
    'https://www.ruanyifeng.com/blog/atom.xml', 'tech', false)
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
  new MarketAiPreset('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-chat', '性价比高，中文情报归纳准确'),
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
  new MarketWebPreset('今日哈工大', 'https://today.hit.edu.cn/'),
  new MarketWebPreset('哈工大就业网', 'https://job.hit.edu.cn/'),
  new MarketWebPreset('研究生院通知', 'https://hitgs.hit.edu.cn/tzgg/list.htm'),
  new MarketWebPreset('IT之家', 'https://www.ithome.com/'),
  new MarketWebPreset('少数派', 'https://sspai.com/'),
  new MarketWebPreset('稀土掘金', 'https://juejin.cn/')
];

export const DEFAULT_MARKET_WATCH_KEYWORDS: string[] = [
  '哈工大', '力学', '机械', '航天', '联培', '补贴', '讲座', '奖学金', '实习', '避雷'
];

/** 专栏 2（哈工大就业）默认激活专业关键词 */
export const DEFAULT_JOB_MAJORS: string[] = ['力学', '机械'];

/** 专栏 2 快捷备选专业/方向关键词 */
export const JOB_MAJOR_PRESETS: string[] = [
  '力学', '机械', '航天', '仿真', 'CAE', '结构', '流体', '机器人', '材料', '控制', '车辆', '科研院所', '实习'
];

/** 专栏 3（校园吃瓜）默认关注方向关键词 */
export const DEFAULT_GOSSIP_KEYWORDS: string[] = [
  '联培', '郑州研究院', '重庆研究院', '苏州研究院', '导师', '避雷', '食堂', '宿舍', '实习'
];

export const DEFAULT_MARKET_PROMPT_HINT: string =
  '重点关注哈尔滨工业大学（本部）力学/机械方向研究生关心的校内通知、全网热点科技、科研/实习避雷与福利工具，自动过滤营销广告。';

export class MarketAiConfig {
  baseUrl: string = 'https://api.deepseek.com/v1';
  apiKey: string = '';
  model: string = 'deepseek-chat';
  /** 可选自定义标准 JSON 订阅源 URL */
  feedUrl: string = '';
  /** 可选订阅源鉴权 Header（如 Bearer your_token） */
  feedAuthHeader: string = '';
  /** 内置网页提取默认打开的公开站点 */
  marketWebUrl: string = 'https://today.hit.edu.cn/';
  /** 关键词雷达（命中后高亮置顶） */
  watchKeywords: string[] = DEFAULT_MARKET_WATCH_KEYWORDS.slice();
  /** 自定义 AI 总结关注偏好 */
  customPromptHint: string = DEFAULT_MARKET_PROMPT_HINT;
  /** 专栏 1 启用的公开源 ID 列表 */
  enabledSourceIds: string[] = getDefaultEnabledSourceIds();
  /** 用户自定义的公开 RSS / Atom 链接列表 */
  customRssUrls: string[] = [];
  /** 专栏 2（哈工大就业）专业筛选关键词，默认力学/机械 */
  jobMajorKeywords: string[] = DEFAULT_JOB_MAJORS.slice();
  /** 专栏 2 是否优先筛选硕博研究生岗位 */
  jobMasterOnly: boolean = true;
  /** 专栏 3（校园吃瓜）关注关键词 */
  gossipKeywords: string[] = DEFAULT_GOSSIP_KEYWORDS.slice();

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
