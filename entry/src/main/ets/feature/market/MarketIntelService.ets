/**
 * MarketIntelService.ets — 哈工大官方通知与就业的 AI 原文精准检索、单篇划重点与高优简报引擎。
 *
 * 严格遵循「先抓官方原文、再按需 AI 提炼」原则：
 *  1. 绝不抓取校外新闻/热榜，绝不脱离官方原文自由发挥；
 *  2. 校内精准检索（answerOfficialQueryWithAi）：将官方站内检索命中的前 6 篇带日期完整正文喂给模型，
 *     优先采用最新日期官方公告，提取时间/楼宇/面向群体/截止日期并附原文引用编号；
 *  3. 单篇划重点（summarizeSingleArticleWithAi）：拉取单条官方通知或招聘页正文，提炼面向群体、时间地点与核心要点；
 *  4. 硕博要事简报（summarizeOfficialNoticesWithAi）：过滤例行水贴后，自动读取高优通知正文生成结构化简报。
 */
import { rcp } from '@kit.RemoteCommunicationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { generateId } from '../../common/model/GradModels';
import {
  ArticleDetailDigest,
  HitJobItem,
  MarketAiConfig,
  MarketIntelItem,
  OfficialSearchCitation,
  OfficialSearchResult
} from '../../common/model/MarketModels';
import { ArticleTextResult, PublicFeedFetcher } from './PublicFeedFetcher';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradOfficialAi';
const MAX_INPUT_CHARS: number = 14000;
const MAX_STORED_ITEMS: number = 220;

export class AiChatMessage {
  role: string = 'user';
  content: string = '';

  constructor(role: string, content: string) {
    this.role = role;
    this.content = content;
  }
}

export class MarketParseResult {
  digestSummary: string = '';
  items: MarketIntelItem[] = [];
  sourceLabel: string = '';
}

export class MarketServiceError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'MarketServiceError';
  }
}

interface HttpResult {
  statusCode: number;
  body: string;
  errorCode: number;
  errorMessage: string;
}

export class MarketIntelService {
  /**
   * 归一化校内官方分类标签。
   */
  static normalizeCategory(raw: string): string {
    const s: string = raw.trim().toLowerCase();
    if (s.length === 0) {
      return 'campus';
    }
    if (s === 'urgent' || s.includes('封楼') || s.includes('紧急') || s.includes('停水') ||
      s.includes('停电') || s.includes('放假') || s.includes('调课') || s.includes('施工')) {
      return 'urgent';
    }
    if (s === 'grad' || s.includes('硕博') || s.includes('研究生') || s.includes('培养') ||
      s.includes('答辩') || s.includes('学位') || s.includes('开题') || s.includes('选课')) {
      return 'grad';
    }
    if (s === 'award' || s.includes('奖助') || s.includes('奖学金') || s.includes('助研') ||
      s.includes('津贴') || s.includes('学术') || s.includes('讲座') || s.includes('基金')) {
      return 'award';
    }
    if (s === 'college' || s.includes('学院') || s.includes('学部') || s.includes('研究院')) {
      return 'college';
    }
    if (s === 'routine' || s.includes('例行') || s.includes('值班') || s.includes('心理辅导')) {
      return 'routine';
    }
    return 'campus';
  }

  /**
   * 从大模型输出中鲁棒地提取 JSON 字符串（兼容 <think> 思考块与 Markdown 代码围栏）。
   */
  static extractJsonFromAiReply(content: string): string {
    if (content === undefined || content === null) {
      return '';
    }
    let cleaned: string = content.replace(/<think>[\s\S]*?<\/think>/gi, '').trim();
    const fenceMatch: RegExpExecArray | null = /```(?:json)?\s*([\s\S]*?)```/i.exec(cleaned);
    if (fenceMatch !== null && fenceMatch[1].trim().length > 0) {
      cleaned = fenceMatch[1].trim();
    }
    const objStart: number = cleaned.indexOf('{');
    const objEnd: number = cleaned.lastIndexOf('}');
    const arrStart: number = cleaned.indexOf('[');
    const arrEnd: number = cleaned.lastIndexOf(']');

    if (objStart >= 0 && objEnd > objStart && (arrStart < 0 || objStart < arrStart)) {
      return cleaned.substring(objStart, objEnd + 1);
    }
    if (arrStart >= 0 && arrEnd > arrStart) {
      return cleaned.substring(arrStart, arrEnd + 1);
    }
    return cleaned;
  }

