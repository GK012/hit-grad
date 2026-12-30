/**
 * HitPeopleService.ets — 哈尔滨工业大学公开在校教职工/导师/研究院学者检索 + AI 研报总结引擎。
 *
 * 合规与数据源说明：
 *  1. 100% 直连哈尔滨工业大学官方公开教师主页平台（https://homepage.hit.edu.cn/），免登录即可检索
 *     校本部全部学部学院、郑州/重庆/苏州/北京地方研究院及威海/深圳校区公开学者主页；
 *  2. 严格仅展示与分析学校官网主动公开的学术与工作信息，绝不抓取或推断非公开个人隐私；
 *  3. 自动解码主页反爬倒序邮箱（class="EmailText"），并支持零 API Key 本地结构化速览与 BYOK AI 深度研报双模式。
 */
import { rcp } from '@kit.RemoteCommunicationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MarketAiConfig } from '../../common/model/MarketModels';
import { MarketIntelService } from '../market/MarketIntelService';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradPeople';
const HOMEPAGE_BASE: string = 'https://homepage.hit.edu.cn';
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

export class HitDeptOption {
  id: string;
  name: string;
  group: string; // 'all' | 'institute' | 'college'

  constructor(id: string, name: string, group: string = 'college') {
    this.id = id;
    this.name = name;
    this.group = group;
  }
}

export class HitPersonCard {
  id: string = '';
  name: string = '';
  englishName: string = '';
  department: string = '';
  deptId: string = '';
  urlSlug: string = '';
  homepageUrl: string = '';
  avatarUrl: string = '';
  browseCount: number = 0;
  browseMonth: number = 0;
  shortDesc: string = '';
}

export class HitProfileSection {
  title: string = '';
  content: string = '';

  constructor(title: string, content: string) {
    this.title = title;
    this.content = content;
  }
}

export class HitPersonDetail {
  card: HitPersonCard = new HitPersonCard();
  title: string = '';
  email: string = '';
  phone: string = '';
  office: string = '';
  sections: HitProfileSection[] = [];
  plainText: string = '';
  fetchedAtMs: number = 0;
}

export class HitPersonAiReport {
  oneLineTag: string = '';
  researchFocus: string[] = [];
  highlights: string[] = [];
  advisorFit: string = '';
  contactAdvice: string = '';
  aiGenerated: boolean = false;
  modelName: string = '';
}

export class HitPersonWebItem {
  /** 'campus' 校内动态 | 'background' 背景成果 | 'reputation' 风评口碑 */
  category: string = 'background';
  title: string = '';
  url: string = '';
  snippet: string = '';
  sourceDomain: string = '';
  dateText: string = '';
}

export class HitPersonWebIntelReport {
  backgroundSummary: string = '';
  latestUpdates: string[] = [];
  reputationSummary: string = '';
  overallAdvice: string = '';
  citations: HitPersonWebItem[] = [];
  aiGenerated: boolean = false;
  modelName: string = '';
  retrievedCount: number = 0;
  statusNote: string = '';
}

/** 内置高频院系与地方研究院快捷筛选项（与 homepage.hit.edu.cn 官方 deptId 实测对齐） */
export const QUICK_HIT_DEPTS: HitDeptOption[] = [
  new HitDeptOption('', '全校院系', 'all'),
  new HitDeptOption('000001', '航天学院', 'college'),
  new HitDeptOption('000002', '电子与信息工程学院', 'college'),
  new HitDeptOption('000003', '机电工程学院', 'college'),
  new HitDeptOption('000004', '材料科学与工程学院', 'college'),
  new HitDeptOption('000005', '能源科学与工程学院', 'college'),
  new HitDeptOption('000006', '电气工程及自动化学院', 'college'),
  new HitDeptOption('000007', '仪器科学与工程学院', 'college'),
  new HitDeptOption('000009', '土木工程学院', 'college'),
  new HitDeptOption('000025', '计算学部', 'college'),
  new HitDeptOption('700001', '郑州高等研究院', 'institute'),
  new HitDeptOption('700002', '重庆研究院', 'institute')
];

export const TITLE_FILTERS: string[] = ['全部职称', '教授', '副教授', '研究员', '副研究员', '讲师'];

export class HitPeopleService {
  private static cachedDepts: HitDeptOption[] = [];

  /** 解码 homepage.hit.edu.cn 的倒序反爬邮箱（如 nc.ude.tih@gnahzcz -> zczhang@hit.edu.cn）。 */
  static decodeHomepageEmail(raw: string): string {
    const clean: string = raw.trim().replace(/\s+/g, '');
    if (clean.length === 0) {
      return '';
    }
    // 正常邮箱直接返回
    if (/^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$/.test(clean) &&
      (clean.toLowerCase().endsWith('.cn') || clean.toLowerCase().endsWith('.com') ||
        clean.toLowerCase().endsWith('.edu') || clean.toLowerCase().endsWith('.org'))) {
      return clean;
    }
    const rev: string = clean.split('').reverse().join('');
    if (/^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$/.test(rev)) {
      return rev;
    }
    return clean;
  }

