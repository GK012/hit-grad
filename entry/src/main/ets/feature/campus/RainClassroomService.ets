/**
 * RainClassroomService.ets — 长江雨课堂（changjiang.yuketang.cn）课程作业、单元测验与考试同步客户端。
 *
 * 特点：
 *  - 全部凭证仅保存在设备本地（ArkWeb 登录后自动提取 sessionid / csrftoken），不经过任何第三方服务器；
 *  - 自动核对交卷状态，过滤已交卷与过旧条目，按课程+任务去重合并；
 *  - 支持一键转存为工大研助手「科研与学习待办」及写入系统日历提醒。
 */
import { http } from '@kit.NetworkKit';
import { GradEasUrls } from '../eas/GradEasConfig';

export class RainHomeworkItem {
  id: string = '';
  courseName: string = '';
  title: string = '';
  /** 'homework' | 'quiz' | 'exam' */
  kind: string = 'homework';
  deadlineMs: number = 0;
  deadlineText: string = '';
  submitted: boolean = false;
  url: string = '';
}

export class RainSyncReport {
  items: RainHomeworkItem[] = [];
  courseCount: number = 0;
  syncedAt: number = Date.now();
  accountId: string = '';
  note: string = '';
}

type JsonRec = Record<string, Object>;

export class RainClassroomService {
  static readonly ORIGIN: string = 'https://changjiang.yuketang.cn';
  static readonly LOGIN_URL: string = 'https://changjiang.yuketang.cn/web';

  static parseCsrfToken(cookieHeader: string): string {
    const m: RegExpExecArray | null = /(?:^|;\s*)csrftoken=([^;\s]+)/i.exec(cookieHeader);
    return m !== null ? m[1].trim() : '';
  }

  static hasValidSessionCookie(cookieHeader: string): boolean {
    return /(?:^|;\s*)sessionid=[^;\s]+/i.test(cookieHeader);
  }