  /**
   * 解析标准订阅源 JSON 或 AI 输出的 JSON 文本。
   */
  static parseFeedJson(rawJson: string, fallbackSource: string = '哈工大官方',
    fallbackUrl: string = ''): MarketParseResult {
    const out: MarketParseResult = new MarketParseResult();
    out.sourceLabel = fallbackSource;
    const trimmed: string = MarketIntelService.extractJsonFromAiReply(rawJson);
    if (trimmed.length === 0) {
      throw new MarketServiceError('返回内容为空，无法解析通知数据');
    }

    let parsed: Object;
    try {
      parsed = JSON.parse(trimmed) as Object;
    } catch (_) {
      throw new MarketServiceError('JSON 格式解析失败，请检查订阅源格式或模型输出');
    }

    let rawItems: Object[] = [];
    if (Array.isArray(parsed)) {
      rawItems = parsed as Object[];
    } else {
      const rec: Record<string, Object> = parsed as Record<string, Object>;
      out.digestSummary = MarketIntelService.safeStr(rec['digestSummary'] ?? rec['digest'] ?? rec['overview']);
      const srcName: string = MarketIntelService.safeStr(rec['sourceLabel'] ?? rec['source']);
      if (srcName.length > 0) {
        out.sourceLabel = srcName;
      }
      const listCandidate: Object | undefined = rec['items'] ?? rec['posts'] ?? rec['data'];
      if (Array.isArray(listCandidate)) {
        rawItems = listCandidate as Object[];
      }
    }

    const nowText: string = MarketIntelService.formatNowShort();
    for (let i: number = 0; i < rawItems.length; i++) {
      const rowObj: Object = rawItems[i];
      if (rowObj === undefined || rowObj === null || typeof rowObj !== 'object') {
        continue;
      }
      const r: Record<string, Object> = rowObj as Record<string, Object>;
      const title: string = MarketIntelService.safeStr(r['title'] ?? r['headline']);
      const summary: string = MarketIntelService.safeStr(r['summary'] ?? r['content'] ?? r['desc']);
      if (title.length === 0 && summary.length === 0) {
        continue;
      }
      const item: MarketIntelItem = new MarketIntelItem();
      const rawId: string = MarketIntelService.safeStr(r['id']);
      item.id = rawId.length > 0 ? rawId : generateId('notice');
      item.channel = 'campus';
      item.category = MarketIntelService.normalizeCategory(MarketIntelService.safeStr(r['category'] ?? r['type']));
      item.title = title.length > 0 ? title : summary.substring(0, 32);
      item.summary = summary.length > 0 ? summary : item.title;
      item.highlights = MarketIntelService.safeStringList(r['highlights'] ?? r['keyPoints']);
      item.tags = MarketIntelService.safeStringList(r['tags']);
      const sName: string = MarketIntelService.safeStr(r['sourceName'] ?? r['source']);
      item.sourceName = sName.length > 0 ? sName : fallbackSource;
      const sUrl: string = MarketIntelService.safeStr(r['sourceUrl'] ?? r['url'] ?? r['link']);
      item.sourceUrl = sUrl.length > 0 ? sUrl : fallbackUrl;
      const pub: string = MarketIntelService.safeStr(r['publishedAt'] ?? r['time'] ?? r['date']);
      item.publishedAt = pub.length > 0 ? pub : nowText;
      const heatNum: number = Number(r['heatScore'] ?? r['score'] ?? 80);
      item.heatScore = isNaN(heatNum) ? 80 : Math.max(0, Math.min(100, Math.round(heatNum)));
      item.isRoutine = item.category === 'routine';
      item.createdAt = Date.now() - i;
      out.items.push(item);
    }

    if (out.digestSummary.length === 0 && out.items.length > 0) {
      out.digestSummary = MarketIntelService.buildAutoDigest(out.items);
    }
    return out;
  }