  /** 解析 findTeachersByName.do 返回的 JSON 列表。 */
  static parseSearchResponse(rawJson: string): HitPersonCard[] {
    const out: HitPersonCard[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const rowsObj: Object | undefined = root['rows'];
      if (!Array.isArray(rowsObj)) {
        return out;
      }
      const rows: Object[] = rowsObj as Object[];
      const seen: Set<string> = new Set<string>();
      for (let i: number = 0; i < rows.length; i++) {
        const rec: Record<string, Object> = rows[i] as Record<string, Object>;
        if (rec === undefined || rec === null) continue;
        const id: string = String(rec['id'] ?? '').trim();
        const name: string = String(rec['userName'] ?? '').trim();
        if (id.length === 0 || name.length === 0 || seen.has(id)) continue;
        seen.add(id);
        const card: HitPersonCard = new HitPersonCard();
        card.id = id;
        card.name = name;
        card.englishName = String(rec['englishName'] ?? '').trim();
        card.department = String(rec['department'] ?? '').trim();
        card.deptId = String(rec['deptId'] ?? '').trim();
        card.urlSlug = String(rec['url'] ?? '').trim();
        card.homepageUrl = card.urlSlug.length > 0 ?
          (HOMEPAGE_BASE + '/' + card.urlSlug) : (HOMEPAGE_BASE + '/home-index');
        card.avatarUrl = HOMEPAGE_BASE + '/file/showHP.do?d=' + encodeURIComponent(id) + '&w=84&h=84';
        card.browseCount = Number(rec['browse'] ?? 0) || 0;
        card.browseMonth = Number(rec['browsemonth'] ?? 0) || 0;
        const desc: string = String(rec['shortDescription'] ?? '').trim();
        card.shortDesc = desc === 'null' ? '' : desc;
        out.push(card);
      }
    } catch (_) {
    }
    return out;
  }

