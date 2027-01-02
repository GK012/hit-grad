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
  GradTimetable,
  TimetableHistoryEntry
} from '../model/GradModels';
import {
  HitJobItem,
  MarketAiConfig,
  MarketFeedMeta,
  MarketIntelItem,
  sanitizeEnabledSourceIds
} from '../model/MarketModels';
import {
  BenbuSpendingSummary,
  CardBalance,
  CardSnapshot,
  CardTransaction
} from '../../feature/card/BenbuCardService';
import {
  FriendOccurrence,
  FriendPeriod,
  SavedFriendEntry,
  SharedTimetable
} from '../../feature/friends/GradFriendProtocol';
import {
  AcademicTalkItem,
  CultivationMilestone,
  GradBaseId,
  GradProfileConfig,
  GradTrackId,
  MilestoneCheckItem,
  MilestoneStatus,
  OutputKind,
  OutputStatus,
  PracticeLogEntry,
  ReimbursementItem,
  ReimbursementStatus,
  ResearchHubHelper,
  ResearchHubState,
  ResearchOutputItem
} from '../../feature/research/ResearchHubModels';
import { RainHomeworkItem, RainSyncReport } from '../../feature/campus/RainClassroomService';
import { DATA_REVISION_KEY } from '../theme/GradTheme';