  /**
   * 合并新旧通知条目并按标题去重，保留用户收藏状态与最新摘要。
   */
  static mergeIntelItems(existing: MarketIntelItem[], incoming: MarketIntelItem[]): MarketIntelItem[] {
    const favoriteMap: Map<string, boolean> = new Map<string, boolean>();
    const existingByKey: Map<string, MarketIntelItem> = new Map<string, MarketIntelItem>();
    for (let i: number = 0; i < existing.length; i++) {
      const k: string = MarketIntelService.dedupKey(existing[i]);
      if (existing[i].favorite) {
        favoriteMap.set(k, true);
      }
      existingByKey.set(k, existing[i]);
    }

    const merged: MarketIntelItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < incoming.length; i++) {
      const item: MarketIntelItem = incoming[i];
      const k: string = MarketIntelService.dedupKey(item);
      if (seen.has(k)) {
        continue;
      }
      seen.add(k);
      if (favoriteMap.get(k) === true) {
        item.favorite = true;
      }
      const prev: MarketIntelItem | undefined = existingByKey.get(k);
      if (prev !== undefined) {
        // AI 精编条目可能缺少 sourceId / sourceGroup / publishedAt / sourceUrl，保留原官方元数据防止学院/研院筛选丢失
        if (item.sourceId.length === 0 && prev.sourceId.length > 0) {
          item.sourceId = prev.sourceId;
        }
        if ((item.sourceGroup.length === 0 || item.sourceGroup === 'core') && prev.sourceGroup.length > 0 && prev.sourceGroup !== 'core') {
          item.sourceGroup = prev.sourceGroup;
        }
        if ((item.sourceName.length === 0 || item.sourceName === '今日哈工大') && prev.sourceName.length > 0) {
          item.sourceName = prev.sourceName;
        }
        if (item.sourceUrl.length === 0 && prev.sourceUrl.length > 0) {
          item.sourceUrl = prev.sourceUrl;
        }
        if (item.publishedAt.length === 0 && prev.publishedAt.length > 0) {
          item.publishedAt = prev.publishedAt;
        }
      }
      merged.push(item);
    }

    for (let i: number = 0; i < existing.length; i++) {
      const oldItem: MarketIntelItem = existing[i];
      const k: string = MarketIntelService.dedupKey(oldItem);
      if (!seen.has(k)) {
        seen.add(k);
        merged.push(oldItem);
      }
    }

