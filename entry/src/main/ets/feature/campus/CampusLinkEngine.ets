/**
 * CampusLinkEngine.ets — 工大研助手 v2.0 跨模块智能联动引擎（纯逻辑，零 UI/Kit 依赖，可完整单测）。
 *
 * 五大核心能力：
 *  1. 封楼/停水停电通知 ↔ 课表教室智能交叉预警（命中即在课表与首页亮灯提示）；
 *  2. 统一动态 DDL 雷达（自动汇聚：考试 + 长江雨课堂作业 + 科研里程碑/论文截稿 + 待办）；
 *  3. 哈工大本部一二校区/科学园通勤校车实时倒计时与空教室快捷楼栋索引；
 *  4. 全局 Spotlight 跨模块万能搜索（课程 / 71校站通知 / 213办事窗口 / 教学楼导航 / 查人员直达）；
 *  5. 科研碎片 → 一键生成周五组会 Markdown/微信周报 & 桌面卡片/实况提醒精简快照。
 */
import {
  GradCourse,
  GradExamItem,
  GradTaskItem,
  GradTimetable
} from '../../common/model/GradModels';
import { MarketIntelItem } from '../../common/model/MarketModels';
import { GradTimeUtils, TodayCourseSlot } from '../../common/util/GradTimeUtils';
import { CardSnapshot } from '../card/BenbuCardService';
import {
  GradProfileConfig,
  OutputDeadlineInfo,
  PracticeLogEntry,
  ResearchHubHelper,
  ResearchHubState
} from '../research/ResearchHubModels';
import { HitBuildingInfo, HitCampusMap } from './HitCampusMap';
import { ContactSearchHit } from './HitContactsService';
import { RainHomeworkItem, RainSyncReport } from './RainClassroomService';

export class BuildingCourseAlert {
  buildingName: string = '';
  courseName: string = '';
  classroom: string = '';
  noticeTitle: string = '';
  noticeUrl: string = '';
  publishedAt: string = '';
  snippet: string = '';
}

export class UnifiedDeadlineItem {
  id: string = '';
  /** 'exam' | 'rain' | 'milestone' | 'output' | 'task' */
  source: string = 'task';
  sourceBadge: string = '待办';
  title: string = '';
  subtitle: string = '';
  dueText: string = '';
  daysLeft: number = 999;
  urgent: boolean = false;
  url: string = '';
}

export class ShuttleRouteInfo {
  id: string;
  name: string;
  fromStop: string;
  toStop: string;
  weekdayTimes: string[];
  weekendTimes: string[];
  note: string;

  constructor(id: string, name: string, fromStop: string, toStop: string,
    weekdayTimes: string[], weekendTimes: string[], note: string) {
    this.id = id;
    this.name = name;
    this.fromStop = fromStop;
    this.toStop = toStop;
    this.weekdayTimes = weekdayTimes;
    this.weekendTimes = weekendTimes;
    this.note = note;
  }
}

export class ShuttleNextStatus {
  route: ShuttleRouteInfo;
  nextTime: string = '';
  minutesUntil: number = -1;
  upcomingTimes: string[] = [];
  isWeekend: boolean = false;
  statusText: string = '';

  constructor(route: ShuttleRouteInfo) {
    this.route = route;
  }
}

export class SpotlightItem {
  /** 'course' | 'notice' | 'building' | 'contact' | 'people' */
  kind: string = 'notice';
  badge: string = '';
  title: string = '';
  subtitle: string = '';
  actionPayload: string = '';
  courseRef: GradCourse | undefined = undefined;
  buildingRef: HitBuildingInfo | undefined = undefined;
  noticeRef: MarketIntelItem | undefined = undefined;
}

export class WidgetCourseCompact {
  name: string = '';
  room: string = '';
  time: string = '';
  startMs: number = 0;
  endMs: number = 0;
  status: string = 'upcoming';
}

export class WidgetDdlCompact {
  badge: string = '';
  title: string = '';
  due: string = '';
  daysLeft: number = 0;
}

