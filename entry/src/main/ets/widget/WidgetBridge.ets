/**
 * WidgetBridge.ets — 鸿蒙万能卡片（FormExtensionAbility）跨进程快照桥梁。
 *
 * 使用独立的轻量 Preferences 文件（hit_grad_widget_store），每次读取前强制清跨进程缓存，
 * 并在主应用更新课表/待办/雨课堂/科研/校园卡后主动通过 formProvider.updateForm 实时推送到桌面卡片。
 */
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { formBindingData, formProvider } from '@kit.FormKit';
import {
  GradExamItem,
  GradSession,
  GradTaskItem,
  GradTimetable
} from '../common/model/GradModels';
import { MarketIntelItem } from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import { CardSnapshot } from '../feature/card/BenbuCardService';
import {
  CampusLinkEngine,
  WidgetSnapshotPayload
} from '../feature/campus/CampusLinkEngine';
import { RainSyncReport } from '../feature/campus/RainClassroomService';
import { GradProfileConfig, ResearchHubState } from '../feature/research/ResearchHubModels';

export const WIDGET_STORE_NAME: string = 'hit_grad_widget_store';
const KEY_WIDGET_SNAPSHOT: string = 'widget_snapshot_v1';
const KEY_WIDGET_FORM_IDS: string = 'widget_form_ids_v1';

export class WidgetBridge {
  static toFlatRecord(snap: WidgetSnapshotPayload): Record<string, Object> {
    const c1 = snap.todayCourses.length > 0 ? snap.todayCourses[0] : undefined;
    const c2 = snap.todayCourses.length > 1 ? snap.todayCourses[1] : undefined;
    const c3 = snap.todayCourses.length > 2 ? snap.todayCourses[2] : undefined;
    const d1 = snap.ddls.length > 0 ? snap.ddls[0] : undefined;
    const d2 = snap.ddls.length > 1 ? snap.ddls[1] : undefined;
    return {
      'dateLabel': snap.dateLabel || '今日',
      'weekLabel': snap.weekNumber > 0 ? ('第 ' + snap.weekNumber.toString() + ' 周') : '工大研助手',
      'headline': snap.headline || '打开工大研助手',
      'subline': snap.subline || '查看课表与科研日程',
      'nextStatus': snap.nextStatus || 'idle',
      'nextRoom': snap.nextRoom || '',
      'alertText': snap.alertText || '',
      'cardBalance': snap.cardBalance.length > 0 ? ('¥ ' + snap.cardBalance) : '',
      'pendingTasks': snap.pendingTasks,
      'courseCount': snap.todayCourses.length,
      'course1': c1 !== undefined ? (c1.time + ' ' + c1.name + (c1.room.length > 0 ? ' · ' + c1.room : '')) : '',
      'course2': c2 !== undefined ? (c2.time + ' ' + c2.name + (c2.room.length > 0 ? ' · ' + c2.room : '')) : '',
      'course3': c3 !== undefined ? (c3.time + ' ' + c3.name + (c3.room.length > 0 ? ' · ' + c3.room : '')) : '',
      'ddl1': d1 !== undefined ? ('[' + d1.badge + '] ' + d1.title + ' · ' + (d1.daysLeft <= 0 ? '今天' : d1.daysLeft + '天')) : '',
      'ddl2': d2 !== undefined ? ('[' + d2.badge + '] ' + d2.title + ' · ' + (d2.daysLeft <= 0 ? '今天' : d2.daysLeft + '天')) : '',
      'isDemo': snap.isDemo
    };
  }

  static defaultFlatRecord(): Record<string, Object> {
    return {
      'dateLabel': '工大研助手',
      'weekLabel': '哈工大本部',
      'headline': '点击导入研究生课表',
      'subline': '今日课程 · 雨课堂 DDL · 校园卡一瞥',
      'nextStatus': 'idle',
      'nextRoom': '',
      'alertText': '',
      'cardBalance': '',
      'pendingTasks': 0,
      'courseCount': 0,
      'course1': '',
      'course2': '',
      'course3': '',
      'ddl1': '',
      'ddl2': '',
      'isDemo': false
    };
  }

