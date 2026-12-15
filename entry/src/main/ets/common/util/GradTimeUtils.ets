/**
 * GradTimeUtils.ets — 教学周、日期时间、倒计时与 ICS 课表导出工具。
 */
import { BellPeriod, defaultBenbuGradSchedule, generateId, GradCourse, GradTimetable } from '../model/GradModels';

export const WEEKDAY_SHORT: string[] = ['一', '二', '三', '四', '五', '六', '日'];
export const WEEKDAY_FULL: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
export const DAY_MS: number = 24 * 60 * 60 * 1000;

export class TodayCourseSlot {
  course: GradCourse = new GradCourse();
  startLabel: string = '';
  endLabel: string = '';
  startMs: number = 0;
  endMs: number = 0;
  /** 'past' | 'ongoing' | 'upcoming' */
  status: string = 'upcoming';
}

export class GradTimeUtils {
  /** 将任意时间戳归一化到所在周的周一 00:00:00（本地时间）。 */
  static mondayMsOf(timestampMs: number): number {
    const d: Date = new Date(timestampMs);
    d.setHours(0, 0, 0, 0);
    const jsDay: number = d.getDay(); // 0=Sun, 1=Mon, ...
    const offset: number = jsDay === 0 ? 6 : jsDay - 1;
    d.setDate(d.getDate() - offset);
    return d.getTime();
  }

  /** 今天星期几（1=周一 ... 7=周日）。 */
  static dayOfWeek(timestampMs: number = Date.now()): number {
    const d: number = new Date(timestampMs).getDay();
    return d === 0 ? 7 : d;
  }

  /** 计算指定日期处于课表的第几教学周（1-based）；未开学返回 0。 */
  static currentWeek(timetable: GradTimetable | undefined, nowMs: number = Date.now()): number {
    if (timetable === undefined || timetable.startTimeMs <= 0) {
      return 1;
    }
    const startMonday: number = GradTimeUtils.mondayMsOf(timetable.startTimeMs);
    const todayStart: Date = new Date(nowMs);
    todayStart.setHours(0, 0, 0, 0);
    const diffDays: number = Math.floor((todayStart.getTime() - startMonday) / DAY_MS);
    if (diffDays < 0) {
      return 0;
    }
    return Math.floor(diffDays / 7) + 1;
  }

  /** 获取某教学周第 dayOfWeek 天（1..7）的日期对象。 */
  static dateOf(startTimeMs: number, week: number, dayOfWeek: number): Date {
    const base: Date = new Date(GradTimeUtils.mondayMsOf(startTimeMs));
    base.setDate(base.getDate() + (week - 1) * 7 + (dayOfWeek - 1));
    return base;
  }

  static formatDateYMD(timestampMs: number): string {
    const d: Date = new Date(timestampMs);
    const y: string = d.getFullYear().toString();
    const m: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const day: string = d.getDate().toString().padStart(2, '0');
    return y + '-' + m + '-' + day;
  }

  static formatDateCn(timestampMs: number): string {
    const d: Date = new Date(timestampMs);
    return (d.getMonth() + 1).toString() + '月' + d.getDate().toString() + '日';
  }

  static formatFullDateCn(timestampMs: number): string {
    const d: Date = new Date(timestampMs);
    return d.getFullYear().toString() + '年' + (d.getMonth() + 1).toString() + '月' + d.getDate().toString() + '日';
  }

  static formatCountdown(diffMs: number): string {
    if (diffMs <= 0) {
      return '即将开始';
    }
    const totalMinutes: number = Math.ceil(diffMs / 60000);
    if (totalMinutes < 60) {
      return totalMinutes.toString() + ' 分钟后';
    }
    const hours: number = Math.floor(totalMinutes / 60);
    const mins: number = totalMinutes % 60;
    return mins > 0 ? hours.toString() + ' 小时 ' + mins.toString() + ' 分后' : hours.toString() + ' 小时后';
  }

  /** 根据学期代码推算合理的默认开学周一（用于初次导入快捷预填，用户可随时修改）。 */
  static defaultTermStartMs(termCode: string): number {
    const match: RegExpExecArray | null = /^(\d{4})-(\d{4})([1-4])$/.exec(termCode.trim());
    if (match === null) {
      return GradTimeUtils.mondayMsOf(Date.now());
    }
    const startYear: number = Number(match[1]);
    const endYear: number = Number(match[2]);
    const term: number = Number(match[3]);
    let approx: Date;
    if (term === 1) {
      // 秋季学期：一般 9 月第 1 个周一
      approx = new Date(startYear, 8, 1);
    } else if (term === 2) {
      // 春季学期：一般次年 2 月底 / 3 月初
      approx = new Date(endYear, 2, 1);
    } else if (term === 3) {
      // 夏季学期：一般 7 月初
      approx = new Date(endYear, 6, 1);
    } else {
      approx = new Date(endYear, 0, 10);
    }
    return GradTimeUtils.mondayMsOf(approx.getTime());
  }

