/**
 * PublicFeedFetcher.ets — 哈工大官方多源抓取、正文提取、站内精准检索与研究生就业引擎。
 *
 * 100% 面向哈尔滨工业大学官方免登录公开数据源：
 *  1. 校内官方通知聚合：今日哈工大（多页）、研究生院及 8 大硕博专项分栏、研招网、后勤集团、图书馆、
 *     全部 32 个学部学院官网 + 24 个职能部处/异地研究院官网（支持自由勾选与例行水贴自动折叠）；
 *  2. 官方全站精准检索：直连 today.hit.edu.cn/search + 已抓取全校官方库 + 就业网定向搜索，
 *     并自动抓取候选官方通知的完整正文进行二次重排与摘要切片（零 API Key 亦可用）；
 *  3. 硕博就业专栏：直连 job.hit.edu.cn（招聘信息 / 专场宣讲 / 就业公告）+ 今日哈工大招聘栏，默认适配力学/机械。
 */
import { rcp } from '@kit.RemoteCommunicationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { generateId, GradNoticeItem } from '../../common/model/GradModels';
import {
  BUILTIN_PUBLIC_SOURCES,
  HitJobItem,
  MarketAiConfig,
  MarketIntelItem,
  OfficialSearchCitation,
  OfficialSearchResult,
  PublicSourceDef
} from '../../common/model/MarketModels';
import { GradNoticeService } from '../campus/GradNoticeService';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradOfficialFeed';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
const JOB_BASE: string = 'https://job.hit.edu.cn';
const TODAY_BASE: string = 'https://today.hit.edu.cn';
const HIT_NEWS_BASE: string = 'https://news.hit.edu.cn';
const MAX_CONCURRENT_SOURCES: number = 6;

export class RealtimeFetchReport {
  items: MarketIntelItem[] = [];
  succeededSources: string[] = [];
  failedCount: number = 0;
  routineCount: number = 0;
}

export class JobFetchReport {
  items: HitJobItem[] = [];
  succeededSources: string[] = [];
  failedCount: number = 0;
}

export class ArticleTextResult {
  url: string = '';
  title: string = '';
  publishedAt: string = '';
  plainText: string = '';
}

interface HttpResp {
  statusCode: number;
  body: string;
}

class ScoredSearchCandidate {
  item: MarketIntelItem = new MarketIntelItem();
  score: number = 0;
  fullText: string = '';
  snippet: string = '';
}

export class PublicFeedFetcher {
  // ==================== 栏一：哈工大全部官方网站并发抓取（限流 6 并发） ====================

  static async fetchOfficialCampusSources(config: MarketAiConfig): Promise<RealtimeFetchReport> {
    const report: RealtimeFetchReport = new RealtimeFetchReport();
    const enabledDefs: PublicSourceDef[] = [];
    for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
      const def: PublicSourceDef = BUILTIN_PUBLIC_SOURCES[i];
      if (config.isSourceEnabled(def.id)) {
        enabledDefs.push(def);
      }
    }

    const customUrls: string[] = [];
    for (let i: number = 0; i < config.customRssUrls.length; i++) {
      const u: string = config.customRssUrls[i].trim();
      if (u.startsWith('http://') || u.startsWith('https://')) {
        customUrls.push(u);
      }
    }

    const all: MarketIntelItem[] = [];
    const seen: Set<string> = new Set<string>();

    // 分批并发抓取内置哈工大官方源，避免开启 20+ 学院时瞬时连接过多
    for (let offset: number = 0; offset < enabledDefs.length; offset += MAX_CONCURRENT_SOURCES) {
      const chunk: PublicSourceDef[] = enabledDefs.slice(offset, offset + MAX_CONCURRENT_SOURCES);
      const tasks: Promise<MarketIntelItem[]>[] = [];
      for (let j: number = 0; j < chunk.length; j++) {
        tasks.push(PublicFeedFetcher.fetchSingleOfficialSource(chunk[j]));
      }
      const batches: MarketIntelItem[][] = await Promise.all(tasks);
      for (let j: number = 0; j < batches.length; j++) {
        const list: MarketIntelItem[] = batches[j];
        if (list.length > 0) {
          report.succeededSources.push(chunk[j].name);
          PublicFeedFetcher.appendUniqueItems(list, all, seen);
        } else {
          report.failedCount++;
        }
      }
    }

    // 附加用户自定义的校内/学院网页或 RSS/Atom 链接
    if (customUrls.length > 0) {
      const customTasks: Promise<MarketIntelItem[]>[] = [];
      for (let i: number = 0; i < customUrls.length; i++) {
        customTasks.push(PublicFeedFetcher.fetchCustomOfficialOrRss(customUrls[i]));
      }
      const customBatches: MarketIntelItem[][] = await Promise.all(customTasks);
      for (let i: number = 0; i < customBatches.length; i++) {
        if (customBatches[i].length > 0) {
          report.succeededSources.push('自定义源 · ' + PublicFeedFetcher.extractHost(customUrls[i]));
          PublicFeedFetcher.appendUniqueItems(customBatches[i], all, seen);
        } else {
          report.failedCount++;
        }
      }
    }

    // 排序：非例行通知优先 -> 日期降序（优先最新通知）-> 重要度降序
    all.sort((a: MarketIntelItem, b: MarketIntelItem): number => {
      const ra: number = a.isRoutine ? 1 : 0;
      const rb: number = b.isRoutine ? 1 : 0;
      if (ra !== rb) {
        return ra - rb;
      }
      const da: string = PublicFeedFetcher.sortableDateKey(a.publishedAt);
      const db: string = PublicFeedFetcher.sortableDateKey(b.publishedAt);
      if (da !== db) {
        return db.localeCompare(da);
      }
      if (a.heatScore !== b.heatScore) {
        return b.heatScore - a.heatScore;
      }
      return b.createdAt - a.createdAt;
    });

