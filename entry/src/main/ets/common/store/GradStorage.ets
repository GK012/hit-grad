/**
 * GradStorage.ets — 本地持久化存储（Preferences + JSON），管理会话、课表、成绩缓存、考试与科研待办。
 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import {
  GradAppearanceConfig,
  GradCourse,
  GradExamItem,
  GradGradeItem,
  GradGradeResult,
  GradSession,
  GradTaskItem,
  GradTimetable
} from '../model/GradModels';
import {
  HitJobItem,
  MarketAiConfig,
  MarketFeedMeta,
  MarketIntelItem,
  sanitizeEnabledSourceIds
} from '../model/MarketModels';
import { DATA_REVISION_KEY } from '../theme/GradTheme';

const STORE_NAME: string = 'hit_grad_store';
const KEY_SESSION: string = 'grad_session_v1';
const KEY_TIMETABLES: string = 'grad_timetables_v1';
const KEY_ACTIVE_TT_ID: string = 'grad_active_tt_id_v1';
const KEY_EXAMS: string = 'grad_exams_v1';
const KEY_TASKS: string = 'grad_tasks_v1';
const KEY_GRADES_CACHE: string = 'grad_grades_cache_v1';
const KEY_PRIVACY_ACCEPTED: string = 'grad_privacy_accepted_v1';
const KEY_MARKET_CONFIG: string = 'grad_market_config_v1';
const KEY_MARKET_ITEMS: string = 'grad_campus_notices_v2';
const KEY_MARKET_META: string = 'grad_campus_meta_v2';
const KEY_JOB_ITEMS: string = 'grad_job_items_v1';
const KEY_JOB_META: string = 'grad_job_meta_v1';
const KEY_APPEARANCE: string = 'grad_appearance_v1';

interface KvPair {
  k: string;
  v: string;
}

export class GradStorage {
  private static instance: GradStorage | undefined = undefined;
  private pref: preferences.Preferences | undefined = undefined;

  static getInstance(): GradStorage {
    if (GradStorage.instance === undefined) {
      GradStorage.instance = new GradStorage();
    }
    return GradStorage.instance;
  }

  async init(context: common.Context): Promise<void> {
    if (this.pref !== undefined) {
      return;
    }
    try {
      this.pref = await preferences.getPreferences(context, { name: STORE_NAME });
    } catch (_) {
      this.pref = undefined;
    }
  }

  private bumpRevision(): void {
    const rev: number = AppStorage.get<number>(DATA_REVISION_KEY) ?? 0;
    AppStorage.setOrCreate(DATA_REVISION_KEY, rev + 1);
  }

  private async readString(key: string): Promise<string> {
    if (this.pref === undefined) {
      return '';
    }
    try {
      const val: preferences.ValueType = await this.pref.get(key, '');
      return val === undefined || val === null ? '' : String(val);
    } catch (_) {
      return '';
    }
  }

  private async writeString(key: string, value: string): Promise<void> {
    if (this.pref === undefined) {
      return;
    }
    try {
      await this.pref.put(key, value);
      await this.pref.flush();
      this.bumpRevision();
    } catch (_) {
    }
  }

  // ==================== Privacy Consent & Wipe ====================

  async hasAcceptedPrivacy(): Promise<boolean> {
    const raw: string = await this.readString(KEY_PRIVACY_ACCEPTED);
    return raw === '1';
  }

  async setPrivacyAccepted(accepted: boolean): Promise<void> {
    await this.writeString(KEY_PRIVACY_ACCEPTED, accepted ? '1' : '0');
  }

  /** 一键清空本应用全部本地数据并撤回隐私同意（应用市场合规必需） */
  async clearAllLocalData(): Promise<void> {
    if (this.pref === undefined) {
      return;
    }
    try {
      await this.pref.clear();
      await this.pref.flush();
      this.bumpRevision();
    } catch (_) {
    }
  }

  // ==================== Session ====================

  async loadSession(): Promise<GradSession | undefined> {
    const raw: string = await this.readString(KEY_SESSION);
    if (raw.length === 0) {
      return undefined;
    }
    return GradStorage.decodeSession(raw);
  }

  async saveSession(session: GradSession): Promise<void> {
    await this.writeString(KEY_SESSION, GradStorage.encodeSession(session));
  }

  async clearSession(): Promise<void> {
    if (this.pref === undefined) {
      return;
    }
    try {
      await this.pref.delete(KEY_SESSION);
      await this.pref.flush();
      this.bumpRevision();
    } catch (_) {
    }
  }

  static encodeSession(session: GradSession): string {
    const mapToPairs = (m: Map<string, string>): KvPair[] => {
      const arr: KvPair[] = [];
      m.forEach((v: string, k: string) => {
        arr.push({ k: k, v: v });
      });
      return arr;
    };
    const obj: Record<string, Object> = {
      'demoMode': session.demoMode,
      'studentId': session.studentId,
      'studentName': session.studentName,
      'yjsglCookies': mapToPairs(session.yjsglCookies),
      'gcourseCookies': mapToPairs(session.gcourseCookies),
      'loginTimeMs': session.loginTimeMs,
      'gcourseSyncedAtMs': session.gcourseSyncedAtMs,
      'expired': session.expired,
      'expiredReason': session.expiredReason
    };
    return JSON.stringify(obj);
  }

  static decodeSession(raw: string): GradSession | undefined {
    try {
      const obj: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const s: GradSession = new GradSession();
      s.demoMode = obj['demoMode'] === true;
      s.studentId = String(obj['studentId'] ?? '');
      s.studentName = String(obj['studentName'] ?? '');
      s.yjsglCookies = GradStorage.pairsToMap(obj['yjsglCookies']);
      s.gcourseCookies = GradStorage.pairsToMap(obj['gcourseCookies']);
      s.loginTimeMs = Number(obj['loginTimeMs'] ?? 0);
      s.gcourseSyncedAtMs = Number(obj['gcourseSyncedAtMs'] ?? 0);
      s.expired = obj['expired'] === true;
      s.expiredReason = String(obj['expiredReason'] ?? '');
      return s;
    } catch (_) {
      return undefined;
    }
  }

  private static pairsToMap(raw: Object | undefined): Map<string, string> {
    const out: Map<string, string> = new Map<string, string>();
    if (raw === undefined || raw === null || !Array.isArray(raw)) {
      return out;
    }
    const arr: Object[] = raw as Object[];
    for (let i: number = 0; i < arr.length; i++) {
      const item: Record<string, Object> = arr[i] as Record<string, Object>;
      if (item !== undefined && item !== null) {
        const k: string = String(item['k'] ?? '');
        const v: string = String(item['v'] ?? '');
        if (k.length > 0 && v.length > 0) {
          out.set(k, v);
        }
      }
    }
    return out;
  }

  // ==================== Timetables ====================

  async loadTimetables(): Promise<GradTimetable[]> {
    const raw: string = await this.readString(KEY_TIMETABLES);
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr: Object[] = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) {
        return [];
      }
      const list: GradTimetable[] = [];
      for (let i: number = 0; i < arr.length; i++) {
        const rec: Record<string, Object> = arr[i] as Record<string, Object>;
        const tt: GradTimetable = new GradTimetable();
        tt.id = String(rec['id'] ?? '');
        tt.name = String(rec['name'] ?? '');
        tt.termCode = String(rec['termCode'] ?? '');
        tt.startTimeMs = Number(rec['startTimeMs'] ?? 0);
        tt.totalWeeks = Number(rec['totalWeeks'] ?? 20);
        tt.updatedAt = Number(rec['updatedAt'] ?? Date.now());
        tt.courses = [];
        const rawCourses: Object | undefined = rec['courses'];
        if (Array.isArray(rawCourses)) {
          const cArr: Object[] = rawCourses as Object[];
          for (let j: number = 0; j < cArr.length; j++) {
            const cRec: Record<string, Object> = cArr[j] as Record<string, Object>;
            const c: GradCourse = new GradCourse();
            c.id = String(cRec['id'] ?? '');
            c.name = String(cRec['name'] ?? '');
            c.teacher = String(cRec['teacher'] ?? '');
            c.classroom = String(cRec['classroom'] ?? '');
            c.courseProperty = String(cRec['courseProperty'] ?? '');
            c.dayOfWeek = Number(cRec['dayOfWeek'] ?? 1);
            c.beginSection = Number(cRec['beginSection'] ?? 1);
            c.sectionCount = Number(cRec['sectionCount'] ?? 2);
            c.colorIndex = Number(cRec['colorIndex'] ?? 0);
            c.manual = cRec['manual'] === true;
            c.weeks = [];
            const wArr: Object | undefined = cRec['weeks'];
            if (Array.isArray(wArr)) {
              for (let k: number = 0; k < (wArr as Object[]).length; k++) {
                c.weeks.push(Number((wArr as Object[])[k]));
              }
            }
            tt.courses.push(c);
          }
        }
        list.push(tt);
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  async saveTimetables(list: GradTimetable[]): Promise<void> {
    await this.writeString(KEY_TIMETABLES, JSON.stringify(list));
  }

  async loadActiveTimetableId(): Promise<string> {
    return this.readString(KEY_ACTIVE_TT_ID);
  }

  async saveActiveTimetableId(id: string): Promise<void> {
    await this.writeString(KEY_ACTIVE_TT_ID, id);
  }

  async loadActiveTimetable(): Promise<GradTimetable | undefined> {
    const list: GradTimetable[] = await this.loadTimetables();
    if (list.length === 0) {
      return undefined;
    }
    const activeId: string = await this.loadActiveTimetableId();
    const found: GradTimetable | undefined = list.find((t: GradTimetable): boolean => t.id === activeId);
    return found ?? list[0];
  }

  async upsertTimetable(tt: GradTimetable, setActive: boolean = true): Promise<void> {
    const list: GradTimetable[] = await this.loadTimetables();
    let replaced: boolean = false;
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].id === tt.id || (tt.termCode.length > 0 && list[i].termCode === tt.termCode)) {
        // 保留原有手动添加的课程
        const manualCourses: GradCourse[] = list[i].courses.filter((c: GradCourse): boolean => c.manual);
        if (!tt.courses.some((c: GradCourse): boolean => c.manual) && manualCourses.length > 0) {
          for (let m: number = 0; m < manualCourses.length; m++) {
            tt.courses.push(manualCourses[m]);
          }
        }
        tt.id = list[i].id;
        list[i] = tt;
        replaced = true;
        break;
      }
    }
    if (!replaced) {
      list.unshift(tt);
    }
    await this.saveTimetables(list);
    if (setActive) {
      await this.saveActiveTimetableId(tt.id);
    }
  }

  async deleteTimetable(id: string): Promise<void> {
    const list: GradTimetable[] = (await this.loadTimetables()).filter((t: GradTimetable): boolean => t.id !== id);
    await this.saveTimetables(list);
    const activeId: string = await this.loadActiveTimetableId();
    if (activeId === id) {
      await this.saveActiveTimetableId(list.length > 0 ? list[0].id : '');
    }
  }

  // ==================== Exams ====================

  async loadExams(): Promise<GradExamItem[]> {
    const raw: string = await this.readString(KEY_EXAMS);
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr: Object[] = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) {
        return [];
      }
      return arr.map((item: Object): GradExamItem => {
        const rec: Record<string, Object> = item as Record<string, Object>;
        const exam: GradExamItem = new GradExamItem();
        exam.id = String(rec['id'] ?? '');
        exam.courseName = String(rec['courseName'] ?? '');
        exam.dateText = String(rec['dateText'] ?? '');
        exam.timeText = String(rec['timeText'] ?? '');
        exam.location = String(rec['location'] ?? '');
        exam.seat = String(rec['seat'] ?? '');
        exam.note = String(rec['note'] ?? '');
        exam.timestampMs = Number(rec['timestampMs'] ?? 0);
        return exam;
      });
    } catch (_) {
      return [];
    }
  }

  async saveExams(exams: GradExamItem[]): Promise<void> {
    await this.writeString(KEY_EXAMS, JSON.stringify(exams));
  }

  // ==================== Tasks ====================

  async loadTasks(): Promise<GradTaskItem[]> {
    const raw: string = await this.readString(KEY_TASKS);
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr: Object[] = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) {
        return [];
      }
      return arr.map((item: Object): GradTaskItem => {
        const rec: Record<string, Object> = item as Record<string, Object>;
        const task: GradTaskItem = new GradTaskItem();
        task.id = String(rec['id'] ?? '');
        task.title = String(rec['title'] ?? '');
        task.category = String(rec['category'] ?? '科研');
        task.dueText = String(rec['dueText'] ?? '');
        task.note = String(rec['note'] ?? '');
        task.completed = rec['completed'] === true;
        task.createdAt = Number(rec['createdAt'] ?? Date.now());
        return task;
      });
    } catch (_) {
      return [];
    }
  }

  async saveTasks(tasks: GradTaskItem[]): Promise<void> {
    await this.writeString(KEY_TASKS, JSON.stringify(tasks));
  }

  // ==================== Grades Cache ====================

  async loadGradesCache(): Promise<GradGradeResult | undefined> {
    const raw: string = await this.readString(KEY_GRADES_CACHE);
    if (raw.length === 0) {
      return undefined;
    }
    try {
      const rec: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const res: GradGradeResult = new GradGradeResult();
      res.includesAllTerms = rec['includesAllTerms'] === true;
      res.fetchedAt = Number(rec['fetchedAt'] ?? 0);
      const rawItems: Object | undefined = rec['items'];
      if (Array.isArray(rawItems)) {
        res.items = (rawItems as Object[]).map((o: Object): GradGradeItem => {
          const r: Record<string, Object> = o as Record<string, Object>;
          const g: GradGradeItem = new GradGradeItem();
          g.courseName = String(r['courseName'] ?? '');
          g.courseCode = String(r['courseCode'] ?? '');
          g.termName = String(r['termName'] ?? '');
          g.credit = Number(r['credit'] ?? 0);
          g.scoreText = String(r['scoreText'] ?? '');
          g.numericScore = Number(r['numericScore'] ?? -1);
          g.courseProperty = String(r['courseProperty'] ?? '');
          return g;
        });
      }
      return res;
    } catch (_) {
      return undefined;
    }
  }

  async saveGradesCache(result: GradGradeResult): Promise<void> {
    await this.writeString(KEY_GRADES_CACHE, JSON.stringify(result));
  }

  // ==================== Campus Market Intel ====================

  async loadMarketConfig(): Promise<MarketAiConfig> {
    const cfg: MarketAiConfig = new MarketAiConfig();
    const raw: string = await this.readString(KEY_MARKET_CONFIG);
    if (raw.length === 0) {
      return cfg;
    }
    try {
      const rec: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const baseUrl: string = String(rec['baseUrl'] ?? '').trim();
      if (baseUrl.length > 0) {
        cfg.baseUrl = baseUrl;
      }
      cfg.apiKey = String(rec['apiKey'] ?? '');
      const model: string = String(rec['model'] ?? '').trim();
      if (model.length > 0) {
        cfg.model = model;
      }
      cfg.feedUrl = String(rec['feedUrl'] ?? '');
      cfg.feedAuthHeader = String(rec['feedAuthHeader'] ?? '');
      const webUrl: string = String(rec['marketWebUrl'] ?? '').trim();
      if (webUrl.length > 0 && !webUrl.includes('zanao.com')) {
        cfg.marketWebUrl = webUrl;
      }
      const hint: string = String(rec['customPromptHint'] ?? '').trim();
      if (hint.length > 0) {
        cfg.customPromptHint = hint;
      }
      const rawKw: Object | undefined = rec['watchKeywords'];
      if (Array.isArray(rawKw) && (rawKw as Object[]).length > 0) {
        cfg.watchKeywords = GradStorage.decodeStringArray(rawKw);
      }
      const rawSources: Object | undefined = rec['enabledSourceIds'];
      if (Array.isArray(rawSources)) {
        cfg.enabledSourceIds = sanitizeEnabledSourceIds(GradStorage.decodeStringArray(rawSources));
      }
      const rawCustomRss: Object | undefined = rec['customRssUrls'];
      if (Array.isArray(rawCustomRss)) {
        cfg.customRssUrls = GradStorage.decodeStringArray(rawCustomRss);
      }
      const rawJobMajors: Object | undefined = rec['jobMajorKeywords'];
      if (Array.isArray(rawJobMajors)) {
        cfg.jobMajorKeywords = GradStorage.decodeStringArray(rawJobMajors);
      }
      if (typeof rec['jobMasterOnly'] === 'boolean') {
        cfg.jobMasterOnly = rec['jobMasterOnly'] === true;
      }
      if (typeof rec['hideRoutineNotices'] === 'boolean') {
        cfg.hideRoutineNotices = rec['hideRoutineNotices'] === true;
      }
      if (typeof rec['enableAiSearch'] === 'boolean') {
        cfg.enableAiSearch = rec['enableAiSearch'] === true;
      }
      return cfg;
    } catch (_) {
      return cfg;
    }
  }

  async saveMarketConfig(cfg: MarketAiConfig): Promise<void> {
    await this.writeString(KEY_MARKET_CONFIG, JSON.stringify(cfg));
  }

  async loadMarketItems(): Promise<MarketIntelItem[]> {
    return this.loadIntelListByKey(KEY_MARKET_ITEMS, 'campus');
  }

  async saveMarketItems(items: MarketIntelItem[]): Promise<void> {
    await this.writeString(KEY_MARKET_ITEMS, JSON.stringify(items));
  }

  async loadMarketMeta(): Promise<MarketFeedMeta> {
    return this.loadMetaByKey(KEY_MARKET_META);
  }

  async saveMarketMeta(meta: MarketFeedMeta): Promise<void> {
    await this.writeString(KEY_MARKET_META, JSON.stringify(meta));
  }

  // ==================== 专栏 2：哈工大研究生就业缓存 ====================

  async loadJobItems(): Promise<HitJobItem[]> {
    const raw: string = await this.readString(KEY_JOB_ITEMS);
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr: Object[] = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) {
        return [];
      }
      return arr.map((o: Object): HitJobItem => {
        const rec: Record<string, Object> = o as Record<string, Object>;
        const item: HitJobItem = new HitJobItem();
        item.id = String(rec['id'] ?? '');
        item.kind = String(rec['kind'] ?? 'recruit');
        item.title = String(rec['title'] ?? '');
        item.company = String(rec['company'] ?? '');
        item.orgType = String(rec['orgType'] ?? '');
        item.industry = String(rec['industry'] ?? '');
        item.location = String(rec['location'] ?? '');
        item.publishDate = String(rec['publishDate'] ?? '');
        item.eventDate = String(rec['eventDate'] ?? '');
        item.eventTime = String(rec['eventTime'] ?? '');
        item.venue = String(rec['venue'] ?? '');
        item.campus = String(rec['campus'] ?? '');
        item.url = String(rec['url'] ?? '');
        item.sourceName = String(rec['sourceName'] ?? '哈工大就业网');
        item.isDefense = rec['isDefense'] === true;
        item.isCentralSoe = rec['isCentralSoe'] === true;
        item.isFortune500 = rec['isFortune500'] === true;
        item.matchedMajors = GradStorage.decodeStringArray(rec['matchedMajors']);
        item.summary = String(rec['summary'] ?? '');
        item.favorite = rec['favorite'] === true;
        item.createdAt = Number(rec['createdAt'] ?? Date.now());
        return item;
      });
    } catch (_) {
      return [];
    }
  }

  async saveJobItems(items: HitJobItem[]): Promise<void> {
    await this.writeString(KEY_JOB_ITEMS, JSON.stringify(items));
  }

  async loadJobMeta(): Promise<MarketFeedMeta> {
    return this.loadMetaByKey(KEY_JOB_META);
  }

  async saveJobMeta(meta: MarketFeedMeta): Promise<void> {
    await this.writeString(KEY_JOB_META, JSON.stringify(meta));
  }

  private async loadIntelListByKey(key: string, defaultChannel: string): Promise<MarketIntelItem[]> {
    const raw: string = await this.readString(key);
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr: Object[] = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) {
        return [];
      }
      return arr.map((o: Object): MarketIntelItem => {
        const rec: Record<string, Object> = o as Record<string, Object>;
        const item: MarketIntelItem = new MarketIntelItem();
        item.id = String(rec['id'] ?? '');
        item.channel = String(rec['channel'] ?? defaultChannel);
        item.category = String(rec['category'] ?? 'campus');
        item.title = String(rec['title'] ?? '');
        item.summary = String(rec['summary'] ?? '');
        item.highlights = GradStorage.decodeStringArray(rec['highlights']);
        item.tags = GradStorage.decodeStringArray(rec['tags']);
        item.sourceId = String(rec['sourceId'] ?? '');
        item.sourceName = String(rec['sourceName'] ?? '今日哈工大');
        item.sourceGroup = String(rec['sourceGroup'] ?? 'core');
        item.sourceUrl = String(rec['sourceUrl'] ?? '');
        item.publishedAt = String(rec['publishedAt'] ?? '');
        item.heatScore = Number(rec['heatScore'] ?? 74);
        item.favorite = rec['favorite'] === true;
        item.isRoutine = rec['isRoutine'] === true || item.category === 'routine';
        item.aiSummarized = rec['aiSummarized'] === true;
        item.createdAt = Number(rec['createdAt'] ?? Date.now());
        return item;
      });
    } catch (_) {
      return [];
    }
  }

  private async loadMetaByKey(key: string): Promise<MarketFeedMeta> {
    const meta: MarketFeedMeta = new MarketFeedMeta();
    const raw: string = await this.readString(key);
    if (raw.length === 0) {
      return meta;
    }
    try {
      const rec: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      meta.digestSummary = String(rec['digestSummary'] ?? '');
      meta.updatedAt = Number(rec['updatedAt'] ?? 0);
      meta.sourceLabel = String(rec['sourceLabel'] ?? '');
      meta.totalFetched = Number(rec['totalFetched'] ?? 0);
      return meta;
    } catch (_) {
      return meta;
    }
  }

  // ==================== Appearance & Backup ====================

  async loadAppearance(): Promise<GradAppearanceConfig> {
    const cfg: GradAppearanceConfig = new GradAppearanceConfig();
    const raw: string = await this.readString(KEY_APPEARANCE);
    if (raw.length === 0) {
      return cfg;
    }
    try {
      const rec: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const tm: string = String(rec['themeMode'] ?? '').trim();
      if (tm === 'light' || tm === 'dark') cfg.themeMode = tm;
      if (typeof rec['liquidGlass'] === 'boolean') cfg.liquidGlass = rec['liquidGlass'] === true;
      const st: string = String(rec['timetableStyle'] ?? '').trim();
      if (st === 'capsule' || st === 'classic') cfg.timetableStyle = st;
      const pal: string = String(rec['paletteStyle'] ?? '').trim();
      if (pal === 'pastel' || pal === 'vivid') cfg.paletteStyle = pal;
      if (typeof rec['showRoom'] === 'boolean') cfg.showRoom = rec['showRoom'] === true;
      if (typeof rec['showTeacher'] === 'boolean') cfg.showTeacher = rec['showTeacher'] === true;
      if (typeof rec['fadePastCourses'] === 'boolean') cfg.fadePastCourses = rec['fadePastCourses'] === true;
      cfg.colorSeed = Number(rec['colorSeed'] ?? 0);
      return cfg;
    } catch (_) {
      return cfg;
    }
  }

  async saveAppearance(cfg: GradAppearanceConfig): Promise<void> {
    await this.writeString(KEY_APPEARANCE, JSON.stringify(cfg));
  }

  /**
   * 导出本地课表、待办、考试与外观偏好为 JSON 备份文本。
   * 严格不包含任何教务 Cookie、学号或 BYOK API Key，避免隐私与凭据泄露。
   */
  async exportSafeBackupJson(): Promise<string> {
    const timetables: GradTimetable[] = await this.loadTimetables();
    const activeId: string = await this.loadActiveTimetableId();
    const tasks: GradTaskItem[] = await this.loadTasks();
    const exams: GradExamItem[] = await this.loadExams();
    const appearance: GradAppearanceConfig = await this.loadAppearance();
    const payload: Record<string, Object> = {
      'schema': 'hit-grad-backup-v1',
      'exportedAt': Date.now(),
      'activeTimetableId': activeId,
      'timetables': timetables,
      'tasks': tasks,
      'exams': exams,
      'appearance': appearance
    };
    return JSON.stringify(payload, null, 2);
  }

  /** 从安全 JSON 备份文本恢复课表、待办、考试与外观设置，返回恢复摘要。 */
  async importSafeBackupJson(rawJson: string): Promise<string> {
    const trimmed: string = rawJson.trim();
    if (trimmed.length === 0) {
      throw new Error('备份文本为空');
    }
    const obj: Record<string, Object> = JSON.parse(trimmed) as Record<string, Object>;
    if (obj === null || typeof obj !== 'object') {
      throw new Error('JSON 格式无效');
    }
    let ttCount: number = 0;
    let taskCount: number = 0;
    let examCount: number = 0;

    if (Array.isArray(obj['timetables'])) {
      await this.writeString(KEY_TIMETABLES, JSON.stringify(obj['timetables']));
      ttCount = (obj['timetables'] as Object[]).length;
    }
    const activeId: string = String(obj['activeTimetableId'] ?? '').trim();
    if (activeId.length > 0) {
      await this.saveActiveTimetableId(activeId);
    }
    if (Array.isArray(obj['tasks'])) {
      await this.writeString(KEY_TASKS, JSON.stringify(obj['tasks']));
      taskCount = (obj['tasks'] as Object[]).length;
    }
    if (Array.isArray(obj['exams'])) {
      await this.writeString(KEY_EXAMS, JSON.stringify(obj['exams']));
      examCount = (obj['exams'] as Object[]).length;
    }
    if (obj['appearance'] !== undefined && obj['appearance'] !== null && typeof obj['appearance'] === 'object') {
      await this.writeString(KEY_APPEARANCE, JSON.stringify(obj['appearance']));
    }
    return '已恢复 ' + ttCount.toString() + ' 份课表、' + taskCount.toString() + ' 条待办、' + examCount.toString() + ' 场考试';
  }

  private static decodeStringArray(raw: Object | undefined): string[] {
    if (raw === undefined || raw === null || !Array.isArray(raw)) {
      return [];
    }
    const arr: Object[] = raw as Object[];
    const out: string[] = [];
    for (let i: number = 0; i < arr.length; i++) {
      const s: string = String(arr[i] ?? '').trim();
      if (s.length > 0) {
        out.push(s);
      }
    }
    return out;
  }
}