  /** 返回当天所有课程及其精确时间戳与状态。 */
  static todaySlots(timetable: GradTimetable | undefined, nowMs: number = Date.now()): TodayCourseSlot[] {
    if (timetable === undefined) {
      return [];
    }
    const week: number = GradTimeUtils.currentWeek(timetable, nowMs);
    if (week <= 0) {
      return [];
    }
    const dow: number = GradTimeUtils.dayOfWeek(nowMs);
    const periods: BellPeriod[] = defaultBenbuGradSchedule();
    const todayDate: Date = new Date(nowMs);
    const slots: TodayCourseSlot[] = [];
    for (let i: number = 0; i < timetable.courses.length; i++) {
      const c: GradCourse = timetable.courses[i];
      if (c.dayOfWeek !== dow || c.weeks.indexOf(week) < 0) {
        continue;
      }
      const beginIdx: number = Math.max(0, Math.min(periods.length - 1, c.beginSection - 1));
      const endIdx: number = Math.max(beginIdx, Math.min(periods.length - 1, c.endSection() - 1));
      const pStart: BellPeriod = periods[beginIdx];
      const pEnd: BellPeriod = periods[endIdx];
      const sDate: Date = new Date(todayDate.getFullYear(), todayDate.getMonth(), todayDate.getDate(),
        pStart.startHour, pStart.startMinute, 0, 0);
      const eDate: Date = new Date(todayDate.getFullYear(), todayDate.getMonth(), todayDate.getDate(),
        pEnd.endHour, pEnd.endMinute, 0, 0);
      const slot: TodayCourseSlot = new TodayCourseSlot();
      slot.course = c;
      slot.startLabel = pStart.startLabel();
      slot.endLabel = pEnd.endLabel();
      slot.startMs = sDate.getTime();
      slot.endMs = eDate.getTime();
      if (nowMs >= slot.endMs) {
        slot.status = 'past';
      } else if (nowMs >= slot.startMs) {
        slot.status = 'ongoing';
      } else {
        slot.status = 'upcoming';
      }
      slots.push(slot);
    }
    slots.sort((a: TodayCourseSlot, b: TodayCourseSlot): number => a.startMs - b.startMs);
    return slots;
  }

