/**
 * MarketModels.ets — 校园集市 AI 情报数据模型与配置结构。
 *
 * 严格遵循纯本机配置原则：AI API Key、自定义订阅源 URL 与关键词雷达仅保存在用户设备本地。
 */
import { generateId } from './GradModels';

export class MarketCategoryMeta {
  code: string = 'other';
  label: string = '校园综合';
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
  new MarketCategoryMeta('gossip', '校园八卦', '八卦', '#DB2777', '#FDF2F8'),
  new MarketCategoryMeta('trade', '二手买卖', '二手', '#D97706', '#FFFBEB'),
  new MarketCategoryMeta('perk', '校园福利', '福利', '#059669', '#ECFDF5'),
  new MarketCategoryMeta('dating', '婚恋交友', '婚恋', '#7C3AED', '#F5F3FF'),
  new MarketCategoryMeta('other', '校园综合', '综合', '#2563EB', '#EFF6FF')
];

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
  /** gossip | trade | perk | dating | other */
  category: string = 'other';
  title: string = '';
  summary: string = '';
  /** 关键提取字段，如：["💰 450元", "📍 一校区", "⏰ 本周五截止"] */
  highlights: string[] = [];
  tags: string[] = [];
  sourceName: string = '校园集市';
  sourceUrl: string = '';
  publishedAt: string = '';
  /** 热度/重要度 0..100 */
  heatScore: number = 60;
  favorite: boolean = false;
  createdAt: number = Date.now();
}

export class MarketFeedMeta {
  digestSummary: string = '';
  updatedAt: number = 0;
  sourceLabel: string = '';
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
  new MarketAiPreset('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-chat', '性价比高，中文校园信息归纳准确'),
  new MarketAiPreset('通义千问 (百炼)', 'https://dashscope.aliyuncs.com/compatible-mode/v1', 'qwen-plus', '阿里云百炼 OpenAI 兼容接口'),
  new MarketAiPreset('硅基流动', 'https://api.siliconflow.cn/v1', 'Qwen/Qwen2.5-72B-Instruct', '支持多种开源中文大模型'),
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
  new MarketWebPreset('校园集市网页', 'https://c.zanao.com/'),
  new MarketWebPreset('今日哈工大', 'https://today.hit.edu.cn/'),
  new MarketWebPreset('研究生院通知', 'https://hitgs.hit.edu.cn/tzgg/list.htm')
];

export const DEFAULT_MARKET_WATCH_KEYWORDS: string[] = [
  '显示器', '自行车', '补贴', '讲座', '奖学金', '实习', '兼职', '羽毛球', '转租'
];

export const DEFAULT_MARKET_PROMPT_HINT: string =
  '重点关注哈工大本部（一校区、二校区、科学园）研究生的校园八卦吃瓜、高性价比二手出物、校内免费福利/补贴/讲座打卡，以及优质婚恋交友信息，自动过滤培训与中介广告。';

export class MarketAiConfig {
  baseUrl: string = 'https://api.deepseek.com/v1';
  apiKey: string = '';
  model: string = 'deepseek-chat';
  /** 自定义标准 JSON 订阅源 URL（可选，留空时一键刷新自动抓取校内公开动态并 AI 总结） */
  feedUrl: string = '';
  /** 可选订阅源鉴权 Header（如 Bearer your_token） */
  feedAuthHeader: string = '';
  /** 内置网页提取默认打开的校园集市/论坛网址 */
  marketWebUrl: string = 'https://c.zanao.com/';
  /** 关键词雷达（已预填常用词，命中后卡片高亮置顶） */
  watchKeywords: string[] = DEFAULT_MARKET_WATCH_KEYWORDS.slice();
  /** 自定义 AI 总结关注偏好（已预填哈工大本部研究生偏好） */
  customPromptHint: string = DEFAULT_MARKET_PROMPT_HINT;

  hasAiReady(): boolean {
    return this.baseUrl.trim().length > 0 && this.apiKey.trim().length > 0 && this.model.trim().length > 0;
  }

  hasFeedUrl(): boolean {
    const u: string = this.feedUrl.trim();
    return u.startsWith('http://') || u.startsWith('https://');
  }
}
