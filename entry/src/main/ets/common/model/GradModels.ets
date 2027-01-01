/**
 * GradModels.ets — 哈工大本部研究生核心数据模型。
 */

export function generateId(prefix: string = 'id'): string {
  const rand: string = Math.floor(Math.random() * 1000000).toString(36);
  return prefix + '_' + Date.now().toString(36) + '_' + rand;
}

export class BellPeriod {
  index: number = 1;
  startHour: number = 8;
  startMinute: number = 0;
  endHour: number = 8;
  endMinute: number = 50;

  constructor(index: number = 1, sh: number = 8, sm: number = 0, eh: number = 8, em: number = 50) {
    this.index = index;
    this.startHour = sh;
    this.startMinute = sm;
    this.endHour = eh;
    this.endMinute = em;
  }

  startMinutes(): number {
    return this.startHour * 60 + this.startMinute;
  }

  endMinutes(): number {
    return this.endHour * 60 + this.endMinute;
  }

  startLabel(): string {
    return this.startHour.toString().padStart(2, '0') + ':' + this.startMinute.toString().padStart(2, '0');
  }

  endLabel(): string {
    return this.endHour.toString().padStart(2, '0') + ':' + this.endMinute.toString().padStart(2, '0');
  }
}

/** 哈工大校本部官方标准作息时间表（12 节，08:00–22:15；下午 13:45 上课，晚间 18:30 上课）。 */
export function defaultBenbuGradSchedule(): BellPeriod[] {
  return [
    new BellPeriod(1, 8, 0, 8, 50),
    new BellPeriod(2, 8, 55, 9, 45),
    new BellPeriod(3, 10, 0, 10, 50),
    new BellPeriod(4, 10, 55, 11, 45),
    new BellPeriod(5, 13, 45, 14, 35),
    new BellPeriod(6, 14, 40, 15, 30),
    new BellPeriod(7, 15, 45, 16, 35),
    new BellPeriod(8, 16, 40, 17, 30),
    new BellPeriod(9, 18, 30, 19, 20),
    new BellPeriod(10, 19, 25, 20, 15),
    new BellPeriod(11, 20, 30, 21, 20),
    new BellPeriod(12, 21, 25, 22, 15)
  ];
}

/** 哈工大教学日历学期里程碑信息（供导入页与我的页面同步校历）。 */
export class HitCalendarInfo {
  termCode: string = '';
  startDateYmd: string = '';
  totalWeeks: number = 18;
  exactOfficial: boolean = false;
  calendarLabel: string = '';
}

export class GradTerm {
  yearCode: string = '';
  termCode: string = '';
  name: string = '';
  isCurrent: boolean = false;

  getCode(): string {
    return this.yearCode + this.termCode;
  }
}

export class GradCourse {
  id: string = generateId('course');
  name: string = '';
  teacher: string = '';
  classroom: string = '';
  courseProperty: string = '';
  /** 1=周一 ... 7=周日 */
  dayOfWeek: number = 1;
  /** 起始节次 1..12 */
  beginSection: number = 1;
  /** 连续节数 */
  sectionCount: number = 2;
  /** 上课周次列表 */
  weeks: number[] = [];
  /** 课程颜色索引 */
  colorIndex: number = 0;
  /** 是否手动添加/编辑 */
  manual: boolean = false;

  endSection(): number {
    return this.beginSection + this.sectionCount - 1;
  }

  weeksText(): string {
    if (this.weeks.length === 0) {
      return '';
    }
    const sorted: number[] = this.weeks.slice().sort((a: number, b: number): number => a - b);
    const parts: string[] = [];
    let start: number = sorted[0];
    let prev: number = sorted[0];
    for (let i: number = 1; i < sorted.length; i++) {
      if (sorted[i] === prev + 1) {
        prev = sorted[i];
      } else {
        parts.push(start === prev ? start.toString() : start.toString() + '-' + prev.toString());
        start = sorted[i];
        prev = sorted[i];
      }
    }
    parts.push(start === prev ? start.toString() : start.toString() + '-' + prev.toString());
    return parts.join(',') + '周';
  }
}

export class GradTimetable {
  id: string = generateId('tt');
  name: string = '';
  termCode: string = '';
  /** 第一教学周周一 00:00:00 的时间戳（毫秒） */
  startTimeMs: number = 0;
  totalWeeks: number = 20;
  courses: GradCourse[] = [];
  updatedAt: number = Date.now();
}

