/**
 * MarketIntelService.ets — 校园集市 AI 情报拉取、大模型分类总结、网页正文提取与去重合并引擎。
 *
 * 支持 3 种完全合规且可插拔的数据来源：
 *  1. 自定义标准 JSON 订阅源（Feed URL，详见 docs/MARKET_FEED_SPEC.md）
 *  2. 内置 ArkWeb 网页助手提取当前用户已登录浏览页面的可见文本 + AI 分类归纳
 *  3. 剪贴板 / 手动粘贴文本批量 AI 分类归纳（适配微信小程序、QQ群、微信群）
 */
import { rcp } from '@kit.RemoteCommunicationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { generateId, GradNoticeItem } from '../../common/model/GradModels';
import { MarketAiConfig, MarketIntelItem } from '../../common/model/MarketModels';
import { GradNoticeService } from '../campus/GradNoticeService';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradMarket';
const MAX_INPUT_CHARS: number = 14000;
const MAX_STORED_ITEMS: number = 150;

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
   * 归一化分类标签，兼容中英文常见别名。
   */
  static normalizeCategory(raw: string): string {
    const s: string = raw.trim().toLowerCase();
    if (s.length === 0) {
      return 'other';
    }
    if (s === 'gossip' || s.includes('八卦') || s.includes('吃瓜') || s.includes('树洞') ||
      s.includes('吐槽') || s.includes('热议') || s.includes('瓜')) {
      return 'gossip';
    }
    if (s === 'trade' || s.includes('二手') || s.includes('买卖') || s.includes('闲置') ||
      s.includes('出物') || s.includes('转让') || s.includes('交易') || s.includes('求购') || s.includes('拼单')) {
      return 'trade';
    }
    if (s === 'perk' || s.includes('福利') || s.includes('羊毛') || s.includes('优惠') ||
      s.includes('补贴') || s.includes('兼职') || s.includes('实习') || s.includes('奖学金') ||
      s.includes('讲座') || s.includes('免费') || s.includes('领券')) {
      return 'perk';
    }
    if (s === 'dating' || s.includes('婚恋') || s.includes('脱单') || s.includes('交友') ||
      s.includes('征友') || s.includes('相亲') || s.includes('对象') || s.includes('恋爱') || s.includes('捞人')) {
      return 'dating';
    }
    return 'other';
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
  static parseFeedJson(rawJson: string, fallbackSource: string = '校园集市',
    fallbackUrl: string = ''): MarketParseResult {
    const out: MarketParseResult = new MarketParseResult();
    out.sourceLabel = fallbackSource;
    const trimmed: string = MarketIntelService.extractJsonFromAiReply(rawJson);
    if (trimmed.length === 0) {
      throw new MarketServiceError('返回内容为空，无法解析情报数据');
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
      const entry: Object = rawItems[i];
      if (entry === undefined || entry === null || typeof entry !== 'object') {
        continue;
      }
      const r: Record<string, Object> = entry as Record<string, Object>;
      const title: string = MarketIntelService.safeStr(r['title']);
      const summary: string = MarketIntelService.safeStr(r['summary'] ?? r['content']);
      if (title.length === 0 && summary.length === 0) {
        continue;
      }

      const item: MarketIntelItem = new MarketIntelItem();
      const rawId: string = MarketIntelService.safeStr(r['id']);
      item.id = rawId.length > 0 ? rawId : generateId('intel');
      item.category = MarketIntelService.normalizeCategory(MarketIntelService.safeStr(r['category']));
      item.title = title.length > 0 ? title : summary.substring(0, 28);
      item.summary = summary.length > 0 ? summary : title;
      item.highlights = MarketIntelService.safeStringList(r['highlights']);
      item.tags = MarketIntelService.safeStringList(r['tags']);
      const itemSource: string = MarketIntelService.safeStr(r['sourceName'] ?? r['source']);
      item.sourceName = itemSource.length > 0 ? itemSource : out.sourceLabel;
      const itemUrl: string = MarketIntelService.safeStr(r['sourceUrl'] ?? r['url']);
      item.sourceUrl = itemUrl.length > 0 ? itemUrl : fallbackUrl;
      const pub: string = MarketIntelService.safeStr(r['publishedAt'] ?? r['time']);
      item.publishedAt = pub.length > 0 ? pub : nowText;
      const rawHeat: number = Number(r['heatScore'] ?? r['heat'] ?? 65);
      item.heatScore = isNaN(rawHeat) ? 65 : Math.max(0, Math.min(100, Math.round(rawHeat)));
      item.favorite = r['favorite'] === true;
      const rawCreated: number = Number(r['createdAt'] ?? Date.now() - i * 10);
      item.createdAt = isNaN(rawCreated) || rawCreated <= 0 ? Date.now() - i * 10 : rawCreated;
      out.items.push(item);
    }

    if (out.digestSummary.length === 0 && out.items.length > 0) {
      out.digestSummary = MarketIntelService.buildAutoDigest(out.items);
    }
    return out;
  }

  /**
   * 构造发送给 OpenAI 兼容大模型的 Prompt（结构化分类 + 去噪 + 要点提取）。
   */
  static buildSummarizeMessages(rawText: string, sourceName: string, watchKeywords: string[],
    customHint: string): AiChatMessage[] {
    const clipped: string = rawText.trim().length > MAX_INPUT_CHARS
      ? rawText.trim().substring(0, MAX_INPUT_CHARS) + '\n...(已截断超长部分)'
      : rawText.trim();

    const sysPrompt: string =
      '你是「工大研助手」的校园情报分析助手，服务于哈尔滨工业大学（本部）研究生。\n' +
      '请从用户提供的校园集市/论坛/社群原始文本中，过滤掉纯广告、刷屏灌水和无意义水帖，提取有价值的最新校园信息，并严格按以下 5 个分类整理：\n' +
      '- gossip：校园八卦（热议事件、吃瓜讨论、避雷吐槽、校园新鲜事）\n' +
      '- trade：二手买卖（闲置出物、求购、转租、拼单；务必在 highlights 中提取价格、校区/地点、成色）\n' +
      '- perk：校园福利（校内免费福利、补助、奖学金、学术讲座、实习兼职、优惠活动；务必在 highlights 中提取截止时间/条件）\n' +
      '- dating：婚恋交友（脱单征友、相亲交友、寻搭子；务必在 highlights 中提取性别/年级/关键要求）\n' +
      '- other：校园综合（失物招领、选课攻略、生活求助等其他实用信息）\n\n' +
      '严格只输出一个合法 JSON 对象，不要包含任何 Markdown 说明文字，JSON 结构如下：\n' +
      '{\n' +
      '  "digestSummary": "用 1-2 句话高度概括本期最值得关注的校园动态",\n' +
      '  "items": [\n' +
      '    {\n' +
      '      "category": "gossip | trade | perk | dating | other",\n' +
      '      "title": "不超过 28 字的精炼标题",\n' +
      '      "summary": "2-3 句客观清晰的事实提炼，保留关键细节",\n' +
      '      "highlights": ["价格/地点/时间/核心条件等短要点，最多 4 条"],\n' +
      '      "tags": ["短标签，最多 3 个"],\n' +
      '      "publishedAt": "原文时间，未提及则填 刚刚",\n' +
      '      "heatScore": 75\n' +
      '    }\n' +
      '  ]\n' +
      '}';

    let userPrompt: string = '信息来源：' + sourceName + '\n';
    if (watchKeywords.length > 0) {
      userPrompt += '用户重点关注关键词（如命中请优先保留并适当提高 heatScore）：' + watchKeywords.join('、') + '\n';
    }
    if (customHint.trim().length > 0) {
      userPrompt += '用户额外偏好：' + customHint.trim() + '\n';
    }
    userPrompt += '\n以下是原始文本内容，请提炼最多 15 条最有价值的校园情报：\n---\n' + clipped;

    return [
      new AiChatMessage('system', sysPrompt),
      new AiChatMessage('user', userPrompt)
    ];
  }

  /**
   * 合并新旧情报条目：按 id 或「分类+标题」去重，保留已有收藏标记，按时间与热度整理。
   */
  static mergeIntelItems(existing: MarketIntelItem[], incoming: MarketIntelItem[],
    maxItems: number = MAX_STORED_ITEMS): MarketIntelItem[] {
    const favByKey: Map<string, boolean> = new Map<string, boolean>();
    const seenKeys: Set<string> = new Set<string>();
    const result: MarketIntelItem[] = [];

    for (let i: number = 0; i < existing.length; i++) {
      const k: string = MarketIntelService.dedupKey(existing[i]);
      if (existing[i].favorite) {
        favByKey.set(k, true);
        favByKey.set(existing[i].id, true);
      }
    }

    const pushIfNew = (item: MarketIntelItem): void => {
      const k: string = MarketIntelService.dedupKey(item);
      if (seenKeys.has(k) || seenKeys.has(item.id)) {
        return;
      }
      if (favByKey.get(k) === true || favByKey.get(item.id) === true) {
        item.favorite = true;
      }
      seenKeys.add(k);
      seenKeys.add(item.id);
      result.push(item);
    };

    for (let i: number = 0; i < incoming.length; i++) {
      pushIfNew(incoming[i]);
    }
    for (let i: number = 0; i < existing.length; i++) {
      pushIfNew(existing[i]);
    }

    if (result.length > maxItems) {
      return result.slice(0, maxItems);
    }
    return result;
  }

  /**
   * 关键词雷达匹配：返回某条情报命中的关注关键词列表。
   */
  static matchWatchKeywords(item: MarketIntelItem, keywords: string[]): string[] {
    if (keywords.length === 0) {
      return [];
    }
    const haystack: string = (
      item.title + ' ' +
      item.summary + ' ' +
      item.highlights.join(' ') + ' ' +
      item.tags.join(' ')
    ).toLowerCase();
    const matched: string[] = [];
    for (let i: number = 0; i < keywords.length; i++) {
      const kw: string = keywords[i].trim();
      if (kw.length > 0 && haystack.includes(kw.toLowerCase())) {
        matched.push(kw);
      }
    }
    return matched;
  }

  /**
   * 解析用户输入的逗号/空格分隔关键词字符串。
   */
  static parseKeywordsInput(raw: string): string[] {
    const segs: string[] = raw.split(/[,，、;；\n]+/);
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < segs.length; i++) {
      const kw: string = segs[i].trim();
      const low: string = kw.toLowerCase();
      if (kw.length > 0 && !seen.has(low)) {
        seen.add(low);
        out.push(kw);
      }
    }
    return out;
  }

  /**
   * 从自定义 JSON 订阅源拉取情报。
   */
  static async fetchFeedFromUrl(config: MarketAiConfig): Promise<MarketParseResult> {
    const url: string = config.feedUrl.trim();
    if (!config.hasFeedUrl()) {
      throw new MarketServiceError('请先在配置页填写有效的 http/https JSON 订阅源地址');
    }
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Accept', 'application/json, text/plain, */*');
    const auth: string = config.feedAuthHeader.trim();
    if (auth.length > 0) {
      headers.set('Authorization', auth);
    }
    const resp: HttpResult = await MarketIntelService.httpFetch(url, 'GET', headers, '', 20000);
    if (resp.statusCode === 0) {
      throw new MarketServiceError('无法连接订阅源，请检查网络或 URL 是否可访问');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw new MarketServiceError('订阅源请求失败（HTTP ' + resp.statusCode.toString() + '）');
    }
    return MarketIntelService.parseFeedJson(resp.body, '自定义订阅源', '');
  }

  /**
   * 零配置一键获取最新校内动态（今日哈工大 + 研究生院公告）并用用户填写的 AI Key 自动分类提炼。
   * 解决“只填了 API Key、没搭私有订阅源也能一键拉出真实最新情报”的痛点。
   */
  static async fetchLiveCampusDigestWithAi(config: MarketAiConfig): Promise<MarketParseResult> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先填写你的 AI API Key');
    }
    const results: GradNoticeItem[][] = await Promise.all([
      GradNoticeService.fetchTodayHitNotices(0),
      GradNoticeService.fetchGraduateSchoolNotices()
    ]);
    const todayList: GradNoticeItem[] = results[0] ?? [];
    const gsList: GradNoticeItem[] = results[1] ?? [];
    const lines: string[] = [];
    for (let i: number = 0; i < todayList.length && i < 18; i++) {
      const it: GradNoticeItem = todayList[i];
      lines.push('[今日哈工大 · ' + it.source + ' · ' + it.date + '] ' + it.title + ' | 链接: ' + it.url);
    }
    for (let i: number = 0; i < gsList.length && i < 12; i++) {
      const it: GradNoticeItem = gsList[i];
      lines.push('[哈工大研究生院 · ' + it.date + '] ' + it.title + ' | 链接: ' + it.url);
    }
    if (lines.length === 0) {
      throw new MarketServiceError('暂时未能拉取到校内公开动态，请检查手机网络后重试');
    }
    return MarketIntelService.summarizeWithAi(
      lines.join('\n'),
      '哈工大最新校内动态',
      'https://today.hit.edu.cn/',
      config
    );
  }

  /**
   * 调用用户配置的 OpenAI 兼容接口总结原始文本。
   */
  static async summarizeWithAi(rawText: string, sourceName: string, sourceUrl: string,
    config: MarketAiConfig): Promise<MarketParseResult> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先在「情报配置」中填写 AI Base URL、API Key 与模型名');
    }
    if (rawText.trim().length < 8) {
      throw new MarketServiceError('待总结的文本内容过短，请先粘贴或打开有内容的页面');
    }

    const endpoint: string = MarketIntelService.normalizeChatEndpoint(config.baseUrl);
    const messages: AiChatMessage[] = MarketIntelService.buildSummarizeMessages(
      rawText, sourceName, config.watchKeywords, config.customPromptHint
    );
    const payloadObj: Record<string, Object> = {
      'model': config.model.trim(),
      'temperature': 0.2,
      'messages': messages
    };

    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/json');
    headers.set('Authorization', 'Bearer ' + config.apiKey.trim());

    const resp: HttpResult = await MarketIntelService.httpFetch(
      endpoint, 'POST', headers, JSON.stringify(payloadObj), 60000
    );

    if (resp.statusCode === 0) {
      throw new MarketServiceError('连接 AI 接口失败，请检查 Base URL 与手机网络');
    }
    if (resp.statusCode === 401 || resp.statusCode === 403) {
      throw new MarketServiceError('AI 鉴权失败（HTTP ' + resp.statusCode.toString() + '），请检查 API Key 是否有效');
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
      throw new MarketServiceError('AI 返回内容为空，请确认模型支持 OpenAI Chat Completions 格式');
    }
    return MarketIntelService.parseFeedJson(aiContent, sourceName, sourceUrl);
  }

  /**
   * 测试用户填写的 AI 接口是否连通可用。
   */
  static async testAiConnection(config: MarketAiConfig): Promise<string> {
    if (!config.hasAiReady()) {
      throw new MarketServiceError('请先填写完整的 Base URL、API Key 和模型名称');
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

  /**
   * 规范化 OpenAI 兼容 Chat Completions 端点。
   */
  static normalizeChatEndpoint(baseUrl: string): string {
    const clean: string = baseUrl.trim().replace(/\/+$/, '');
    if (clean.endsWith('/chat/completions')) {
      return clean;
    }
    return clean + '/chat/completions';
  }

  /**
   * 构造注入到 ArkWeb 的页面正文采集脚本（仅读取用户当前屏幕上已渲染的可见文本）。
   */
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
      hilog.warn(DOMAIN, TAG, 'market http failed method=%{public}s code=%{public}d', method, out.errorCode);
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
    return item.category + '::' + normTitle;
  }

  private static buildAutoDigest(items: MarketIntelItem[]): string {
    let gossip: number = 0;
    let trade: number = 0;
    let perk: number = 0;
    let dating: number = 0;
    for (let i: number = 0; i < items.length; i++) {
      if (items[i].category === 'gossip') gossip++;
      else if (items[i].category === 'trade') trade++;
      else if (items[i].category === 'perk') perk++;
      else if (items[i].category === 'dating') dating++;
    }
    const parts: string[] = [];
    if (gossip > 0) parts.push('八卦 ' + gossip.toString() + ' 条');
    if (trade > 0) parts.push('二手 ' + trade.toString() + ' 条');
    if (perk > 0) parts.push('福利 ' + perk.toString() + ' 条');
    if (dating > 0) parts.push('婚恋 ' + dating.toString() + ' 条');
    return '本次共提炼 ' + items.length.toString() + ' 条校园情报' +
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

  private static formatNowShort(): string {
    const d: Date = new Date();
    const mm: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mi: string = d.getMinutes().toString().padStart(2, '0');
    return mm + '-' + dd + ' ' + hh + ':' + mi;
  }
}