export class WidgetSnapshotPayload {
  updatedAt: number = 0;
  isDemo: boolean = false;
  weekNumber: number = 0;
  dateLabel: string = '';
  headline: string = '今日无课';
  subline: string = '打开工大研助手查看详情';
  nextStatus: string = 'idle'; // 'ongoing' | 'upcoming' | 'ddl' | 'idle'
  nextStartMs: number = 0;
  nextEndMs: number = 0;
  nextRoom: string = '';
  alertText: string = '';
  cardBalance: string = '';
  pendingTasks: number = 0;
  todayCourses: WidgetCourseCompact[] = [];
  ddls: WidgetDdlCompact[] = [];
}

const CLOSURE_KEYWORDS: string[] = [
  '封楼', '封闭', '停电', '停水', '停课', '调课', '教室调整', '教室变更', '考场', '四六级', '研究生招生考试', '检修', '施工'
];

/** 哈工大本部常用通勤班车参考时刻（支持工作日 / 双休日切换；如遇寒暑假或校方临时调整请以总务处最新公告为准） */
export const HIT_SHUTTLE_ROUTES: ShuttleRouteInfo[] = [
  new ShuttleRouteInfo(
    'c1_to_c2',
    '一校区 → 二校区',
    '一校区主楼前 / 电机楼侧',
    '二校区主楼前',
    ['07:10', '07:25', '07:40', '08:30', '09:30', '10:30', '11:45', '12:30', '13:10', '14:30', '15:30', '16:30', '17:20', '18:00', '19:30', '21:10'],
    ['07:30', '09:00', '11:30', '13:15', '15:30', '17:30', '20:30'],
    '早高峰 07:10-07:40 约 15 分钟一班，上车出示校园卡或电子校园卡'
  ),
  new ShuttleRouteInfo(
    'c2_to_c1',
    '二校区 → 一校区',
    '二校区主楼前',
    '一校区电机楼 / 主楼前',
    ['07:15', '07:35', '08:00', '09:00', '10:00', '11:00', '12:05', '13:00', '13:30', '15:00', '16:00', '17:00', '17:45', '18:30', '20:00', '21:40'],
    ['08:00', '09:30', '12:00', '14:00', '16:00', '18:00', '21:00'],
    '二区下课后 12:05 与 17:45 为高峰班次，建议提前 5 分钟候车'
  ),
  new ShuttleRouteInfo(
    'c1_to_sp',
    '一校区 ↔ 科学园步行/微循环',
    '一校区南门（西大直街/教化街）',
    '科学园 2H / 科创大厦',
    ['07:40', '08:15', '09:00', '11:40', '13:20', '17:15', '18:10', '20:30'],
    ['08:30', '11:40', '14:00', '17:30'],
    '一校区经护军街/教化桥步行至科学园约 12-15 分钟，冬季建议走地下通道'
  ),
  new ShuttleRouteInfo(
    'airport_bus',
    '机场大巴 2 号线（会展/教化参考）',
    '教化广场 / 哈工大附近站',
    '哈尔滨太平国际机场',
    ['05:30', '06:00', '06:30', '07:00', '07:30', '08:00', '09:00', '10:00', '11:00', '12:00', '13:00', '14:00', '15:00', '16:00', '17:00', '18:00', '19:00', '20:00'],
    ['05:30', '06:30', '07:30', '08:30', '09:30', '10:30', '12:00', '13:30', '15:00', '16:30', '18:00', '19:30'],
    '出差/寒暑假返乡参考时刻，车程约 50-65 分钟（雪天请预留充足时间）'
  )
];