  /** 解析部门/研究院接口 JSON。 */
  static parseDepartmentsResponse(rawJson: string, group: string): HitDeptOption[] {
    const out: HitDeptOption[] = [];
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const listObj: Object | undefined = root['list'];
      if (!Array.isArray(listObj)) {
        return out;
      }
      const arr: Object[] = listObj as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const rec: Record<string, Object> = arr[i] as Record<string, Object>;
        const id: string = String(rec['id'] ?? '').trim();
        const name: string = String(rec['deptname'] ?? '').trim();
        if (id.length > 0 && name.length > 0) {
          out.push(new HitDeptOption(id, name, group));
        }
      }
    } catch (_) {
    }
    return out;
  }

  /** 从教师主页外层 HTML 提取职称、倒序邮箱、电话与办公地址。 */
  static extractProfileContactFromHtml(html: string, detail: HitPersonDetail): void {
    if (!html || html.length === 0) return;

    // 1. 邮箱（class="EmailText" 为 CSS 倒序文本）
    const emailMatch: RegExpExecArray | null = /class=["'][^"']*EmailText[^"']*["'][^>]*>([^<]+)</i.exec(html);
    if (emailMatch !== null && emailMatch[1].trim().length > 0) {
      detail.email = HitPeopleService.decodeHomepageEmail(emailMatch[1]);
    } else {
      const plainEmail: RegExpExecArray | null = /[a-zA-Z0-9._%+-]+@hit\.edu\.cn/i.exec(html);
      if (plainEmail !== null) {
        detail.email = plainEmail[0];
      }
    }

    // 2. 办公地址
    const addrMatch: RegExpExecArray | null = /邮箱[\s\S]{0,300}?地址<\/em>\s*<div[^>]*>\s*<p[^>]*>([\s\S]*?)<\/p>/i.exec(html) ??
      /地址<\/em>\s*<div[^>]*>\s*<p[^>]*>([\s\S]*?)<\/p>/i.exec(html);
    if (addrMatch !== null) {
      detail.office = HitPeopleService.cleanHtmlText(addrMatch[1]);
    }

    // 3. 办公电话
    const telMatch: RegExpExecArray | null = /电话<\/em>\s*<div[^>]*>\s*<p[^>]*>([\s\S]*?)<\/p>/i.exec(html);
    if (telMatch !== null) {
      detail.phone = HitPeopleService.cleanHtmlText(telMatch[1]);
    }

    // 4. 职称（优先匹配头卡职称标签）
    const titleMatch: RegExpExecArray | null =
      /(教授[，,\/\s]*博士生导师|副教授[，,\/\s]*博士生导师|研究员[，,\/\s]*博士生导师|博士生导师|硕士生导师|正高级工程师|教授|副教授|研究员|副研究员|助理研究员|讲师)/.exec(
        HitPeopleService.cleanHtmlText(html.substring(0, 12000))
      );
    if (titleMatch !== null) {
      detail.title = titleMatch[1];
    }
  }

  /** 解析 teacherBody.do 返回的 JSON 字符串 HTML，拆出干净的分栏段落与纯文本。 */
  static parseTeacherBodyHtml(rawResp: string): HitProfileSection[] {
    let html: string = rawResp.trim();
    if (html.startsWith('"') && html.endsWith('"')) {
      try {
        html = String(JSON.parse(html));
      } catch (_) {
      }
    }
    if (html.length === 0 || html.includes('user not login')) {
      return [];
    }
    // 清除 script/style/tab 导航条
    const stripped: string = html
      .replace(/<script[\s\S]*?<\/script>/gi, ' ')
      .replace(/<style[\s\S]*?<\/style>/gi, ' ')
      .replace(/<div[^>]*id=["']teacherTabs["'][\s\S]*?<\/div>\s*<\/div>/gi, ' ');

    const text: string = stripped
      .replace(/<\/(p|div|li|tr|h1|h2|h3|h4|br)>/gi, '\n')
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<[^>]+>/g, ' ')
      .replace(/&nbsp;/gi, ' ')
      .replace(/&amp;/gi, '&')
      .replace(/&lt;/gi, '<')
      .replace(/&gt;/gi, '>')
      .replace(/&quot;/gi, '"');

    const rawLines: string[] = text.split('\n');
    const cleanLines: string[] = [];
    for (let i: number = 0; i < rawLines.length; i++) {
      const line: string = rawLines[i].replace(/\s+/g, ' ').trim();
      if (line.length < 2) continue;
      if (line === '名称' || line === '暂无填写' || line === '新建主栏目' || line === '展开' || line === '收起') {
        continue;
      }
      if (cleanLines.length > 0 && cleanLines[cleanLines.length - 1] === line) {
        continue;
      }
      cleanLines.push(line);
    }

    const knownHeaders: string[] = [
      '基本信息', '研究领域', '研究方向', '教育经历', '工作经历', '荣誉称号',
      '主要任职', '科学研究', '科研项目', '论文专著', '论著成果', '代表性论文',
      '获奖情况', '讲授课程', '招生信息', '团队成员', '社会兼职'
    ];
    const sections: HitProfileSection[] = [];
    let currentTitle: string = '主页概览';
    let buf: string[] = [];
    const flush = (): void => {
      const body: string = buf.join('\n').trim();
      if (body.length > 0) {
        sections.push(new HitProfileSection(currentTitle, body.substring(0, 1800)));
      }
      buf = [];
    };

    for (let i: number = 0; i < cleanLines.length; i++) {
      const l: string = cleanLines[i];
      if (knownHeaders.indexOf(l) >= 0) {
        flush();
        currentTitle = l;
      } else {
        buf.push(l);
      }
    }
    flush();
    return sections.slice(0, 12);
  }

  static cleanHtmlText(raw: string): string {
    return raw
      .replace(/<[^>]+>/g, ' ')
      .replace(/&nbsp;/gi, ' ')
      .replace(/&amp;/gi, '&')
      .replace(/\s+/g, ' ')
      .trim();
  }

  /** 拉取全校学院与地方研究院列表（含内存缓存与内置兜底）。 */
  static async fetchDepartments(demoMode: boolean = false): Promise<HitDeptOption[]> {
    if (demoMode) {
      return QUICK_HIT_DEPTS;
    }
    if (HitPeopleService.cachedDepts.length > 0) {
      return HitPeopleService.cachedDepts;
    }
    const merged: HitDeptOption[] = [new HitDeptOption('', '全校院系', 'all')];
    const seen: Set<string> = new Set<string>(['']);
    try {
      const results: string[] = await Promise.all([
        HitPeopleService.postForm(HOMEPAGE_BASE + '/sysBrowseShow/executeBrowseAllOfSchoolDepartYjy.do', ''),
        HitPeopleService.postForm(HOMEPAGE_BASE + '/sysBrowseShow/executeBrowseAllOfSchoolDepartNew.do', '')
      ]);
      const institutes: HitDeptOption[] = HitPeopleService.parseDepartmentsResponse(results[0], 'institute');
      const colleges: HitDeptOption[] = HitPeopleService.parseDepartmentsResponse(results[1], 'college');
      for (let i: number = 0; i < institutes.length; i++) {
        if (!seen.has(institutes[i].id)) {
          seen.add(institutes[i].id);
          merged.push(institutes[i]);
        }
      }
      for (let i: number = 0; i < colleges.length; i++) {
        if (!seen.has(colleges[i].id)) {
          seen.add(colleges[i].id);
          merged.push(colleges[i]);
        }
      }
    } catch (_) {
    }
    if (merged.length > 3) {
      HitPeopleService.cachedDepts = merged;
      return merged;
    }
    return QUICK_HIT_DEPTS;
  }

  /** 按姓名 / 院系 / 职称实时检索哈工大公开在校教职工与学者。 */
  static async searchPeople(query: string, deptId: string = '', titleFilter: string = '',
    sortByBrowse: boolean = true, demoMode: boolean = false): Promise<HitPersonCard[]> {
    if (demoMode) {
      return HitPeopleService.demoSearchPeople(query, deptId);
    }
    const cleanQ: string = query.trim();
    const cleanTitle: string = (titleFilter === '全部职称' ? '' : titleFilter.trim());
    const orderBy: string = sortByBrowse ? 'u.browse desc' : 'u.modify_time desc';
    const form: string =
      'userName=' + encodeURIComponent(cleanQ) +
      '&userChina=' +
      '&deptId=' + encodeURIComponent(deptId.trim()) +
      '&userTitle=' + encodeURIComponent(cleanTitle) +
      '&orderByCause=' + encodeURIComponent(orderBy);
    const body: string = await HitPeopleService.postForm(
      HOMEPAGE_BASE + '/hompage/findTeachersByName.do', form
    );
    return HitPeopleService.parseSearchResponse(body);
  }

  /** 抓取单个在校人员的完整公开主页详情（头卡联系信息 + 全文分栏）。 */
  static async fetchPersonDetail(card: HitPersonCard, demoMode: boolean = false): Promise<HitPersonDetail> {
    if (demoMode) {
      return HitPeopleService.demoPersonDetail(card);
    }
    const detail: HitPersonDetail = new HitPersonDetail();
    detail.card = card;
    detail.fetchedAtMs = Date.now();

    const tasks: Promise<string>[] = [
      HitPeopleService.postForm(
        HOMEPAGE_BASE + '/TeacherHome/teacherBody.do',
        'id=' + encodeURIComponent(card.id) + '&lang=zh'
      ),
      card.urlSlug.length > 0 ?
        HitPeopleService.httpGet(HOMEPAGE_BASE + '/' + encodeURIComponent(card.urlSlug)) :
        Promise.resolve('')
    ];
    const res: string[] = await Promise.all(tasks);
    const bodyHtml: string = res[0];
    const outerHtml: string = res[1];

    HitPeopleService.extractProfileContactFromHtml(outerHtml, detail);
    detail.sections = HitPeopleService.parseTeacherBodyHtml(bodyHtml);

    const lines: string[] = [
      '姓名：' + card.name + (card.englishName.length > 0 ? ' (' + card.englishName + ')' : ''),
      '院系/单位：' + card.department,
      detail.title.length > 0 ? '职称/头衔：' + detail.title : '',
      detail.email.length > 0 ? '公开邮箱：' + detail.email : '',
      detail.office.length > 0 ? '办公地址：' + detail.office : ''
    ].filter((s: string): boolean => s.length > 0);
    for (let i: number = 0; i < detail.sections.length; i++) {
      lines.push('【' + detail.sections[i].title + '】\n' + detail.sections[i].content);
    }
    detail.plainText = lines.join('\n\n').substring(0, 12000);
    return detail;
  }

  /** 零 API Key 本地结构化速览（永远可用，绝不编造）。 */
  static buildLocalSummary(detail: HitPersonDetail): HitPersonAiReport {
    const out: HitPersonAiReport = new HitPersonAiReport();
    out.aiGenerated = false;
    out.oneLineTag = [
      detail.card.department || '哈尔滨工业大学',
      detail.title || '在校教职工/学者'
    ].join(' · ');

    const focusSec: HitProfileSection | undefined = detail.sections.find(
      (s: HitProfileSection): boolean => s.title.includes('研究') || s.title.includes('科学')
    );
    if (focusSec !== undefined) {
      const parts: string[] = focusSec.content.split(/[\n；;。]/).map((p: string): string => p.trim())
        .filter((p: string): boolean => p.length >= 3);
      out.researchFocus = parts.slice(0, 4);
    } else if (detail.card.shortDesc.length > 0) {
      out.researchFocus = [detail.card.shortDesc];
    } else {
      out.researchFocus = ['主页暂未单独列出研究方向，建议查看下方全文或官方主页'];
    }

    const paperSec: HitProfileSection | undefined = detail.sections.find(
      (s: HitProfileSection): boolean => s.title.includes('论文') || s.title.includes('论著') || s.title.includes('获奖')
    );
    if (paperSec !== undefined) {
      out.highlights = paperSec.content.split('\n').map((p: string): string => p.trim())
        .filter((p: string): boolean => p.length >= 4).slice(0, 3);
    } else if (detail.sections.length > 0) {
      out.highlights = [detail.sections[0].content.substring(0, 140)];
    }

    const recruitSec: HitProfileSection | undefined = detail.sections.find(
      (s: HitProfileSection): boolean => s.title.includes('招生')
    );
    out.advisorFit = recruitSec !== undefined ?
      ('主页公开招生信息：' + recruitSec.content.substring(0, 120)) :
      '配置 AI 密钥后，可一键深度提炼该学者的方向契合度、代表成果与硕博联系/邀请评审建议。';
    out.contactAdvice = detail.email.length > 0 ?
      ('公开邮箱：' + detail.email + (detail.office.length > 0 ? ' · 办公地点：' + detail.office : '')) :
      '主页未公开邮箱，可点击「打开官方主页」核对最新联系方式。';
    return out;
  }

  /** 解析 AI 返回的学者研报 JSON。 */
  static parseAiReportJson(rawReply: string, modelName: string): HitPersonAiReport {
    const cleaned: string = MarketIntelService.extractJsonFromAiReply(rawReply);
    const out: HitPersonAiReport = new HitPersonAiReport();
    out.aiGenerated = true;
    out.modelName = modelName;
    try {
      const obj: Record<string, Object> = JSON.parse(cleaned) as Record<string, Object>;
      out.oneLineTag = String(obj['oneLineTag'] ?? '').trim();
      out.advisorFit = String(obj['advisorFit'] ?? '').trim();
      out.contactAdvice = String(obj['contactAdvice'] ?? '').trim();
      if (Array.isArray(obj['researchFocus'])) {
        out.researchFocus = (obj['researchFocus'] as Object[])
          .map((v: Object): string => String(v ?? '').trim())
          .filter((s: string): boolean => s.length > 0).slice(0, 5);
      }
      if (Array.isArray(obj['highlights'])) {
        out.highlights = (obj['highlights'] as Object[])
          .map((v: Object): string => String(v ?? '').trim())
          .filter((s: string): boolean => s.length > 0).slice(0, 5);
      }
    } catch (_) {
      out.oneLineTag = 'AI 学术档案总结';
      out.advisorFit = rawReply.trim().substring(0, 500);
    }
    return out;
  }

  /** 调用用户已配置的 BYOK 大模型，基于官方公开主页原文生成结构化 AI 快速总结分析。 */
  static async analyzePersonWithAi(detail: HitPersonDetail, config: MarketAiConfig,
    userTrackLabel: string = '硕博研究生'): Promise<HitPersonAiReport> {
    if (!config.hasAiReady()) {
      return HitPeopleService.buildLocalSummary(detail);
    }
    const sysPrompt: string =
      '你是哈尔滨工业大学研究生的学术导师与专家调研助手。请严格依据提供的哈工大教师官方公开主页（homepage.hit.edu.cn）文本，' +
      '面向「' + userTrackLabel + '」输出一份简洁、客观、有信息密度的结构化 JSON 研报，绝不可编造原文未提及的论文、头衔或联系方式；' +
      '若主页未提及某项信息，请明确写“主页未公开”。\n' +
      '严格返回合法 JSON 对象：\n' +
      '{\n' +
      '  "oneLineTag": "15~28字一句话精准画像（院系+职称+核心方向）",\n' +
      '  "researchFocus": ["核心研究方向1", "核心研究方向2", "核心研究方向3"],\n' +
      '  "highlights": ["学术背景/重大项目/代表性成果亮点1", "亮点2", "亮点3"],\n' +
      '  "advisorFit": "80~140字客观分析：适合哪些方向硕博合作、开题/预答辩评审邀请或卓工联培契合点",\n' +
      '  "contactAdvice": "40~80字联系建议（引用主页公开邮箱/办公地点及沟通前建议准备的材料）"\n' +
      '}';
    const userPrompt: string = '以下为哈工大官方主页抓取原文：\n\n' +
      (detail.plainText.length > 0 ? detail.plainText : ('姓名：' + detail.card.name + '，院系：' + detail.card.department));
    const reply: string = await MarketIntelService.runCustomChatPrompt(sysPrompt, userPrompt, config, 50000);
    return HitPeopleService.parseAiReportJson(reply, config.model);
  }

  // ==================== AI 相关信息全网检索（背景情况 · 风评 · 最新动态） ====================

  /** 解析 360 搜索公开结果页（data-mdurl + res-title + res-list-summary/res-desc）。 */
  static parseSo360SearchHtml(html: string, personName: string, category: string): HitPersonWebItem[] {
    const out: HitPersonWebItem[] = [];
    if (!html || html.length === 0) return out;
    const liRe: RegExp = /<li[^>]*class=["'][^"']*res-list[^"']*["'][^>]*>([\s\S]*?)<\/li>/gi;
    let m: RegExpExecArray | null = liRe.exec(html);
    const cleanName: string = personName.trim();
    while (m !== null && out.length < 8) {
      const block: string = m[1];
      m = liRe.exec(html);
      const titleMatch: RegExpExecArray | null =
        /<h3[^>]*>[\s\S]*?<a[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/i.exec(block);
      if (titleMatch === null) continue;
      const mdUrlMatch: RegExpExecArray | null = /data-mdurl=["']([^"']+)["']/i.exec(block);
      const rawUrl: string = (mdUrlMatch !== null && mdUrlMatch[1].startsWith('http')) ?
        mdUrlMatch[1].trim() : titleMatch[1].trim();
      const title: string = HitPeopleService.cleanHtmlText(titleMatch[2]);
      if (title.length < 4 || !rawUrl.startsWith('http')) continue;

      const sumMatch: RegExpExecArray | null =
        /<span[^>]*class=["'][^"']*res-list-summary[^"']*["'][^>]*>([\s\S]*?)<\/span>/i.exec(block) ??
        /<p[^>]*class=["'][^"']*res-desc[^"']*["'][^>]*>([\s\S]*?)<\/p>/i.exec(block);
      const snippet: string = sumMatch !== null ?
        HitPeopleService.cleanHtmlText(sumMatch[1]).replace(/\+/g, ' ') : '';

      const dateMatch: RegExpExecArray | null =
        /<span[^>]*class=["'][^"']*g-c-gray[^"']*["'][^>]*>([\s\S]*?)<\/span>/i.exec(block);
      const dateText: string = dateMatch !== null ?
        HitPeopleService.cleanHtmlText(dateMatch[1]).replace(/[-\s]+$/, '').trim() : '';

      const citeMatch: RegExpExecArray | null = /<cite[^>]*>([\s\S]*?)<\/cite>/i.exec(block);
      let domain: string = citeMatch !== null ? HitPeopleService.cleanHtmlText(citeMatch[1]) : '';
      if (domain.length === 0) {
        const hostM: RegExpExecArray | null = /^https?:\/\/([^/]+)/i.exec(rawUrl);
        domain = hostM !== null ? hostM[1] : '网页来源';
      }

      // 过滤与目标学者无关的噪音词条
      if (cleanName.length >= 2 && !title.includes(cleanName) && !snippet.includes(cleanName)) {
        continue;
      }

      const item: HitPersonWebItem = new HitPersonWebItem();
      item.category = category;
      item.title = title;
      item.url = rawUrl;
      item.snippet = snippet.substring(0, 260);
      item.sourceDomain = domain.substring(0, 40);
      item.dateText = dateText.substring(0, 24);
      out.push(item);
    }
    return out;
  }

  /** 解析今日哈工大站内检索页，获取该学者在校内官网的最新讲座、获奖与动态。 */
  static parseTodayHitPersonHtml(html: string, personName: string): HitPersonWebItem[] {
    const out: HitPersonWebItem[] = [];
    if (!html || html.length === 0) return out;
    const linkRe: RegExp = /<a[^>]+href=["'](\/article\/(\d{4})\/(\d{2})\/(\d{2})\/[^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
    let m: RegExpExecArray | null = linkRe.exec(html);
    const seen: Set<string> = new Set<string>();
    while (m !== null && out.length < 6) {
      const path: string = m[1];
      const dateStr: string = m[2] + '-' + m[3] + '-' + m[4];
      const title: string = HitPeopleService.cleanHtmlText(m[5]);
      m = linkRe.exec(html);
      if (title.length < 4 || seen.has(path)) continue;
      seen.add(path);
      const item: HitPersonWebItem = new HitPersonWebItem();
      item.category = 'campus';
      item.title = title;
      item.url = 'https://today.hit.edu.cn' + path;
      item.snippet = '今日哈工大校内官方动态（涉及 ' + personName + '）';
      item.sourceDomain = 'today.hit.edu.cn';
      item.dateText = dateStr;
      out.push(item);
    }
    return out;
  }

  /** 并发检索三路公开来源：今日哈工大校内动态 + 全网背景/最新成果 + 导学风评/公开讨论。 */
  static async fetchWebIntelSources(card: HitPersonCard, demoMode: boolean = false): Promise<HitPersonWebItem[]> {
    if (demoMode) {
      return HitPeopleService.demoWebIntelItems(card);
    }
    const name: string = card.name.trim();
    const deptShort: string = card.department.replace(/学院|学部|研究院/g, '').trim();
    const qToday: string = 'https://today.hit.edu.cn/search?keys=' + encodeURIComponent(name);
    const qBg: string = 'https://www.so.com/s?q=' + encodeURIComponent(
      '哈尔滨工业大学 ' + name + (deptShort.length > 0 ? ' ' + deptShort : '') + ' 科研 获奖 最新'
    );
    const qRep: string = 'https://www.so.com/s?q=' + encodeURIComponent(
      '哈工大 ' + name + ' 导师 评价 知乎 课题组'
    );

    const htmls: string[] = await Promise.all([
      HitPeopleService.httpGet(qToday),
      HitPeopleService.httpGet(qBg),
      HitPeopleService.httpGet(qRep)
    ]);

    const merged: HitPersonWebItem[] = [];
    const seenUrl: Set<string> = new Set<string>();
    const seenTitle: Set<string> = new Set<string>();
    const appendAll = (arr: HitPersonWebItem[]): void => {
      for (let i: number = 0; i < arr.length; i++) {
        const it: HitPersonWebItem = arr[i];
        const normT: string = it.title.replace(/\s+/g, '').toLowerCase().substring(0, 28);
        if (seenUrl.has(it.url) || seenTitle.has(normT)) continue;
        seenUrl.add(it.url);
        seenTitle.add(normT);
        merged.push(it);
      }
    };
    appendAll(HitPeopleService.parseTodayHitPersonHtml(htmls[0], name));
    appendAll(HitPeopleService.parseSo360SearchHtml(htmls[2], name, 'reputation'));
    appendAll(HitPeopleService.parseSo360SearchHtml(htmls[1], name, 'background'));
    return merged.slice(0, 14);
  }

  /** 零 Key 时的全网检索本地汇总（直接按校内动态/背景/风评归类，绝不编造）。 */
  static buildLocalWebIntelReport(card: HitPersonCard, items: HitPersonWebItem[]): HitPersonWebIntelReport {
    const out: HitPersonWebIntelReport = new HitPersonWebIntelReport();
    out.aiGenerated = false;
    out.citations = items;
    out.retrievedCount = items.length;
    const campusList: HitPersonWebItem[] = items.filter((i: HitPersonWebItem): boolean => i.category === 'campus');
    const repList: HitPersonWebItem[] = items.filter((i: HitPersonWebItem): boolean => i.category === 'reputation');
    const bgList: HitPersonWebItem[] = items.filter((i: HitPersonWebItem): boolean => i.category === 'background');

    out.statusNote = '已实时检索到 ' + items.length.toString() + ' 条全网与校内公开线索（配置 AI 密钥可生成深度研报）';
    out.backgroundSummary = bgList.length > 0 ?
      bgList.slice(0, 2).map((b: HitPersonWebItem): string => b.title + (b.snippet.length > 0 ? '：' + b.snippet : '')).join('\n') :
      '已获取该学者官方主页，点击下方快捷入口可进一步检索知乎与学术成果。';
    out.latestUpdates = campusList.length > 0 ?
      campusList.slice(0, 4).map((c: HitPersonWebItem): string => '[' + (c.dateText || '校内') + '] ' + c.title) :
      bgList.slice(0, 3).map((b: HitPersonWebItem): string => '[' + (b.dateText || b.sourceDomain) + '] ' + b.title);
    out.reputationSummary = repList.length > 0 ?
      repList.slice(0, 2).map((r: HitPersonWebItem): string => '【' + r.sourceDomain + '】' + r.title +
        (r.snippet.length > 0 ? ' — ' + r.snippet : '')).join('\n') :
      '暂未检索到明确的公开网络评价条目，建议点击下方「知乎直搜」或向课题组在读硕博同学核实。';
    out.overallAdvice = '所有外部线索均附原文链接，建议结合个人主页最新论文与在读学生一线反馈交叉判断。';
    return out;
  }

  /** 解析 AI 全网背景·风评·动态研报 JSON。 */
  static parseWebIntelAiJson(rawReply: string, items: HitPersonWebItem[], modelName: string): HitPersonWebIntelReport {
    const cleaned: string = MarketIntelService.extractJsonFromAiReply(rawReply);
    const out: HitPersonWebIntelReport = new HitPersonWebIntelReport();
    out.aiGenerated = true;
    out.modelName = modelName;
    out.citations = items;
    out.retrievedCount = items.length;
    out.statusNote = 'AI 已综合 ' + items.length.toString() + ' 条校内动态与全网公开线索生成研报';
    try {
      const obj: Record<string, Object> = JSON.parse(cleaned) as Record<string, Object>;
      out.backgroundSummary = String(obj['backgroundSummary'] ?? '').trim();
      out.reputationSummary = String(obj['reputationSummary'] ?? '').trim();
      out.overallAdvice = String(obj['overallAdvice'] ?? '').trim();
      if (Array.isArray(obj['latestUpdates'])) {
        out.latestUpdates = (obj['latestUpdates'] as Object[])
          .map((v: Object): string => String(v ?? '').trim())
          .filter((s: string): boolean => s.length > 0).slice(0, 6);
      }
    } catch (_) {
      out.backgroundSummary = rawReply.trim().substring(0, 600);
    }
    return out;
  }

  /** 一键执行「多源实时检索 + AI 背景/风评/最新动态深度总结」。 */
  static async runWebIntelSearchAndAi(detail: HitPersonDetail, config: MarketAiConfig,
    userTrackLabel: string = '硕博研究生', demoMode: boolean = false): Promise<HitPersonWebIntelReport> {
    const items: HitPersonWebItem[] = await HitPeopleService.fetchWebIntelSources(detail.card, demoMode);
    if (!config.hasAiReady()) {
      return HitPeopleService.buildLocalWebIntelReport(detail.card, items);
    }
    const evidenceLines: string[] = [];
    for (let i: number = 0; i < items.length; i++) {
      const it: HitPersonWebItem = items[i];
      const tag: string = it.category === 'campus' ? '校内动态' :
        (it.category === 'reputation' ? '公开讨论/评价' : '全网背景/报道');
      evidenceLines.push('[' + (i + 1).toString() + '] (' + tag + ' · ' + it.sourceDomain +
        (it.dateText.length > 0 ? ' · ' + it.dateText : '') + ') ' + it.title +
        (it.snippet.length > 0 ? '\n摘要：' + it.snippet : ''));
    }

    const sysPrompt: string =
      '你是哈尔滨工业大学「' + userTrackLabel + '」的导师与校内学者背景尽调助手。' +
      '请严格基于下方实时检索到的校内动态、媒体报道、公开评价线索以及该学者的官方主页摘要，输出一份客观、克制、带引用编号（如 [1][2]）的 JSON 研报。\n' +
      '核心纪律：\n' +
      '1) 严禁编造任何未出现在原文中的评价、头衔、奖项或负面传闻；\n' +
      '2) 若检索结果中没有明确的学生评价/风评信息，reputationSummary 必须如实写“当前全网公开检索未见明确学生风评，建议私下联系课题组在读硕博或通过知乎/导师评价渠道进一步核实”，不得胡猜；\n' +
      '3) 严格区分“官方客观事实（职称/获奖/校内讲座）”与“网络公开讨论/主观评价”。\n' +
      '严格返回合法 JSON 对象：\n' +
      '{\n' +
      '  "backgroundSummary": "80~140字：综合官方主页与全网报道概括背景实力、学术地位、所在团队与工程/科研风格（带 [编号]）",\n' +
      '  "latestUpdates": ["[年份/校内] 最新动态、近期讲座、获奖或科研进展1", "动态2", "动态3"],\n' +
      '  "reputationSummary": "70~130字：客观提炼全网公开讨论中的导学风格、组内口碑或师生报道；无公开评价则如实说明",\n' +
      '  "overallAdvice": "50~90字：给硕博选导/套磁/卓工双导师对接或邀请开题预答辩专家的实操核实建议"\n' +
      '}';

    const userPrompt: string =
      '目标学者：' + detail.card.name + '（' + detail.card.department +
      (detail.title.length > 0 ? ' · ' + detail.title : '') + '）\n\n' +
      '【官方主页摘录】\n' + detail.plainText.substring(0, 2600) + '\n\n' +
      '【实时检索到的全网与校内线索（共 ' + items.length.toString() + ' 条）】\n' +
      (evidenceLines.length > 0 ? evidenceLines.join('\n\n') : '（本次未检索到额外外部网页，请仅依据官方主页客观说明并提示用户点击外部链接核查）');

    const reply: string = await MarketIntelService.runCustomChatPrompt(sysPrompt, userPrompt, config, 55000);
    return HitPeopleService.parseWebIntelAiJson(reply, items, config.model);
  }

  static demoWebIntelItems(card: HitPersonCard): HitPersonWebItem[] {
    const mk = (cat: string, title: string, url: string, snip: string, dom: string, dt: string): HitPersonWebItem => {
      const it: HitPersonWebItem = new HitPersonWebItem();
      it.category = cat;
      it.title = title;
      it.url = url;
      it.snippet = snip;
      it.sourceDomain = dom;
      it.dateText = dt;
      return it;
    };
    return [
      mk('campus', card.name + '课题组在国际顶刊发表智能结构最新突破（示例）',
        'https://today.hit.edu.cn/', '今日哈工大校内科研动态报道课题组近期实验进展与研究生培养成果。', 'today.hit.edu.cn', '2026-11-18'),
      mk('reputation', '哈工大' + card.department + ' ' + card.name + ' 导师课题组氛围与培养情况讨论（示例）',
        'https://www.zhihu.com/', '公开讨论普遍反馈组内科研节奏扎实、工程项目充足，每周例会指导具体。', 'zhihu.com', '2026-08-05'),
      mk('background', '师者风采 · ' + card.name + '：面向国家重大需求深耕工程硕博联合攻关（示例）',
        'https://news.hit.edu.cn/', '长期承担国家级重点项目，注重学生实践能力与学术规范并重。', 'news.hit.edu.cn', '2026-05-20')
    ];
  }

  private static async postForm(url: string, formBody: string): Promise<string> {
    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 10000, transferMs: 12000 }
          }
        }
      });
      const req: rcp.Request = new rcp.Request(url, 'POST', {
        'User-Agent': DESKTOP_UA,
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'Accept': 'application/json, text/plain, */*',
        'Referer': HOMEPAGE_BASE + '/search-teacher-by-phoneticize'
      }, formBody);
      const resp: rcp.Response = await session.fetch(req);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return resp.toString() ?? '';
      }
      return '';
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'postForm failed: %{public}s', String(e));
      return '';
    } finally {
      if (session !== undefined) {
        try {
          session.close();
        } catch (_) {
        }
      }
    }
  }

  private static async httpGet(url: string): Promise<string> {
    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 10000, transferMs: 12000 }
          }
        }
      });
      const req: rcp.Request = new rcp.Request(url, 'GET', {
        'User-Agent': DESKTOP_UA,
        'Accept': 'text/html,application/xhtml+xml'
      });
      const resp: rcp.Response = await session.fetch(req);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return resp.toString() ?? '';
      }
      return '';
    } catch (_) {
      return '';
    } finally {
      if (session !== undefined) {
        try {
          session.close();
        } catch (_) {
        }
      }
    }
  }

  /** 本地演示数据（演示模式零外网请求）。 */
  static demoSearchPeople(query: string, deptId: string): HitPersonCard[] {
    const mk = (id: string, name: string, dept: string, did: string, slug: string, browse: number, desc: string): HitPersonCard => {
      const c: HitPersonCard = new HitPersonCard();
      c.id = id;
      c.name = name;
      c.department = dept;
      c.deptId = did;
      c.urlSlug = slug;
      c.homepageUrl = HOMEPAGE_BASE + '/' + slug;
      c.browseCount = browse;
      c.shortDesc = desc;
      return c;
    };
    const all: HitPersonCard[] = [
      mk('demo_1', '张志远（示例）', '航天学院', '000001', 'demo-zhang', 28410, '飞行器动力学与智能结构健康监测'),
      mk('demo_2', '李明浩（示例）', '计算学部', '000025', 'demo-li', 41920, '具身智能、多模态大模型与机器人控制'),
      mk('demo_3', '王思远（示例）', '郑州高等研究院', '700001', 'demo-wang', 12350, '国家卓越工程师学院校企联培 · 精密装备数字孪生')
    ];
    const q: string = query.trim();
    return all.filter((c: HitPersonCard): boolean => {
      if (deptId.length > 0 && c.deptId !== deptId) return false;
      if (q.length > 0 && !c.name.includes(q) && !c.department.includes(q) && !c.shortDesc.includes(q)) return false;
      return true;
    });
  }

  static demoPersonDetail(card: HitPersonCard): HitPersonDetail {
    const d: HitPersonDetail = new HitPersonDetail();
    d.card = card;
    d.title = '教授，博士生导师';
    d.email = 'demo.faculty@hit.edu.cn';
    d.office = '哈尔滨市南岗区科学园 2H 栋（示例）';
    d.sections = [
      new HitProfileSection('基本信息', card.name + '，' + card.department + '教授、博士生导师，长期从事前沿工程与基础研究。'),
      new HitProfileSection('研究领域', card.shortDesc + '；复杂系统建模仿真；工程硕博联合攻关。'),
      new HitProfileSection('招生信息', '欢迎力学、控制、计算机与工程硕博专项同学邮件附简历联系。')
    ];
    d.plainText = d.sections.map((s: HitProfileSection): string => s.title + '：' + s.content).join('\n');
    d.fetchedAtMs = Date.now();
    return d;
  }
}