  /** 导出标准 iCalendar (.ics) 字符串。 */
  static exportToIcs(timetable: GradTimetable): string {
    const periods: BellPeriod[] = defaultBenbuGradSchedule();
    const lines: string[] = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//HIT Grad Assistant//CN',
      'CALSCALE:GREGORIAN',
      'X-WR-CALNAME:' + GradTimeUtils.escapeIcs(timetable.name || '哈工大研究生课表'),
      'X-WR-TIMEZONE:Asia/Shanghai'
    ];
    for (let i: number = 0; i < timetable.courses.length; i++) {
      const c: GradCourse = timetable.courses[i];
      const beginIdx: number = Math.max(0, Math.min(periods.length - 1, c.beginSection - 1));
      const endIdx: number = Math.max(beginIdx, Math.min(periods.length - 1, c.endSection() - 1));
      const pStart: BellPeriod = periods[beginIdx];
      const pEnd: BellPeriod = periods[endIdx];
      for (let w: number = 0; w < c.weeks.length; w++) {
        const week: number = c.weeks[w];
        const dayDate: Date = GradTimeUtils.dateOf(timetable.startTimeMs, week, c.dayOfWeek);
        const dtStart: string = GradTimeUtils.formatIcsDateTime(dayDate, pStart.startHour, pStart.startMinute);
        const dtEnd: string = GradTimeUtils.formatIcsDateTime(dayDate, pEnd.endHour, pEnd.endMinute);
        lines.push('BEGIN:VEVENT');
        lines.push('UID:' + c.id + '-w' + week.toString() + '@hitgrad');
        lines.push('SUMMARY:' + GradTimeUtils.escapeIcs(c.name));
        lines.push('DTSTART;TZID=Asia/Shanghai:' + dtStart);
        lines.push('DTEND;TZID=Asia/Shanghai:' + dtEnd);
        if (c.classroom.length > 0) {
          lines.push('LOCATION:' + GradTimeUtils.escapeIcs(c.classroom));
        }
        const descParts: string[] = [];
        if (c.teacher.length > 0) {
          descParts.push('教师：' + c.teacher);
        }
        descParts.push('第' + week.toString() + '周 第' + c.beginSection.toString() + '-' + c.endSection().toString() + '节');
        lines.push('DESCRIPTION:' + GradTimeUtils.escapeIcs(descParts.join(' | ')));
        lines.push('END:VEVENT');
      }
    }
    lines.push('END:VCALENDAR');
    return lines.join('\r\n');
  }

  private static formatIcsDateTime(date: Date, hour: number, minute: number): string {
    return date.getFullYear().toString() +
      (date.getMonth() + 1).toString().padStart(2, '0') +
      date.getDate().toString().padStart(2, '0') + 'T' +
      hour.toString().padStart(2, '0') +
      minute.toString().padStart(2, '0') + '00';
  }

  private static escapeIcs(text: string): string {
    return text.replace(/\\/g, '\\\\').replace(/;/g, '\\;').replace(/,/g, '\\,').replace(/\n/g, '\\n');
  }

  private static unescapeIcs(text: string): string {
    return text.replace(/\\n/g, '\n').replace(/\\,/g, ',').replace(/\\;/g, ';').replace(/\\\\/g, '\\').trim();
  }

  /**
   * 从标准 iCalendar (.ics) 文本解析并导入为 GradTimetable。
   * 支持折叠行、DTSTART/DTEND（本地时间或 Z 时间）、SUMMARY、LOCATION、DESCRIPTION 教师提取，
   * 并自动将同名同节次事件归并为周次列表。
   */
  static importFromIcs(rawIcs: string, fallbackName: string = 'ICS 导入课表'): GradTimetable {
    const tt: GradTimetable = new GradTimetable();
    tt.id = generateId('tt');
    tt.name = fallbackName;
    tt.updatedAt = Date.now();

    // 展开 RFC 5545 折叠行（CRLF + 空格/制表符）
    const unfolded: string = rawIcs.replace(/\r\n[ \t]/g, '').replace(/\n[ \t]/g, '');
    const lines: string[] = unfolded.split(/\r?\n/);

    const periods: BellPeriod[] = defaultBenbuGradSchedule();
    const rawEvents: IcsParsedEvent[] = [];
    let inEvent: boolean = false;
    let cur: IcsParsedEvent | undefined = undefined;

    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line.length === 0) continue;
      if (line.startsWith('X-WR-CALNAME:')) {
        const calName: string = GradTimeUtils.unescapeIcs(line.substring('X-WR-CALNAME:'.length));
        if (calName.length > 0) tt.name = calName;
        continue;
      }
      if (line === 'BEGIN:VEVENT') {
        inEvent = true;
        cur = new IcsParsedEvent();
        continue;
      }
      if (line === 'END:VEVENT') {
        if (cur !== undefined && cur.summary.length > 0 && cur.startMs > 0) {
          rawEvents.push(cur);
        }
        inEvent = false;
        cur = undefined;
        continue;
      }
      if (!inEvent || cur === undefined) continue;
      const colonIdx: number = line.indexOf(':');
      if (colonIdx <= 0) continue;
      const keyPart: string = line.substring(0, colonIdx).toUpperCase();
      const valPart: string = line.substring(colonIdx + 1);
      const baseKey: string = keyPart.split(';')[0];

      if (baseKey === 'SUMMARY') {
        cur.summary = GradTimeUtils.unescapeIcs(valPart);
      } else if (baseKey === 'LOCATION') {
        cur.location = GradTimeUtils.unescapeIcs(valPart);
      } else if (baseKey === 'DESCRIPTION') {
        cur.description = GradTimeUtils.unescapeIcs(valPart);
      } else if (baseKey === 'DTSTART') {
        cur.startMs = GradTimeUtils.parseIcsDateTime(valPart);
      } else if (baseKey === 'DTEND') {
        cur.endMs = GradTimeUtils.parseIcsDateTime(valPart);
      }
    }

    if (rawEvents.length === 0) {
      tt.startTimeMs = GradTimeUtils.mondayMsOf(Date.now());
      return tt;
    }

    let minStartMs: number = rawEvents[0].startMs;
    for (let i: number = 1; i < rawEvents.length; i++) {
      if (rawEvents[i].startMs < minStartMs) {
        minStartMs = rawEvents[i].startMs;
      }
    }
    const baseMondayMs: number = GradTimeUtils.mondayMsOf(minStartMs);
    tt.startTimeMs = baseMondayMs;

    const grouped: Map<string, GradCourse> = new Map<string, GradCourse>();
    let maxWeek: number = 16;

    for (let i: number = 0; i < rawEvents.length; i++) {
      const ev: IcsParsedEvent = rawEvents[i];
      const sDate: Date = new Date(ev.startMs);
      const eDate: Date = new Date(ev.endMs > ev.startMs ? ev.endMs : ev.startMs + 100 * 60 * 1000);
      const evMonday: number = GradTimeUtils.mondayMsOf(ev.startMs);
      const week: number = Math.max(1, Math.round((evMonday - baseMondayMs) / (7 * DAY_MS)) + 1);
      if (week > 30) continue;
      if (week > maxWeek) maxWeek = week;

      const dow: number = GradTimeUtils.dayOfWeek(ev.startMs);
      const startMins: number = sDate.getHours() * 60 + sDate.getMinutes();
      const endMins: number = eDate.getHours() * 60 + eDate.getMinutes();

      // 优先从 DESCRIPTION 中提取精确节次（兼容自身导出的 ICS）
      let beginSec: number = GradTimeUtils.nearestSection(periods, startMins, true);
      let endSec: number = GradTimeUtils.nearestSection(periods, endMins, false);
      const secHint: RegExpExecArray | null = /第(\d{1,2})-(\d{1,2})节/.exec(ev.description);
      if (secHint !== null) {
        beginSec = Math.max(1, Math.min(12, Number(secHint[1])));
        endSec = Math.max(beginSec, Math.min(12, Number(secHint[2])));
      }
      if (endSec < beginSec) endSec = Math.min(12, beginSec + 1);

      let teacher: string = '';
      const tMatch: RegExpExecArray | null = /教师[:：]\s*([^|\n,，]+)/.exec(ev.description);
      if (tMatch !== null) {
        teacher = tMatch[1].trim();
      }

      const key: string = ev.summary + '|' + dow.toString() + '|' + beginSec.toString() + '|' + endSec.toString() + '|' + ev.location;
      const existing: GradCourse | undefined = grouped.get(key);
      if (existing !== undefined) {
        if (existing.weeks.indexOf(week) < 0) {
          existing.weeks.push(week);
        }
      } else {
        const c: GradCourse = new GradCourse();
        c.id = generateId('ics');
        c.name = ev.summary;
        c.classroom = ev.location;
        c.teacher = teacher;
        c.dayOfWeek = dow;
        c.beginSection = beginSec;
        c.sectionCount = Math.max(1, endSec - beginSec + 1);
        c.weeks = [week];
        c.manual = true;
        grouped.set(key, c);
      }
    }

    const courses: GradCourse[] = [];
    let colorIdx: number = 0;
    grouped.forEach((c: GradCourse) => {
      c.weeks.sort((a: number, b: number): number => a - b);
      c.colorIndex = colorIdx % 10;
      colorIdx++;
      courses.push(c);
    });
    tt.totalWeeks = Math.max(16, Math.min(26, maxWeek));
    tt.courses = courses;
    return tt;
  }

  private static parseIcsDateTime(raw: string): number {
    const clean: string = raw.trim();
    const m: RegExpExecArray | null = /^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?/.exec(clean);
    if (m === null) {
      return 0;
    }
    const y: number = Number(m[1]);
    const mo: number = Number(m[2]) - 1;
    const d: number = Number(m[3]);
    const h: number = m[4] !== undefined ? Number(m[4]) : 8;
    const mi: number = m[5] !== undefined ? Number(m[5]) : 0;
    const s: number = m[6] !== undefined ? Number(m[6]) : 0;
    if (m[7] === 'Z') {
      return Date.UTC(y, mo, d, h, mi, s);
    }
    return new Date(y, mo, d, h, mi, s, 0).getTime();
  }

  private static nearestSection(periods: BellPeriod[], mins: number, isStart: boolean): number {
    let bestIdx: number = 1;
    let bestDiff: number = 99999;
    for (let i: number = 0; i < periods.length; i++) {
      const ref: number = isStart ? periods[i].startMinutes() : periods[i].endMinutes();
      const diff: number = Math.abs(mins - ref);
      if (diff < bestDiff) {
        bestDiff = diff;
        bestIdx = periods[i].index;
      }
    }
    return bestIdx;
  }
}

class IcsParsedEvent {
  summary: string = '';
  location: string = '';
  description: string = '';
  startMs: number = 0;
  endMs: number = 0;
}