export class CampusLinkEngine {
  /** 解析相对时间或 YYYY-MM-DD 文本，计算距离现在的天数（过去为负，今天为 0）。 */
  static daysUntilDateText(dateText: string, nowMs: number = Date.now()): number {
    const raw: string = dateText.trim();
    if (raw.length === 0) return 999;
    const mFull: RegExpExecArray | null = /(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})/.exec(raw);
    const now: Date = new Date(nowMs);
    const todayStart: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    if (mFull !== null) {
      const target: number = new Date(Number(mFull[1]), Number(mFull[2]) - 1, Number(mFull[3])).getTime();
      return Math.round((target - todayStart) / 86400000);
    }
    const mShort: RegExpExecArray | null = /(\d{1,2})[-/.月](\d{1,2})/.exec(raw);
    if (mShort !== null) {
      let y: number = now.getFullYear();
      const targetThisYear: number = new Date(y, Number(mShort[1]) - 1, Number(mShort[2])).getTime();
      let diff: number = Math.round((targetThisYear - todayStart) / 86400000);
      if (diff < -180) {
        const nextYear: number = new Date(y + 1, Number(mShort[1]) - 1, Number(mShort[2])).getTime();
        diff = Math.round((nextYear - todayStart) / 86400000);
      }
      return diff;
    }
    return 999;
  }

  /** 判断一条校内通知是否涉及封楼/教室变动且处于近期（14天内）。 */
  static isRecentBuildingClosureNotice(notice: MarketIntelItem, nowMs: number = Date.now()): boolean {
    const blob: string = (notice.title + ' ' + notice.summary + ' ' + notice.highlights.join(' ')).toLowerCase();
    const hasKeyword: boolean = notice.category === 'urgent' ||
      CLOSURE_KEYWORDS.some((kw: string): boolean => blob.includes(kw));
    if (!hasKeyword) {
      return false;
    }
    if (notice.publishedAt.trim().length > 0) {
      const days: number = CampusLinkEngine.daysUntilDateText(notice.publishedAt, nowMs);
      if (days !== 999 && days < -14) {
        return false;
      }
    }
    return true;
  }

  /** 将近期封楼/停电/调课通知与课表课程的教室自动交叉匹配。 */
  static matchBuildingAlerts(
    courses: GradCourse[],
    notices: MarketIntelItem[],
    nowMs: number = Date.now()
  ): BuildingCourseAlert[] {
    if (courses.length === 0 || notices.length === 0) {
      return [];
    }
    const recentUrgent: MarketIntelItem[] = notices.filter((n: MarketIntelItem): boolean =>
      CampusLinkEngine.isRecentBuildingClosureNotice(n, nowMs)
    );
    if (recentUrgent.length === 0) {
      return [];
    }

    const alerts: BuildingCourseAlert[] = [];
    const seenKeys: Set<string> = new Set<string>();
    for (let i: number = 0; i < courses.length; i++) {
      const c: GradCourse = courses[i];
      if (c.classroom.trim().length === 0) continue;
      const b: HitBuildingInfo | undefined = HitCampusMap.matchBuilding(c.classroom);
      if (b === undefined) continue;

      for (let j: number = 0; j < recentUrgent.length; j++) {
        const n: MarketIntelItem = recentUrgent[j];
        const blob: string = (n.title + ' ' + n.summary + ' ' + n.highlights.join(' ')).toLowerCase();
        const hitBuilding: boolean = blob.includes(b.name.toLowerCase()) ||
          b.aliases.some((al: string): boolean => al.length >= 2 && blob.includes(al.toLowerCase()));
        if (!hitBuilding) continue;

        const key: string = b.id + '|' + n.id;
        if (seenKeys.has(key)) continue;
        seenKeys.add(key);

        const alert: BuildingCourseAlert = new BuildingCourseAlert();
        alert.buildingName = b.name;
        alert.courseName = c.name;
        alert.classroom = c.classroom;
        alert.noticeTitle = n.title;
        alert.noticeUrl = n.sourceUrl;
        alert.publishedAt = n.publishedAt;
        alert.snippet = n.summary.length > 0 ? n.summary : n.highlights.join(' · ');
        alerts.push(alert);
        break;
      }
    }
    return alerts;
  }

  /** 汇聚考试、雨课堂作业、科研里程碑/论文截稿与带日期的待办，形成「统一动态 DDL 雷达」。 */
  static collectUnifiedDeadlines(
    exams: GradExamItem[],
    tasks: GradTaskItem[],
    rainReport: RainSyncReport | undefined,
    hub: ResearchHubState,
    nowMs: number = Date.now(),
    windowDays: number = 30
  ): UnifiedDeadlineItem[] {
    const out: UnifiedDeadlineItem[] = [];
    const now: Date = new Date(nowMs);
    const todayStart: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();

    // 1. 考试
    for (let i: number = 0; i < exams.length; i++) {
      const ex: GradExamItem = exams[i];
      const days: number = CampusLinkEngine.daysUntilDateText(ex.dateText, nowMs);
      if (days < -1 || (days !== 999 && days > windowDays)) continue;
      const it: UnifiedDeadlineItem = new UnifiedDeadlineItem();
      it.id = 'exam_' + ex.id;
      it.source = 'exam';
      it.sourceBadge = '考试';
      it.title = ex.courseName;
      it.subtitle = [ex.timeText, ex.location, ex.seat.length > 0 ? '座位 ' + ex.seat : '']
        .filter((s: string): boolean => s.length > 0).join(' · ');
      it.dueText = ex.dateText;
      it.daysLeft = days;
      it.urgent = days <= 3;
      out.push(it);
    }

    // 2. 长江雨课堂未交作业/测验/考试
    if (rainReport !== undefined && rainReport.items.length > 0) {
      for (let i: number = 0; i < rainReport.items.length; i++) {
        const rw: RainHomeworkItem = rainReport.items[i];
        if (rw.submitted) continue;
        let days: number = 999;
        if (rw.deadlineMs > 0) {
          days = Math.floor((rw.deadlineMs - todayStart) / 86400000);
        } else if (rw.deadlineText.length > 0) {
          days = CampusLinkEngine.daysUntilDateText(rw.deadlineText, nowMs);
        }
        if (days < -1 || (days !== 999 && days > windowDays)) continue;
        const it: UnifiedDeadlineItem = new UnifiedDeadlineItem();
        it.id = 'rain_' + rw.id;
        it.source = 'rain';
        it.sourceBadge = rw.kind === 'exam' ? '雨课堂考' : '雨课堂';
        it.title = rw.title;
        it.subtitle = rw.courseName;
        it.dueText = rw.deadlineText;
        it.daysLeft = days;
        it.urgent = days <= 2;
        it.url = rw.url;
        out.push(it);
      }
    }

    // 3. 科研中枢：成果截稿（摘要/全文/Rebuttal）+ 培养里程碑目标日期
    for (let i: number = 0; i < hub.outputs.length; i++) {
      const o = hub.outputs[i];
      if (o.status === 'accepted') continue;
      const ddl: OutputDeadlineInfo | undefined = ResearchHubHelper.activeOutputDeadline(o, nowMs);
      if (ddl === undefined || ddl.days < -1 || ddl.days > windowDays) continue;
      const it: UnifiedDeadlineItem = new UnifiedDeadlineItem();
      it.id = 'out_' + o.id;
      it.source = 'output';
      it.sourceBadge = ddl.label;
      it.title = o.title;
      it.subtitle = o.venue.length > 0 ? o.venue : '学术成果';
      it.dueText = ddl.ymd;
      it.daysLeft = ddl.days;
      it.urgent = ddl.days <= 5;
      out.push(it);
    }
    for (let i: number = 0; i < hub.milestones.length; i++) {
      const m = hub.milestones[i];
      if (m.status === 'done' || m.targetDateYmd.trim().length === 0) continue;
      const days: number = CampusLinkEngine.daysUntilDateText(m.targetDateYmd, nowMs);
      if (days < -1 || (days !== 999 && days > windowDays)) continue;
      const it: UnifiedDeadlineItem = new UnifiedDeadlineItem();
      it.id = 'ms_' + m.id;
      it.source = 'milestone';
      it.sourceBadge = '培养节点';
      it.title = m.title;
      it.subtitle = m.stage;
      it.dueText = m.targetDateYmd;
      it.daysLeft = days;
      it.urgent = days <= 7;
      out.push(it);
    }

    // 4. 未完成且标了截止时间的科研/课程待办（避免与雨课堂重复展示）
    for (let i: number = 0; i < tasks.length; i++) {
      const t: GradTaskItem = tasks[i];
      if (t.completed || t.dueText.trim().length === 0) continue;
      if (t.title.startsWith('[雨课堂]') && rainReport !== undefined && rainReport.items.length > 0) {
        continue;
      }
      const days: number = CampusLinkEngine.daysUntilDateText(t.dueText, nowMs);
      if (days === 999 || days < -1 || days > windowDays) continue;
      const it: UnifiedDeadlineItem = new UnifiedDeadlineItem();
      it.id = 'task_' + t.id;
      it.source = 'task';
      it.sourceBadge = t.category || '待办';
      it.title = t.title;
      it.subtitle = t.note;
      it.dueText = t.dueText;
      it.daysLeft = days;
      it.urgent = days <= 2;
      out.push(it);
    }

    out.sort((a: UnifiedDeadlineItem, b: UnifiedDeadlineItem): number => a.daysLeft - b.daysLeft);
    return out;
  }

  /** 计算哈工大各通勤班车线路的下一班发车倒计时。 */
  static computeShuttleStatuses(nowMs: number = Date.now(), forceWeekend?: boolean): ShuttleNextStatus[] {
    const now: Date = new Date(nowMs);
    const day: number = now.getDay(); // 0=Sun, 6=Sat
    const isWeekend: boolean = forceWeekend !== undefined ? forceWeekend : (day === 0 || day === 6);
    const curMin: number = now.getHours() * 60 + now.getMinutes();

    const list: ShuttleNextStatus[] = [];
    for (let i: number = 0; i < HIT_SHUTTLE_ROUTES.length; i++) {
      const route: ShuttleRouteInfo = HIT_SHUTTLE_ROUTES[i];
      const times: string[] = isWeekend ? route.weekendTimes : route.weekdayTimes;
      const st: ShuttleNextStatus = new ShuttleNextStatus(route);
      st.isWeekend = isWeekend;

      const upcoming: string[] = [];
      let nextMin: number = -1;
      for (let j: number = 0; j < times.length; j++) {
        const parts: string[] = times[j].split(':');
        if (parts.length !== 2) continue;
        const tMin: number = Number(parts[0]) * 60 + Number(parts[1]);
        if (tMin >= curMin) {
          upcoming.push(times[j]);
          if (nextMin < 0) {
            nextMin = tMin - curMin;
            st.nextTime = times[j];
          }
        }
      }
      st.upcomingTimes = upcoming.slice(0, 5);
      st.minutesUntil = nextMin;
      if (nextMin === 0) {
        st.statusText = '即将发车 (' + st.nextTime + ')';
      } else if (nextMin > 0 && nextMin < 60) {
        st.statusText = nextMin.toString() + ' 分钟后 · ' + st.nextTime;
      } else if (nextMin >= 60) {
        const h: number = Math.floor(nextMin / 60);
        const m: number = nextMin % 60;
        st.statusText = h.toString() + '小时' + (m > 0 ? m.toString() + '分' : '') + '后 · ' + st.nextTime;
      } else {
        st.nextTime = times.length > 0 ? times[0] : '--:--';
        st.statusText = '今日末班已发 · 明日首班 ' + st.nextTime;
      }
      list.push(st);
    }
    return list;
  }

  /** 全局 Spotlight 跨模块搜索（课程、教学楼、校内通知、办事窗口、教师主页快捷入口）。 */
  static spotlightSearch(
    query: string,
    tt: GradTimetable | undefined,
    notices: MarketIntelItem[],
    contactHits: ContactSearchHit[]
  ): SpotlightItem[] {
    const q: string = query.trim().toLowerCase();
    if (q.length === 0) return [];
    const results: SpotlightItem[] = [];

    // 1. 课表课程
    if (tt !== undefined) {
      for (let i: number = 0; i < tt.courses.length; i++) {
        const c: GradCourse = tt.courses[i];
        const blob: string = (c.name + ' ' + c.teacher + ' ' + c.classroom).toLowerCase();
        if (blob.includes(q)) {
          const it: SpotlightItem = new SpotlightItem();
          it.kind = 'course';
          it.badge = '课程';
          it.title = c.name;
          it.subtitle = [c.classroom, c.teacher, '第' + c.beginSection + '-' + c.endSection() + '节']
            .filter((s: string): boolean => s.length > 0).join(' · ');
          it.courseRef = c;
          results.push(it);
          if (results.length >= 4) break;
        }
      }
    }

    // 2. 教学楼与校园地标（一键步行导航）
    let bCount: number = 0;
    for (let i: number = 0; i < HitCampusMap.BUILDINGS.length; i++) {
      const b: HitBuildingInfo = HitCampusMap.BUILDINGS[i];
      const match: boolean = b.name.toLowerCase().includes(q) ||
        b.campus.toLowerCase().includes(q) ||
        b.aliases.some((a: string): boolean => a.toLowerCase().includes(q));
      if (match) {
        const it: SpotlightItem = new SpotlightItem();
        it.kind = 'building';
        it.badge = '导航';
        it.title = b.name;
        it.subtitle = b.campus + ' · ' + b.category + ' · 点击步行导航';
        it.buildingRef = b;
        results.push(it);
        bCount++;
        if (bCount >= 3) break;
      }
    }

    // 3. 校内官方通知缓存
    let nCount: number = 0;
    for (let i: number = 0; i < notices.length; i++) {
      const n: MarketIntelItem = notices[i];
      const blob: string = (n.title + ' ' + n.summary + ' ' + n.sourceName).toLowerCase();
      if (blob.includes(q)) {
        const it: SpotlightItem = new SpotlightItem();
        it.kind = 'notice';
        it.badge = n.category === 'urgent' ? '紧急' : '通知';
        it.title = n.title;
        it.subtitle = n.sourceName + (n.publishedAt.length > 0 ? ' · ' + n.publishedAt : '');
        it.actionPayload = n.sourceUrl;
        it.noticeRef = n;
        results.push(it);
        nCount++;
        if (nCount >= 5) break;
      }
    }

    // 4. 办事通讯录命中
    const cLimit: number = Math.min(contactHits.length, 4);
    for (let i: number = 0; i < cLimit; i++) {
      const h: ContactSearchHit = contactHits[i];
      const it: SpotlightItem = new SpotlightItem();
      it.kind = 'contact';
      it.badge = '办事';
      it.title = h.entry !== undefined
        ? (h.department.shortName + ' · ' + (h.entry.unit || h.entry.person))
        : h.department.name;
      it.subtitle = h.matchHint + (h.entry !== undefined && h.entry.phones.length > 0
        ? ' · ' + h.entry.phones[0]
        : (h.department.mainPhone.length > 0 ? ' · ' + h.department.mainPhone : ''));
      it.actionPayload = query.trim();
      results.push(it);
    }

    // 5. 始终附带一条「在哈工大公开教师主页检索」快捷入口
    const peopleHint: SpotlightItem = new SpotlightItem();
    peopleHint.kind = 'people';
    peopleHint.badge = '查导师';
    peopleHint.title = '在哈工大教师主页与 Crossref 学术库搜索「' + query.trim() + '」';
    peopleHint.subtitle = '查看官方主页、真实近5年论文画像与 AI 总结';
    peopleHint.actionPayload = query.trim();
    results.push(peopleHint);

    return results;
  }

  /** 一键汇总实践日志、论文成果、培养节点与已完成待办，生成可直接发给导师的 Markdown/微信周报。 */
  static generateWeeklyMeetingReport(
    profile: GradProfileConfig,
    hub: ResearchHubState,
    tasks: GradTaskItem[],
    nowMs: number = Date.now()
  ): string {
    const todayStr: string = ResearchHubHelper.todayYmd(nowMs);
    const trackLabel: string = ResearchHubHelper.trackOption(profile.track).label;
    const baseLabel: string = ResearchHubHelper.baseLabel(profile);
    const lines: string[] = [];
    lines.push('【科研与学习周报 · ' + todayStr + '】');
    lines.push('培养方向：' + trackLabel + ' · ' + baseLabel);
    if (profile.schoolAdvisor.trim().length > 0) {
      lines.push('校内导师：' + profile.schoolAdvisor.trim() +
        (profile.enterpriseAdvisor.trim().length > 0 ? ' / 企业导师：' + profile.enterpriseAdvisor.trim() : ''));
    }
    lines.push('');

    lines.push('一、本周核心进展');
    let progressCount: number = 0;
    const recentLogs: PracticeLogEntry[] = hub.practiceLogs.slice(0, 3);
    for (let i: number = 0; i < recentLogs.length; i++) {
      const log: PracticeLogEntry = recentLogs[i];
      if (log.workDone.trim().length > 0) {
        progressCount++;
        lines.push(progressCount.toString() + '. [' + (log.periodLabel || log.dateYmd) + '] ' + log.workDone.trim());
      }
    }
    const doneTasks: GradTaskItem[] = tasks.filter((t: GradTaskItem): boolean => t.completed).slice(0, 4);
    for (let i: number = 0; i < doneTasks.length; i++) {
      progressCount++;
      lines.push(progressCount.toString() + '. [已完成' + (doneTasks[i].category || '任务') + '] ' + doneTasks[i].title);
    }
    const activeOutputs = hub.outputs.filter((o): boolean => o.status !== 'accepted').slice(0, 3);
    for (let i: number = 0; i < activeOutputs.length; i++) {
      const o = activeOutputs[i];
      progressCount++;
      lines.push(progressCount.toString() + '. [成果推进 · ' + ResearchHubHelper.outputStatusLabel(o.status) + '] ' +
        o.title + (o.venue.length > 0 ? '（目标：' + o.venue + '）' : ''));
    }
    if (progressCount === 0) {
      lines.push('1. （暂无已记录进展，可在科研中枢「实践/待办」中补充实验记录）');
    }

    lines.push('');
    lines.push('二、待讨论与遇到的问题');
    let issueCount: number = 0;
    for (let i: number = 0; i < recentLogs.length; i++) {
      if (recentLogs[i].issues.trim().length > 0) {
        issueCount++;
        lines.push(issueCount.toString() + '. ' + recentLogs[i].issues.trim());
      }
    }
    if (issueCount === 0) {
      lines.push('1. 目前按计划推进中，无阻塞项。');
    }

    lines.push('');
    lines.push('三、下周计划与临近节点');
    let planCount: number = 0;
    const ddls: UnifiedDeadlineItem[] = CampusLinkEngine.collectUnifiedDeadlines([], tasks, undefined, hub, nowMs, 21);
    const maxPlan: number = Math.min(ddls.length, 4);
    for (let i: number = 0; i < maxPlan; i++) {
      planCount++;
      const d: UnifiedDeadlineItem = ddls[i];
      lines.push(planCount.toString() + '. [' + d.sourceBadge + '] ' + d.title +
        (d.dueText.length > 0 ? '（截止 ' + d.dueText + '，剩余 ' + Math.max(0, d.daysLeft) + ' 天）' : ''));
    }
    const openTasks: GradTaskItem[] = tasks.filter((t: GradTaskItem): boolean => !t.completed).slice(0, 3);
    for (let i: number = 0; i < openTasks.length && planCount < 5; i++) {
      if (ddls.some((d: UnifiedDeadlineItem): boolean => d.title === openTasks[i].title)) continue;
      planCount++;
      lines.push(planCount.toString() + '. ' + openTasks[i].title);
    }
    if (planCount === 0) {
      lines.push('1. 继续推进实验与论文撰写。');
    }

    return lines.join('\n');
  }

  /** 构建给鸿蒙万能卡片与 Android 桌面小组件/通知栏看板共用的轻量 JSON 快照。 */
  static buildWidgetSnapshot(
    tt: GradTimetable | undefined,
    exams: GradExamItem[],
    tasks: GradTaskItem[],
    rainReport: RainSyncReport | undefined,
    hub: ResearchHubState,
    notices: MarketIntelItem[],
    cardSnap: CardSnapshot | undefined,
    isDemo: boolean,
    nowMs: number = Date.now()
  ): WidgetSnapshotPayload {
    const snap: WidgetSnapshotPayload = new WidgetSnapshotPayload();
    snap.updatedAt = nowMs;
    snap.isDemo = isDemo;
    snap.weekNumber = tt !== undefined ? GradTimeUtils.currentWeek(tt, nowMs) : 0;
    snap.dateLabel = GradTimeUtils.formatDateCn(nowMs);
    snap.pendingTasks = tasks.filter((t: GradTaskItem): boolean => !t.completed).length;
    snap.cardBalance = cardSnap !== undefined && cardSnap.balance.amount.length > 0 ? cardSnap.balance.amount : '';

    const slots: TodayCourseSlot[] = GradTimeUtils.todaySlots(tt, nowMs);
    for (let i: number = 0; i < slots.length && i < 6; i++) {
      const s: TodayCourseSlot = slots[i];
      const item: WidgetCourseCompact = new WidgetCourseCompact();
      item.name = s.course.name;
      item.room = s.course.classroom;
      item.time = s.startLabel + '-' + s.endLabel;
      item.startMs = s.startMs;
      item.endMs = s.endMs;
      item.status = s.status;
      snap.todayCourses.push(item);
    }

    const todayCoursesRaw: GradCourse[] = slots.map((s: TodayCourseSlot): GradCourse => s.course);
    const alerts: BuildingCourseAlert[] = CampusLinkEngine.matchBuildingAlerts(todayCoursesRaw, notices, nowMs);
    if (alerts.length > 0) {
      snap.alertText = '⚠ ' + alerts[0].buildingName + '：' + alerts[0].noticeTitle;
    }

    const ddls: UnifiedDeadlineItem[] = CampusLinkEngine.collectUnifiedDeadlines(
      exams, tasks, rainReport, hub, nowMs, 30
    );
    for (let i: number = 0; i < ddls.length && i < 3; i++) {
      const d: UnifiedDeadlineItem = ddls[i];
      const dc: WidgetDdlCompact = new WidgetDdlCompact();
      dc.badge = d.sourceBadge;
      dc.title = d.title;
      dc.due = d.dueText;
      dc.daysLeft = d.daysLeft;
      snap.ddls.push(dc);
    }

    const ongoing: TodayCourseSlot | undefined = slots.find((s: TodayCourseSlot): boolean => s.status === 'ongoing');
    const upcoming: TodayCourseSlot | undefined = slots.find((s: TodayCourseSlot): boolean => s.status === 'upcoming');
    if (ongoing !== undefined) {
      snap.nextStatus = 'ongoing';
      snap.headline = ongoing.course.name;
      snap.subline = '正在上课 · ' + (ongoing.course.classroom || '教室待定') + ' · ' + ongoing.endLabel + ' 下课';
      snap.nextStartMs = ongoing.startMs;
      snap.nextEndMs = ongoing.endMs;
      snap.nextRoom = ongoing.course.classroom;
    } else if (upcoming !== undefined) {
      const mins: number = Math.max(1, Math.round((upcoming.startMs - nowMs) / 60000));
      snap.nextStatus = 'upcoming';
      snap.headline = upcoming.course.name;
      snap.subline = (mins < 60 ? mins + '分钟后' : upcoming.startLabel) + ' · ' + (upcoming.course.classroom || '教室待定');
      snap.nextStartMs = upcoming.startMs;
      snap.nextEndMs = upcoming.endMs;
      snap.nextRoom = upcoming.course.classroom;
    } else if (ddls.length > 0) {
      const top: UnifiedDeadlineItem = ddls[0];
      snap.nextStatus = 'ddl';
      snap.headline = '[' + top.sourceBadge + '] ' + top.title;
      snap.subline = top.daysLeft <= 0 ? '今天截止 · ' + top.dueText : ('还有 ' + top.daysLeft + ' 天 · ' + top.dueText);
    } else {
      snap.nextStatus = 'idle';
      snap.headline = tt === undefined ? '点击导入研究生课表' : '今日课程已全部结束';
      snap.subline = snap.pendingTasks > 0
        ? ('还有 ' + snap.pendingTasks + ' 项科研/学习待办')
        : '专注科研，保持节奏';
    }
    return snap;
  }
}