    return merged.slice(0, MAX_STORED_ITEMS);
  }

  /**
   * 检测某条通知命中的用户关注关键词雷达列表。
   */
  static matchWatchKeywords(item: MarketIntelItem, keywords: string[]): string[] {
    if (keywords.length === 0) {
      return [];
    }
    const haystack: string = (
      item.title + ' ' +
      item.summary + ' ' +
      item.sourceName + ' ' +
      item.highlights.join(' ') + ' ' +
      item.tags.join(' ')
    ).toLowerCase();

    const hits: string[] = [];
    for (let i: number = 0; i < keywords.length; i++) {
      const kw: string = keywords[i].trim();
      if (kw.length > 0 && haystack.includes(kw.toLowerCase())) {
        hits.push(kw);
      }
    }
    return hits;
  }

  static parseKeywordsInput(raw: string): string[] {
    const parts: string[] = raw.split(/[,，;；\n]+/);
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < parts.length; i++) {
      const kw: string = parts[i].trim();
      const lower: string = kw.toLowerCase();
      if (kw.length > 0 && !seen.has(lower)) {
        seen.add(lower);
        out.push(kw);
      }
    }
    return out;
  }

  // ==================== 核心 AI 能力 1：基于官方原文的精准检索问答 ====================

  /**
   * 仅基于哈工大官方检索返回的完整原文进行严格事实回答（带 [1]..[n] 引用与要点提取）。
   * 若用户未配置 API Key 或无检索原文，直接原样返回纯官方检索结果，绝不报错打断纯官方体验。
   */
  static async answerOfficialQueryWithAi(
    searchResult: OfficialSearchResult,
    config: MarketAiConfig
  ): Promise<OfficialSearchResult> {
    if (!config.hasAiReady() || searchResult.citations.length === 0) {
      return searchResult;
    }

    const todayStr: string = MarketIntelService.formatTodayDate();
    const docs: string[] = [];
    for (let i: number = 0; i < searchResult.citations.length && i < 6; i++) {
      const c: OfficialSearchCitation = searchResult.citations[i];
      const bodyText: string = (c.fullText.length > 0 ? c.fullText : c.snippet).substring(0, 1500);
      docs.push(
        '[' + c.index.toString() + '] 标题：' + c.title +
        '\n来源：' + c.sourceName + ' | 发布日期：' + (c.publishedAt.length > 0 ? c.publishedAt : '未知') +
        '\n正文：' + bodyText
      );
    }

    const sysPrompt: string =
      '你是哈尔滨工业大学（本部）研究生的官方信息精准检索助手。今天日期是 ' + todayStr + '。\n' +
      '请【严格只依据】下面提供的哈工大官方网站原文回答用户问题，严禁编造或引入原文以外的校外新闻：\n' +
      '1. 如果存在多个年份的同类通知（例如 2023/2024/2025 与 2026），必须优先依据发布日期最新的通知作答，并在答案中写明发布日期；\n' +
      '2. 精准提取具体时间段、楼宇/地点、面向群体（硕士/博士/全校）、办理流程或注意事项，并在关键句后标注引用编号如 [1]；\n' +
      '3. 如果提供的官方原文中确实没有相关最新信息，必须直接坦诚说明“在本次抓取的哈工大官方通知中暂未查到最新记录”，切勿胡编。\n\n' +
      '严格只输出合法 JSON 对象（不要 Markdown 代码块）：\n' +
      '{"answer":"2~4句清晰准确的直接结论（含[1]引用）","keyPoints":["⏰ 具体时间/截止","📍 涉及楼宇/范围","🎓 面向群体与注意事项"]}';

    const userMsg: string =
      '用户检索问题：' + searchResult.query + '\n\n哈工大官方原文如下：\n\n' + docs.join('\n\n---\n\n');

    const aiReply: string = await MarketIntelService.callChatCompletions([
      new AiChatMessage('system', sysPrompt),
      new AiChatMessage('user', userMsg)
    ], config, 45000);

    const jsonText: string = MarketIntelService.extractJsonFromAiReply(aiReply);
    try {
      const obj: Record<string, Object> = JSON.parse(jsonText) as Record<string, Object>;
      const ans: string = MarketIntelService.safeStr(obj['answer']);
      const pts: string[] = MarketIntelService.safeStringList(obj['keyPoints']);
      if (ans.length > 0) {
        searchResult.usedAi = true;
        searchResult.aiAnswer = ans;
        searchResult.keyPoints = pts.slice(0, 5);
        return searchResult;
      }
    } catch (_) {
    }

    const plainAns: string = aiReply.replace(/<think>[\s\S]*?<\/think>/gi, '').trim();
    if (plainAns.length > 0) {
      searchResult.usedAi = true;
      searchResult.aiAnswer = plainAns;
    }
    return searchResult;
  }

  // ==================== 核心 AI 能力 2：单篇官方通知 / 招聘读正文划重点 ====================

  static async summarizeSingleArticleWithAi(
    title: string,
    sourceName: string,
    publishedAt: string,
    url: string,
    plainText: string,
    config: MarketAiConfig
  ): Promise<ArticleDetailDigest> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先在「筛选与 AI 设置」中填写 API Key');
    }
    const digest: ArticleDetailDigest = new ArticleDetailDigest();
    digest.title = title;
    digest.sourceName = sourceName;
    digest.publishedAt = publishedAt;
    digest.url = url;
    digest.plainText = plainText;

    const inputText: string = (plainText.trim().length > 20 ? plainText : title).substring(0, 3600);
    const sysPrompt: string =
      '你是哈尔滨工业大学研究生的官方公文提炼助手。请严格根据下面的哈工大官方原文，提取对研究生最关键的结构化信息，不编造任何原文没有的细节。\n' +
      '严格只输出合法 JSON 对象：\n' +
      '{"aiSummary":"2句话核心概括","targetAudience":"面向群体（如：全体硕博/一校区师生/力学机械毕业生）","deadlineOrTime":"关键时间或截止日期（无则填未注明）","locationOrScope":"涉及楼宇/地点/系统入口（无则填未注明）","keyPoints":["要点1","要点2","要点3"]}';

    const reply: string = await MarketIntelService.callChatCompletions([
      new AiChatMessage('system', sysPrompt),
      new AiChatMessage('user', '标题：' + title + '\n来源：' + sourceName + ' | 日期：' + publishedAt + '\n\n正文：\n' + inputText)
    ], config, 40000);

    const jsonText: string = MarketIntelService.extractJsonFromAiReply(reply);
    try {
      const obj: Record<string, Object> = JSON.parse(jsonText) as Record<string, Object>;
      digest.aiSummary = MarketIntelService.safeStr(obj['aiSummary']);
      digest.targetAudience = MarketIntelService.safeStr(obj['targetAudience']);
      digest.deadlineOrTime = MarketIntelService.safeStr(obj['deadlineOrTime']);
      digest.locationOrScope = MarketIntelService.safeStr(obj['locationOrScope']);
      digest.keyPoints = MarketIntelService.safeStringList(obj['keyPoints']).slice(0, 5);
      digest.aiGenerated = true;
      return digest;
    } catch (_) {
      digest.aiSummary = reply.replace(/<think>[\s\S]*?<\/think>/gi, '').trim();
      digest.aiGenerated = digest.aiSummary.length > 0;
      return digest;
    }
  }

  // ==================== 核心 AI 能力 3：读正文生成近期硕博要事简报 ====================

  /**
   * 过滤掉例行水贴后，对最新高优官方通知（紧急封楼 / 硕博培养 / 奖助科研 / 学院通知）
   * 并发抓取前 8 篇真实正文，再交由 AI 提炼准确简报与每条的关键时间/楼宇/要求。
   */
  static async summarizeOfficialNoticesWithAi(
    rawItems: MarketIntelItem[],
    config: MarketAiConfig
  ): Promise<MarketParseResult> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先填写你的 AI API Key 与 Model ID');
    }
    const important: MarketIntelItem[] = rawItems.filter((it: MarketIntelItem): boolean => !it.isRoutine);
    if (important.length === 0) {
      throw new MarketServiceError('当前暂无可提炼的官方通知，请先刷新校内官方源');
    }

    // 精选最新高优前 8 篇抓取真实正文（确保像「正心楼封楼」这种正文里才写细节的通知绝不漏掉！）
    const topForBody: MarketIntelItem[] = important.slice(0, 8);
    const bodyTasks: Promise<ArticleTextResult>[] = [];
    for (let i: number = 0; i < topForBody.length; i++) {
      bodyTasks.push(PublicFeedFetcher.fetchArticleFullText(topForBody[i].sourceUrl));
    }
    const bodies: ArticleTextResult[] = await Promise.all(bodyTasks);

    const blocks: string[] = [];
    for (let i: number = 0; i < topForBody.length; i++) {
      const it: MarketIntelItem = topForBody[i];
      const bodySnippet: string = bodies[i].plainText.length > 0
        ? bodies[i].plainText.substring(0, 700)
        : it.summary;
      blocks.push(
        '[' + (i + 1).toString() + '] (' + it.sourceName + ' | ' + it.publishedAt + ' | ' + it.category + ')\n' +
        '标题：' + it.title + '\nURL：' + it.sourceUrl + '\n正文摘录：' + bodySnippet
      );
    }
    // 补充其余最多 12 条高优通知的标题作为上下文
    for (let i: number = 8; i < important.length && i < 20; i++) {
      const it: MarketIntelItem = important[i];
      blocks.push(
        '[' + (i + 1).toString() + '] (' + it.sourceName + ' | ' + it.publishedAt + ') ' +
        it.title + ' | URL：' + it.sourceUrl
      );
    }

    const sysPrompt: string =
      '你是哈尔滨工业大学（本部）研究生的官方通知精编助手。今天日期是 ' + MarketIntelService.formatTodayDate() + '。\n' +
      '请严格依据以下哈工大官网（含正文摘录），为本部硕士/博士研究生提炼最值得立即关注的高价值通知（自动忽略与学生关系不大的水贴）：\n' +
      '分类 code 只能是以下 5 种之一：urgent（封楼/停水停电/施工/放假/考场调整）、grad（硕博培养/开题/答辩/学位/选课考试）、award（奖助学金/津贴/学术报告/基金项目）、college（各学院/研究院专项通知）、campus（校级生活/图书馆/综合）。\n' +
      '严格只输出合法 JSON 对象，字段：\n' +
      '- digestSummary：2~3句话总结今天/近期最需要硕博生注意的事项（如有封楼时间/楼宇、答辩/奖助截止日，必须直接点明具体楼宇和时间）；\n' +
      '- items：6~12 条精编条目，每条含 category, title, summary（直接提炼正文干货如封楼楼宇/具体时段/面向群体）, highlights（2~3个短标签如"🏢 正心楼及暖廊"、"⏰ 12月18日18:00-20日20:00"）, sourceName, sourceUrl（务必原样保留）, publishedAt, heatScore。';

    const userMsg: string =
      (config.customPromptHint.trim().length > 0 ? ('用户关注偏好：' + config.customPromptHint.trim() + '\n\n') : '') +
      '哈工大官方最新通知与正文如下：\n\n' + blocks.join('\n\n');

    const aiContent: string = await MarketIntelService.callChatCompletions([
      new AiChatMessage('system', sysPrompt),
      new AiChatMessage('user', userMsg)
    ], config, 60000);

    const parsed: MarketParseResult = MarketIntelService.parseFeedJson(aiContent, 'AI 官方原文精编', '');
    for (let i: number = 0; i < parsed.items.length; i++) {
      parsed.items[i].channel = 'campus';
      parsed.items[i].aiSummarized = true;
    }
    return parsed;
  }

  // ==================== 栏二 AI 能力：硕博就业智能简报 ====================

  static async summarizeJobsWithAi(jobs: HitJobItem[], majorKeywords: string[],
    config: MarketAiConfig): Promise<string> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先填写你的 AI API Key 与 Model ID');
    }
    if (jobs.length === 0) {
      throw new MarketServiceError('当前暂无就业数据，请先刷新哈工大就业源');
    }
    const lines: string[] = [];
    for (let i: number = 0; i < jobs.length && i < 32; i++) {
      const j: HitJobItem = jobs[i];
      const tag: string = j.kind === 'talk' ? '宣讲会' : (j.kind === 'notice' ? '公告' : '招聘');
      const badges: string[] = [];
      if (j.isDefense) badges.push('国防重点');
      if (j.isCentralSoe) badges.push('央企');
      if (j.isFortune500) badges.push('世界500强');
      if (j.matchedMajors.length > 0) badges.push('命中:' + j.matchedMajors.join('/'));
      lines.push('[' + tag + (badges.length > 0 ? ' · ' + badges.join(',') : '') + '] ' +
        j.title + ' | ' + j.summary + ' | 日期:' + (j.eventDate || j.publishDate));
    }

    const focusScope: string = majorKeywords.length > 0
      ? ('重点关注「' + majorKeywords.join('、') + '」相关岗位，')
      : '面向哈工大全体硕博研究生，';
    const sysPrompt: string =
      '你是哈工大本部研究生的就业信息整理助手。请严格根据提供的哈工大就业网与今日哈工大最新招聘/宣讲会列表，' +
      focusScope + '输出一份简洁、高信息密度的 4~6 行中文就业简报（纯文本，不要使用 Markdown 标题符号）：\n' +
      '1) 点出最值得重点关注的 3~5 家单位/宣讲会（注明时间/地点/国防或院所属性）；\n' +
      '2) 总结近期岗位趋势与投递提醒。控制在 240 字以内。';

    const reply: string = await MarketIntelService.callChatCompletions([
      new AiChatMessage('system', sysPrompt),
      new AiChatMessage('user', (majorKeywords.length > 0 ? ('查询关键词：' + majorKeywords.join('、') + '\n\n') : '') +
        '最新就业列表：\n' + lines.join('\n'))
    ], config, 50000);

    return reply.replace(/<think>[\s\S]*?<\/think>/gi, '').trim();
  }

  // ==================== 兼容保留：外部标准 JSON 订阅源 & 网页文本提炼 ====================

  static async fetchFeedFromUrl(config: MarketAiConfig): Promise<MarketParseResult> {
    const url: string = config.feedUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      throw new MarketServiceError('请先填写有效的自定义订阅源链接（http/https）');
    }
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Accept', 'application/json, text/plain, */*');
    if (config.feedAuthHeader.trim().length > 0) {
      headers.set('Authorization', config.feedAuthHeader.trim());
    }
    const resp: HttpResult = await MarketIntelService.httpFetch(url, 'GET', headers, '', 20000);
    if (resp.statusCode === 0) {
      throw new MarketServiceError('无法连接订阅源，请检查网络或链接地址');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw new MarketServiceError('订阅源返回异常状态码 HTTP ' + resp.statusCode.toString());
    }
    return MarketIntelService.parseFeedJson(resp.body, '自定义官方源', url);
  }

  static async summarizeWithAi(rawText: string, sourceName: string, sourceUrl: string,
    config: MarketAiConfig): Promise<MarketParseResult> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先在「筛选与 AI 设置」中填写 AI Base URL、API Key 与 Model ID');
    }
    if (rawText.trim().length < 8) {
      throw new MarketServiceError('待总结的文本内容过短');
    }
    const clipped: string = rawText.trim().substring(0, MAX_INPUT_CHARS);
    const sysPrompt: string =
      '你是哈工大研究生官方信息提炼助手。请严格基于给定网页正文提炼重要通知，输出合法 JSON 对象：' +
      '{"digestSummary":"1~2句话总结","items":[{"category":"urgent|grad|award|college|campus","title":"标题","summary":"正文干货","highlights":["时间/地点/对象"],"tags":["标签"],"publishedAt":"日期","heatScore":85}]}';
    const reply: string = await MarketIntelService.callChatCompletions([
      new AiChatMessage('system', sysPrompt),
      new AiChatMessage('user', '来源：' + sourceName + '\n正文：\n' + clipped)
    ], config, 55000);
    const parsed: MarketParseResult = MarketIntelService.parseFeedJson(reply, sourceName, sourceUrl);
    for (let i: number = 0; i < parsed.items.length; i++) {
      parsed.items[i].aiSummarized = true;
    }
    return parsed;
  }

  static async testAiConnection(config: MarketAiConfig): Promise<string> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先填写完整的 Base URL、API Key 和 Model ID');
    }
    const endpoint: string = MarketIntelService.normalizeChatEndpoint(config.baseUrl);
    const payloadObj: Record<string, Object> = {
      'model': config.model.trim(),
      'temperature': 0,
      'max_tokens': 24,
      'messages': [new AiChatMessage('user', '请只回复 OK 两个字母。')]
    };
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/json');
    headers.set('Authorization', 'Bearer ' + config.apiKey.trim());

    const resp: HttpResult = await MarketIntelService.httpFetch(
      endpoint, 'POST', headers, JSON.stringify(payloadObj), 25000
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      const detail: string = MarketIntelService.extractErrorDetail(resp.body);
      throw new MarketServiceError('连通测试失败（HTTP ' + resp.statusCode.toString() + '）' +
        (detail.length > 0 ? '：' + detail : ''));
    }
    const reply: string = MarketIntelService.extractChatReplyContent(resp.body);
    return reply.length > 0 ? reply.trim() : 'OK';
  }

  static normalizeChatEndpoint(baseUrl: string): string {
    const clean: string = baseUrl.trim().replace(/\/+$/, '');
    if (clean.endsWith('/chat/completions')) {
      return clean;
    }
    return clean + '/chat/completions';
  }

  static buildWebExtractionScript(): string {
    return `(function(){
      try {
        var title = (document.title || '').trim();
        var url = location.href || '';
        var root = document.body ? document.body.cloneNode(true) : null;
        if (!root) { return JSON.stringify({ title: title, url: url, text: '' }); }
        var junk = root.querySelectorAll('script,style,noscript,svg,iframe,canvas');
        for (var i = 0; i < junk.length; i++) { junk[i].remove(); }
        var raw = (root.innerText || root.textContent || '').replace(/\\r/g, '');
        var lines = raw.split('\\n');
        var kept = [];
        var last = '';
        for (var j = 0; j < lines.length; j++) {
          var line = lines[j].replace(/\\s+/g, ' ').trim();
          if (line.length < 2) continue;
          if (line === last) continue;
          kept.push(line);
          last = line;
        }
        var text = kept.join('\\n').slice(0, 14000);
        return JSON.stringify({ title: title, url: url, text: text });
      } catch (e) {
        return JSON.stringify({ title: '', url: '', text: '', error: String(e) });
      }
    })();`;
  }

  /** 供校内其他模块（如师资检索 AI 研报）复用统一的 BYOK OpenAI 兼容对话通道。 */
  static async runCustomChatPrompt(systemPrompt: string, userPrompt: string,
    config: MarketAiConfig, timeoutMs: number = 50000): Promise<string> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先在「校内 → 官网筛选与 AI 设置」中配置 API Key');
    }
    const reply: string = await MarketIntelService.callChatCompletions([
      new AiChatMessage('system', systemPrompt),
      new AiChatMessage('user', userPrompt)
    ], config, timeoutMs);
    return reply.replace(/<think>[\s\S]*?<\/think>/gi, '').trim();
  }

  private static async callChatCompletions(messages: AiChatMessage[], config: MarketAiConfig,
    timeoutMs: number): Promise<string> {
    const endpoint: string = MarketIntelService.normalizeChatEndpoint(config.baseUrl);
    const payloadObj: Record<string, Object> = {
      'model': config.model.trim(),
      'temperature': 0.15,
      'messages': messages
    };
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/json');
    headers.set('Authorization', 'Bearer ' + config.apiKey.trim());

    const resp: HttpResult = await MarketIntelService.httpFetch(
      endpoint, 'POST', headers, JSON.stringify(payloadObj), timeoutMs
    );
    if (resp.statusCode === 0) {
      throw new MarketServiceError('连接 AI 接口失败，请检查 Base URL 与手机网络');
    }
    if (resp.statusCode === 401 || resp.statusCode === 403) {
      throw new MarketServiceError('AI 鉴权失败（HTTP ' + resp.statusCode.toString() + '），请检查 API Key 或 Model ID 是否有效');
    }
    if (resp.statusCode === 429) {
      throw new MarketServiceError('AI 接口触发频率或额度限制（HTTP 429），请稍后重试');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      const detail: string = MarketIntelService.extractErrorDetail(resp.body);
      throw new MarketServiceError('AI 请求失败（HTTP ' + resp.statusCode.toString() + '）' +
        (detail.length > 0 ? '：' + detail : ''));
    }
    const aiContent: string = MarketIntelService.extractChatReplyContent(resp.body);
    if (aiContent.length === 0) {
      throw new MarketServiceError('AI 返回内容为空，请确认 Model ID 与接口兼容 OpenAI 格式');
    }
    return aiContent;
  }

  private static extractChatReplyContent(rawBody: string): string {
    try {
      const obj: Record<string, Object> = JSON.parse(rawBody) as Record<string, Object>;
      const choices: Object | undefined = obj['choices'];
      if (Array.isArray(choices) && (choices as Object[]).length > 0) {
        const first: Record<string, Object> = (choices as Object[])[0] as Record<string, Object>;
        const msg: Record<string, Object> | undefined = first['message'] as Record<string, Object> | undefined;
        if (msg !== undefined && msg !== null) {
          return MarketIntelService.safeStr(msg['content']);
        }
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  private static extractErrorDetail(rawBody: string): string {
    try {
      const obj: Record<string, Object> = JSON.parse(rawBody) as Record<string, Object>;
      const err: Object | undefined = obj['error'];
      if (err !== undefined && err !== null && typeof err === 'object') {
        const msg: string = MarketIntelService.safeStr((err as Record<string, Object>)['message']);
        if (msg.length > 0) {
          return msg.substring(0, 120);
        }
      }
      const msgTop: string = MarketIntelService.safeStr(obj['message']);
      return msgTop.substring(0, 120);
    } catch (_) {
      return rawBody.trim().substring(0, 80);
    }
  }

  private static async httpFetch(url: string, method: string, headers: Map<string, string>,
    body: string, timeoutMs: number): Promise<HttpResult> {
    const out: HttpResult = { statusCode: 0, body: '', errorCode: 0, errorMessage: '' };
    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: {
              connectMs: timeoutMs,
              transferMs: timeoutMs
            }
          }
        }
      });
      const reqHeaders: rcp.RequestHeaders = {};
      headers.forEach((value: string, key: string) => {
        reqHeaders[key] = value;
      });
      const req: rcp.Request = new rcp.Request(url, method, reqHeaders, body.length > 0 ? body : undefined);
      const resp: rcp.Response = await session.fetch(req);
      out.statusCode = resp.statusCode;
      out.body = resp.toString() ?? '';
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      out.errorCode = be?.code ?? -1;
      out.errorMessage = be?.message ?? '';
      hilog.warn(DOMAIN, TAG, 'official ai http failed method=%{public}s code=%{public}d', method, out.errorCode);
    } finally {
      if (session !== undefined) {
        try {
          session.close();
        } catch (_) {
        }
      }
    }
    return out;
  }

  private static dedupKey(item: MarketIntelItem): string {
    const normTitle: string = item.title.replace(/\s+/g, '').toLowerCase();
    return normTitle.length > 0 ? normTitle : item.sourceUrl;
  }

  private static buildAutoDigest(items: MarketIntelItem[]): string {
    let urgent: number = 0;
    let grad: number = 0;
    let award: number = 0;
    let college: number = 0;
    for (let i: number = 0; i < items.length; i++) {
      if (items[i].category === 'urgent') urgent++;
      else if (items[i].category === 'grad') grad++;
      else if (items[i].category === 'award') award++;
      else if (items[i].category === 'college') college++;
    }
    const parts: string[] = [];
    if (urgent > 0) parts.push('封楼/紧急 ' + urgent.toString() + ' 条');
    if (grad > 0) parts.push('硕博培养 ' + grad.toString() + ' 条');
    if (award > 0) parts.push('奖助/学术 ' + award.toString() + ' 条');
    if (college > 0) parts.push('学院/院所 ' + college.toString() + ' 条');
    return '本次共提炼 ' + items.length.toString() + ' 条哈工大官方通知' +
      (parts.length > 0 ? '（' + parts.join(' · ') + '）' : '') + '。';
  }

  private static safeStr(v: Object | undefined): string {
    if (v === undefined || v === null) {
      return '';
    }
    return String(v).trim();
  }

  private static safeStringList(v: Object | undefined): string[] {
    if (v === undefined || v === null || !Array.isArray(v)) {
      return [];
    }
    const arr: Object[] = v as Object[];
    const out: string[] = [];
    for (let i: number = 0; i < arr.length; i++) {
      const s: string = MarketIntelService.safeStr(arr[i]);
      if (s.length > 0) {
        out.push(s);
      }
    }
    return out;
  }

  private static formatTodayDate(): string {
    const d: Date = new Date();
    const y: string = d.getFullYear().toString();
    const mm: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    return y + '-' + mm + '-' + dd;
  }

  private static formatNowShort(): string {
    const d: Date = new Date();
    const mm: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mi: string = d.getMinutes().toString().padStart(2, '0');
    return mm + '-' + dd + ' ' + hh + ':' + mi;
  }
}