export class TimetableHistoryEntry {
  id: string = generateId('hist');
  timetableId: string = '';
  timetableName: string = '';
  reason: string = '';
  savedAt: number = Date.now();
  snapshot: GradTimetable = new GradTimetable();
}

export class GradGradeItem {
  courseName: string = '';
  courseCode: string = '';
  termName: string = '';
  credit: number = 0;
  scoreText: string = '';
  numericScore: number = -1;
  courseProperty: string = '';
}

export class GradGradeResult {
  items: GradGradeItem[] = [];
  includesAllTerms: boolean = false;
  fetchedAt: number = Date.now();
}

export class GradExamItem {
  id: string = generateId('exam');
  courseName: string = '';
  dateText: string = '';
  timeText: string = '';
  location: string = '';
  seat: string = '';
  note: string = '';
  timestampMs: number = 0;
}

export class GradTaskItem {
  id: string = generateId('task');
  title: string = '';
  /** 科研 / 组会 / 论文 / 作业 / 考试 */
  category: string = '科研';
  dueText: string = '';
  note: string = '';
  completed: boolean = false;
  createdAt: number = Date.now();
}

/**
 * 本部研究生双系统会话：
 *  - yjsglCookies：研究生管理系统 (yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080) 会话与网关凭据
 *  - gcourseCookies：研究生课程系统 (gcourse-hit-edu-cn.vpn.hit.edu.cn:1080) 独立会话与主机网关凭据
 * 两者独立存储，避免跨主机桥接时被 VPN 网关要求重新验证而误判整套会话过期。
 */
export class GradSession {
  /** 纯本地演示体验标记：开启时绝不向学校服务器发送任何网络请求 */
  demoMode: boolean = false;
  studentId: string = '';
  studentName: string = '';
  yjsglCookies: Map<string, string> = new Map<string, string>();
  gcourseCookies: Map<string, string> = new Map<string, string>();
  loginTimeMs: number = 0;
  gcourseSyncedAtMs: number = 0;
  expired: boolean = false;
  expiredReason: string = '';

  isLoggedIn(): boolean {
    return this.demoMode || this.yjsglCookies.size > 0;
  }

  hasGcourseSession(): boolean {
    if (this.demoMode) {
      return true;
    }
    const js: string = this.gcourseCookies.get('JSESSIONID') ?? '';
    return js.trim().length > 0;
  }

  static buildCookieHeader(cookies: Map<string, string>): string {
    const parts: string[] = [];
    cookies.forEach((value: string, key: string) => {
      if (key.trim().length > 0 && value.trim().length > 0) {
        parts.push(key.trim() + '=' + value.trim());
      }
    });
    return parts.join('; ');
  }

  static copyMap(src: Map<string, string>): Map<string, string> {
    const out: Map<string, string> = new Map<string, string>();
    src.forEach((v: string, k: string) => {
      out.set(k, v);
    });
    return out;
  }
}

export class GradNoticeItem {
  title: string = '';
  url: string = '';
  source: string = '';
  date: string = '';
}

export class GradPortalItem {
  title: string = '';
  subtitle: string = '';
  url: string = '';
  group: string = '';
  requiresVpn: boolean = false;

  constructor(title: string, subtitle: string, url: string, group: string, requiresVpn: boolean = false) {
    this.title = title;
    this.subtitle = subtitle;
    this.url = url;
    this.group = group;
    this.requiresVpn = requiresVpn;
  }
}

/** 外观与课表视图偏好（纯本地存储）。 */
export class GradAppearanceConfig {
  /** 'system' 跟随系统（默认，遵循 Apple HIG Dark Mode 规范）| 'light' 白天模式 | 'dark' 夜间模式 */
  themeMode: string = 'system';
  /** 是否启用液态玻璃沉浸光感（严格作用于悬浮功能层：底栏、半模态与浮动胶囊） */
  liquidGlass: boolean = true;
  /** 'capsule' 胶囊玻璃 | 'classic' 经典网格 */
  timetableStyle: string = 'capsule';
  /** 'pastel' 柔和玻璃 | 'vivid' 经典饱和 */
  paletteStyle: string = 'pastel';
  showRoom: boolean = true;
  showTeacher: boolean = false;
  fadePastCourses: boolean = false;
  colorSeed: number = 0;
  /** 研究生毕业学分目标（硕士默认 32，博士可自定义如 18） */
  creditGoal: number = 32;
  /** 本地自定义昵称（用于首页问候与好友课表分享） */
  nickname: string = '';
}