    let routineCount: number = 0;
    for (let i: number = 0; i < all.length; i++) {
      if (all[i].isRoutine) {
        routineCount++;
      }
    }
    report.items = all;
    report.routineCount = routineCount;
    return report;
  }

  private static appendUniqueItems(list: MarketIntelItem[], target: MarketIntelItem[], seen: Set<string>): void {
    for (let i: number = 0; i < list.length; i++) {
      const it: MarketIntelItem = list[i];
      const key: string = PublicFeedFetcher.normTitleKey(it.title);
      if (key.length > 0 && !seen.has(key)) {
        seen.add(key);
        target.push(it);
      }
    }
  }

  private static async fetchSingleOfficialSource(def: PublicSourceDef): Promise<MarketIntelItem[]> {
    try {
      if (def.id === 'today_hit_notice') {
        // 并发抓取前 3 页（约 45 条），彻底解决高频例行通知把重要封楼/硕博通知挤出首页的问题
        const pages: GradNoticeItem[][] = await Promise.all([
          GradNoticeService.fetchTodayHitNotices(0),
          GradNoticeService.fetchTodayHitNotices(1),
          GradNoticeService.fetchTodayHitNotices(2)
        ]);
        const merged: GradNoticeItem[] = [];
        for (let p: number = 0; p < pages.length; p++) {
          for (let k: number = 0; k < pages[p].length; k++) {
            merged.push(pages[p][k]);
          }
        }
        return PublicFeedFetcher.noticesToOfficialItems(merged.slice(0, 48), def);
      }

      if (def.kind === 'today_category' || def.kind === 'today_taxonomy') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          return [];
        }
        const parsed: GradNoticeItem[] = PublicFeedFetcher.parseTodayHitAnyPage(resp.body, def.name);
        return PublicFeedFetcher.noticesToOfficialItems(parsed.slice(0, 14), def);
      }

      if (def.kind === 'hitgs_list') {
        const tasks: Promise<HttpResp>[] = [PublicFeedFetcher.httpGet(def.url, 8500)];
        if (def.fallbackUrl.length > 0) {
          tasks.push(PublicFeedFetcher.httpGet(def.fallbackUrl, 8500));
        }
        const resps: HttpResp[] = await Promise.all(tasks);
        const combined: GradNoticeItem[] = [];
        if (resps[0].statusCode >= 200 && resps[0].statusCode < 300) {
          const primary: GradNoticeItem[] = GradNoticeService.parseHitgs(resps[0].body);
          for (let i: number = 0; i < primary.length && i < 12; i++) {
            primary[i].source = def.name;
            combined.push(primary[i]);
          }
        }
        if (resps.length > 1 && resps[1].statusCode >= 200 && resps[1].statusCode < 300) {
          const fallback: GradNoticeItem[] = PublicFeedFetcher.parseTodayHitAnyPage(resps[1].body, def.name);
          for (let i: number = 0; i < fallback.length && i < 10; i++) {
            combined.push(fallback[i]);
          }
        }
        return PublicFeedFetcher.noticesToOfficialItems(combined, def);
      }

      if (def.kind === 'hit_news') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          return [];
        }
        return PublicFeedFetcher.parseHitOfficialWebPlusHtml(resp.body, def, 10);
      }

      // 默认 webplus_site：主抓取学院/部处独立官网 + 若配置了今日哈工大院部频道则并发互补，保证高覆盖率
      const reqs: Promise<HttpResp>[] = [PublicFeedFetcher.httpGet(def.url, 8500)];
      if (def.fallbackUrl.length > 0) {
        reqs.push(PublicFeedFetcher.httpGet(def.fallbackUrl, 8500));
      }
      const resps: HttpResp[] = await Promise.all(reqs);
      const out: MarketIntelItem[] = [];
      const seenLocal: Set<string> = new Set<string>();

      if (resps[0].statusCode >= 200 && resps[0].statusCode < 300) {
        const directItems: MarketIntelItem[] = PublicFeedFetcher.parseHitOfficialWebPlusHtml(resps[0].body, def, 10);
        PublicFeedFetcher.appendUniqueItems(directItems, out, seenLocal);
      }
      if (resps.length > 1 && resps[1].statusCode >= 200 && resps[1].statusCode < 300) {
        const taxNotices: GradNoticeItem[] = PublicFeedFetcher.parseTodayHitAnyPage(resps[1].body, def.name);
        const taxItems: MarketIntelItem[] = PublicFeedFetcher.noticesToOfficialItems(taxNotices.slice(0, 10), def);
        PublicFeedFetcher.appendUniqueItems(taxItems, out, seenLocal);
      }
      return out.slice(0, 14);
    } catch (_) {
      return [];
    }
  }

  private static async fetchCustomOfficialOrRss(url: string): Promise<MarketIntelItem[]> {
    try {
      const resp: HttpResp = await PublicFeedFetcher.httpGet(url, 8500);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return [];
      }
      const trimmed: string = resp.body.trim();
      const host: string = PublicFeedFetcher.extractHost(url);
      if (trimmed.startsWith('<?xml') || trimmed.includes('<rss') || trimmed.includes('<feed')) {
        return PublicFeedFetcher.parseRssOrAtomXml(resp.body, '自定义 · ' + host, 'campus', 'campus', 76).slice(0, 10);
      }
      const def: PublicSourceDef = new PublicSourceDef(
        'custom_' + PublicFeedFetcher.hashStr(url),
        '自定义 · ' + host,
        'college',
        'webplus_site',
        url,
        'campus',
        true
      );
      return PublicFeedFetcher.parseHitOfficialWebPlusHtml(resp.body, def, 12);
    } catch (_) {
      return [];
    }
  }

  // ==================== 校内全站精准检索（零 Key 可用 + AI 原文问答基础） ====================

  /**
   * 拆解自然语言查询为哈工大站内检索关键词（例如「正心楼考研封楼」-> ["正心楼", "封楼", "考研"]）。
   */
  static extractSearchKeywords(query: string): string[] {
    const clean: string = query.trim().replace(/[？?！!，,。；;、（）()【】\[\]]+/g, ' ');
    if (clean.length === 0) {
      return [];
    }
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    const add = (kw: string): void => {
      const t: string = kw.trim();
      if (t.length >= 2 && !seen.has(t)) {
        seen.add(t);
        out.push(t);
      }
    };

    // 先按空格分词
    const parts: string[] = clean.split(/\s+/);
    for (let i: number = 0; i < parts.length; i++) {
      const p: string = parts[i].trim();
      if (p.length >= 2 && p.length <= 12) {
        add(p);
      }
    }

    // 再从无空格中文长句中提取哈工大高频实体与意图词，防止整句搜不出结果
    const domainTerms: string[] = [
      '正心楼', '诚意楼', '致知楼', '格物楼', '理学楼', '主楼', '新技术楼', '科学园', '活动中心', '一校区', '二校区',
      '封楼', '封闭', '暖廊', '停水', '停电', '停暖', '施工', '校车', '放假', '寒假', '暑假', '调课', '教室',
      '考研', '初试', '复试', '四六级', '选课', '成绩', '缓考', '补考',
      '硕士', '博士', '硕博', '研究生', '开题', '中期', '预答辩', '答辩', '盲审', '学位', '毕业', '培养方案', '延期',
      '奖学金', '助学金', '助研', '助教', '津贴', '评优', '公派', '出国', '联培',
      '力学', '机械', '航天', '机电', '材料', '能源', '电气', '电信', '仪器', '计算', '数学', '物理', '土木', '环境', '建筑', '交通', '化工',
      '招聘', '宣讲', '就业', '实习', '研究所', '研究院', '郑州', '重庆', '苏州', '北京'
    ];
    for (let i: number = 0; i < domainTerms.length; i++) {
      if (clean.includes(domainTerms[i])) {
        add(domainTerms[i]);
      }
    }

    if (out.length === 0) {
      add(clean);
    }
    return out.slice(0, 6);
  }

  /**
   * 哈工大官方跨站精准检索（完全免登录、零 API Key 可用）：
   *  1. 并行请求 today.hit.edu.cn/search（全词 + 关键意图词）与最新公告第 0 页；
   *  2. 联合本地已抓取的全部官方/学院通知库 + 就业库做关键词匹配；
   *  3. 自动拉取最相关且最新的前 6 篇官方通知正文，进行正文级二次重排与精准切片。
   */
  static async searchHitOfficial(
    query: string,
    cachedNotices: MarketIntelItem[],
    cachedJobs: HitJobItem[]
  ): Promise<OfficialSearchResult> {
    const result: OfficialSearchResult = new OfficialSearchResult();
    result.query = query.trim();
    result.searchedAt = Date.now();
    if (result.query.length === 0) {
      result.statusNote = '请输入要检索的校内关键词，如“正心楼封楼”“硕博答辩”。';
      return result;
    }

    const keywords: string[] = PublicFeedFetcher.extractSearchKeywords(result.query);
    const searchTasks: Promise<GradNoticeItem[]>[] = [];

    // 1) 今日哈工大官方全站检索：查原始词（若短）+ 最核心的 2 个拆解词（如“正心楼” + “封楼”）
    const remoteQueries: string[] = [];
    if (result.query.length <= 10) {
      remoteQueries.push(result.query);
    }
    for (let i: number = 0; i < keywords.length && remoteQueries.length < 3; i++) {
      if (remoteQueries.indexOf(keywords[i]) < 0) {
        remoteQueries.push(keywords[i]);
      }
    }
    for (let i: number = 0; i < remoteQueries.length; i++) {
      searchTasks.push(PublicFeedFetcher.fetchTodayHitSearch(remoteQueries[i]));
    }
    // 同步补抓今日哈工大公告第 0 页，防止极新通知尚未进入站内搜索索引（如当天刚发布的封楼提示！）
    searchTasks.push(GradNoticeService.fetchTodayHitNotices(0));

    // 判断是否需要同时检索就业网
    const wantsJobs: boolean = PublicFeedFetcher.isJobOrientedQuery(result.query);
    const jobPromise: Promise<HitJobItem[]> = wantsJobs
      ? PublicFeedFetcher.fetchHitJobZpxx(keywords.length > 0 ? keywords[0] : result.query, false, 12)
      : Promise.resolve([]);

    const searchBatches: GradNoticeItem[][] = await Promise.all(searchTasks);
    const liveJobs: HitJobItem[] = await jobPromise;

    // 汇总候选官方通知（去重）
    const poolMap: Map<string, MarketIntelItem> = new Map<string, MarketIntelItem>();
    const addCandidate = (it: MarketIntelItem): void => {
      const key: string = it.sourceUrl.length > 0
        ? it.sourceUrl
        : PublicFeedFetcher.normTitleKey(it.title);
      if (key.length > 0 && !poolMap.has(key)) {
        poolMap.set(key, it);
      }
    };

    for (let i: number = 0; i < cachedNotices.length; i++) {
      addCandidate(cachedNotices[i]);
    }
    const defaultCoreDef: PublicSourceDef = BUILTIN_PUBLIC_SOURCES[0];
    for (let b: number = 0; b < searchBatches.length; b++) {
      const converted: MarketIntelItem[] = PublicFeedFetcher.noticesToOfficialItems(searchBatches[b], defaultCoreDef);
      for (let j: number = 0; j < converted.length; j++) {
        addCandidate(converted[j]);
      }
    }

    // 初筛打分（综合标题命中率 + 最新年份新鲜度 + 紧急/硕博优先级）
    const currentYear: number = new Date().getFullYear();
    const candidates: ScoredSearchCandidate[] = [];
    poolMap.forEach((it: MarketIntelItem) => {
      const score: number = PublicFeedFetcher.scoreNoticeForQuery(it, result.query, keywords, currentYear);
      if (score > 0) {
        const sc: ScoredSearchCandidate = new ScoredSearchCandidate();
        sc.item = it;
        sc.score = score;
        candidates.push(sc);
      }
    });

    candidates.sort((a: ScoredSearchCandidate, b: ScoredSearchCandidate): number => {
      if (b.score !== a.score) {
        return b.score - a.score;
      }
      return PublicFeedFetcher.sortableDateKey(b.item.publishedAt)
        .localeCompare(PublicFeedFetcher.sortableDateKey(a.item.publishedAt));
    });

    // 拉取前 6 篇候选官方通知的完整正文，做正文级二次命中验证与精准切片！
    const topForBody: ScoredSearchCandidate[] = candidates.slice(0, 6);
    if (topForBody.length > 0) {
      const bodyTasks: Promise<ArticleTextResult>[] = [];
      for (let i: number = 0; i < topForBody.length; i++) {
        bodyTasks.push(PublicFeedFetcher.fetchArticleFullText(topForBody[i].item.sourceUrl));
      }
      const bodies: ArticleTextResult[] = await Promise.all(bodyTasks);
      for (let i: number = 0; i < topForBody.length; i++) {
        const bodyRes: ArticleTextResult = bodies[i];
        if (bodyRes.plainText.length > 0) {
          topForBody[i].fullText = bodyRes.plainText;
          if (topForBody[i].item.publishedAt.length === 0 && bodyRes.publishedAt.length > 0) {
            topForBody[i].item.publishedAt = bodyRes.publishedAt;
          }
          // 正文命中关键词加权（例如标题只写“封楼温馨提示”，正文写明“正心楼 12月18日18:00-20日20:00”！）
          const bodyBonus: number = PublicFeedFetcher.scoreBodyHits(bodyRes.plainText, result.query, keywords);
          topForBody[i].score += bodyBonus;
          topForBody[i].snippet = PublicFeedFetcher.extractRelevantSnippet(bodyRes.plainText, keywords, 180);
          if (topForBody[i].snippet.length > 0) {
            topForBody[i].item.summary = topForBody[i].snippet;
          }
        }
      }
      topForBody.sort((a: ScoredSearchCandidate, b: ScoredSearchCandidate): number => {
        if (b.score !== a.score) {
          return b.score - a.score;
        }
        return PublicFeedFetcher.sortableDateKey(b.item.publishedAt)
          .localeCompare(PublicFeedFetcher.sortableDateKey(a.item.publishedAt));
      });
    }

    // 合并重排后的前 6 + 剩余候选（最多保留 15 条通知结果）
    const finalCandidates: ScoredSearchCandidate[] = topForBody.concat(candidates.slice(6, 15));
    for (let i: number = 0; i < finalCandidates.length; i++) {
      result.matchedNotices.push(finalCandidates[i].item);
    }

    // 生成供展示与 AI 读原文问答使用的 Citations（前 6 条带正文）
    for (let i: number = 0; i < topForBody.length; i++) {
      const sc: ScoredSearchCandidate = topForBody[i];
      const cit: OfficialSearchCitation = new OfficialSearchCitation();
      cit.index = i + 1;
      cit.title = sc.item.title;
      cit.sourceName = sc.item.sourceName;
      cit.publishedAt = sc.item.publishedAt;
      cit.url = sc.item.sourceUrl;
      cit.snippet = sc.snippet.length > 0 ? sc.snippet : sc.item.summary;
      cit.fullText = sc.fullText;
      cit.itemType = 'notice';
      result.citations.push(cit);
    }

    // 同步检索就业岗位（合并本地就业缓存 + 在线定向查询）
    const jobSeen: Set<string> = new Set<string>();
    const combinedJobs: HitJobItem[] = [];
    const jobSource: HitJobItem[] = liveJobs.concat(cachedJobs);
    for (let i: number = 0; i < jobSource.length; i++) {
      const j: HitJobItem = jobSource[i];
      const hay: string = (j.title + ' ' + j.company + ' ' + j.industry + ' ' + j.summary + ' ' + j.location).toLowerCase();
      let matched: boolean = hay.includes(result.query.toLowerCase());
      if (!matched) {
        for (let k: number = 0; k < keywords.length; k++) {
          if (hay.includes(keywords[k].toLowerCase())) {
            matched = true;
            break;
          }
        }
      }
      if (matched) {
        const jk: string = j.kind + '::' + PublicFeedFetcher.normTitleKey(j.title);
        if (!jobSeen.has(jk)) {
          jobSeen.add(jk);
          combinedJobs.push(j);
        }
      }
    }
    result.matchedJobs = combinedJobs.slice(0, 12);

    // 若就业命中且通知较少，也把前 2 条就业信息纳入 citations 方便 AI 联合回答
    for (let i: number = 0; i < result.matchedJobs.length && result.citations.length < 8; i++) {
      const job: HitJobItem = result.matchedJobs[i];
      const cit: OfficialSearchCitation = new OfficialSearchCitation();
      cit.index = result.citations.length + 1;
      cit.title = job.title;
      cit.sourceName = job.sourceName;
      cit.publishedAt = job.eventDate.length > 0 ? job.eventDate : job.publishDate;
      cit.url = job.url;
      cit.snippet = job.summary;
      cit.fullText = job.title + '。' + job.summary;
      cit.itemType = 'job';
      result.citations.push(cit);
    }

    result.statusNote = '已从哈工大官方渠道匹配 ' + result.matchedNotices.length.toString() +
      ' 条通知、' + result.matchedJobs.length.toString() + ' 条就业信息' +
      (topForBody.length > 0 ? '（已自动读取前 ' + topForBody.length.toString() + ' 篇原文正文）' : '');
    return result;
  }

  private static async fetchTodayHitSearch(keyword: string): Promise<GradNoticeItem[]> {
    try {
      const url: string = TODAY_BASE + '/search?keys=' + encodeURIComponent(keyword);
      const resp: HttpResp = await PublicFeedFetcher.httpGet(url, 8500);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return [];
      }
      return PublicFeedFetcher.parseTodayHitAnyPage(resp.body, '今日哈工大检索').slice(0, 12);
    } catch (_) {
      return [];
    }
  }

  private static isJobOrientedQuery(query: string): boolean {
    return /招聘|宣讲|就业|岗位|秋招|春招|实习|面试|薪资|研究所|研究院|航天|力学|机械|央企|国企|选调|offer/i.test(query);
  }

  private static scoreNoticeForQuery(item: MarketIntelItem, fullQuery: string,
    keywords: string[], currentYear: number): number {
    const titleLower: string = item.title.toLowerCase();
    const hayLower: string = (item.title + ' ' + item.summary + ' ' + item.sourceName + ' ' + item.tags.join(' ')).toLowerCase();
    const qLower: string = fullQuery.toLowerCase();

    let hitCount: number = 0;
    let score: number = 0;

    if (titleLower.includes(qLower)) {
      score += 55;
      hitCount += keywords.length;
    } else if (hayLower.includes(qLower)) {
      score += 35;
      hitCount += keywords.length;
    }

    for (let i: number = 0; i < keywords.length; i++) {
      const kw: string = keywords[i].toLowerCase();
      if (titleLower.includes(kw)) {
        score += 24;
        hitCount++;
      } else if (hayLower.includes(kw)) {
        score += 12;
        hitCount++;
      }
    }

    if (hitCount === 0) {
      return 0;
    }

    // 多词同时命中额外奖励
    if (keywords.length >= 2 && hitCount >= 2) {
      score += 18;
    }

    // 强新鲜度加权：当前年份（如 2026）显著优先于去年及更早历史归档，防止 2024/2025 老封楼通知压过今年新通知
    const dateKey: string = PublicFeedFetcher.sortableDateKey(item.publishedAt);
    if (dateKey.length >= 4) {
      const yr: number = parseInt(dateKey.substring(0, 4), 10);
      if (!isNaN(yr)) {
        if (yr >= currentYear) {
          score += 75;
        } else if (yr === currentYear - 1) {
          score += 10;
        } else {
          score -= Math.min(40, (currentYear - yr) * 12);
        }
      }
    }

    if (item.category === 'urgent') {
      score += 10;
    } else if (item.category === 'grad') {
      score += 6;
    } else if (item.isRoutine) {
      score -= 15;
    }

    return Math.max(1, score);
  }

  private static scoreBodyHits(bodyText: string, fullQuery: string, keywords: string[]): number {
    const lower: string = bodyText.toLowerCase();
    let bonus: number = 0;
    if (lower.includes(fullQuery.toLowerCase())) {
      bonus += 35;
    }
    let matchedCount: number = 0;
    for (let i: number = 0; i < keywords.length; i++) {
      if (lower.includes(keywords[i].toLowerCase())) {
        bonus += 22;
        matchedCount++;
      }
    }
    if (keywords.length >= 2 && matchedCount === keywords.length) {
      bonus += 30;
    }
    return bonus;
  }

  static extractRelevantSnippet(plainText: string, keywords: string[], maxLen: number = 180): string {
    const clean: string = plainText.replace(/\s+/g, ' ').trim();
    if (clean.length <= maxLen) {
      return clean;
    }
    let bestIdx: number = -1;
    const lower: string = clean.toLowerCase();
    for (let i: number = 0; i < keywords.length; i++) {
      const idx: number = lower.indexOf(keywords[i].toLowerCase());
      if (idx >= 0 && (bestIdx < 0 || idx < bestIdx)) {
        bestIdx = idx;
      }
    }
    if (bestIdx < 0) {
      return clean.substring(0, maxLen) + '…';
    }
    const start: number = Math.max(0, bestIdx - 36);
    const end: number = Math.min(clean.length, start + maxLen);
    return (start > 0 ? '…' : '') + clean.substring(start, end) + (end < clean.length ? '…' : '');
  }

  // ==================== 官方原文正文提取器（支持今日哈工大 / WebPlus / 就业网） ====================

  static async fetchArticleFullText(url: string): Promise<ArticleTextResult> {
    const out: ArticleTextResult = new ArticleTextResult();
    out.url = url;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return out;
    }
    try {
      const resp: HttpResp = await PublicFeedFetcher.httpGet(url, 8500);
      if (resp.statusCode < 200 || resp.statusCode >= 300 || resp.body.length === 0) {
        return out;
      }
      return PublicFeedFetcher.extractArticleBodyFromHtml(resp.body, url);
    } catch (_) {
      return out;
    }
  }

  static extractArticleBodyFromHtml(html: string, url: string): ArticleTextResult {
    const out: ArticleTextResult = new ArticleTextResult();
    out.url = url;

    const titleMatch: RegExpExecArray | null = /<title[^>]*>([\s\S]*?)<\/title>/i.exec(html);
    if (titleMatch !== null) {
      out.title = PublicFeedFetcher.stripHtml(titleMatch[1]).split('|')[0].trim();
    }

    // 提取发布日期
    const urlDate: RegExpExecArray | null = /\/(20\d{2})\/(\d{2})\/?(\d{2})\//.exec(url);
    if (urlDate !== null) {
      out.publishedAt = urlDate[1] + '-' + urlDate[2] + '-' + urlDate[3];
    } else {
      const dMatch: RegExpExecArray | null = /(20\d{2}-\d{1,2}-\d{1,2})/.exec(html);
      if (dMatch !== null) {
        out.publishedAt = dMatch[1];
      }
    }

    // 优先匹配哈工大今日哈工大与 WebPlus 正文容器（采用括号深度计数提取，避免内部嵌套 <div> 提前截断）
    let rawSection: string = PublicFeedFetcher.extractBalancedDiv(
      html,
      /(?:wp_articlecontent|v_news_content|article-content|field-name-body|read-content|detail-content)/i
    );
    if (rawSection.length <= 40) {
      const artMatch: RegExpExecArray | null = /<article\b[^>]*>([\s\S]*?)<\/article>/i.exec(html);
      if (artMatch !== null && artMatch[1].trim().length > 40) {
        rawSection = artMatch[1];
      }
    }
    if (rawSection.length === 0) {
      const bodyMatch: RegExpExecArray | null = /<body\b[^>]*>([\s\S]*?)<\/body>/i.exec(html);
      rawSection = bodyMatch !== null ? bodyMatch[1] : html;
    }

    // 清理脚本、样式、导航、页脚
    let cleaned: string = rawSection
      .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, ' ')
      .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, ' ')
      .replace(/<(?:nav|header|footer|aside)\b[^>]*>[\s\S]*?<\/(?:nav|header|footer|aside)>/gi, ' ')
      .replace(/<\/(?:p|div|li|tr|h[1-6]|br)\s*>/gi, '\n')
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<[^>]+>/g, ' ');

    cleaned = PublicFeedFetcher.decodeEntities(cleaned);
    const lines: string[] = cleaned.split(/\r?\n/);
    const kept: string[] = [];
    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i].replace(/\s+/g, ' ').trim();
      if (line.length < 2) {
        continue;
      }
      // 剔除常见网页导航栏噪音行
      if (/^(?:跳转到主要内容|首页|菜单|返回顶部|版权所有|站内搜索|院部导航|活动预报|访问排行|打印本页|关闭窗口)$/.test(line)) {
        continue;
      }
      kept.push(line);
    }

    const joined: string = kept.join('\n');
    out.plainText = joined.length > 3000 ? joined.substring(0, 3000) + '…' : joined;
    return out;
  }

  // ==================== 栏二：哈工大研究生就业专栏（默认力学/机械） ====================

  static async fetchHitGraduateJobs(majorKeywords: string[], masterOnly: boolean): Promise<JobFetchReport> {
    const report: JobFetchReport = new JobFetchReport();
    const cleanedMajors: string[] = [];
    for (let i: number = 0; i < majorKeywords.length; i++) {
      const kw: string = majorKeywords[i].trim();
      if (kw.length > 0) {
        cleanedMajors.push(kw);
      }
    }

    const tasks: Promise<HitJobItem[]>[] = [];
    const labels: string[] = [];

    labels.push('哈工大就业网 · 最新招聘');
    tasks.push(PublicFeedFetcher.fetchHitJobZpxx('', masterOnly, 24));

    const maxTargeted: number = Math.min(cleanedMajors.length, 4);
    for (let i: number = 0; i < maxTargeted; i++) {
      const kw: string = cleanedMajors[i];
      labels.push('就业网定向 · ' + kw);
      tasks.push(PublicFeedFetcher.fetchHitJobZpxx(kw, masterOnly, 12));
    }

    labels.push('哈工大就业网 · 专场宣讲');
    tasks.push(PublicFeedFetcher.fetchHitJobTalks(20));

    labels.push('哈工大就业网 · 公告通知');
    tasks.push(PublicFeedFetcher.fetchHitJobNotices(12));

    labels.push('今日哈工大 · 就业与招聘');
    tasks.push(PublicFeedFetcher.fetchTodayHitCareerNotices());

    const batches: HitJobItem[][] = await Promise.all(tasks);
    const seen: Set<string> = new Set<string>();
    const combined: HitJobItem[] = [];

    for (let i: number = 0; i < batches.length; i++) {
      const list: HitJobItem[] = batches[i];
      if (list.length > 0) {
        report.succeededSources.push(labels[i]);
        for (let j: number = 0; j < list.length; j++) {
          const item: HitJobItem = list[j];
          const key: string = item.kind + '::' + PublicFeedFetcher.normTitleKey(item.title);
          if (!seen.has(key)) {
            seen.add(key);
            item.matchedMajors = PublicFeedFetcher.matchJobMajors(item, cleanedMajors);
            combined.push(item);
          }
        }
      } else {
        report.failedCount++;
      }
    }

    combined.sort((a: HitJobItem, b: HitJobItem): number => {
      const ma: number = a.matchedMajors.length > 0 ? 1 : 0;
      const mb: number = b.matchedMajors.length > 0 ? 1 : 0;
      if (ma !== mb) {
        return mb - ma;
      }
      if (a.matchedMajors.length !== b.matchedMajors.length) {
        return b.matchedMajors.length - a.matchedMajors.length;
      }
      const da: string = a.eventDate.length > 0 ? a.eventDate : a.publishDate;
      const db: string = b.eventDate.length > 0 ? b.eventDate : b.publishDate;
      if (da !== db) {
        return db.localeCompare(da);
      }
      return (b.isDefense ? 1 : 0) - (a.isDefense ? 1 : 0);
    });

    report.items = combined;
    return report;
  }

  static matchJobMajors(item: HitJobItem, activeMajors: string[]): string[] {
    if (activeMajors.length === 0) {
      return [];
    }
    const hay: string = (
      item.title + ' ' +
      item.company + ' ' +
      item.industry + ' ' +
      item.orgType + ' ' +
      item.summary
    ).toLowerCase();

    const hits: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < activeMajors.length; i++) {
      const kw: string = activeMajors[i].trim();
      if (kw.length === 0) {
        continue;
      }
      const synonyms: string[] = PublicFeedFetcher.expandMajorSynonyms(kw);
      for (let s: number = 0; s < synonyms.length; s++) {
        if (hay.includes(synonyms[s].toLowerCase())) {
          if (!seen.has(kw)) {
            seen.add(kw);
            hits.push(kw);
          }
          break;
        }
      }
    }
    return hits;
  }

  /** 按嵌套深度完整提取指定 class 的 <div> 内容，避免正文内嵌表格/图片容器导致截断。 */
  private static extractBalancedDiv(html: string, classRe: RegExp): string {
    const openDivRe: RegExp = /<div\b[^>]*class=["']([^"']+)["'][^>]*>/gi;
    let m: RegExpExecArray | null = openDivRe.exec(html);
    while (m !== null) {
      if (classRe.test(m[1])) {
        const contentStart: number = m.index + m[0].length;
        const tagRe: RegExp = /<\/?div\b[^>]*>/gi;
        tagRe.lastIndex = contentStart;
        let depth: number = 1;
        let t: RegExpExecArray | null = tagRe.exec(html);
        while (t !== null) {
          if (t[0].startsWith('</')) {
            depth--;
            if (depth === 0) {
              const candidate: string = html.substring(contentStart, t.index).trim();
              if (candidate.length > 40) {
                return candidate;
              }
              break;
            }
          } else {
            depth++;
          }
          t = tagRe.exec(html);
        }
      }
      m = openDivRe.exec(html);
    }
    return '';
  }

  static expandMajorSynonyms(keyword: string): string[] {
    const k: string = keyword.trim().toLowerCase();
    if (k === '力学') {
      return ['力学', '固体力学', '流体力学', '工程力学', '有限元', '仿真', 'cae', '结构强度',
        '振动', '气动', '动力学', '航天', '航空', '飞行器', '火箭', '船舶', '兵器', '中航', '航天科工', '航天科技'];
    }
    if (k === '机械') {
      return ['机械', '机电', '智能制造', '装备制造', '精密', '机床', '机器人', '数控', '液压',
        '传动', '轴承', '车辆', '汽车', '工业工程', '自动化', '工艺', '结构工程师', '机械工程师'];
    }
    if (k === '航天') {
      return ['航天', '航空', '飞行器', '空间', '卫星', '火箭', '中航', '航发', '国防', '军工'];
    }
    if (k === '仿真' || k === 'cae') {
      return ['仿真', 'cae', '有限元', 'ansys', 'abaqus', 'fluent', 'cfd', '数值模拟', '力学'];
    }
    if (k === '科研院所') {
      return ['研究所', '研究院', '科研设计', '中国科学院', '中科院', '航天一院', '航天五院', '实验室', '设计院'];
    }
    return [keyword.trim()];
  }

  private static async fetchHitJobZpxx(keyword: string, masterOnly: boolean, pageSize: number): Promise<HitJobItem[]> {
    try {
      const payload: Record<string, Object> = {
        'zpxxmc': keyword,
        'dwmc': '', 'xz': '', 'dwxz': '', 'dwhy': '',
        'sheng': '', 'shi': '', 'qu': '', 'fbsj': '',
        'bkxlyq': '', 'ssxlyq': masterOnly ? '1' : '', 'bsxlyq': masterOnly ? '1' : '',
        'zplx': '', 'dwgm': '', 'sfcxcy': '', 'sfwbqqy': '', 'sfgzwssyq': '', 'sfgfdw': '',
        'lm1': '', 'lm2': '', 'lm3': '', 'lm4': '', 'lm5': '', 'lm6': '',
        'lx': 1, 'page': 1, 'pageSize': pageSize, 'take': pageSize, 'skip': 0
      };
      const body: string = 'info=' + encodeURIComponent(JSON.stringify(payload));
      const resp: HttpResp = await PublicFeedFetcher.httpPostForm(
        JOB_BASE + '/zhxy-xszyfzpt/zpxx/getZpxxList', body, 10000
      );
      if (resp.statusCode !== 200) {
        return [];
      }
      return PublicFeedFetcher.parseHitJobZpxxJson(resp.body);
    } catch (_) {
      return [];
    }
  }

  static parseHitJobZpxxJson(rawJson: string): HitJobItem[] {
    const out: HitJobItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      if (root['isSuccess'] !== true) {
        return out;
      }
      const mod: Record<string, Object> | undefined = root['module'] as Record<string, Object> | undefined;
      const data: Object | undefined = mod ? mod['data'] : undefined;
      if (!Array.isArray(data)) {
        return out;
      }
      const arr: Object[] = data as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.safeStr(r['zpxxmc'] ?? r['dwmc']);
        if (title.length === 0) {
          continue;
        }
        const item: HitJobItem = new HitJobItem();
        const rawId: string = PublicFeedFetcher.safeStr(r['zpxxid'] ?? r['id']);
        item.id = rawId.length > 0 ? 'zpxx_' + rawId : generateId('job');
        item.kind = 'recruit';
        item.title = title;
        item.company = PublicFeedFetcher.safeStr(r['dwmc']);
        item.orgType = PublicFeedFetcher.safeStr(r['dwxz']);
        item.industry = PublicFeedFetcher.safeStr(r['dwhy']);
        item.location = PublicFeedFetcher.safeStr(r['gzdd'] ?? r['shimc'] ?? r['shengmc']);
        item.publishDate = PublicFeedFetcher.safeStr(r['fbsj'] ?? r['zpksrq']).substring(0, 10);
        item.isDefense = PublicFeedFetcher.safeStr(r['sfgfdw']) === '1';
        item.isCentralSoe = PublicFeedFetcher.safeStr(r['sfgzwssyq']) === '1';
        item.isFortune500 = PublicFeedFetcher.safeStr(r['sfwbqqy']) === '1';
        item.url = rawId.length > 0
          ? JOB_BASE + '/zhxy-xszyfzpt/zpxx/zpxxxq?id=' + encodeURIComponent(rawId)
          : JOB_BASE + '/zhxy-xszyfzpt/zpxx?xxfl=0';
        item.sourceName = '哈工大就业网';
        const parts: string[] = [];
        if (item.company.length > 0 && item.company !== item.title) parts.push(item.company);
        if (item.orgType.length > 0) parts.push(item.orgType);
        if (item.industry.length > 0) parts.push(item.industry);
        if (item.location.length > 0) parts.push('地点：' + item.location);
        const endDate: string = PublicFeedFetcher.safeStr(r['zpjsrq']);
        if (endDate.length > 0) parts.push('截止：' + endDate);
        item.summary = parts.join(' · ');
        item.createdAt = Date.now() - i * 10;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  private static async fetchHitJobTalks(pageSize: number): Promise<HitJobItem[]> {
    try {
      const payload: Record<string, Object> = {
        'dwmc': '', 'dwxz': '', 'dwhy': '', 'kssj': '', 'jssj': '', 'jbxs': '',
        'zphcd': '', 'xq': '', 'zplx': '', 'dwgm': '', 'sfcxcy': '',
        'sfwbqqy': '', 'sfgzwssyq': '', 'sfgfdw': '',
        'lm1': '', 'lm2': '', 'lm3': '', 'lm4': '', 'lm5': '', 'lm6': '',
        'page': 1, 'pageSize': pageSize, 'take': pageSize, 'skip': 0
      };
      const body: string = 'info=' + encodeURIComponent(JSON.stringify(payload));
      const resp: HttpResp = await PublicFeedFetcher.httpPostForm(
        JOB_BASE + '/zhxy-xszyfzpt/zpxx/getZczpList', body, 10000
      );
      if (resp.statusCode !== 200) {
        return [];
      }
      return PublicFeedFetcher.parseHitJobTalksJson(resp.body);
    } catch (_) {
      return [];
    }
  }

  static parseHitJobTalksJson(rawJson: string): HitJobItem[] {
    const out: HitJobItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      if (root['isSuccess'] !== true) {
        return out;
      }
      const mod: Record<string, Object> | undefined = root['module'] as Record<string, Object> | undefined;
      const data: Object | undefined = mod ? mod['data'] : undefined;
      if (!Array.isArray(data)) {
        return out;
      }
      const arr: Object[] = data as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.safeStr(r['zczphmc'] ?? r['dwmc']);
        if (title.length === 0) {
          continue;
        }
        const item: HitJobItem = new HitJobItem();
        const rawId: string = PublicFeedFetcher.safeStr(r['zczphid'] ?? r['id']);
        item.id = rawId.length > 0 ? 'zczp_' + rawId : generateId('talk');
        item.kind = 'talk';
        item.title = title;
        item.company = PublicFeedFetcher.safeStr(r['dwmc']);
        item.orgType = PublicFeedFetcher.safeStr(r['dwxz']);
        item.industry = PublicFeedFetcher.safeStr(r['dwhy']);
        item.campus = PublicFeedFetcher.safeStr(r['xqmc']);
        item.venue = PublicFeedFetcher.safeStr(r['zphcd']);
        item.eventDate = PublicFeedFetcher.safeStr(r['zphrq']);
        item.eventTime = PublicFeedFetcher.safeStr(r['zphjtsj']);
        item.publishDate = PublicFeedFetcher.safeStr(r['fbsj']).substring(0, 10);
        item.location = item.venue.length > 0 ? item.venue : item.campus;
        item.isDefense = PublicFeedFetcher.safeStr(r['sfgfdw']) === '1';
        item.isCentralSoe = PublicFeedFetcher.safeStr(r['sfgzwssyq']) === '1';
        item.isFortune500 = PublicFeedFetcher.safeStr(r['sfwbqqy']) === '1';
        item.url = rawId.length > 0
          ? JOB_BASE + '/zhxy-xszyfzpt/zpxx/zczphxq?id=' + encodeURIComponent(rawId)
          : JOB_BASE + '/zhxy-xszyfzpt/zpxx?xxfl=3';
        item.sourceName = '哈工大专场宣讲';
        const parts: string[] = [];
        if (item.eventDate.length > 0) {
          parts.push('时间：' + item.eventDate + (item.eventTime.length > 0 ? ' ' + item.eventTime : ''));
        }
        if (item.venue.length > 0) parts.push('地点：' + item.venue);
        else if (item.campus.length > 0) parts.push('校区：' + item.campus);
        if (item.orgType.length > 0) parts.push(item.orgType);
        item.summary = parts.join(' · ');
        item.createdAt = Date.now() - i * 10;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  private static async fetchHitJobNotices(limit: number): Promise<HitJobItem[]> {
    try {
      const resp: HttpResp = await PublicFeedFetcher.httpPostForm(
        JOB_BASE + '/zhxy-xszyfzpt/listTzgg', 'pageNumber=1&pageSize=' + limit.toString(), 9000
      );
      if (resp.statusCode !== 200) {
        return [];
      }
      const out: HitJobItem[] = [];
      const root: Record<string, Object> = JSON.parse(resp.body) as Record<string, Object>;
      const mod: Object | undefined = root['module'];
      if (!Array.isArray(mod)) {
        return out;
      }
      const arr: Object[] = mod as Object[];
      for (let i: number = 0; i < arr.length && i < limit; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.safeStr(r['fbxxbt']);
        if (title.length === 0) {
          continue;
        }
        const item: HitJobItem = new HitJobItem();
        const rawId: string = PublicFeedFetcher.safeStr(r['id']);
        item.id = rawId.length > 0 ? 'tzgg_' + rawId : generateId('jnotice');
        item.kind = 'notice';
        item.title = title;
        item.company = '哈工大就业指导中心';
        item.orgType = '就业通知';
        item.publishDate = PublicFeedFetcher.safeStr(r['fbsj']).replace(/\//g, '-');
        const extUrl: string = PublicFeedFetcher.safeStr(r['tzurl']);
        item.url = extUrl.startsWith('http')
          ? extUrl
          : (rawId.length > 0 ? JOB_BASE + '/zhxy-xszyfzpt/tzgg/tzggxq?id=' + encodeURIComponent(rawId) : JOB_BASE + '/zhxy-xszyfzpt/tzgg');
        item.sourceName = '就业中心公告';
        item.summary = '发布日期：' + (item.publishDate.length > 0 ? item.publishDate : '近期');
        item.createdAt = Date.now() - i * 10;
        out.push(item);
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  private static async fetchTodayHitCareerNotices(): Promise<HitJobItem[]> {
    const out: HitJobItem[] = [];
    try {
      const resps: HttpResp[] = await Promise.all([
        PublicFeedFetcher.httpGet(TODAY_BASE + '/category/14', 8000),
        PublicFeedFetcher.httpGet(TODAY_BASE + '/category/13', 8000)
      ]);
      const cat14: GradNoticeItem[] = resps[0].statusCode === 200 ? GradNoticeService.parseTodayHit(resps[0].body) : [];
      const cat13: GradNoticeItem[] = resps[1].statusCode === 200 ? GradNoticeService.parseTodayHit(resps[1].body) : [];

      for (let i: number = 0; i < cat13.length && i < 10; i++) {
        const n: GradNoticeItem = cat13[i];
        const item: HitJobItem = new HitJobItem();
        item.id = 'today13_' + PublicFeedFetcher.hashStr(n.url);
        item.kind = 'recruit';
        item.title = n.title;
        item.company = n.source;
        item.orgType = '校内/研究所公开招聘';
        item.publishDate = n.date;
        item.url = n.url;
        item.sourceName = '今日哈工大 · 公开招聘';
        item.summary = n.source + (n.date.length > 0 ? ' · ' + n.date : '');
        out.push(item);
      }
      for (let i: number = 0; i < cat14.length && i < 8; i++) {
        const n: GradNoticeItem = cat14[i];
        const item: HitJobItem = new HitJobItem();
        item.id = 'today14_' + PublicFeedFetcher.hashStr(n.url);
        item.kind = 'notice';
        item.title = n.title;
        item.company = n.source;
        item.orgType = '就业实习动态';
        item.publishDate = n.date;
        item.url = n.url;
        item.sourceName = '今日哈工大 · 就业实习';
        item.summary = n.source + (n.date.length > 0 ? ' · ' + n.date : '');
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  // ==================== 哈工大官网解析器（今日哈工大 / 全部学院 WebPlus / RSS） ====================

  /** 智能识别通知类型并自动识别例行低优先水贴（心理站预约、帮扶认购、例行工会等） */
  static classifyOfficialNotice(title: string, def: PublicSourceDef): string {
    if (/(?:心理辅导站|二级心理|职涯辅导站|就业辅导站|预约安排|值班表|消费帮扶|脐橙|自愿认购|先进工会|优秀工会|工会积极分子|模范教职工小家|教代会.*预备会议|述职述廉大会|结对共建活动|党支部.*共建)/i.test(title)) {
      return 'routine';
    }
    if (/(?:封楼|封闭|正心楼|诚意楼|暖廊|停电|停水|停暖|施工|改造|停课|调课|放假通知|放假安排|寒假放假|暑假放假|校车|班车|考场|考研|初试|四六级|安全提示|温馨提示|教室.*占用|临时用于|作息.*调整)/i.test(title)) {
      return 'urgent';
    }
    if (/(?:奖学金|助学金|助研|助教|助管|津贴|评优|国家公派|CSC|基金|项目申报|课题|论坛|讲座|学术报告|大师讲坛|竞赛|大赛|出国|访学|博士后|春雁)/i.test(title)) {
      return 'award';
    }
    if (/(?:硕士|博士|研究生|硕博|培养方案|开题|中期检查|预答辩|答辩|盲审|学位|选课|成绩|补考|缓考|学籍|推免|复试|招生|导师|联培|工程博士|研院|考前提示)/i.test(title)) {
      return 'grad';
    }
    if (def.group === 'college' || def.defaultCategory === 'college') {
      return 'college';
    }
    if (def.group === 'grad') {
      return 'grad';
    }
    return 'campus';
  }

  private static heatForCategory(category: string): number {
    if (category === 'urgent') return 95;
    if (category === 'grad') return 88;
    if (category === 'award') return 84;
    if (category === 'college') return 80;
    if (category === 'routine') return 35;
    return 74;
  }

  /** 解析今日哈工大任意列表页（category / taxonomy / search 通用） */
  static parseTodayHitAnyPage(html: string, fallbackSource: string): GradNoticeItem[] {
    const standard: GradNoticeItem[] = GradNoticeService.parseTodayHit(html);
    if (standard.length > 0) {
      return standard;
    }
    // 兼容 search / taxonomy 页结构：提取 /article/YYYY/MM/DD/... 链接
    const out: GradNoticeItem[] = [];
    const seen: Set<string> = new Set<string>();
    const re: RegExp = /<a\b[^>]*href=["'](\/article\/[^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
    let m: RegExpExecArray | null = re.exec(html);
    while (m !== null && out.length < 24) {
      const href: string = m[1].trim();
      const title: string = PublicFeedFetcher.stripHtml(m[2]);
      m = re.exec(html);
      if (title.length < 4 || seen.has(href)) {
        continue;
      }
      seen.add(href);
      const item: GradNoticeItem = new GradNoticeItem();
      item.url = TODAY_BASE + href;
      item.title = title;
      item.source = fallbackSource;
      const dMatch: RegExpExecArray | null = /\/article\/(\d{4})\/(\d{2})\/(\d{2})\//.exec(href);
      item.date = dMatch !== null ? (dMatch[1] + '-' + dMatch[2] + '-' + dMatch[3]) : '';
      out.push(item);
    }
    return out;
  }

  /**
   * 通用哈工大 WebPlus 官方网站解析器（适配 32 个学院 + 后勤/研招网/图书馆/科研院/新闻网）。
   * 自动跳过图片空链接与过旧静态简介页，保留最新日期的真实通知并按日期降序排列。
   */
  static parseHitOfficialWebPlusHtml(html: string, def: PublicSourceDef, limit: number = 12): MarketIntelItem[] {
    const origin: string = PublicFeedFetcher.extractOrigin(def.url.length > 0 ? def.url : HIT_NEWS_BASE);
    const byUrl: Map<string, MarketIntelItem> = new Map<string, MarketIntelItem>();
    const aRe: RegExp = /<a\b([^>]*)href=["']([^"']*\/page\.htm[^"']*)["']([^>]*)>([\s\S]*?)<\/a>/gi;
    let m: RegExpExecArray | null = aRe.exec(html);
    const minYear: number = new Date().getFullYear() - 2;

    while (m !== null) {
      const attrs: string = m[1] + ' ' + m[3];
      const href: string = m[2].trim();
      const innerText: string = PublicFeedFetcher.stripHtml(m[4]);
      m = aRe.exec(html);

      const titleAttr: RegExpExecArray | null = /\btitle=["']([^"']+)["']/i.exec(attrs);
      let title: string = titleAttr !== null ? PublicFeedFetcher.decodeEntities(titleAttr[1]).trim() : innerText;
      // 某些后勤/学工网站 <a> 里同时包了标题和长正文摘要，截断过长文本
      if (title.length > 68) {
        const spaceSplit: number = title.indexOf(' ', 20);
        title = spaceSplit > 12 && spaceSplit <= 68 ? title.substring(0, spaceSplit) : title.substring(0, 66) + '…';
      }
      if (title.length < 6) {
        continue;
      }
      // 跳过纯栏目静态简介
      if (/^(?:学院简介|机构简介|基本情况|学科介绍|研究方向|联系我们|历史沿革|现任领导|师资队伍|我的图书馆)$/.test(title)) {
        continue;
      }

      const fullUrl: string = href.startsWith('http')
        ? href
        : (origin + (href.startsWith('/') ? href : '/' + href));

      let pubDate: string = '';
      const urlDate: RegExpExecArray | null = /\/(20\d{2})\/(\d{2})(\d{2})\//.exec(fullUrl);
      if (urlDate !== null) {
        const yr: number = parseInt(urlDate[1], 10);
        if (yr < minYear) {
          continue;
        }
        pubDate = urlDate[1] + '-' + urlDate[2] + '-' + urlDate[3];
      }

      const existing: MarketIntelItem | undefined = byUrl.get(fullUrl);
      if (existing !== undefined && existing.title.length >= title.length) {
        continue;
      }

      const category: string = PublicFeedFetcher.classifyOfficialNotice(title, def);
      const item: MarketIntelItem = new MarketIntelItem();
      item.id = def.id + '_' + PublicFeedFetcher.hashStr(fullUrl);
      item.channel = 'campus';
      item.category = category;
      item.title = title;
      item.sourceId = def.id;
      item.sourceName = def.name;
      item.sourceGroup = def.group;
      item.sourceUrl = fullUrl;
      item.publishedAt = pubDate.length > 0 ? pubDate : '最新';
      item.isRoutine = category === 'routine';
      item.heatScore = PublicFeedFetcher.heatForCategory(category);
      item.summary = def.name + (pubDate.length > 0 ? ' · 发布于 ' + pubDate : '') + '。点按可读取官方正文或 AI 划重点。';
      item.createdAt = Date.now() - byUrl.size * 50;
      byUrl.set(fullUrl, item);
    }

    const list: MarketIntelItem[] = [];
    byUrl.forEach((v: MarketIntelItem) => list.push(v));
    list.sort((a: MarketIntelItem, b: MarketIntelItem): number => {
      return PublicFeedFetcher.sortableDateKey(b.publishedAt)
        .localeCompare(PublicFeedFetcher.sortableDateKey(a.publishedAt));
    });
    return list.slice(0, limit);
  }

  private static noticesToOfficialItems(notices: GradNoticeItem[], def: PublicSourceDef): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    for (let i: number = 0; i < notices.length; i++) {
      const n: GradNoticeItem = notices[i];
      const category: string = PublicFeedFetcher.classifyOfficialNotice(n.title, def);
      const item: MarketIntelItem = new MarketIntelItem();
      item.id = def.id + '_' + PublicFeedFetcher.hashStr(n.url.length > 0 ? n.url : n.title);
      item.channel = 'campus';
      item.category = category;
      item.title = n.title;
      item.sourceId = def.id;
      item.sourceGroup = def.group;
      const issuer: string = n.source.length > 0 ? n.source : def.name;
      item.sourceName = issuer === def.name ? def.name : (def.group === 'core' ? issuer : def.name);
      item.sourceUrl = n.url;
      item.publishedAt = n.date.length > 0 ? n.date : '最新';
      item.isRoutine = category === 'routine';
      item.heatScore = PublicFeedFetcher.heatForCategory(category);
      item.summary = issuer + (n.date.length > 0 ? ' · 发布于 ' + n.date : '') +
        '。点按可读取官方正文或 AI 划重点。';
      item.createdAt = Date.now() - i * 100;
      out.push(item);
    }
    return out;
  }

  /** 保留标准 RSS 2.0 / Atom 1.0 解析器以兼容用户自定义 RSS 订阅源 */
  static parseRssOrAtomXml(xml: string, sourceName: string, defaultCategory: string,
    channel: string = 'campus', baseHeat: number = 74): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    const isAtom: boolean = xml.includes('<entry') && !xml.includes('<item>');
    const blockRe: RegExp = isAtom ? /<entry\b[^>]*>([\s\S]*?)<\/entry>/gi : /<item\b[^>]*>([\s\S]*?)<\/item>/gi;
    let m: RegExpExecArray | null = blockRe.exec(xml);
    while (m !== null && out.length < 12) {
      const block: string = m[1];
      m = blockRe.exec(xml);
      const title: string = PublicFeedFetcher.extractXmlTag(block, 'title');
      if (title.length < 3) {
        continue;
      }
      let link: string = PublicFeedFetcher.extractXmlTag(block, 'link');
      if (link.length === 0) {
        const hrefMatch: RegExpExecArray | null = /<link\b[^>]*href=["']([^"']+)["']/i.exec(block);
        if (hrefMatch !== null) {
          link = hrefMatch[1].trim();
        }
      }
      const desc: string = PublicFeedFetcher.stripHtml(
        PublicFeedFetcher.extractXmlTag(block, isAtom ? 'summary' : 'description') ||
        PublicFeedFetcher.extractXmlTag(block, 'content')
      );
      const pubDate: string = PublicFeedFetcher.extractXmlTag(block, isAtom ? 'updated' : 'pubDate');

      const item: MarketIntelItem = new MarketIntelItem();
      item.id = 'rss_' + PublicFeedFetcher.hashStr(link.length > 0 ? link : title);
      item.channel = channel;
      item.category = defaultCategory;
      item.title = title;
      item.summary = desc.length > 0 ? (desc.length > 120 ? desc.substring(0, 120) + '…' : desc) : sourceName + ' 自定义订阅更新。';
      item.sourceId = 'custom_rss';
      item.sourceName = sourceName;
      item.sourceGroup = 'custom';
      item.sourceUrl = link;
      item.publishedAt = pubDate.length > 0 ? pubDate.substring(0, 10) : '最新';
      item.heatScore = baseHeat;
      item.createdAt = Date.now() - out.length * 1000;
      out.push(item);
    }
    return out;
  }

  // ==================== HTTP 与文本工具 ====================

  private static async httpGet(url: string, timeoutMs: number): Promise<HttpResp> {
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('User-Agent', DESKTOP_UA);
    headers.set('Accept', 'application/json, application/xml, text/xml, text/html, */*');
    return PublicFeedFetcher.httpRequest(url, 'GET', headers, '', timeoutMs);
  }

  private static async httpPostForm(url: string, formBody: string, timeoutMs: number): Promise<HttpResp> {
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('User-Agent', DESKTOP_UA);
    headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    headers.set('Accept', 'application/json, text/plain, */*');
    return PublicFeedFetcher.httpRequest(url, 'POST', headers, formBody, timeoutMs);
  }

  private static async httpRequest(url: string, method: string, headers: Map<string, string>,
    body: string, timeoutMs: number): Promise<HttpResp> {
    const out: HttpResp = { statusCode: 0, body: '' };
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
      headers.forEach((v: string, k: string) => {
        reqHeaders[k] = v;
      });
      const req: rcp.Request = new rcp.Request(url, method, reqHeaders, body.length > 0 ? body : undefined);
      const resp: rcp.Response = await session.fetch(req);
      out.statusCode = resp.statusCode;
      out.body = resp.toString() ?? '';
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'official feed fetch failed host=%{public}s code=%{public}d',
        PublicFeedFetcher.extractHost(url), be?.code ?? -1);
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

  private static sortableDateKey(publishedAt: string): string {
    const m: RegExpExecArray | null = /(20\d{2})-(\d{1,2})-(\d{1,2})/.exec(publishedAt);
    if (m !== null) {
      const mm: string = m[2].length === 1 ? '0' + m[2] : m[2];
      const dd: string = m[3].length === 1 ? '0' + m[3] : m[3];
      return m[1] + '-' + mm + '-' + dd;
    }
    return '0000-00-00';
  }

  private static extractOrigin(url: string): string {
    const m: RegExpExecArray | null = /^(https?:\/\/[^/]+)/i.exec(url);
    return m !== null ? m[1] : HIT_NEWS_BASE;
  }

  private static extractXmlTag(block: string, tag: string): string {
    const re: RegExp = new RegExp('<' + tag + '\\b[^>]*>([\\s\\S]*?)<\\/' + tag + '>', 'i');
    const m: RegExpExecArray | null = re.exec(block);
    if (m === null) {
      return '';
    }
    let val: string = m[1].trim();
    const cdata: RegExpExecArray | null = /^<!\[CDATA\[([\s\S]*?)\]\]>$/.exec(val);
    if (cdata !== null) {
      val = cdata[1].trim();
    }
    return PublicFeedFetcher.decodeEntities(val).replace(/\s+/g, ' ').trim();
  }

  static stripHtml(raw: string): string {
    return PublicFeedFetcher.decodeEntities(raw.replace(/<[^>]+>/g, ''))
      .replace(/\s+/g, ' ')
      .trim();
  }

  static decodeEntities(raw: string): string {
    return raw
      .replace(/&nbsp;/gi, ' ')
      .replace(/&amp;/gi, '&')
      .replace(/&lt;/gi, '<')
      .replace(/&gt;/gi, '>')
      .replace(/&quot;/gi, '"')
      .replace(/&#39;/gi, '\'')
      .replace(/&apos;/gi, '\'');
  }

  private static normTitleKey(title: string): string {
    return title.replace(/[\s\p{P}]/gu, '').toLowerCase().substring(0, 36);
  }

  private static extractHost(url: string): string {
    const m: RegExpExecArray | null = /^https?:\/\/([^/]+)/i.exec(url);
    return m !== null ? m[1] : url.substring(0, 24);
  }

  private static hashStr(s: string): string {
    let h: number = 0;
    for (let i: number = 0; i < s.length; i++) {
      h = ((h << 5) - h + s.charCodeAt(i)) | 0;
    }
    return Math.abs(h).toString(36);
  }

  private static safeStr(v: Object | undefined): string {
    if (v === undefined || v === null) {
      return '';
    }
    return String(v).trim();
  }
}