  static async fetchTasks(cookieHeader: string, demoMode: boolean = false): Promise<RainSyncReport> {
    if (demoMode) {
      return RainClassroomService.createDemoReport();
    }
    const cleanCookie: string = cookieHeader.trim();
    if (!RainClassroomService.hasValidSessionCookie(cleanCookie)) {
      throw new Error('尚未登录长江雨课堂，请先扫码或使用账号登录');
    }

    const userRoot: JsonRec = await RainClassroomService.getJson(
      '/v/course_meta/user_info', cleanCookie, RainClassroomService.LOGIN_URL
    );
    const userData: JsonRec = RainClassroomService.unwrapData(userRoot);
    const accountId: string = RainClassroomService.extractAccountId(userData);

    const listRoot: JsonRec = await RainClassroomService.getJson(
      '/v/course_meta/learning_list/', cleanCookie, RainClassroomService.LOGIN_URL
    );
    const listData: JsonRec = RainClassroomService.unwrapData(listRoot);
    const rawCourses: JsonRec[] = RainClassroomService.extractCourseArray(listData);

    const report: RainSyncReport = new RainSyncReport();
    report.accountId = accountId;
    report.courseCount = rawCourses.length;
    report.syncedAt = Date.now();

    const dedup: Map<string, RainHomeworkItem> = new Map<string, RainHomeworkItem>();
    const nowMs: number = Date.now();
    const minCutoff: number = nowMs - 7 * 86400000;

    // 1. 拉取未开考 / 近期雨课堂考试
    try {
      const upRoot: JsonRec = await RainClassroomService.getJson(
        '/v/rain_exam/get_upcoming_exam/', cleanCookie, RainClassroomService.LOGIN_URL
      );
      const upData: Object | undefined = upRoot['data'] ?? upRoot;
      if (Array.isArray(upData)) {
        const arr: Object[] = upData as Object[];
        for (let i: number = 0; i < arr.length; i++) {
          const row: JsonRec = arr[i] as JsonRec;
          const item: RainHomeworkItem | undefined = RainClassroomService.parseUpcomingExam(row);
          if (item !== undefined && !item.submitted) {
            dedup.set(item.id, item);
          }
        }
      }
    } catch (_) {
    }

    // 2. 按每批 5 门并发拉取章节作业、测验与考试（最多前 25 门，比串行提速约 5 倍）
    const limit: number = Math.min(rawCourses.length, 25);
    const batchSize: number = 5;
    for (let start: number = 0; start < limit; start += batchSize) {
      const batch: Promise<RainHomeworkItem[]>[] = [];
      const end: number = Math.min(start + batchSize, limit);
      for (let i: number = start; i < end; i++) {
        const c: JsonRec = rawCourses[i];
        const cid: string = String(c['classroom_id'] ?? '').trim();
        const skuId: string = String(c['course_id'] ?? c['sku_id'] ?? '').trim();
        const courseName: string = String(c['course_name'] ?? '课程').trim();
        if (cid.length === 0 || skuId.length === 0) continue;
        const referer: string = RainClassroomService.ORIGIN + '/v2/web/studentLog/' + cid;
        batch.push(
          RainClassroomService.getJson(
            '/mooc-api/v1/lms/learn/course/chapter?cid=' + encodeURIComponent(cid) + '&sku_id=' + encodeURIComponent(skuId),
            cleanCookie,
            referer
          ).then((chapRoot: JsonRec): RainHomeworkItem[] => {
            const chapData: JsonRec = RainClassroomService.unwrapData(chapRoot);
            return RainClassroomService.extractChapterLeaves(chapData, cid, courseName);
          }).catch((): RainHomeworkItem[] => [])
        );
      }
      const settled: RainHomeworkItem[][] = await Promise.all(batch);
      for (let bIdx: number = 0; bIdx < settled.length; bIdx++) {
        const extracted: RainHomeworkItem[] = settled[bIdx];
        for (let k: number = 0; k < extracted.length; k++) {
          const it: RainHomeworkItem = extracted[k];
          if (it.submitted) continue;
          if (it.deadlineMs > 0 && it.deadlineMs < minCutoff) continue;
          if (!dedup.has(it.id)) {
            dedup.set(it.id, it);
          }
        }
      }
    }

    const items: RainHomeworkItem[] = Array.from(dedup.values());
    items.sort((a: RainHomeworkItem, b: RainHomeworkItem): number => {
      if (a.deadlineMs === 0 && b.deadlineMs === 0) return a.courseName.localeCompare(b.courseName);
      if (a.deadlineMs === 0) return 1;
      if (b.deadlineMs === 0) return -1;
      return a.deadlineMs - b.deadlineMs;
    });
    report.items = items;
    report.note = '已扫描 ' + rawCourses.length.toString() + ' 门雨课堂课程，筛出 ' + items.length.toString() + ' 项待完成任务';
    return report;
  }

