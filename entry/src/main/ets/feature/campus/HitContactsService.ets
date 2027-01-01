/**
 * HitContactsService.ets — 哈工大校本部「办事查」全量办事通讯录服务。
 *
 * 数据源：rawfile/campus_contacts_harbin.json（24 个校级部门与学院、213 条办公窗口与责任人、6 条紧急热线、12 个高频办事场景）。
 * 支持按事项、部门、姓名、职务、办公地点、拼音、首字母、电话号码实时综合排序检索。
 */
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

export class ContactEntry {
  id: string = '';
  unit: string = '';
  person: string = '';
  role: string = '';
  duties: string = '';
  phones: string[] = [];
  email: string = '';
  officeLocation: string = '';
  keywords: string[] = [];
  pinyin: string = '';
  initials: string = '';
}

export class ContactHotline {
  id: string = '';
  title: string = '';
  subtitle: string = '';
  phone: string = '';
  badge: string = '';
  officeLocation: string = '';
  sourceURL: string = '';
}

export class ContactDepartment {
  id: string = '';
  name: string = '';
  shortName: string = '';
  category: string = '';
  summary: string = '';
  officeLocation: string = '';
  mainPhone: string = '';
  email: string = '';
  sourceURL: string = '';
  accessNote: string = '';
  keywords: string[] = [];
  pinyin: string = '';
  initials: string = '';
  entries: ContactEntry[] = [];
}

export class CampusContactDirectory {
  campusTitle: string = '哈尔滨工业大学（校本部）';
  switchboard: string = '0451-86412114';
  address: string = '黑龙江省哈尔滨市南岗区西大直街92号';
  updatedAt: string = '';
  quickScenarios: string[] = [];
  emergencyHotlines: ContactHotline[] = [];
  departments: ContactDepartment[] = [];
}

export class ContactSearchHit {
  department: ContactDepartment;
  entry: ContactEntry | undefined;
  score: number;
  matchHint: string;

  constructor(department: ContactDepartment, entry: ContactEntry | undefined, score: number, matchHint: string) {
    this.department = department;
    this.entry = entry;
    this.score = score;
    this.matchHint = matchHint;
  }
}

export class ContactCategoryMeta {
  key: string;
  label: string;

  constructor(key: string, label: string) {
    this.key = key;
    this.label = label;
  }
}

export const CONTACT_CATEGORIES: ContactCategoryMeta[] = [
  new ContactCategoryMeta('all', '全部部门'),
  new ContactCategoryMeta('academic', '研院与教务'),
  new ContactCategoryMeta('financeAssets', '财务与报销'),
  new ContactCategoryMeta('studentAffairs', '学工与就业'),
  new ContactCategoryMeta('itLibrary', '网信与图书'),
  new ContactCategoryMeta('logisticsSecurity', '后勤与医疗'),
  new ContactCategoryMeta('administration', '综合行政'),
  new ContactCategoryMeta('faculties', '学院与学部')
];

/** 研究生高频办事场景优先展示 */
const GRAD_PRIORITY_SCENARIOS: string[] = [
  '研究生院',
  '报销',
  '成绩单',
  '档案证明',
  '师生服务中心',
  '校园网',
  '后勤报修',
  '校医院急诊',
  '图书馆',
  '国际交流',
  '心理咨询',
  '报警求助'
];

export class HitContactsService {
  private static cached: CampusContactDirectory | undefined = undefined;

  static async loadDirectory(context: common.Context): Promise<CampusContactDirectory> {
    if (HitContactsService.cached !== undefined && HitContactsService.cached.departments.length > 0) {
      return HitContactsService.cached;
    }
    try {
      const rawBytes: Uint8Array = await context.resourceManager.getRawFileContent('campus_contacts_harbin.json');
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
      const jsonStr: string = decoder.decodeToString(rawBytes, { stream: false });
      const dir: CampusContactDirectory = HitContactsService.parseDirectoryJson(jsonStr);
      if (dir.departments.length > 0) {
        HitContactsService.cached = dir;
      }
      return dir;
    } catch (_) {
      return new CampusContactDirectory();
    }
  }