const STORE_NAME: string = 'hit_grad_store';
const KEY_SESSION: string = 'grad_session_v1';
const KEY_TIMETABLES: string = 'grad_timetables_v1';
const KEY_ACTIVE_TT_ID: string = 'grad_active_tt_id_v1';
const KEY_EXAMS: string = 'grad_exams_v1';
const KEY_TASKS: string = 'grad_tasks_v1';
const KEY_GRADES_CACHE: string = 'grad_grades_cache_v1';
const KEY_PREV_GRADES_CACHE: string = 'grad_prev_grades_cache_v1';
const KEY_TIMETABLE_HISTORY: string = 'grad_timetable_history_v1';
const KEY_PRIVACY_ACCEPTED: string = 'grad_privacy_accepted_v1';
const KEY_MARKET_CONFIG: string = 'grad_market_config_v1';
const KEY_MARKET_ITEMS: string = 'grad_campus_notices_v2';
const KEY_MARKET_META: string = 'grad_campus_meta_v2';
const KEY_JOB_ITEMS: string = 'grad_job_items_v1';
const KEY_JOB_META: string = 'grad_job_meta_v1';
const KEY_APPEARANCE: string = 'grad_appearance_v1';
const KEY_CARD_SNAPSHOT: string = 'grad_card_snapshot_v1';
const KEY_FRIEND_ENTRIES: string = 'grad_friend_entries_v1';
const KEY_PROFILE: string = 'grad_profile_v1';
const KEY_RESEARCH_HUB: string = 'grad_research_hub_v1';
const KEY_RAIN_REPORT: string = 'grad_rain_report_v1';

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

  async upsertTimetable(tt: GradTimetable, setActive: boolean = true,
    historyReason: string = '课表更新前自动备份', preserveOldManual: boolean = true): Promise<void> {
    const list: GradTimetable[] = await this.loadTimetables();
    let replaced: boolean = false;
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].id === tt.id || (tt.termCode.length > 0 && list[i].termCode === tt.termCode)) {
        // 先保存历史快照（最多保留 20 个版本，支持一键回滚）
        if (list[i].courses.length > 0) {
          await this.pushTimetableHistory(list[i], historyReason);
        }
        // 仅在教务导入覆盖时保留原有手动添加的课程；用户主动编辑/删除课程时允许删空最后一门手动课
        if (preserveOldManual) {
          const manualCourses: GradCourse[] = list[i].courses.filter((c: GradCourse): boolean => c.manual);
          if (!tt.courses.some((c: GradCourse): boolean => c.manual) && manualCourses.length > 0) {
            for (let m: number = 0; m < manualCourses.length; m++) {
              tt.courses.push(manualCourses[m]);
            }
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
    const all: GradTimetable[] = await this.loadTimetables();
    const target: GradTimetable | undefined = all.find((t: GradTimetable): boolean => t.id === id);
    if (target !== undefined && target.courses.length > 0) {
      await this.pushTimetableHistory(target, '删除课表前自动备份');
    }
    const list: GradTimetable[] = all.filter((t: GradTimetable): boolean => t.id !== id);
    await this.saveTimetables(list);
    const activeId: string = await this.loadActiveTimetableId();
    if (activeId === id) {
      await this.saveActiveTimetableId(list.length > 0 ? list[0].id : '');
    }
  }

  // ==================== Timetable History (最近 20 个版本回滚) ====================

  private static decodeTimetableRecord(rec: Record<string, Object>): GradTimetable {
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
    return tt;
  }

  async loadTimetableHistory(): Promise<TimetableHistoryEntry[]> {
    const raw: string = await this.readString(KEY_TIMETABLE_HISTORY);
    if (raw.length === 0) return [];
    try {
      const arr: Object[] = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) return [];
      const out: TimetableHistoryEntry[] = [];
      for (let i: number = 0; i < arr.length; i++) {
        const rec: Record<string, Object> = arr[i] as Record<string, Object>;
        const entry: TimetableHistoryEntry = new TimetableHistoryEntry();
        entry.id = String(rec['id'] ?? '');
        entry.timetableId = String(rec['timetableId'] ?? '');
        entry.timetableName = String(rec['timetableName'] ?? '');
        entry.reason = String(rec['reason'] ?? '自动备份');
        entry.savedAt = Number(rec['savedAt'] ?? 0);
        const snapRaw: Object | undefined = rec['snapshot'];
        if (snapRaw !== undefined && snapRaw !== null && typeof snapRaw === 'object') {
          entry.snapshot = GradStorage.decodeTimetableRecord(snapRaw as Record<string, Object>);
        }
        if (entry.id.length > 0 && entry.snapshot.courses.length > 0) {
          out.push(entry);
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  async pushTimetableHistory(tt: GradTimetable, reason: string): Promise<void> {
    if (tt.courses.length === 0) return;
    const list: TimetableHistoryEntry[] = await this.loadTimetableHistory();
    const entry: TimetableHistoryEntry = new TimetableHistoryEntry();
    entry.timetableId = tt.id;
    entry.timetableName = tt.name || '未命名课表';
    entry.reason = reason;
    entry.savedAt = Date.now();
    entry.snapshot = GradStorage.decodeTimetableRecord(JSON.parse(JSON.stringify(tt)) as Record<string, Object>);
    list.unshift(entry);
    const trimmed: TimetableHistoryEntry[] = list.slice(0, 20);
    await this.writeString(KEY_TIMETABLE_HISTORY, JSON.stringify(trimmed));
  }

  async deleteTimetableHistory(entryId: string): Promise<void> {
    const list: TimetableHistoryEntry[] = (await this.loadTimetableHistory())
      .filter((e: TimetableHistoryEntry): boolean => e.id !== entryId);
    await this.writeString(KEY_TIMETABLE_HISTORY, JSON.stringify(list));
  }

  async restoreTimetableHistory(entryId: string): Promise<GradTimetable | undefined> {
    const list: TimetableHistoryEntry[] = await this.loadTimetableHistory();
    const target: TimetableHistoryEntry | undefined = list.find((e: TimetableHistoryEntry): boolean => e.id === entryId);
    if (target === undefined) return undefined;
    const restored: GradTimetable = GradStorage.decodeTimetableRecord(
      JSON.parse(JSON.stringify(target.snapshot)) as Record<string, Object>
    );
    restored.updatedAt = Date.now();
    await this.upsertTimetable(restored, true, '恢复历史版本前自动备份');
    return restored;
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

  async loadPreviousGradesCache(): Promise<GradGradeResult | undefined> {
    const raw: string = await this.readString(KEY_PREV_GRADES_CACHE);
    if (raw.length === 0) return undefined;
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
    const currentRaw: string = await this.readString(KEY_GRADES_CACHE);
    const nextRaw: string = JSON.stringify(result);
    if (currentRaw.length > 0 && currentRaw !== nextRaw && result.items.length > 0) {
      await this.writeString(KEY_PREV_GRADES_CACHE, currentRaw);
    }
    await this.writeString(KEY_GRADES_CACHE, nextRaw);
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
      if (tm === 'system' || tm === 'light' || tm === 'dark') cfg.themeMode = tm;
      if (typeof rec['liquidGlass'] === 'boolean') cfg.liquidGlass = rec['liquidGlass'] === true;
      const st: string = String(rec['timetableStyle'] ?? '').trim();
      if (st === 'capsule' || st === 'classic') cfg.timetableStyle = st;
      const pal: string = String(rec['paletteStyle'] ?? '').trim();
      if (pal === 'pastel' || pal === 'vivid') cfg.paletteStyle = pal;
      if (typeof rec['showRoom'] === 'boolean') cfg.showRoom = rec['showRoom'] === true;
      if (typeof rec['showTeacher'] === 'boolean') cfg.showTeacher = rec['showTeacher'] === true;
      if (typeof rec['fadePastCourses'] === 'boolean') cfg.fadePastCourses = rec['fadePastCourses'] === true;
      cfg.colorSeed = Number(rec['colorSeed'] ?? 0);
      const goal: number = Number(rec['creditGoal'] ?? 32);
      if (Number.isFinite(goal) && goal >= 1 && goal <= 200) {
        cfg.creditGoal = Math.round(goal * 10) / 10;
      }
      if (typeof rec['nickname'] === 'string') {
        cfg.nickname = String(rec['nickname']).trim().slice(0, 24);
      }
      return cfg;
    } catch (_) {
      return cfg;
    }
  }

  async saveAppearance(cfg: GradAppearanceConfig): Promise<void> {
    await this.writeString(KEY_APPEARANCE, JSON.stringify(cfg));
  }

  // ==================== Campus Card Snapshot & Ledger ====================

  async loadCardSnapshot(): Promise<CardSnapshot | undefined> {
    const raw: string = await this.readString(KEY_CARD_SNAPSHOT);
    if (raw.length === 0) {
      return undefined;
    }
    try {
      const rec: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const snap: CardSnapshot = new CardSnapshot();
      snap.studentId = String(rec['studentId'] ?? '');
      snap.updatedAt = Number(rec['updatedAt'] ?? 0);
      const bRec: Record<string, Object> | undefined = rec['balance'] as Record<string, Object> | undefined;
      if (bRec !== undefined && bRec !== null) {
        const bal: CardBalance = new CardBalance();
        bal.amount = String(bRec['amount'] ?? '');
        bal.status = String(bRec['status'] ?? '');
        bal.updatedAt = Number(bRec['updatedAt'] ?? 0);
        snap.balance = bal;
      }
      const sRec: Record<string, Object> | undefined = rec['spending'] as Record<string, Object> | undefined;
      if (sRec !== undefined && sRec !== null) {
        const sp: BenbuSpendingSummary = new BenbuSpendingSummary();
        sp.count = Number(sRec['count'] ?? 0);
        sp.skipped = Number(sRec['skipped'] ?? 0);
        sp.total = String(sRec['total'] ?? '0.00');
        sp.today = String(sRec['today'] ?? '0.00');
        sp.yesterday = String(sRec['yesterday'] ?? '0.00');
        sp.week = String(sRec['week'] ?? '0.00');
        sp.month = String(sRec['month'] ?? '0.00');
        if (Array.isArray(sRec['daily'])) {
          sp.daily = (sRec['daily'] as Object[]).map((n: Object): number => Number(n ?? 0));
        }
        snap.spending = sp;
      }
      if (Array.isArray(rec['transactions'])) {
        const tArr: Object[] = rec['transactions'] as Object[];
        const list: CardTransaction[] = [];
        for (let i: number = 0; i < tArr.length; i++) {
          const tRec: Record<string, Object> = tArr[i] as Record<string, Object>;
          const tx: CardTransaction = new CardTransaction();
          tx.id = String(tRec['id'] ?? '');
          tx.time = Number(tRec['time'] ?? 0);
          tx.cents = Number(tRec['cents'] ?? 0);
          tx.merchant = String(tRec['merchant'] ?? '');
          tx.type = String(tRec['type'] ?? '');
          if (tx.id.length > 0 && tx.time > 0) {
            list.push(tx);
          }
        }
        snap.transactions = list;
      }
      return snap;
    } catch (_) {
      return undefined;
    }
  }

  async saveCardSnapshot(snap: CardSnapshot): Promise<void> {
    await this.writeString(KEY_CARD_SNAPSHOT, JSON.stringify(snap));
  }

  // ==================== Friend Timetables (HITA1) ====================

  async loadFriendEntries(): Promise<SavedFriendEntry[]> {
    const raw: string = await this.readString(KEY_FRIEND_ENTRIES);
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr: Object[] = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) {
        return [];
      }
      const list: SavedFriendEntry[] = [];
      for (let i: number = 0; i < arr.length; i++) {
        const rec: Record<string, Object> = arr[i] as Record<string, Object>;
        const entry: SavedFriendEntry = new SavedFriendEntry();
        entry.token = String(rec['token'] ?? '');
        entry.nickname = String(rec['nickname'] ?? '');
        entry.shareId = String(rec['shareId'] ?? '');
        entry.importedAt = Number(rec['importedAt'] ?? 0);
        const tRec: Record<string, Object> | undefined = rec['table'] as Record<string, Object> | undefined;
        if (tRec !== undefined && tRec !== null) {
          const tb: SharedTimetable = new SharedTimetable();
          tb.shareId = String(tRec['shareId'] ?? entry.shareId);
          tb.nickname = String(tRec['nickname'] ?? entry.nickname);
          tb.mode = String(tRec['mode'] ?? 'busy');
          tb.timetableName = String(tRec['timetableName'] ?? '课表');
          tb.termName = String(tRec['termName'] ?? '学期');
          tb.startMillis = Number(tRec['startMillis'] ?? 0);
          tb.endMillis = Number(tRec['endMillis'] ?? 0);
          tb.courses = GradStorage.decodeStringArray(tRec['courses']);
          if (Array.isArray(tRec['periods'])) {
            const pArr: Object[] = tRec['periods'] as Object[];
            for (let pi: number = 0; pi < pArr.length; pi++) {
              const pObj: Record<string, Object> = pArr[pi] as Record<string, Object>;
              tb.periods.push(new FriendPeriod(Number(pObj['startMinute'] ?? 0), Number(pObj['endMinute'] ?? 0)));
            }
          }
          if (Array.isArray(tRec['occurrences'])) {
            const oArr: Object[] = tRec['occurrences'] as Object[];
            for (let oi: number = 0; oi < oArr.length; oi++) {
              const oObj: Record<string, Object> = oArr[oi] as Record<string, Object>;
              tb.occurrences.push(new FriendOccurrence(
                Number(oObj['startMillis'] ?? 0),
                Number(oObj['endMillis'] ?? 0),
                Number(oObj['courseIndex'] ?? -1),
                String(oObj['place'] ?? '')
              ));
            }
          }
          entry.table = tb;
        }
        if (entry.shareId.length > 0) {
          list.push(entry);
        }
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  async saveFriendEntries(entries: SavedFriendEntry[]): Promise<void> {
    await this.writeString(KEY_FRIEND_ENTRIES, JSON.stringify(entries));
  }

  // ==================== Profile & Research Hub (PhD / NSEE / Base) ====================

  async loadProfile(): Promise<GradProfileConfig> {
    const raw: string = await this.readString(KEY_PROFILE);
    const out: GradProfileConfig = new GradProfileConfig();
    if (raw.length === 0) {
      return out;
    }
    try {
      const obj: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const t: string = String(obj['track'] ?? 'master_academic');
      if (t === 'master_academic' || t === 'master_prof' || t === 'phd_academic' ||
        t === 'phd_nsee' || t === 'phd_direct') {
        out.track = t as GradTrackId;
      }
      const b: string = String(obj['baseId'] ?? 'harbin');
      if (b === 'harbin' || b === 'zhengzhou' || b === 'chongqing' ||
        b === 'suzhou' || b === 'beijing' || b === 'enterprise') {
        out.baseId = b as GradBaseId;
      }
      out.enterpriseCityKey = String(obj['enterpriseCityKey'] ?? 'beijing');
      out.customBaseName = String(obj['customBaseName'] ?? '');
      const tt: number = Number(obj['talkTarget'] ?? 10);
      out.talkTarget = Number.isFinite(tt) && tt >= 1 && tt <= 100 ? Math.round(tt) : 10;
      out.schoolAdvisor = String(obj['schoolAdvisor'] ?? '');
      out.enterpriseAdvisor = String(obj['enterpriseAdvisor'] ?? '');
      out.configured = obj['configured'] === true;
    } catch (_) {
    }
    return out;
  }

  async saveProfile(profile: GradProfileConfig): Promise<void> {
    await this.writeString(KEY_PROFILE, JSON.stringify(profile));
  }

  async loadResearchHub(trackFallback: GradTrackId = 'master_academic'): Promise<ResearchHubState> {
    const raw: string = await this.readString(KEY_RESEARCH_HUB);
    const state: ResearchHubState = new ResearchHubState();
    if (raw.length === 0) {
      return ResearchHubHelper.ensureInitialized(state, trackFallback);
    }
    try {
      const obj: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      state.initializedTrack = String(obj['initializedTrack'] ?? '');
      if (Array.isArray(obj['milestones'])) {
        const arr: Object[] = obj['milestones'] as Object[];
        for (let i: number = 0; i < arr.length; i++) {
          const rec: Record<string, Object> = arr[i] as Record<string, Object>;
          const m: CultivationMilestone = new CultivationMilestone();
          m.id = String(rec['id'] ?? '');
          m.title = String(rec['title'] ?? '');
          m.stage = String(rec['stage'] ?? '');
          const st: string = String(rec['status'] ?? 'todo');
          m.status = (st === 'doing' || st === 'done') ? st as MilestoneStatus : 'todo';
          m.targetDateYmd = String(rec['targetDateYmd'] ?? '');
          m.note = String(rec['note'] ?? '');
          m.templateLabel = String(rec['templateLabel'] ?? '');
          m.templateUrl = String(rec['templateUrl'] ?? '');
          m.linkedNoticeUrl = String(rec['linkedNoticeUrl'] ?? '');
          m.checklist = [];
          if (Array.isArray(rec['checklist'])) {
            const cArr: Object[] = rec['checklist'] as Object[];
            for (let j: number = 0; j < cArr.length; j++) {
              const cRec: Record<string, Object> = cArr[j] as Record<string, Object>;
              m.checklist.push(new MilestoneCheckItem(
                String(cRec['text'] ?? ''),
                cRec['done'] === true,
                String(cRec['id'] ?? '')
              ));
            }
          }
          if (m.title.length > 0) {
            state.milestones.push(m);
          }
        }
      }
      if (Array.isArray(obj['talks'])) {
        const arr: Object[] = obj['talks'] as Object[];
        for (let i: number = 0; i < arr.length; i++) {
          const rec: Record<string, Object> = arr[i] as Record<string, Object>;
          const t: AcademicTalkItem = new AcademicTalkItem();
          t.id = String(rec['id'] ?? '');
          t.title = String(rec['title'] ?? '');
          t.dateYmd = String(rec['dateYmd'] ?? '');
          t.speaker = String(rec['speaker'] ?? '');
          t.location = String(rec['location'] ?? '');
          t.sourceUrl = String(rec['sourceUrl'] ?? '');
          t.createdAt = Number(rec['createdAt'] ?? Date.now());
          if (t.title.length > 0) {
            state.talks.push(t);
          }
        }
      }
      if (Array.isArray(obj['outputs'])) {
        const arr: Object[] = obj['outputs'] as Object[];
        for (let i: number = 0; i < arr.length; i++) {
          const rec: Record<string, Object> = arr[i] as Record<string, Object>;
          const o: ResearchOutputItem = new ResearchOutputItem();
          o.id = String(rec['id'] ?? '');
          const k: string = String(rec['kind'] ?? 'paper');
          o.kind = (k === 'patent' || k === 'report' || k === 'prototype') ? k as OutputKind : 'paper';
          o.title = String(rec['title'] ?? '');
          o.venue = String(rec['venue'] ?? '');
          o.rankTag = String(rec['rankTag'] ?? '');
          const st: string = String(rec['status'] ?? 'writing');
          o.status = (st === 'idea' || st === 'writing' || st === 'submitted' || st === 'rebuttal' || st === 'accepted')
            ? st as OutputStatus : 'writing';
          o.abstractDdlYmd = String(rec['abstractDdlYmd'] ?? '');
          o.fullDdlYmd = String(rec['fullDdlYmd'] ?? '');
          o.rebuttalDdlYmd = String(rec['rebuttalDdlYmd'] ?? '');
          o.note = String(rec['note'] ?? '');
          o.updatedAt = Number(rec['updatedAt'] ?? Date.now());
          if (o.title.length > 0) {
            state.outputs.push(o);
          }
        }
      }
      if (Array.isArray(obj['practiceLogs'])) {
        const arr: Object[] = obj['practiceLogs'] as Object[];
        for (let i: number = 0; i < arr.length; i++) {
          const rec: Record<string, Object> = arr[i] as Record<string, Object>;
          const p: PracticeLogEntry = new PracticeLogEntry();
          p.id = String(rec['id'] ?? '');
          p.dateYmd = String(rec['dateYmd'] ?? '');
          p.periodLabel = String(rec['periodLabel'] ?? '');
          p.workDone = String(rec['workDone'] ?? '');
          p.issues = String(rec['issues'] ?? '');
          p.advisorFeedback = String(rec['advisorFeedback'] ?? '');
          p.createdAt = Number(rec['createdAt'] ?? Date.now());
          state.practiceLogs.push(p);
        }
      }
      if (Array.isArray(obj['reimbursements'])) {
        const arr: Object[] = obj['reimbursements'] as Object[];
        for (let i: number = 0; i < arr.length; i++) {
          const rec: Record<string, Object> = arr[i] as Record<string, Object>;
          const r: ReimbursementItem = new ReimbursementItem();
          r.id = String(rec['id'] ?? '');
          r.title = String(rec['title'] ?? '');
          r.category = String(rec['category'] ?? '差旅');
          r.amountYuan = Number(rec['amountYuan'] ?? 0);
          const st: string = String(rec['status'] ?? 'pending');
          r.status = (st === 'processing' || st === 'paid') ? st as ReimbursementStatus : 'pending';
          r.dateYmd = String(rec['dateYmd'] ?? '');
          r.voucherNo = String(rec['voucherNo'] ?? '');
          r.note = String(rec['note'] ?? '');
          if (r.title.length > 0) {
            state.reimbursements.push(r);
          }
        }
      }
    } catch (_) {
    }
    return ResearchHubHelper.ensureInitialized(state, trackFallback);
  }

  async saveResearchHub(state: ResearchHubState): Promise<void> {
    await this.writeString(KEY_RESEARCH_HUB, JSON.stringify(state));
  }

  /**
   * 导出本地课表、待办、考试、培养画像、科研台账与外观偏好为 JSON 备份文本。
   * 严格不包含任何教务 Cookie、学号或 BYOK API Key，避免隐私与凭据泄露。
   */
  async exportSafeBackupJson(): Promise<string> {
    const timetables: GradTimetable[] = await this.loadTimetables();
    const activeId: string = await this.loadActiveTimetableId();
    const tasks: GradTaskItem[] = await this.loadTasks();
    const exams: GradExamItem[] = await this.loadExams();
    const appearance: GradAppearanceConfig = await this.loadAppearance();
    const profile: GradProfileConfig = await this.loadProfile();
    const researchHub: ResearchHubState = await this.loadResearchHub(profile.track);
    const payload: Record<string, Object> = {
      'schema': 'hit-grad-backup-v2',
      'exportedAt': Date.now(),
      'activeTimetableId': activeId,
      'timetables': timetables,
      'tasks': tasks,
      'exams': exams,
      'appearance': appearance,
      'profile': profile,
      'researchHub': researchHub
    };
    return JSON.stringify(payload, null, 2);
  }

  /** 从安全 JSON 备份文本恢复课表、待办、考试、画像、科研台账与外观设置，返回恢复摘要。 */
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
    if (obj['profile'] !== undefined && obj['profile'] !== null && typeof obj['profile'] === 'object') {
      await this.writeString(KEY_PROFILE, JSON.stringify(obj['profile']));
    }
    if (obj['researchHub'] !== undefined && obj['researchHub'] !== null && typeof obj['researchHub'] === 'object') {
      await this.writeString(KEY_RESEARCH_HUB, JSON.stringify(obj['researchHub']));
    }
    return '已恢复 ' + ttCount.toString() + ' 份课表、' + taskCount.toString() + ' 条待办、' + examCount.toString() + ' 场考试及科研台账';
  }

  /** 读取本地缓存的长江雨课堂作业/考试同步结果（供今日页统一 DDL 雷达与桌面卡片直接展示）。 */
  async loadRainReport(): Promise<RainSyncReport | undefined> {
    const raw: string = await this.readString(KEY_RAIN_REPORT);
    if (raw.length === 0) return undefined;
    try {
      const obj: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const rep: RainSyncReport = new RainSyncReport();
      rep.courseCount = Number(obj['courseCount'] ?? 0) || 0;
      rep.syncedAt = Number(obj['syncedAt'] ?? 0) || 0;
      rep.accountId = String(obj['accountId'] ?? '');
      rep.note = String(obj['note'] ?? '');
      const rawItems: Object = obj['items'];
      if (Array.isArray(rawItems)) {
        const arr: Object[] = rawItems as Object[];
        for (let i: number = 0; i < arr.length; i++) {
          const r: Record<string, Object> = arr[i] as Record<string, Object>;
          const it: RainHomeworkItem = new RainHomeworkItem();
          it.id = String(r['id'] ?? '');
          it.courseName = String(r['courseName'] ?? '');
          it.title = String(r['title'] ?? '');
          it.kind = String(r['kind'] ?? 'homework');
          it.deadlineMs = Number(r['deadlineMs'] ?? 0) || 0;
          it.deadlineText = String(r['deadlineText'] ?? '');
          it.submitted = r['submitted'] === true;
          it.url = String(r['url'] ?? '');
          if (it.title.length > 0) rep.items.push(it);
        }
      }
      return rep;
    } catch (_) {
      return undefined;
    }
  }

  async saveRainReport(report: RainSyncReport | undefined): Promise<void> {
    if (report === undefined) {
      await this.writeString(KEY_RAIN_REPORT, '');
      return;
    }
    await this.writeString(KEY_RAIN_REPORT, JSON.stringify(report));
  }

  /** 安全退出本地演示模式：清除合成示例课表/成绩/待办/考试/卡片，不误删用户自己录入的真实数据。 */
  async exitDemoModeCleanly(): Promise<void> {
    const sess: GradSession | undefined = await this.loadSession();
    if (sess?.demoMode === true) {
      await this.clearSession();
    }
    const tts: GradTimetable[] = await this.loadTimetables();
    const realTts: GradTimetable[] = tts.filter((t: GradTimetable): boolean => !t.id.startsWith('demo_'));
    if (realTts.length !== tts.length) {
      await this.saveTimetables(realTts);
      await this.saveActiveTimetableId(realTts.length > 0 ? realTts[0].id : '');
    }
    const grades: GradGradeResult | undefined = await this.loadGradesCache();
    if (grades !== undefined && grades.items.some((g: GradGradeItem): boolean => g.courseCode.startsWith('DEMO'))) {
      await this.writeString(KEY_GRADES_CACHE, '');
    }
    const tasks: GradTaskItem[] = await this.loadTasks();
    const realTasks: GradTaskItem[] = tasks.filter((t: GradTaskItem): boolean => !t.id.startsWith('demo_'));
    if (realTasks.length !== tasks.length) {
      await this.saveTasks(realTasks);
    }
    const exams: GradExamItem[] = await this.loadExams();
    const realExams: GradExamItem[] = exams.filter((e: GradExamItem): boolean => !e.id.startsWith('demo_'));
    if (realExams.length !== exams.length) {
      await this.saveExams(realExams);
    }
    const card: CardSnapshot | undefined = await this.loadCardSnapshot();
    if (card !== undefined && card.studentId === 'DEMO') {
      await this.writeString(KEY_CARD_SNAPSHOT, '');
    }
    const rain: RainSyncReport | undefined = await this.loadRainReport();
    if (rain !== undefined && rain.accountId === 'DEMO') {
      await this.saveRainReport(undefined);
    }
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
