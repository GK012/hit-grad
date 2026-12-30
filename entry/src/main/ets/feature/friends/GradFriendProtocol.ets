/**
 * GradFriendProtocol.ets — 好友课表与多人共同空闲对比纯逻辑（100% 兼容 HITA1 口令协议，支持 Node 单元测试）。
 *
 * 与 HITA NEXT / HITA Android / HITA Aura 互通：
 *  - 支持生成 HITA1 课表口令（默认仅分享忙闲，可选含课程与教室）；
 *  - 统一按 Asia/Shanghai 绝对时间戳比较不同校区/院系作息；
 *  - 计算多人按周共同空闲格子及连续空闲时段。
 */
import {
  BellPeriod,
  defaultBenbuGradSchedule,
  GradCourse,
  GradTimetable
} from '../../common/model/GradModels';

export const HITA1_PREFIX: string = 'HITA1:';
const MAX_MESSAGE: number = 131072;
const MAX_TOKEN: number = 65536;
const DAY_MS: number = 86400000;
const WEEK_MS: number = 7 * DAY_MS;
const MINUTE_MS: number = 60000;
const SHANGHAI_MS: number = 8 * 3600000;
const ZONE: string = 'Asia/Shanghai';
const INVALID_TOKEN_MSG: string = '课表口令内容有误，请让好友重新分享';
const TOO_LONG_MSG: string = '课表口令过长，请尝试仅分享忙闲';

export class FriendPeriod {
  startMinute: number = 0;
  endMinute: number = 0;

  constructor(startMinute: number, endMinute: number) {
    this.startMinute = startMinute;
    this.endMinute = endMinute;
  }
}

export class FriendOccurrence {
  startMillis: number = 0;
  endMillis: number = 0;
  courseIndex: number = -1;
  place: string = '';

  constructor(startMillis: number, endMillis: number, courseIndex: number = -1, place: string = '') {
    this.startMillis = startMillis;
    this.endMillis = endMillis;
    this.courseIndex = courseIndex;
    this.place = place;
  }
}

export class SharedTimetable {
  shareId: string = '';
  nickname: string = '';
  mode: string = 'busy'; // 'busy' | 'full'
  timetableName: string = '课表';
  termName: string = '学期';
  startMillis: number = 0;
  endMillis: number = 0;
  periods: FriendPeriod[] = [];
  courses: string[] = [];
  occurrences: FriendOccurrence[] = [];
}

export class SavedFriendEntry {
  token: string = '';
  nickname: string = '';
  shareId: string = '';
  importedAt: number = 0;
  table: SharedTimetable = new SharedTimetable();
}

export class FriendSlot {
  day: number = 1;
  period: number = 1;
  from: number = 0;
  to: number = 0;
  busy: string[] = [];
  unknown: string[] = [];
  details: string[] = [];
  busyBefore: boolean = false;

  constructor(day: number, period: number, from: number, to: number) {
    this.day = day;
    this.period = period;
    this.from = from;
    this.to = to;
  }

  get free(): boolean {
    return this.busy.length === 0 && this.unknown.length === 0;
  }
}

type WireRow = (number | string)[];

interface WireTimetable {
  v: number;
  id: string;
  n: string;
  m: string;
  t: WireRow;
  p: number[][];
  c?: string[];
  e: WireRow[];
}

function verify(cond: boolean, msg: string = INVALID_TOKEN_MSG): void {
  if (!cond) {
    throw new Error(msg);
  }
}

function dayStartShanghai(ms: number): number {
  return Math.floor((ms + SHANGHAI_MS) / DAY_MS) * DAY_MS - SHANGHAI_MS;
}

function mondayShanghai(ms: number): number {
  const day: number = dayStartShanghai(ms);
  const dow: number = new Date(day + SHANGHAI_MS).getUTCDay();
  return day - ((dow + 6) % 7) * DAY_MS;
}

function validTime(ms: number): boolean {
  return Number.isInteger(ms) &&
    ms >= Date.UTC(2000, 0, 1) - SHANGHAI_MS &&
    ms < Date.UTC(2100, 0, 1) - SHANGHAI_MS;
}

function generateUuidV4(): string {
  const hex: string = '0123456789abcdef';
  let out: string = '';
  for (let i: number = 0; i < 36; i++) {
    if (i === 8 || i === 13 || i === 18 || i === 23) {
      out += '-';
    } else if (i === 14) {
      out += '4';
    } else if (i === 19) {
      out += hex[(Math.floor(Math.random() * 4) + 8)];
    } else {
      out += hex[Math.floor(Math.random() * 16)];
    }
  }
  return out;
}