  static parseDirectoryJson(jsonStr: string): CampusContactDirectory {
    const dir: CampusContactDirectory = new CampusContactDirectory();
    try {
      const root: Record<string, Object> = JSON.parse(jsonStr) as Record<string, Object>;
      dir.campusTitle = String(root['campusTitle'] ?? dir.campusTitle);
      dir.switchboard = String(root['switchboard'] ?? dir.switchboard);
      dir.address = String(root['address'] ?? dir.address);
      dir.updatedAt = String(root['updatedAt'] ?? '');
      dir.quickScenarios = GRAD_PRIORITY_SCENARIOS.slice();

      const rawHotlines: Object | undefined = root['emergencyHotlines'];
      if (Array.isArray(rawHotlines)) {
        const list: Object[] = rawHotlines as Object[];
        for (let i: number = 0; i < list.length; i++) {
          const r: Record<string, Object> = list[i] as Record<string, Object>;
          const h: ContactHotline = new ContactHotline();
          h.id = String(r['id'] ?? ('hot_' + i.toString()));
          h.title = String(r['title'] ?? '');
          h.subtitle = String(r['subtitle'] ?? '');
          h.phone = String(r['phone'] ?? '');
          h.badge = String(r['badge'] ?? '');
          h.officeLocation = String(r['officeLocation'] ?? '');
          h.sourceURL = String(r['sourceURL'] ?? '');
          if (h.title.length > 0) {
            dir.emergencyHotlines.push(h);
          }
        }
      }

      const rawDepts: Object | undefined = root['departments'];
      if (Array.isArray(rawDepts)) {
        const dList: Object[] = rawDepts as Object[];
        for (let i: number = 0; i < dList.length; i++) {
          const r: Record<string, Object> = dList[i] as Record<string, Object>;
          const d: ContactDepartment = new ContactDepartment();
          d.id = String(r['id'] ?? ('dept_' + i.toString()));
          d.name = String(r['name'] ?? '');
          d.shortName = String(r['shortName'] ?? d.name);
          d.category = String(r['category'] ?? 'administration');
          d.summary = String(r['summary'] ?? '');
          d.officeLocation = String(r['officeLocation'] ?? '');
          d.mainPhone = String(r['mainPhone'] ?? '');
          d.email = String(r['email'] ?? '');
          d.sourceURL = String(r['sourceURL'] ?? '');
          d.accessNote = String(r['accessNote'] ?? '');
          d.keywords = HitContactsService.decodeStrList(r['keywords']);
          d.pinyin = String(r['pinyin'] ?? '').toLowerCase();
          d.initials = String(r['initials'] ?? '').toLowerCase();

          const rawEntries: Object | undefined = r['entries'];
          if (Array.isArray(rawEntries)) {
            const eList: Object[] = rawEntries as Object[];
            for (let j: number = 0; j < eList.length; j++) {
              const er: Record<string, Object> = eList[j] as Record<string, Object>;
              const e: ContactEntry = new ContactEntry();
              e.id = String(er['id'] ?? (d.id + '_' + j.toString()));
              e.unit = String(er['unit'] ?? '');
              e.person = String(er['person'] ?? '');
              e.role = String(er['role'] ?? '');
              e.duties = String(er['duties'] ?? '');
              e.phones = HitContactsService.decodeStrList(er['phones']);
              e.email = String(er['email'] ?? '');
              e.officeLocation = String(er['officeLocation'] ?? '');
              e.keywords = HitContactsService.decodeStrList(er['keywords']);
              e.pinyin = String(er['pinyin'] ?? '').toLowerCase();
              e.initials = String(er['initials'] ?? '').toLowerCase();
              d.entries.push(e);
            }
          }
          if (d.name.length > 0) {
            dir.departments.push(d);
          }
        }
      }

      // 将「研究生院」「计划财务处」「师生服务中心」排在最前，更契合硕博使用习惯
      dir.departments.sort((a: ContactDepartment, b: ContactDepartment): number => {
        return HitContactsService.deptPriority(a) - HitContactsService.deptPriority(b);
      });
    } catch (_) {
    }
    return dir;
  }

  private static deptPriority(d: ContactDepartment): number {
    if (d.name.includes('研究生院')) return 0;
    if (d.name.includes('计划财务处')) return 1;
    if (d.name.includes('师生服务中心')) return 2;
    if (d.name.includes('网络') || d.name.includes('图书馆')) return 3;
    if (d.name.includes('学生工作') || d.name.includes('心理')) return 4;
    if (d.name.includes('国际合作') || d.name.includes('档案')) return 5;
    if (d.category === 'faculties') return 7;
    return 6;
  }

  private static decodeStrList(raw: Object | undefined): string[] {
    const out: string[] = [];
    if (!Array.isArray(raw)) return out;
    const arr: Object[] = raw as Object[];
    for (let i: number = 0; i < arr.length; i++) {
      const s: string = String(arr[i] ?? '').trim();
      if (s.length > 0) out.push(s);
    }
    return out;
  }

