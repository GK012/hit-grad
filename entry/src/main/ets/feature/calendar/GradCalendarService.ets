/**
 * GradCalendarService.ets — 一键将研究生课表同步至鸿蒙系统日历。
 */
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { calendarManager } from '@kit.CalendarKit';
import { BellPeriod, defaultBenbuGradSchedule, GradCourse, GradTimetable } from '../../common/model/GradModels';
import { GradTimeUtils } from '../../common/util/GradTimeUtils';

const CALENDAR_TAG: string = '[工大研助手]';

export class GradCalendarSyncResult {
  success: boolean = false;
  createdCount: number = 0;
  message: string = '';
}

export class GradCalendarService {
  static async syncTimetable(context: common.UIAbilityContext,
    timetable: GradTimetable): Promise<GradCalendarSyncResult> {
    const out: GradCalendarSyncResult = new GradCalendarSyncResult();
    if (timetable.courses.length === 0) {
      out.message = '当前课表没有可同步的课程';
      return out;
    }
    try {
      const permissions: Permissions[] = [
        'ohos.permission.READ_CALENDAR',
        'ohos.permission.WRITE_CALENDAR'
      ];
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const grant = await atManager.requestPermissionsFromUser(context, permissions);
      const granted: boolean = grant.authResults.every((r: number): boolean => r === 0);
      if (!granted) {
        out.message = '未授予系统日历读写权限';
        return out;
      }

      const mgr: calendarManager.CalendarManager = calendarManager.getCalendarManager(context);
      const cal: calendarManager.Calendar = await mgr.getCalendar();

      // 清理本应用先前同步的旧日程，避免重复
      try {
        const existing: calendarManager.Event[] = await cal.getEvents();
        const toDelete: number[] = [];
        for (let i: number = 0; i < existing.length; i++) {
          const desc: string = existing[i].description ?? '';
          const id: number | undefined = existing[i].id;
          if (desc.includes(CALENDAR_TAG + ' ' + timetable.id) && id !== undefined) {
            toDelete.push(id);
          }
        }
        if (toDelete.length > 0) {
          await cal.deleteEvents(toDelete);
        }
      } catch (_) {
      }

      const periods: BellPeriod[] = defaultBenbuGradSchedule();
      const events: calendarManager.Event[] = [];
      for (let i: number = 0; i < timetable.courses.length; i++) {
        const c: GradCourse = timetable.courses[i];
        const beginIdx: number = Math.max(0, Math.min(periods.length - 1, c.beginSection - 1));
        const endIdx: number = Math.max(beginIdx, Math.min(periods.length - 1, c.endSection() - 1));
        const pStart: BellPeriod = periods[beginIdx];
        const pEnd: BellPeriod = periods[endIdx];
        for (let w: number = 0; w < c.weeks.length; w++) {
          const week: number = c.weeks[w];
          const dayDate: Date = GradTimeUtils.dateOf(timetable.startTimeMs, week, c.dayOfWeek);
          const startDate: Date = new Date(dayDate.getFullYear(), dayDate.getMonth(), dayDate.getDate(),
            pStart.startHour, pStart.startMinute, 0, 0);
          const endDate: Date = new Date(dayDate.getFullYear(), dayDate.getMonth(), dayDate.getDate(),
            pEnd.endHour, pEnd.endMinute, 0, 0);
          const ev: calendarManager.Event = {
            title: c.name,
            type: calendarManager.EventType.NORMAL,
            startTime: startDate.getTime(),
            endTime: endDate.getTime(),
            location: { location: c.classroom },
            description: (c.teacher.length > 0 ? '授课教师：' + c.teacher + '\n' : '') +
              '第' + week.toString() + '周 第' + c.beginSection.toString() + '-' + c.endSection().toString() + '节\n' +
              CALENDAR_TAG + ' ' + timetable.id,
            reminderTime: [15]
          };
          events.push(ev);
        }
      }
      await cal.addEvents(events);
      out.success = true;
      out.createdCount = events.length;
      out.message = '已同步 ' + events.length.toString() + ' 节课程到手机日历（课前 15 分钟提醒）';
      return out;
    } catch (e) {
      out.message = '日历同步失败：' + (e instanceof Error ? e.message : String(e));
      return out;
    }
  }

  /** 将单个培养节点 / 论文截稿 DDL 写入系统日历（提前 1 天与 3 天提醒）。 */
  static async addSingleDeadlineEvent(context: common.UIAbilityContext, title: string,
    dateYmd: string, description: string = ''): Promise<GradCalendarSyncResult> {
    const out: GradCalendarSyncResult = new GradCalendarSyncResult();
    const m: RegExpExecArray | null = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(dateYmd.trim());
    if (m === null) {
      out.message = '请先为该事项设置有效日期（格式 YYYY-MM-DD）';
      return out;
    }
    try {
      const permissions: Permissions[] = [
        'ohos.permission.READ_CALENDAR',
        'ohos.permission.WRITE_CALENDAR'
      ];
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const grant = await atManager.requestPermissionsFromUser(context, permissions);
      const granted: boolean = grant.authResults.every((r: number): boolean => r === 0);
      if (!granted) {
        out.message = '未授予系统日历读写权限';
        return out;
      }
      const mgr: calendarManager.CalendarManager = calendarManager.getCalendarManager(context);
      const cal: calendarManager.Calendar = await mgr.getCalendar();
      const y: number = Number(m[1]);
      const mo: number = Number(m[2]);
      const d: number = Number(m[3]);
      const startMs: number = new Date(y, mo - 1, d, 9, 0, 0, 0).getTime();
      const endMs: number = new Date(y, mo - 1, d, 10, 0, 0, 0).getTime();
      const ev: calendarManager.Event = {
        title: '[硕博节点] ' + title,
        type: calendarManager.EventType.NORMAL,
        startTime: startMs,
        endTime: endMs,
        description: (description.length > 0 ? description + '\n' : '') + CALENDAR_TAG + ' 硕博科研台账',
        reminderTime: [1440, 4320]
      };
      await cal.addEvent(ev);
      out.success = true;
      out.createdCount = 1;
      out.message = '已写入手机日历（提前 3 天与 1 天提醒）';
      return out;
    } catch (e) {
      out.message = '写入日历失败：' + (e instanceof Error ? e.message : String(e));
      return out;
    }
  }
}