export class GradFriendProtocol {
  /** 从任意粘贴的分享消息中提取单个 HITA1: 口令。 */
  static extractToken(message: string): string {
    if (message.length > MAX_MESSAGE) {
      throw new Error('分享消息过长，请只粘贴课表口令');
    }
    const marker: RegExp = /HITA(\d+):/g;
    const match: RegExpExecArray | null = marker.exec(message);
    if (match === null) {
      throw new Error('未识别到 HITA1 课表口令');
    }
    if (marker.exec(message) !== null) {
      throw new Error('请一次只导入一份课表口令');
    }
    if (match[1] !== '1') {
      throw new Error('暂不支持此版本的课表口令');
    }
    const start: number = match.index + HITA1_PREFIX.length;
    const stop: RegExp = /[\s，。；：！？、（）【】《》“”‘’,.!?;:()\[\]<>"']/;
    let end: number = start;
    while (end < message.length && !stop.test(message[end])) {
      end++;
    }
    if (end - match.index > MAX_TOKEN) {
      throw new Error(TOO_LONG_MSG);
    }
    const payload: string = message.slice(start, end);
    verify(/^[A-Za-z0-9_-]+$/.test(payload) && payload.length % 4 !== 1);
    return HITA1_PREFIX + payload;
  }

  /** 将本地研究生 GradTimetable 转换为 HITA1 SharedTimetable 快照。 */
  static fromGradTimetable(
    tt: GradTimetable,
    nickname: string,
    full: boolean = false,
    shareId: string = ''
  ): SharedTimetable {
    const cleanName: string = nickname.trim();
    if (cleanName.length === 0) {
      throw new Error('请填写分享昵称');
    }
    if (tt.startTimeMs <= 0) {
      throw new Error('课表缺少有效的开学日期');
    }
    const totalWeeks: number = Math.max(1, Math.min(30, tt.totalWeeks || 20));
    const firstMonday: number = mondayShanghai(tt.startTimeMs);
    const endMillis: number = firstMonday + totalWeeks * WEEK_MS - MINUTE_MS;
    const bells: BellPeriod[] = defaultBenbuGradSchedule();

    const out: SharedTimetable = new SharedTimetable();
    out.shareId = shareId.trim().length > 0 ? shareId.trim().toLowerCase() : generateUuidV4();
    out.nickname = cleanName;
    out.mode = full ? 'full' : 'busy';
    out.timetableName = full ? (tt.name.trim() || '研究生课表') : '课表';
    out.termName = full ? (tt.termCode.trim() || '学期') : '学期';
    out.startMillis = firstMonday;
    out.endMillis = endMillis;
    for (let i: number = 0; i < bells.length; i++) {
      out.periods.push(new FriendPeriod(bells[i].startMinutes(), bells[i].endMinutes()));
    }

    for (let i: number = 0; i < tt.courses.length; i++) {
      const c: GradCourse = tt.courses[i];
      if (c.dayOfWeek < 1 || c.dayOfWeek > 7 || c.beginSection < 1 || c.beginSection > bells.length) {
        continue;
      }
      const startBell: BellPeriod = bells[c.beginSection - 1];
      const endIdx: number = Math.min(bells.length - 1, c.endSection() - 1);
      const endBell: BellPeriod = bells[endIdx];
      let courseIdx: number = -1;
      if (full) {
        const cname: string = c.name.trim() || '课程';
        courseIdx = out.courses.indexOf(cname);
        if (courseIdx < 0) {
          courseIdx = out.courses.length;
          out.courses.push(cname);
        }
      }
      for (let wi: number = 0; wi < c.weeks.length; wi++) {
        const w: number = c.weeks[wi];
        if (w < 1 || w > totalWeeks) {
          continue;
        }
        const dayBase: number = firstMonday + ((w - 1) * 7 + (c.dayOfWeek - 1)) * DAY_MS;
        const sMs: number = dayBase + startBell.startMinutes() * MINUTE_MS;
        const eMs: number = dayBase + endBell.endMinutes() * MINUTE_MS;
        if (eMs > sMs) {
          out.occurrences.push(new FriendOccurrence(sMs, eMs, courseIdx, full ? c.classroom.trim() : ''));
        }
      }
    }

    if (out.occurrences.length === 0) {
      throw new Error('当前课表暂无可分享的课程安排');
    }
    return out;
  }

  /** 将 SharedTimetable 序列化为 HITA1 Wire JSON 字符串。 */
  static serializeWireJson(schedule: SharedTimetable): string {
    GradFriendProtocol.validate(schedule);
    const full: boolean = schedule.mode === 'full';
    const sorted: FriendOccurrence[] = GradFriendProtocol.orderedOccurrences(schedule);
    const wire: WireTimetable = {
      v: 1,
      id: schedule.shareId.toLowerCase(),
      n: schedule.nickname.trim(),
      m: schedule.mode,
      t: [
        full ? schedule.timetableName : '课表',
        full ? schedule.termName : '学期',
        schedule.startMillis,
        schedule.endMillis,
        ZONE
      ],
      p: schedule.periods.map((p: FriendPeriod): number[] => [p.startMinute, p.endMinute]),
      c: full ? schedule.courses : undefined,
      e: sorted.map((e: FriendOccurrence): WireRow =>
        full ? [e.courseIndex, e.startMillis, e.endMillis, e.place] : [e.startMillis, e.endMillis])
    };
    return JSON.stringify(wire);
  }

  /** 将 HITA1 Wire JSON 反序列化为 SharedTimetable。 */
  static deserializeWireJson(json: string): SharedTimetable {
    const wire: WireTimetable = JSON.parse(json) as WireTimetable;
    verify(wire !== null && typeof wire === 'object');
    verify(wire.v === 1 && (wire.m === 'full' || wire.m === 'busy'));
    verify(typeof wire.id === 'string' && typeof wire.n === 'string');
    verify(Array.isArray(wire.t) && wire.t.length === 5 && wire.t[4] === ZONE);
    verify(Array.isArray(wire.p) && wire.p.length > 0 && wire.p.length <= 48);
    verify(Array.isArray(wire.e) && wire.e.length <= 4096);

    const out: SharedTimetable = new SharedTimetable();
    out.shareId = wire.id.toLowerCase();
    out.nickname = wire.n.trim();
    out.mode = wire.m;
    out.timetableName = String(wire.t[0] ?? '课表');
    out.termName = String(wire.t[1] ?? '学期');
    out.startMillis = Number(wire.t[2]);
    out.endMillis = Number(wire.t[3]);

    for (let i: number = 0; i < wire.p.length; i++) {
      const p: number[] = wire.p[i];
      verify(Array.isArray(p) && p.length === 2);
      out.periods.push(new FriendPeriod(p[0], p[1]));
    }
    if (wire.m === 'full') {
      verify(Array.isArray(wire.c));
      out.courses = (wire.c as string[]).slice();
    }
    for (let i: number = 0; i < wire.e.length; i++) {
      const row: WireRow = wire.e[i];
      verify(Array.isArray(row) && row.length === (wire.m === 'full' ? 4 : 2));
      if (wire.m === 'full') {
        out.occurrences.push(new FriendOccurrence(
          Number(row[1]), Number(row[2]), Number(row[0]), String(row[3] ?? '')
        ));
      } else {
        out.occurrences.push(new FriendOccurrence(Number(row[0]), Number(row[1])));
      }
    }
    GradFriendProtocol.validate(out);
    out.occurrences = GradFriendProtocol.orderedOccurrences(out);
    return out;
  }

  private static validate(schedule: SharedTimetable): void {
    verify(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(schedule.shareId));
    verify(schedule.mode === 'busy' || schedule.mode === 'full');
    verify(schedule.nickname.trim().length > 0 && schedule.nickname.trim().length <= 40);
    verify(validTime(schedule.startMillis) && validTime(schedule.endMillis) &&
      schedule.endMillis > schedule.startMillis && schedule.endMillis - schedule.startMillis <= DAY_MS * 370);
    verify(schedule.periods.length > 0 && schedule.periods.length <= 48);
    verify(schedule.occurrences.length > 0 && schedule.occurrences.length <= 4096);
  }

  private static orderedOccurrences(schedule: SharedTimetable): FriendOccurrence[] {
    const sorted: FriendOccurrence[] = schedule.occurrences.slice().sort(
      (a: FriendOccurrence, b: FriendOccurrence): number =>
        a.startMillis - b.startMillis || a.endMillis - b.endMillis || a.courseIndex - b.courseIndex
    );
    if (schedule.mode === 'full') {
      return sorted;
    }
    const merged: FriendOccurrence[] = [];
    for (let i: number = 0; i < sorted.length; i++) {
      const e: FriendOccurrence = sorted[i];
      const prev: FriendOccurrence | undefined = merged[merged.length - 1];
      if (prev !== undefined && e.startMillis <= prev.endMillis &&
        dayStartShanghai(prev.startMillis) === dayStartShanghai(e.startMillis)) {
        prev.endMillis = Math.max(prev.endMillis, e.endMillis);
      } else {
        merged.push(new FriendOccurrence(e.startMillis, e.endMillis));
      }
    }
    return merged;
  }

  static weekCount(table: SharedTimetable): number {
    return Math.max(1, Math.floor((mondayShanghai(table.endMillis) - mondayShanghai(table.startMillis)) / WEEK_MS) + 1);
  }

  static weekOf(table: SharedTimetable, nowMs: number): number {
    const w: number = Math.floor((nowMs - mondayShanghai(table.startMillis)) / WEEK_MS) + 1;
    return Math.max(1, Math.min(GradFriendProtocol.weekCount(table), w));
  }

  /** 计算指定周次我与勾选好友的共同空闲矩阵（7 天 × 节次）。 */
  static compareWeek(own: SharedTimetable, friends: SharedTimetable[], week: number): FriendSlot[] {
    const weekStart: number = mondayShanghai(own.startMillis) + (week - 1) * WEEK_MS;
    const slots: FriendSlot[] = [];
    for (let day: number = 1; day <= 7; day++) {
      const dayBase: number = weekStart + (day - 1) * DAY_MS;
      for (let i: number = 0; i < own.periods.length; i++) {
        const p: FriendPeriod = own.periods[i];
        slots.push(new FriendSlot(day, i + 1, dayBase + p.startMinute * MINUTE_MS, dayBase + p.endMinute * MINUTE_MS));
      }
    }
    GradFriendProtocol.markTable(slots, own, weekStart);
    for (let i: number = 0; i < friends.length; i++) {
      GradFriendProtocol.markTable(slots, friends[i], weekStart);
    }
    return slots;
  }

  private static markTable(slots: FriendSlot[], table: SharedTimetable, weekStart: number): void {
    const first: number = dayStartShanghai(table.startMillis);
    const after: number = dayStartShanghai(table.endMillis) + DAY_MS;
    const events: FriendOccurrence[] = table.occurrences.filter((ev: FriendOccurrence): boolean =>
      ev.startMillis < weekStart + WEEK_MS && ev.endMillis > weekStart
    ).sort((a: FriendOccurrence, b: FriendOccurrence): number => a.startMillis - b.startMillis);

    for (let i: number = 0; i < slots.length; i++) {
      const slot: FriendSlot = slots[i];
      if (table.occurrences.length === 0 || !(first <= slot.from && slot.to <= after)) {
        slot.unknown.push(table.nickname);
        continue;
      }
      let isBusy: boolean = false;
      const details: string[] = [];
      for (let j: number = 0; j < events.length; j++) {
        const ev: FriendOccurrence = events[j];
        if (ev.startMillis >= slot.to) {
          break;
        }
        if (ev.endMillis <= slot.from) {
          continue;
        }
        isBusy = true;
        if (table.mode === 'full') {
          const courseName: string = table.courses[ev.courseIndex] || '有课';
          const line: string = table.nickname + ' · ' + courseName + (ev.place.length > 0 ? ' · ' + ev.place : '');
          if (details.indexOf(line) < 0 && details.length < 4) {
            details.push(line);
          }
        }
      }
      if (isBusy) {
        slot.busy.push(table.nickname);
      }
      for (let d: number = 0; d < details.length; d++) {
        slot.details.push(details[d]);
      }
    }
  }

  /** 将连续的共同空闲节次合并，方便快速看出“周三第 3-4 节全员空闲”。 */
  static consecutiveFree(slots: FriendSlot[], fromMs: number): FriendSlot[] {
    const idx: number = slots.findIndex((s: FriendSlot): boolean => s.from === fromMs);
    if (idx < 0 || !slots[idx].free) {
      return [];
    }
    const out: FriendSlot[] = [slots[idx]];
    for (let i: number = idx + 1; i < slots.length; i++) {
      const next: FriendSlot = slots[i];
      const prev: FriendSlot = slots[i - 1];
      const gap: number = next.from - prev.to;
      if (!next.free || next.day !== prev.day || next.period !== prev.period + 1 || gap < 0 || gap > 20 * MINUTE_MS) {
        break;
      }
      out.push(next);
    }
    return out;
  }

  /** 格式化时间为 HH:mm（北京时间）。 */
  static formatClock(ms: number): string {
    const d: Date = new Date(ms + SHANGHAI_MS);
    return d.getUTCHours().toString().padStart(2, '0') + ':' + d.getUTCMinutes().toString().padStart(2, '0');
  }
}