  static categoryLabel(key: string): string {
    const found: ContactCategoryMeta | undefined = CONTACT_CATEGORIES.find(
      (c: ContactCategoryMeta): boolean => c.key === key
    );
    return found !== undefined ? found.label : '校内服务';
  }

  static sanitizeDialNumber(phone: string): string {
    return phone.replace(/[^\d+]/g, '');
  }

  static search(dir: CampusContactDirectory, rawQuery: string, category: string = 'all'): ContactSearchHit[] {
    const q: string = rawQuery.trim().toLowerCase();
    const digits: string = q.replace(/\D/g, '');
    const tokens: string[] = q.split(/\s+/).filter((t: string): boolean => t.length > 0);
    if (tokens.length === 0) {
      return [];
    }

    const hits: ContactSearchHit[] = [];
    for (let i: number = 0; i < dir.departments.length; i++) {
      const dept: ContactDepartment = dir.departments[i];
      if (category !== 'all' && dept.category !== category) {
        continue;
      }
      const deptScore: number = HitContactsService.scoreDepartment(dept, tokens, digits);
      if (deptScore > 0) {
        hits.push(new ContactSearchHit(dept, undefined, deptScore, dept.summary || dept.officeLocation));
      }
      for (let j: number = 0; j < dept.entries.length; j++) {
        const entry: ContactEntry = dept.entries[j];
        const eScore: number = HitContactsService.scoreEntry(dept, entry, tokens, digits);
        if (eScore > 0) {
          const hint: string = [entry.unit, entry.role, entry.duties].filter((s: string): boolean => s.length > 0).join(' · ');
          hits.push(new ContactSearchHit(dept, entry, eScore, hint));
        }
      }
    }

    hits.sort((a: ContactSearchHit, b: ContactSearchHit): number => b.score - a.score);
    return hits.slice(0, 60);
  }

  private static scoreDepartment(dept: ContactDepartment, tokens: string[], digits: string): number {
    const nameL: string = dept.name.toLowerCase();
    const shortL: string = dept.shortName.toLowerCase();
    const sumL: string = dept.summary.toLowerCase();
    const locL: string = dept.officeLocation.toLowerCase();
    const kwL: string = dept.keywords.join(' ').toLowerCase();
    const phoneDigits: string = dept.mainPhone.replace(/\D/g, '');

    let total: number = 0;
    for (let i: number = 0; i < tokens.length; i++) {
      const t: string = tokens[i];
      let s: number = 0;
      if (nameL.includes(t) || shortL.includes(t)) s = Math.max(s, 95);
      if (kwL.includes(t)) s = Math.max(s, 88);
      if (sumL.includes(t)) s = Math.max(s, 72);
      if (locL.includes(t)) s = Math.max(s, 65);
      if (dept.pinyin.includes(t) || dept.initials.includes(t)) s = Math.max(s, 70);
      if (digits.length >= 4 && phoneDigits.includes(digits)) s = Math.max(s, 100);
      if (s === 0) return 0;
      total += s;
    }
    if (dept.name.includes('研究生院')) total += 8;
    return total;
  }

  private static scoreEntry(dept: ContactDepartment, e: ContactEntry, tokens: string[], digits: string): number {
    const personL: string = e.person.toLowerCase();
    const unitL: string = e.unit.toLowerCase();
    const roleL: string = e.role.toLowerCase();
    const dutiesL: string = e.duties.toLowerCase();
    const locL: string = e.officeLocation.toLowerCase();
    const kwL: string = e.keywords.join(' ').toLowerCase();
    const deptL: string = (dept.name + ' ' + dept.shortName + ' ' + dept.keywords.join(' ')).toLowerCase();
    const phoneDigits: string = e.phones.join(' ').replace(/\D/g, '');

    let total: number = 0;
    for (let i: number = 0; i < tokens.length; i++) {
      const t: string = tokens[i];
      let s: number = 0;
      if (personL === t) s = Math.max(s, 110);
      else if (personL.includes(t)) s = Math.max(s, 96);
      if (unitL.includes(t) || roleL.includes(t)) s = Math.max(s, 85);
      if (kwL.includes(t)) s = Math.max(s, 84);
      if (dutiesL.includes(t)) s = Math.max(s, 76);
      if (locL.includes(t)) s = Math.max(s, 64);
      if (e.pinyin.includes(t) || e.initials.includes(t)) s = Math.max(s, 75);
      if (digits.length >= 4 && phoneDigits.includes(digits)) s = Math.max(s, 105);
      if (s === 0 && deptL.includes(t)) s = 30;
      if (s === 0) return 0;
      total += s;
    }
    return total;
  }
}