  private static async getJson(path: string, cookieHeader: string, referer: string): Promise<JsonRec> {
    const req: http.HttpRequest = http.createHttp();
    const csrf: string = RainClassroomService.parseCsrfToken(cookieHeader);
    const headers: Record<string, string> = {
      'User-Agent': GradEasUrls.DESKTOP_UA,
      'Accept': 'application/json, text/plain, */*',
      'Cookie': cookieHeader,
      'Referer': referer,
      'X-Client': 'web',
      'xtbz': 'ykt'
    };
    if (csrf.length > 0) {
      headers['X-CSRFToken'] = csrf;
    }
    try {
      const resp: http.HttpResponse = await req.request(RainClassroomService.ORIGIN + path, {
        method: http.RequestMethod.GET,
        header: headers,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 10000,
        readTimeout: 12000,
        usingCache: false
      });
      if (resp.responseCode === 401 || resp.responseCode === 403) {
        throw new Error('长江雨课堂会话已过期，请重新扫码登录');
      }
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error('雨课堂请求失败（HTTP ' + resp.responseCode.toString() + '）');
      }
      const raw: string = resp.result === undefined || resp.result === null ? '' : String(resp.result);
      const parsed: Object = JSON.parse(raw) as Object;
      if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
        return {};
      }
      const rec: JsonRec = parsed as JsonRec;
      const errCode: string = String(rec['errcode'] ?? rec['code'] ?? '');
      if (errCode === '401' || errCode === '50000') {
        throw new Error('长江雨课堂登录态失效，请重新登录');
      }
      return rec;
    } finally {
      req.destroy();
    }
  }

  private static unwrapData(root: JsonRec): JsonRec {
    const d: Object | undefined = root['data'];
    if (d !== undefined && d !== null && typeof d === 'object' && !Array.isArray(d)) {
      return d as JsonRec;
    }
    return root;
  }

  private static extractAccountId(data: JsonRec): string {
    const profile: JsonRec = (data['user_profile'] && typeof data['user_profile'] === 'object') ?
      data['user_profile'] as JsonRec : {};
    const candidates: Object[] = [
      data['user_id'], data['userid'], profile['user_id'], profile['userid'], data['id'], profile['id']
    ];
    for (let i: number = 0; i < candidates.length; i++) {
      const s: string = String(candidates[i] ?? '').trim();
      if (/^[1-9]\d{0,19}$/.test(s)) return s;
    }
    return '';
  }

  private static extractCourseArray(data: JsonRec): JsonRec[] {
    const keys: string[] = ['list', 'courses', 'course_list', 'results'];
    for (let i: number = 0; i < keys.length; i++) {
      const arr: Object | undefined = data[keys[i]];
      if (Array.isArray(arr)) {
        return (arr as Object[]).filter((o: Object): boolean => o !== null && typeof o === 'object') as JsonRec[];
      }
    }
    return [];
  }

  private static parseUpcomingExam(row: JsonRec): RainHomeworkItem | undefined {
    const title: string = String(row['title'] ?? row['exam_title'] ?? '').trim();
    if (title.length === 0) return undefined;
    const item: RainHomeworkItem = new RainHomeworkItem();
    const cid: string = String(row['classroom_id'] ?? '');
    const eid: string = String(row['exam_id'] ?? row['id'] ?? title);
    item.id = 'rain_exam_' + cid + '_' + eid;
    item.courseName = String(row['course_name'] ?? '雨课堂考试').trim();
    item.title = title;
    item.kind = 'exam';
    item.deadlineMs = RainClassroomService.parseTs(row['end_time'] ?? row['deadline'] ?? row['start_time']);
    item.deadlineText = RainClassroomService.formatDeadline(item.deadlineMs);
    item.submitted = RainClassroomService.isRowSubmitted(row);
    item.url = cid.length > 0 && eid.length > 0 ?
      RainClassroomService.ORIGIN + '/v2/web/exam/' + cid + '/' + eid : RainClassroomService.LOGIN_URL;
    return item;
  }

  private static extractChapterLeaves(data: JsonRec, cid: string, courseName: string): RainHomeworkItem[] {
    const out: RainHomeworkItem[] = [];
    const chapters: Object | undefined = data['course_chapter'];
    if (!Array.isArray(chapters)) return out;
    const chapArr: Object[] = chapters as Object[];
    for (let i: number = 0; i < chapArr.length; i++) {
      const ch: JsonRec = chapArr[i] as JsonRec;
      const secs: Object | undefined = ch['section_leaf_list'];
      if (!Array.isArray(secs)) continue;
      RainClassroomService.collectLeaves(secs as Object[], cid, courseName, out);
    }
    return out;
  }

  private static collectLeaves(nodes: Object[], cid: string, courseName: string, out: RainHomeworkItem[]): void {
    for (let i: number = 0; i < nodes.length; i++) {
      const node: JsonRec = nodes[i] as JsonRec;
      if (node === null || typeof node !== 'object') continue;
      const children: Object | undefined = node['leaf_list'];
      if (Array.isArray(children)) {
        RainClassroomService.collectLeaves(children as Object[], cid, courseName, out);
      }
      const leafType: number = Number(node['leaf_type'] ?? -1);
      // 雨课堂 leaf_type: 6=作业, 4=讨论/主观, 5=考试/测验
      if (leafType !== 6 && leafType !== 5) continue;
      const title: string = String(node['name'] ?? node['title'] ?? '').trim();
      if (title.length === 0) continue;
      const leafId: string = String(node['id'] ?? title);
      const item: RainHomeworkItem = new RainHomeworkItem();
      item.id = 'rain_leaf_' + cid + '_' + leafId;
      item.courseName = courseName;
      item.title = title;
      item.kind = leafType === 5 ? 'exam' : 'homework';
      item.deadlineMs = RainClassroomService.parseTs(node['end_time'] ?? node['deadline'] ?? node['score_deadline']);
      item.deadlineText = RainClassroomService.formatDeadline(item.deadlineMs);
      item.submitted = RainClassroomService.isRowSubmitted(node);
      item.url = RainClassroomService.ORIGIN + '/v2/web/studentLog/' + cid;
      out.push(item);
    }
  }

  private static isRowSubmitted(row: JsonRec): boolean {
    const subAt: Object | undefined = row['submit_time'];
    if (typeof subAt === 'number' && subAt > 0) return true;
    const flags: string[] = ['is_submitted', 'submitted', 'is_finish', 'is_assessed', 'is_submit'];
    for (let i: number = 0; i < flags.length; i++) {
      if (/^(true|1|yes|已提交|已交卷)$/i.test(String(row[flags[i]] ?? ''))) {
        return true;
      }
    }
    const status: number = Number(row['status'] ?? -1);
    if (status === 3 || status === 4) return true;
    return false;
  }

  private static parseTs(val: Object | undefined): number {
    if (val === undefined || val === null || val === '') return 0;
    const n: number = Number(val);
    if (!Number.isFinite(n) || n <= 0) return 0;
    return n > 1e11 ? Math.trunc(n) : Math.trunc(n * 1000);
  }

  static formatDeadline(ms: number): string {
    if (ms <= 0) return '无明确截止时间';
    const d: Date = new Date(ms);
    const pad = (n: number): string => n.toString().padStart(2, '0');
    return d.getFullYear().toString() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + ' ' +
      pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  static createDemoReport(): RainSyncReport {
    const now: number = Date.now();
    const r: RainSyncReport = new RainSyncReport();
    r.courseCount = 4;
    r.accountId = 'demo_rain';
    r.note = '示例模式：已展示 3 项长江雨课堂模拟作业与测验';

    const a: RainHomeworkItem = new RainHomeworkItem();
    a.id = 'demo_rain_1';
    a.courseName = '有限元法与工程仿真';
    a.title = '第4章 弹性力学变分原理习题作业';
    a.kind = 'homework';
    a.deadlineMs = now + 2 * 86400000;
    a.deadlineText = RainClassroomService.formatDeadline(a.deadlineMs);
    a.url = RainClassroomService.LOGIN_URL;

    const b: RainHomeworkItem = new RainHomeworkItem();
    b.id = 'demo_rain_2';
    b.courseName = '现代控制理论';
    b.title = '状态空间能控能观性单元测验';
    b.kind = 'quiz';
    b.deadlineMs = now + 4 * 86400000;
    b.deadlineText = RainClassroomService.formatDeadline(b.deadlineMs);
    b.url = RainClassroomService.LOGIN_URL;

    const c: RainHomeworkItem = new RainHomeworkItem();
    c.id = 'demo_rain_3';
    c.courseName = '数值分析（研）';
    c.title = '阶段线上开卷测试';
    c.kind = 'exam';
    c.deadlineMs = now + 6 * 86400000;
    c.deadlineText = RainClassroomService.formatDeadline(c.deadlineMs);
    c.url = RainClassroomService.LOGIN_URL;

    r.items = [a, b, c];
    return r;
  }
}