  /** 供 FormExtensionAbility 跨进程安全读取最新卡片快照（先清本进程缓存）。 */
  static readFlatSnapshotSync(context: common.Context): Record<string, Object> {
    try {
      preferences.removePreferencesFromCacheSync(context, { name: WIDGET_STORE_NAME });
      const pref: preferences.Preferences = preferences.getPreferencesSync(context, { name: WIDGET_STORE_NAME });
      const raw: string = String(pref.getSync(KEY_WIDGET_SNAPSHOT, '') ?? '');
      if (raw.length > 0) {
        const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
        if (parsed !== null && typeof parsed === 'object') {
          return parsed;
        }
      }
    } catch (_) {
    }
    return WidgetBridge.defaultFlatRecord();
  }

  static trackFormIdSync(context: common.Context, formId: string, add: boolean): void {
    if (formId.length === 0) return;
    try {
      preferences.removePreferencesFromCacheSync(context, { name: WIDGET_STORE_NAME });
      const pref: preferences.Preferences = preferences.getPreferencesSync(context, { name: WIDGET_STORE_NAME });
      const raw: string = String(pref.getSync(KEY_WIDGET_FORM_IDS, '[]') ?? '[]');
      let ids: string[] = [];
      try {
        const arr: Object = JSON.parse(raw);
        if (Array.isArray(arr)) {
          ids = (arr as Object[]).map((x: Object): string => String(x)).filter((s: string): boolean => s.length > 0);
        }
      } catch (_) {
      }
      const next: string[] = ids.filter((id: string): boolean => id !== formId);
      if (add) {
        next.push(formId);
      }
      pref.putSync(KEY_WIDGET_FORM_IDS, JSON.stringify(next));
      pref.flushSync();
    } catch (_) {
    }
  }

  /** 从 GradStorage 聚合最新数据，写入卡片快照并推送到所有已添加的鸿蒙桌面卡片。 */
  static async syncFromStorage(context: common.Context): Promise<void> {
    try {
      const store: GradStorage = GradStorage.getInstance();
      await store.init(context);
      const sess: GradSession | undefined = await store.loadSession();
      const tts: GradTimetable[] = await store.loadTimetables();
      const activeId: string = await store.loadActiveTimetableId();
      const activeTt: GradTimetable | undefined = tts.find((t: GradTimetable): boolean => t.id === activeId) ?? tts[0];
      const exams: GradExamItem[] = await store.loadExams();
      const tasks: GradTaskItem[] = await store.loadTasks();
      const rain: RainSyncReport | undefined = await store.loadRainReport();
      const profile: GradProfileConfig = await store.loadProfile();
      const hub: ResearchHubState = await store.loadResearchHub(profile.track);
      const notices: MarketIntelItem[] = await store.loadMarketItems();
      const card: CardSnapshot | undefined = await store.loadCardSnapshot();

      const snap: WidgetSnapshotPayload = CampusLinkEngine.buildWidgetSnapshot(
        activeTt, exams, tasks, rain, hub, notices, card, sess?.demoMode === true, Date.now()
      );
      const flat: Record<string, Object> = WidgetBridge.toFlatRecord(snap);

      preferences.removePreferencesFromCacheSync(context, { name: WIDGET_STORE_NAME });
      const pref: preferences.Preferences = preferences.getPreferencesSync(context, { name: WIDGET_STORE_NAME });
      pref.putSync(KEY_WIDGET_SNAPSHOT, JSON.stringify(flat));
      pref.flushSync();

      const rawIds: string = String(pref.getSync(KEY_WIDGET_FORM_IDS, '[]') ?? '[]');
      const ids: string[] = [];
      try {
        const arr: Object = JSON.parse(rawIds);
        if (Array.isArray(arr)) {
          for (let i: number = 0; i < arr.length; i++) {
            const s: string = String(arr[i] ?? '').trim();
            if (s.length > 0) ids.push(s);
          }
        }
      } catch (_) {
      }
      if (ids.length === 0) return;
      const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(flat);
      for (let i: number = 0; i < ids.length; i++) {
        try {
          await formProvider.updateForm(ids[i], binding);
        } catch (_) {
        }
      }
    } catch (_) {
    }
  }
}
