/**
 * PublicFeedFetcher.ets — 多公开源实时抓取引擎（三专栏共用）。
 *
 * 全部采用免登录公开网页、官方公开 JSON 接口与标准 RSS/Atom 订阅源：
 *  1. 专栏「AI 实时信息」：校内公开网（今日哈工大/研究生院/哈工大新闻网）+ 校外实时热榜（B站/百度/头条/澎湃/知乎日报）+ 科技社区 RSS + 自定义 RSS；
 *  2. 专栏「哈工大就业」：哈工大就业网（job.hit.edu.cn 招聘信息/专场宣讲/就业公告）+ 今日哈工大就业实习与公开招聘栏目，默认适配力学/机械研究生；
 *  3. 专栏「校园吃瓜」：公开社区（B站公开检索/CSDN/稀土掘金）中关于哈工大吐槽、导师避雷、生活动态、实习体验与异地研究院/联培动态的实时汇总（仅供参考）。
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
  PublicSourceDef
} from '../../common/model/MarketModels';
import { GradNoticeService } from '../campus/GradNoticeService';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradPublicFeed';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
const JOB_BASE: string = 'https://job.hit.edu.cn';
const TODAY_BASE: string = 'https://today.hit.edu.cn';
const HIT_NEWS_BASE: string = 'https://news.hit.edu.cn';

export class RealtimeFetchReport {
  items: MarketIntelItem[] = [];
  succeededSources: string[] = [];
  failedCount: number = 0;
}

export class JobFetchReport {
  items: HitJobItem[] = [];
  succeededSources: string[] = [];
  failedCount: number = 0;
}

interface HttpResp {
  statusCode: number;
  body: string;
}

export class PublicFeedFetcher {
  // ==================== 专栏 1：AI 实时信息（多公开源并发抓取） ====================

  static async fetchRealtimePublicSources(config: MarketAiConfig): Promise<RealtimeFetchReport> {
    const report: RealtimeFetchReport = new RealtimeFetchReport();
    const tasks: Promise<MarketIntelItem[]>[] = [];
    const labels: string[] = [];

    for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
      const def: PublicSourceDef = BUILTIN_PUBLIC_SOURCES[i];
      if (!config.isSourceEnabled(def.id)) {
        continue;
      }
      labels.push(def.name);
      tasks.push(PublicFeedFetcher.fetchSingleBuiltinSource(def));
    }

    // 附加用户自定义公开 RSS/Atom 链接
    for (let i: number = 0; i < config.customRssUrls.length; i++) {
      const customUrl: string = config.customRssUrls[i].trim();
      if (customUrl.startsWith('http://') || customUrl.startsWith('https://')) {
        const host: string = PublicFeedFetcher.extractHost(customUrl);
        labels.push('自定义源 · ' + host);
        tasks.push(PublicFeedFetcher.fetchCustomRss(customUrl, host));
      }
    }

    if (tasks.length === 0) {
      return report;
    }

    const batches: MarketIntelItem[][] = await Promise.all(tasks);
    const seen: Set<string> = new Set<string>();
    const all: MarketIntelItem[] = [];

    for (let i: number = 0; i < batches.length; i++) {
      const list: MarketIntelItem[] = batches[i];
      if (list.length > 0) {
        report.succeededSources.push(labels[i]);
        for (let j: number = 0; j < list.length; j++) {
          const it: MarketIntelItem = list[j];
          const key: string = PublicFeedFetcher.normTitleKey(it.title);
          if (key.length > 0 && !seen.has(key)) {
            seen.add(key);
            all.push(it);
          }
        }
      } else {
        report.failedCount++;
      }
    }

    // 校内优先 + 热度/新鲜度混排
    all.sort((a: MarketIntelItem, b: MarketIntelItem): number => {
      if (a.heatScore !== b.heatScore) {
        return b.heatScore - a.heatScore;
      }
      return b.createdAt - a.createdAt;
    });
    report.items = all;
    return report;
  }

  private static async fetchSingleBuiltinSource(def: PublicSourceDef): Promise<MarketIntelItem[]> {
    try {
      if (def.id === 'today_hit_notice') {
        const notices: GradNoticeItem[] = await GradNoticeService.fetchTodayHitNotices(0);
        return PublicFeedFetcher.noticesToIntelItems(notices.slice(0, 12), '今日哈工大', 'campus', 86);
      }
      if (def.id === 'today_hit_news') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          return [];
        }
        const parsed: GradNoticeItem[] = GradNoticeService.parseTodayHit(resp.body);
        return PublicFeedFetcher.noticesToIntelItems(parsed.slice(0, 10), '今日哈工大快讯', 'campus', 82);
      }
      if (def.id === 'hitgs_notice') {
        const notices: GradNoticeItem[] = await GradNoticeService.fetchGraduateSchoolNotices();
        return PublicFeedFetcher.noticesToIntelItems(notices.slice(0, 10), '哈工大研究生院', 'campus', 90);
      }
      if (def.id === 'hit_news') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          return [];
        }
        return PublicFeedFetcher.parseHitNewsHtml(resp.body).slice(0, 8);
      }
      if (def.id === 'bilibili_hot') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        return resp.statusCode === 200 ? PublicFeedFetcher.parseBilibiliPopular(resp.body).slice(0, 10) : [];
      }
      if (def.id === 'baidu_hot') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        return resp.statusCode === 200 ? PublicFeedFetcher.parseBaiduHot(resp.body).slice(0, 10) : [];
      }
      if (def.id === 'toutiao_hot') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        return resp.statusCode === 200 ? PublicFeedFetcher.parseToutiaoHot(resp.body).slice(0, 10) : [];
      }
      if (def.id === 'thepaper_hot') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        return resp.statusCode === 200 ? PublicFeedFetcher.parseThePaperHot(resp.body).slice(0, 8) : [];
      }
      if (def.id === 'zhihu_daily') {
        const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
        return resp.statusCode === 200 ? PublicFeedFetcher.parseZhihuDaily(resp.body).slice(0, 8) : [];
      }
      // 默认按标准 RSS / Atom 解析
      const resp: HttpResp = await PublicFeedFetcher.httpGet(def.url, 8000);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return [];
      }
      return PublicFeedFetcher.parseRssOrAtomXml(resp.body, def.name, def.defaultCategory, 'realtime', 74).slice(0, 8);
    } catch (_) {
      return [];
    }
  }

  private static async fetchCustomRss(url: string, label: string): Promise<MarketIntelItem[]> {
    try {
      const resp: HttpResp = await PublicFeedFetcher.httpGet(url, 8000);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return [];
      }
      return PublicFeedFetcher.parseRssOrAtomXml(resp.body, label, 'other', 'realtime', 76).slice(0, 10);
    } catch (_) {
      return [];
    }
  }

  // ==================== 专栏 2：哈工大研究生就业专栏（默认力学/机械） ====================

  static async fetchHitGraduateJobs(majorKeywords: string[], masterOnly: boolean): Promise<JobFetchReport> {
    const report: JobFetchReport = new JobFetchReport();
    const cleanedMajors: string[] = [];
    for (let i: number = 0; i < majorKeywords.length; i++) {
      const kw: string = majorKeywords[i].trim();
      if (kw.length > 0) {
        cleanedMajors.push(kw);
      }
    }

    // 并行拉取：最新招聘全集（支持硕博优先） + 最多 4 个专业定向搜索 + 专场宣讲会 + 就业公告 + 今日哈工大就业/招聘栏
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

    // 专业命中优先，其次国防重点/宣讲会，再按发布日期降序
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

  /** 智能专业匹配：精确匹配用户关键词 + 力学/机械/航天等领域关联词识别 */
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
        'dwmc': '',
        'xz': '',
        'dwxz': '',
        'dwhy': '',
        'sheng': '',
        'shi': '',
        'qu': '',
        'fbsj': '',
        'bkxlyq': '',
        'ssxlyq': masterOnly ? '1' : '',
        'bsxlyq': '',
        'zplx': '',
        'dwgm': '',
        'sfcxcy': '',
        'sfwbqqy': '',
        'sfgzwssyq': '',
        'sfgfdw': '',
        'lm1': '',
        'lm2': '',
        'lm3': '',
        'lm4': '',
        'lm5': '',
        'lm6': '',
        'lx': 1,
        'page': 1,
        'pageSize': pageSize,
        'take': pageSize,
        'skip': 0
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

  // ==================== 专栏 3：校园吃瓜（哈工大吐槽/导师/舆情/实习避雷/研究院与联培） ====================

  static async fetchHitCampusGossip(customTopic: string = ''): Promise<RealtimeFetchReport> {
    const report: RealtimeFetchReport = new RealtimeFetchReport();
    const extra: string = customTopic.trim();

    // 分两批礼貌请求，避免 B 站公开搜索触发短时限流
    const biliQueries: string[] = extra.length > 0
      ? [
          '哈工大 ' + extra,
          '哈尔滨工业大学 ' + extra
        ]
      : [
          '哈工大 研究院 联培',
          '哈工大 吐槽 避雷',
          '哈工大 导师 研究生',
          '哈工大 实习 体验'
        ];

    const csdnQuery: string = extra.length > 0 ? ('哈工大 ' + extra) : '哈工大 联培 避雷';
    const juejinQuery: string = extra.length > 0 ? ('哈工大 ' + extra) : '哈工大 实习';

    const batch1: MarketIntelItem[][] = await Promise.all([
      PublicFeedFetcher.fetchBilibiliSearch(biliQueries[0], 'B站社区'),
      biliQueries.length > 1 ? PublicFeedFetcher.fetchBilibiliSearch(biliQueries[1], 'B站社区') : Promise.resolve([]),
      PublicFeedFetcher.fetchCsdnSearch(csdnQuery),
      PublicFeedFetcher.fetchJuejinSearch(juejinQuery)
    ]);

    const batch2: MarketIntelItem[][] = biliQueries.length > 2
      ? await Promise.all([
          PublicFeedFetcher.fetchBilibiliSearch(biliQueries[2], 'B站社区'),
          biliQueries.length > 3 ? PublicFeedFetcher.fetchBilibiliSearch(biliQueries[3], 'B站社区') : Promise.resolve([]),
          PublicFeedFetcher.fetchCsdnSearch('哈工大 导师 体验')
        ])
      : [];

    const allBatches: MarketIntelItem[][] = batch1.concat(batch2);
    const seen: Set<string> = new Set<string>();
    const merged: MarketIntelItem[] = [];

    for (let i: number = 0; i < allBatches.length; i++) {
      const list: MarketIntelItem[] = allBatches[i];
      if (list.length > 0) {
        const src: string = list[0].sourceName;
        if (!report.succeededSources.includes(src)) {
          report.succeededSources.push(src);
        }
        for (let j: number = 0; j < list.length; j++) {
          const it: MarketIntelItem = list[j];
          const key: string = PublicFeedFetcher.normTitleKey(it.title);
          if (key.length > 0 && !seen.has(key)) {
            seen.add(key);
            merged.push(it);
          }
        }
      } else {
        report.failedCount++;
      }
    }

    merged.sort((a: MarketIntelItem, b: MarketIntelItem): number => b.createdAt - a.createdAt);
    report.items = merged;
    return report;
  }

  static classifyHitGossipCategory(text: string): string {
    const s: string = text.toLowerCase();
    if (s.includes('联培') || s.includes('研究院') || s.includes('郑州') || s.includes('重庆') ||
      s.includes('苏州') || s.includes('青岛') || s.includes('基地') || s.includes('卓工')) {
      return 'lianpei';
    }
    if (s.includes('导师') || s.includes('选导') || s.includes('课题组') || s.includes('延毕') ||
      s.includes('实验室') || s.includes('老师') || s.includes('组会')) {
      return 'mentor';
    }
    if (s.includes('避雷') || s.includes('实习') || s.includes('秋招') || s.includes('春招') ||
      s.includes('劝退') || s.includes('坑') || s.includes('薪资') || s.includes('offer')) {
      return 'avoid';
    }
    if (s.includes('食堂') || s.includes('宿舍') || s.includes('快递') || s.includes('二手') ||
      s.includes('租房') || s.includes('生活') || s.includes('澡堂')) {
      return 'trade';
    }
    return 'gossip';
  }

  static isHitRelatedText(text: string): boolean {
    const s: string = text.toLowerCase();
    return s.includes('哈工大') || s.includes('哈尔滨工业大学') || s.includes('工大') ||
      s.includes('hit') || s.includes('一校区') || s.includes('二校区') || s.includes('科学园');
  }

  private static async fetchBilibiliSearch(keyword: string, sourceLabel: string): Promise<MarketIntelItem[]> {
    try {
      const url: string = 'https://api.bilibili.com/x/web-interface/search/type?search_type=video&order=pubdate&page_size=10&keyword=' +
        encodeURIComponent(keyword);
      const headers: Map<string, string> = new Map<string, string>();
      headers.set('User-Agent', DESKTOP_UA);
      headers.set('Referer', 'https://search.bilibili.com/');
      const resp: HttpResp = await PublicFeedFetcher.httpGetWithHeaders(url, headers, 8000);
      if (resp.statusCode !== 200) {
        return [];
      }
      return PublicFeedFetcher.parseBilibiliSearchJson(resp.body, sourceLabel);
    } catch (_) {
      return [];
    }
  }

  static parseBilibiliSearchJson(rawJson: string, sourceLabel: string = 'B站社区'): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      if (Number(root['code'] ?? -1) !== 0) {
        return out;
      }
      const data: Record<string, Object> | undefined = root['data'] as Record<string, Object> | undefined;
      const list: Object | undefined = data ? data['result'] : undefined;
      if (!Array.isArray(list)) {
        return out;
      }
      const arr: Object[] = list as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.stripHtml(PublicFeedFetcher.safeStr(r['title']));
        const desc: string = PublicFeedFetcher.stripHtml(PublicFeedFetcher.safeStr(r['description']));
        const tagStr: string = PublicFeedFetcher.safeStr(r['tag']);
        const combined: string = title + ' ' + desc + ' ' + tagStr;
        if (title.length < 4 || !PublicFeedFetcher.isHitRelatedText(combined)) {
          continue;
        }
        const bvid: string = PublicFeedFetcher.safeStr(r['bvid']);
        const author: string = PublicFeedFetcher.safeStr(r['author']);
        const pubSec: number = Number(r['pubdate'] ?? 0);
        const playCount: number = Number(r['play'] ?? 0);
        const item: MarketIntelItem = new MarketIntelItem();
        item.id = bvid.length > 0 ? 'bili_' + bvid : generateId('gossip');
        item.channel = 'gossip';
        item.category = PublicFeedFetcher.classifyHitGossipCategory(combined);
        item.title = title;
        item.summary = desc.length > 8 ? desc.substring(0, 140) : ('UP主「' + author + '」发布的哈工大相关动态与体验分享。');
        const hl: string[] = [];
        if (author.length > 0) hl.push('UP: ' + author);
        if (playCount > 0) hl.push('播放 ' + PublicFeedFetcher.formatCount(playCount));
        item.highlights = hl;
        item.tags = tagStr.length > 0 ? tagStr.split(',').slice(0, 3) : ['哈工大'];
        item.sourceName = sourceLabel;
        item.sourceUrl = bvid.length > 0 ? 'https://www.bilibili.com/video/' + bvid : 'https://search.bilibili.com/';
        item.createdAt = pubSec > 0 ? pubSec * 1000 : Date.now() - i * 1000;
        item.publishedAt = pubSec > 0 ? PublicFeedFetcher.formatDateMs(pubSec * 1000) : '近期';
        item.heatScore = playCount >= 10000 ? 88 : (playCount >= 2000 ? 78 : 68);
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  private static async fetchCsdnSearch(keyword: string): Promise<MarketIntelItem[]> {
    try {
      const url: string = 'https://so.csdn.net/api/v3/search?q=' + encodeURIComponent(keyword) + '&t=blog&p=1';
      const resp: HttpResp = await PublicFeedFetcher.httpGet(url, 8000);
      if (resp.statusCode !== 200) {
        return [];
      }
      return PublicFeedFetcher.parseCsdnSearchJson(resp.body);
    } catch (_) {
      return [];
    }
  }

  static parseCsdnSearchJson(rawJson: string): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const list: Object | undefined = root['result_vos'];
      if (!Array.isArray(list)) {
        return out;
      }
      const arr: Object[] = list as Object[];
      for (let i: number = 0; i < arr.length && out.length < 8; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.stripHtml(PublicFeedFetcher.safeStr(r['title']));
        const desc: string = PublicFeedFetcher.stripHtml(PublicFeedFetcher.safeStr(r['description'] ?? r['body']));
        const combined: string = title + ' ' + desc;
        if (title.length < 4 || !PublicFeedFetcher.isHitRelatedText(combined)) {
          continue;
        }
        const item: MarketIntelItem = new MarketIntelItem();
        const url: string = PublicFeedFetcher.safeStr(r['url']);
        item.id = 'csdn_' + PublicFeedFetcher.hashStr(url.length > 0 ? url : title);
        item.channel = 'gossip';
        item.category = PublicFeedFetcher.classifyHitGossipCategory(combined);
        item.title = title;
        item.summary = desc.length > 6 ? desc.substring(0, 150) : title;
        const author: string = PublicFeedFetcher.safeStr(r['nickname']);
        item.highlights = author.length > 0 ? ['作者: ' + author] : [];
        item.tags = ['博客经验'];
        item.sourceName = 'CSDN 社区';
        item.sourceUrl = url;
        const dateStr: string = PublicFeedFetcher.safeStr(r['create_time_str']);
        item.publishedAt = dateStr.length > 0 ? dateStr : '近期';
        const parsedMs: number = Date.parse(dateStr);
        item.createdAt = isNaN(parsedMs) ? Date.now() - i * 1000 : parsedMs;
        item.heatScore = 72;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  private static async fetchJuejinSearch(keyword: string): Promise<MarketIntelItem[]> {
    try {
      const payload: Record<string, Object> = {
        'key_word': keyword,
        'id_type': 2,
        'cursor': '0',
        'limit': 12,
        'search_type': 0,
        'sort_type': 2,
        'version': 1
      };
      const resp: HttpResp = await PublicFeedFetcher.httpPostJson(
        'https://api.juejin.cn/search_api/v1/search', JSON.stringify(payload), 8000
      );
      if (resp.statusCode !== 200) {
        return [];
      }
      return PublicFeedFetcher.parseJuejinSearchJson(resp.body);
    } catch (_) {
      return [];
    }
  }

  static parseJuejinSearchJson(rawJson: string): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const list: Object | undefined = root['data'];
      if (!Array.isArray(list)) {
        return out;
      }
      const arr: Object[] = list as Object[];
      for (let i: number = 0; i < arr.length && out.length < 6; i++) {
        const entry: Record<string, Object> = arr[i] as Record<string, Object>;
        const model: Record<string, Object> | undefined = entry['result_model'] as Record<string, Object> | undefined;
        const info: Record<string, Object> | undefined = model
          ? (model['article_info'] as Record<string, Object> | undefined)
          : undefined;
        if (info === undefined || info === null) {
          continue;
        }
        const title: string = PublicFeedFetcher.stripHtml(PublicFeedFetcher.safeStr(info['title']));
        const brief: string = PublicFeedFetcher.stripHtml(PublicFeedFetcher.safeStr(info['brief_content']));
        const combined: string = title + ' ' + brief;
        if (title.length < 4 || !PublicFeedFetcher.isHitRelatedText(combined)) {
          continue;
        }
        const artId: string = PublicFeedFetcher.safeStr(info['article_id']);
        const ctimeSec: number = Number(info['ctime'] ?? 0);
        const item: MarketIntelItem = new MarketIntelItem();
        item.id = artId.length > 0 ? 'juejin_' + artId : generateId('jj');
        item.channel = 'gossip';
        item.category = PublicFeedFetcher.classifyHitGossipCategory(combined);
        item.title = title;
        item.summary = brief.length > 6 ? brief.substring(0, 150) : title;
        item.tags = ['稀土掘金'];
        item.sourceName = '稀土掘金';
        item.sourceUrl = artId.length > 0 ? 'https://juejin.cn/post/' + artId : 'https://juejin.cn/';
        item.createdAt = ctimeSec > 0 ? ctimeSec * 1000 : Date.now() - i * 1000;
        item.publishedAt = ctimeSec > 0 ? PublicFeedFetcher.formatDateMs(ctimeSec * 1000) : '近期';
        item.heatScore = 70;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  // ==================== 通用解析器：RSS / Atom / 热榜 JSON / 校内 HTML ====================

  static parseRssOrAtomXml(xml: string, sourceName: string, defaultCategory: string,
    channel: string = 'realtime', baseHeat: number = 72): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    if (xml.trim().length === 0) {
      return out;
    }
    const isAtom: boolean = /<entry\b/i.test(xml) && !/<item\b/i.test(xml);
    const blockRe: RegExp = isAtom ? /<entry\b[^>]*>([\s\S]*?)<\/entry>/gi : /<item\b[^>]*>([\s\S]*?)<\/item>/gi;
    let m: RegExpExecArray | null = blockRe.exec(xml);
    let idx: number = 0;
    while (m !== null && idx < 16) {
      const block: string = m[1];
      m = blockRe.exec(xml);
      const title: string = PublicFeedFetcher.extractXmlTag(block, 'title');
      if (title.length < 3) {
        continue;
      }
      let link: string = PublicFeedFetcher.extractXmlTag(block, 'link');
      if (link.length === 0) {
        const hrefMatch: RegExpExecArray | null = /<link\b[^>]*href=["']([^"']+)["'][^>]*\/?>/i.exec(block);
        if (hrefMatch !== null) {
          link = PublicFeedFetcher.decodeEntities(hrefMatch[1].trim());
        }
      }
      const descRaw: string = PublicFeedFetcher.extractXmlTag(block, 'description') ||
        PublicFeedFetcher.extractXmlTag(block, 'summary') ||
        PublicFeedFetcher.extractXmlTag(block, 'content');
      const summary: string = PublicFeedFetcher.stripHtml(descRaw).substring(0, 140);
      const pubRaw: string = PublicFeedFetcher.extractXmlTag(block, 'pubDate') ||
        PublicFeedFetcher.extractXmlTag(block, 'published') ||
        PublicFeedFetcher.extractXmlTag(block, 'updated');

      const item: MarketIntelItem = new MarketIntelItem();
      item.id = 'rss_' + PublicFeedFetcher.hashStr(sourceName + '::' + (link.length > 0 ? link : title));
      item.channel = channel;
      item.category = defaultCategory;
      item.title = title;
      item.summary = summary.length > 6 ? summary : ('来自 ' + sourceName + ' 的最新公开更新。');
      item.sourceName = sourceName;
      item.sourceUrl = link;
      const ms: number = Date.parse(pubRaw);
      item.createdAt = !isNaN(ms) && ms > 0 ? ms : Date.now() - idx * 60000;
      item.publishedAt = !isNaN(ms) && ms > 0 ? PublicFeedFetcher.formatDateMs(ms) : '最新';
      item.heatScore = Math.max(55, baseHeat - idx);
      out.push(item);
      idx++;
    }
    return out;
  }

  static parseBilibiliPopular(rawJson: string): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const data: Record<string, Object> | undefined = root['data'] as Record<string, Object> | undefined;
      const list: Object | undefined = data ? data['list'] : undefined;
      if (!Array.isArray(list)) {
        return out;
      }
      const arr: Object[] = list as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.safeStr(r['title']);
        if (title.length === 0) continue;
        const bvid: string = PublicFeedFetcher.safeStr(r['bvid']);
        const owner: Record<string, Object> | undefined = r['owner'] as Record<string, Object> | undefined;
        const upName: string = owner ? PublicFeedFetcher.safeStr(owner['name']) : '';
        const desc: string = PublicFeedFetcher.safeStr(r['desc']);
        const item: MarketIntelItem = new MarketIntelItem();
        item.id = bvid.length > 0 ? 'bpop_' + bvid : generateId('bpop');
        item.channel = 'realtime';
        item.category = 'hot';
        item.title = title;
        item.summary = desc.length > 6 ? desc.substring(0, 120) : ('B站热门榜 · UP主：' + upName);
        item.highlights = upName.length > 0 ? ['UP: ' + upName] : [];
        item.sourceName = 'B站热门榜';
        item.sourceUrl = bvid.length > 0 ? 'https://www.bilibili.com/video/' + bvid : 'https://www.bilibili.com/v/popular/all';
        item.publishedAt = '实时热门';
        item.heatScore = Math.max(70, 92 - i * 2);
        item.createdAt = Date.now() - i * 1000;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  static parseBaiduHot(rawJson: string): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const data: Record<string, Object> | undefined = root['data'] as Record<string, Object> | undefined;
      const cards: Object | undefined = data ? data['cards'] : undefined;
      if (!Array.isArray(cards) || (cards as Object[]).length === 0) return out;
      const firstCard: Record<string, Object> = (cards as Object[])[0] as Record<string, Object>;
      const contentArr: Object | undefined = firstCard['content'];
      if (!Array.isArray(contentArr) || (contentArr as Object[]).length === 0) return out;
      const innerObj: Record<string, Object> = (contentArr as Object[])[0] as Record<string, Object>;
      const list: Object | undefined = innerObj['content'];
      if (!Array.isArray(list)) return out;
      const arr: Object[] = list as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const word: string = PublicFeedFetcher.safeStr(r['word']);
        if (word.length === 0) continue;
        const desc: string = PublicFeedFetcher.safeStr(r['desc']);
        const item: MarketIntelItem = new MarketIntelItem();
        item.id = 'bdhot_' + PublicFeedFetcher.hashStr(word);
        item.channel = 'realtime';
        item.category = 'hot';
        item.title = word;
        item.summary = desc.length > 4 ? desc.substring(0, 120) : '百度实时热搜榜单话题。';
        item.sourceName = '百度实时热搜';
        item.sourceUrl = PublicFeedFetcher.safeStr(r['appUrl'] ?? r['url']);
        item.publishedAt = '实时热搜 #' + (i + 1).toString();
        item.heatScore = Math.max(72, 95 - i * 2);
        item.createdAt = Date.now() - i * 1000;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  static parseToutiaoHot(rawJson: string): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const list: Object | undefined = root['data'];
      if (!Array.isArray(list)) return out;
      const arr: Object[] = list as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.safeStr(r['Title']);
        if (title.length === 0) continue;
        const item: MarketIntelItem = new MarketIntelItem();
        item.id = 'tthot_' + PublicFeedFetcher.safeStr(r['ClusterId'] ?? PublicFeedFetcher.hashStr(title));
        item.channel = 'realtime';
        item.category = 'hot';
        item.title = title;
        item.summary = '今日头条实时热榜话题。';
        const hotVal: string = PublicFeedFetcher.safeStr(r['HotValue']);
        if (hotVal.length > 0) {
          item.highlights = ['热度 ' + PublicFeedFetcher.formatCount(Number(hotVal))];
        }
        item.sourceName = '今日头条热榜';
        item.sourceUrl = PublicFeedFetcher.safeStr(r['Url']);
        item.publishedAt = '热榜 #' + (i + 1).toString();
        item.heatScore = Math.max(70, 94 - i * 2);
        item.createdAt = Date.now() - i * 1000;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  static parseThePaperHot(rawJson: string): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const data: Record<string, Object> | undefined = root['data'] as Record<string, Object> | undefined;
      const list: Object | undefined = data ? data['hotNews'] : undefined;
      if (!Array.isArray(list)) return out;
      const arr: Object[] = list as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.safeStr(r['name']);
        if (title.length === 0) continue;
        const contId: string = PublicFeedFetcher.safeStr(r['contId']);
        const item: MarketIntelItem = new MarketIntelItem();
        item.id = 'paper_' + (contId.length > 0 ? contId : PublicFeedFetcher.hashStr(title));
        item.channel = 'realtime';
        item.category = 'hot';
        item.title = title;
        item.summary = '澎湃新闻实时热榜资讯。';
        item.sourceName = '澎湃热榜';
        item.sourceUrl = contId.length > 0 ? 'https://www.thepaper.cn/newsDetail_forward_' + contId : 'https://www.thepaper.cn/';
        item.publishedAt = PublicFeedFetcher.safeStr(r['pubTime'] ?? '近期');
        item.heatScore = Math.max(68, 88 - i * 2);
        item.createdAt = Date.now() - i * 1000;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  static parseZhihuDaily(rawJson: string): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const list: Object | undefined = root['stories'];
      if (!Array.isArray(list)) return out;
      const arr: Object[] = list as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const r: Record<string, Object> = arr[i] as Record<string, Object>;
        const title: string = PublicFeedFetcher.safeStr(r['title']);
        if (title.length === 0) continue;
        const item: MarketIntelItem = new MarketIntelItem();
        item.id = 'zhd_' + PublicFeedFetcher.safeStr(r['id'] ?? PublicFeedFetcher.hashStr(title));
        item.channel = 'realtime';
        item.category = 'hot';
        item.title = title;
        const hint: string = PublicFeedFetcher.safeStr(r['hint']);
        item.summary = hint.length > 0 ? hint : '知乎日报精选问答。';
        item.sourceName = '知乎日报';
        item.sourceUrl = PublicFeedFetcher.safeStr(r['url']);
        item.publishedAt = '今日精选';
        item.heatScore = 76;
        item.createdAt = Date.now() - i * 1000;
        out.push(item);
      }
    } catch (_) {
    }
    return out;
  }

  private static parseHitNewsHtml(html: string): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    const seen: Set<string> = new Set<string>();
    const aRe: RegExp = /<a\b[^>]*href=["']([^"']+\/page\.htm[^"']*)["'][^>]*>([\s\S]*?)<\/a>/gi;
    let m: RegExpExecArray | null = aRe.exec(html);
    while (m !== null && out.length < 12) {
      const href: string = m[1].trim();
      const rawText: string = PublicFeedFetcher.stripHtml(m[2]);
      m = aRe.exec(html);
      if (rawText.length < 6) {
        continue;
      }
      const fullUrl: string = href.startsWith('http')
        ? href
        : HIT_NEWS_BASE + (href.startsWith('/') ? href : '/' + href);
      if (seen.has(fullUrl)) {
        continue;
      }
      seen.add(fullUrl);
      const item: MarketIntelItem = new MarketIntelItem();
      item.id = 'hitnews_' + PublicFeedFetcher.hashStr(fullUrl);
      item.channel = 'realtime';
      item.category = 'campus';
      item.title = rawText;
      item.summary = '哈尔滨工业大学新闻网校内要闻。';
      item.sourceName = '哈工大新闻网';
      item.sourceUrl = fullUrl;
      item.publishedAt = '校内要闻';
      item.heatScore = 80;
      item.createdAt = Date.now() - out.length * 1000;
      out.push(item);
    }
    return out;
  }

  private static noticesToIntelItems(notices: GradNoticeItem[], fallbackSrc: string,
    category: string, baseHeat: number): MarketIntelItem[] {
    const out: MarketIntelItem[] = [];
    for (let i: number = 0; i < notices.length; i++) {
      const n: GradNoticeItem = notices[i];
      const item: MarketIntelItem = new MarketIntelItem();
      item.id = 'campus_' + PublicFeedFetcher.hashStr(n.url.length > 0 ? n.url : n.title);
      item.channel = 'realtime';
      item.category = category;
      item.title = n.title;
      item.summary = (n.source.length > 0 ? n.source : fallbackSrc) +
        (n.date.length > 0 ? ' · 发布于 ' + n.date : '') + '。点击可查看完整通知。';
      item.sourceName = n.source.length > 0 ? n.source : fallbackSrc;
      item.sourceUrl = n.url;
      item.publishedAt = n.date.length > 0 ? n.date : '最新';
      item.heatScore = Math.max(72, baseHeat - i);
      item.createdAt = Date.now() - i * 1000;
      out.push(item);
    }
    return out;
  }

  // ==================== HTTP 与文本工具 ====================

  private static async httpGet(url: string, timeoutMs: number): Promise<HttpResp> {
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('User-Agent', DESKTOP_UA);
    headers.set('Accept', 'application/json, application/xml, text/xml, text/html, */*');
    return PublicFeedFetcher.httpGetWithHeaders(url, headers, timeoutMs);
  }

  private static async httpGetWithHeaders(url: string, headers: Map<string, string>,
    timeoutMs: number): Promise<HttpResp> {
    return PublicFeedFetcher.httpRequest(url, 'GET', headers, '', timeoutMs);
  }

  private static async httpPostForm(url: string, formBody: string, timeoutMs: number): Promise<HttpResp> {
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('User-Agent', DESKTOP_UA);
    headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    headers.set('Accept', 'application/json, text/plain, */*');
    return PublicFeedFetcher.httpRequest(url, 'POST', headers, formBody, timeoutMs);
  }

  private static async httpPostJson(url: string, jsonBody: string, timeoutMs: number): Promise<HttpResp> {
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('User-Agent', DESKTOP_UA);
    headers.set('Content-Type', 'application/json; charset=UTF-8');
    headers.set('Accept', 'application/json, */*');
    return PublicFeedFetcher.httpRequest(url, 'POST', headers, jsonBody, timeoutMs);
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
      hilog.warn(DOMAIN, TAG, 'public feed fetch failed url=%{public}s code=%{public}d',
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

  private static formatCount(n: number): string {
    if (isNaN(n) || n <= 0) return '';
    if (n >= 10000) {
      return (n / 10000).toFixed(1) + '万';
    }
    return Math.round(n).toString();
  }

  private static formatDateMs(ms: number): string {
    const d: Date = new Date(ms);
    const y: string = d.getFullYear().toString();
    const mm: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    const now: Date = new Date();
    if (d.getFullYear() === now.getFullYear()) {
      return mm + '-' + dd;
    }
    return y + '-' + mm + '-' + dd;
  }

  private static safeStr(v: Object | undefined): string {
    if (v === undefined || v === null) {
      return '';
    }
    return String(v).trim();
  }
}
