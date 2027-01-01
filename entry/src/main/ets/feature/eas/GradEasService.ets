/**
 * GradEasService.ets — 哈工大本部研究生教务（yjsgl + gcourse）数据客户端与解析器。
 *
 * 彻底解决原 HITA NEXT 本部研究生课表导入提示“教务登录已过期”的问题：
 *  1. 优先复用登录时 ArkWeb 预桥接获取的 gcourseCookies（直接访问 /kbgl/queryXsckcb，零跨站跳转）。
 *  2. 若 gcourseCookies 缺失或失效，保留全部 VPN 网关 Cookie 从 yjsgl 桥接至 gcourse（支持多跳及 HTML/JS 跳转）。
 *  3. 若 VPN 网关要求对 gcourse 执行 ivpn verify / shortcut_main.js 浏览器握手，抛出 GCOURSE_BRIDGE_NEEDED
 *     而非误判为“登录已过期”，由导入页自动在 ArkWeb 内完成无感桥接或网页直采。
 */
import {
  GradCourse,
  GradGradeItem,
  GradGradeResult,
  GradSession,
  GradTerm
} from '../../common/model/GradModels';
import { GradEasUrls } from './GradEasConfig';
import { GradHttpClient, GradHttpMethod, GradHttpResponse } from './GradHttpClient';
import { GradDemoData } from '../demo/GradDemoData';

const DAYS: string[] = ['MON', 'TUES', 'WED', 'THUR', 'FRI', 'SAT', 'SUN'];
const SEASONS: string[] = ['秋', '春', '夏', '冬'];
const ORDINALS: string[] = ['一', '二', '三', '四'];

type JsonMap = Record<string, Object>;

export enum GradEasErrorKind {
  GCOURSE_BRIDGE_NEEDED = 'GCOURSE_BRIDGE_NEEDED',
  YJSGL_EXPIRED = 'YJSGL_EXPIRED',
  NETWORK = 'NETWORK',
  PARSE = 'PARSE'
}

export class GradEasError extends Error {
  readonly kind: GradEasErrorKind;

  constructor(kind: GradEasErrorKind, message: string) {
    super(message);
    this.kind = kind;
  }
}

export class GradProfileInfo {
  studentId: string = '';
  studentName: string = '';
  valid: boolean = false;
}

export class GradGradeSummary {
  totalCourses: number = 0;
  totalCredits: number = 0;
  weightedAvg: number = 0;
  weightedGpa: number = 0;
}

export class GradCreditCategory {
  name: string = '';
  credits: number = 0;
  courseCount: number = 0;
  color: string = '#0A4DA2';

  constructor(name: string, credits: number, courseCount: number, color: string) {
    this.name = name;
    this.credits = credits;
    this.courseCount = courseCount;
    this.color = color;
  }
}

export class GradEasService {
  /**
   * 校验 yjsgl 会话并读取研究生学号(XH)与姓名(XM)。
   */
  static async verifyYjsglProfile(yjsglCookies: Map<string, string>,
    timeoutMs: number = 15000): Promise<GradProfileInfo> {
    const headers: Map<string, string> = GradEasService.yjsglHeaders(true, yjsglCookies);
    const resp: GradHttpResponse = await GradHttpClient.request(
      GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_PROFILE_PATH,
      GradHttpMethod.POST, headers, '', timeoutMs
    );
    const info: GradProfileInfo = GradEasService.parseProfile(resp);
    if (info.valid) {
      GradHttpClient.mergeSetCookie(yjsglCookies, resp.setCookies);
    }
    return info;
  }

  static parseProfile(resp: GradHttpResponse): GradProfileInfo {
    const info: GradProfileInfo = new GradProfileInfo();
    if (resp.statusCode !== 200) {
      return info;
    }
    try {
      const root: JsonMap = JSON.parse(resp.body) as JsonMap;
      if (root['isSuccess'] !== true) {
        return info;
      }
      const mod: JsonMap = root['module'] as JsonMap;
      const data: JsonMap = mod['data'] as JsonMap;
      const xh: string = String(data['XH'] ?? '').trim();
      const xm: string = String(data['XM'] ?? '').trim();
      if (/^[A-Za-z0-9-]{4,32}$/.test(xh)) {
        info.studentId = xh;
        info.studentName = xm;
        info.valid = true;
      }
    } catch (_) {
    }
    return info;
  }

  /**
   * 获取本部研究生可选学期列表。
   */
  static async fetchTerms(session: GradSession): Promise<GradTerm[]> {
    if (session.demoMode) {
      return GradDemoData.createDemoTerms();
    }
    const headers: Map<string, string> = GradEasService.yjsglHeaders(true, session.yjsglCookies);
    const resp: GradHttpResponse = await GradHttpClient.request(
      GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_SEMESTER_PATH,
      GradHttpMethod.POST, headers, '', 20000
    );
    if (resp.statusCode === 0) {
      throw new GradEasError(GradEasErrorKind.NETWORK, '无法连接研究生管理系统，请检查网络');
    }
    if (GradHttpClient.isCasAuthExpired(resp) || GradHttpClient.isVpnVerifyBounce(resp)) {
      throw new GradEasError(GradEasErrorKind.YJSGL_EXPIRED, '研究生系统会话已过期，请重新登录');
    }
    GradHttpClient.mergeSetCookie(session.yjsglCookies, resp.setCookies);
    const portalTerms: GradTerm[] = resp.statusCode === 200 ? GradEasService.parseTermsJson(resp.body) : [];
    if (portalTerms.length > 1 && portalTerms.some((t: GradTerm): boolean => t.isCurrent)) {
      return portalTerms;
    }

    // 若门户未返回任何学期，先快速核验 yjsgl 会话是否其实已经过期，避免误报“未获取到学期列表”
    if (portalTerms.length === 0) {
      const profileCheck: GradProfileInfo = await GradEasService.verifyYjsglProfile(session.yjsglCookies, 10000);
      if (!profileCheck.valid) {
        throw new GradEasError(GradEasErrorKind.YJSGL_EXPIRED, '研究生系统登录已过期，请重新登录');
      }
    }

    // 优先尝试温热的 gcourse 会话直接读取课表页 <select name="xnxq">
    if (session.hasGcourseSession()) {
      try {
        const directPage: GradHttpResponse = await GradEasService.requestGcourse(
          GradEasUrls.GCOURSE_TIMETABLE_REFERER, session.gcourseCookies, false, ''
        );
        if (directPage.statusCode === 200 && !GradHttpClient.isVpnVerifyBounce(directPage) &&
          !GradHttpClient.isCasAuthExpired(directPage) && !GradHttpClient.isGcourseNoAuthPage(directPage)) {
          const directTerms: GradTerm[] = GradEasService.parseTermsFromSelect(directPage.body, 'xnxq');
          if (directTerms.length > 0) {
            return GradEasService.mergePortalAndHtmlTerms(portalTerms, directTerms);
          }
        }
      } catch (_) {
      }
    }

    // 若门户只返回当前学期或未返回全量学期，尝试从 yjsgl -> gcourse 课表页补全 <select name="xnxq">
    try {
      const html: string = await GradEasService.openGcourseEntry(session, GradEasUrls.YJSGL_TIMETABLE_ENTRY);
      const htmlTerms: GradTerm[] = GradEasService.parseTermsFromSelect(html, 'xnxq');
      if (htmlTerms.length > 0) {
        return GradEasService.mergePortalAndHtmlTerms(portalTerms, htmlTerms);
      }
    } catch (e) {
      if (portalTerms.length > 0) {
        return portalTerms;
      }
      if (e instanceof GradEasError) {
        throw e;
      }
    }
    if (portalTerms.length > 0) {
      return portalTerms;
    }
    throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED,
      '未自动获取到学期列表（可能为教务会话刷新或系统维护），请尝试网页通道或重新登录');
  }

  private static mergePortalAndHtmlTerms(portalTerms: GradTerm[], htmlTerms: GradTerm[]): GradTerm[] {
    const officialCurrent: GradTerm | undefined = portalTerms.find((t: GradTerm): boolean => t.isCurrent);
    for (let i: number = 0; i < htmlTerms.length; i++) {
      if (officialCurrent !== undefined) {
        htmlTerms[i].isCurrent = htmlTerms[i].getCode() === officialCurrent.getCode();
      }
    }
    for (let i: number = 0; i < portalTerms.length; i++) {
      const pt: GradTerm = portalTerms[i];
      if (!htmlTerms.some((ht: GradTerm): boolean => ht.getCode() === pt.getCode())) {
        htmlTerms.push(pt);
      }
    }
    if (htmlTerms.length === 1) {
      htmlTerms[0].isCurrent = true;
    }
    return htmlTerms;
  }

  /**
   * 获取指定学期的本部研究生个人课表。
   */
  static async fetchTimetable(session: GradSession, term: GradTerm): Promise<GradCourse[]> {
    if (session.demoMode) {
      return GradDemoData.createDemoCourses();
    }
    const xh: string = await GradEasService.ensureStudentId(session);
    const path: string = (term.isCurrent ? GradEasUrls.GCOURSE_TIMETABLE_CURRENT : GradEasUrls.GCOURSE_TIMETABLE_HISTORY) +
      '?xh=' + encodeURIComponent(xh) +
      '&xnxq=' + encodeURIComponent(term.getCode()) +
      (term.isCurrent ? '&ys=1' : '');

    // 路径 A：若已有登录时预桥接好的 gcourseCookies，直接请求课程系统（最快且不触发 VPN 跨站跳转）
    if (session.hasGcourseSession()) {
      const directResp: GradHttpResponse = await GradEasService.requestGcourse(
        path, session.gcourseCookies, true, GradEasUrls.GCOURSE_TIMETABLE_REFERER
      );
      if (directResp.statusCode === 200 && !GradHttpClient.isVpnVerifyBounce(directResp) &&
        !GradHttpClient.isCasAuthExpired(directResp)) {
        try {
          return GradEasService.parseTimetableJson(directResp.body);
        } catch (_) {
          // 返回非预期内容时继续尝试重新桥接
        }
      }
    }

    // 路径 B：通过 yjsgl /yjsgl/outInterface/grkb 桥接获取新鲜 gcourseCookies
    await GradEasService.openGcourseEntry(session, GradEasUrls.YJSGL_TIMETABLE_ENTRY);
    const resp: GradHttpResponse = await GradEasService.requestGcourse(
      path, session.gcourseCookies, true, GradEasUrls.GCOURSE_TIMETABLE_REFERER
    );
    if (resp.statusCode === 0) {
      throw new GradEasError(GradEasErrorKind.NETWORK, '研究生课程系统连接失败，请检查网络');
    }
    if (GradHttpClient.isVpnVerifyBounce(resp)) {
      throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '需要通过网页通道同步课程系统凭据');
    }
    if (GradHttpClient.isCasAuthExpired(resp)) {
      throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '课程系统会话需刷新，正在切换网页通道');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw new GradEasError(GradEasErrorKind.NETWORK, '课程系统暂时无法访问（HTTP ' + resp.statusCode.toString() + '）');
    }
    return GradEasService.parseTimetableJson(resp.body);
  }

  /**
   * 获取本部研究生已公布成绩。
   */
  static async fetchGrades(session: GradSession, term?: GradTerm): Promise<GradGradeResult> {
    if (session.demoMode) {
      return GradDemoData.createDemoGrades();
    }
    const xh: string = await GradEasService.ensureStudentId(session);
    const query: string = '?xh=' + encodeURIComponent(xh);
    let html: string = '';

    // 优先尝试温热的 gcourse 会话
    if (session.hasGcourseSession()) {
      const directResp: GradHttpResponse = await GradEasService.requestGcourse(
        GradEasUrls.GCOURSE_GRADE_PAGE + query, session.gcourseCookies, false, GradEasUrls.GCOURSE_GRADE_PAGE
      );
      if (directResp.statusCode === 200 && !GradHttpClient.isVpnVerifyBounce(directResp) &&
        !GradHttpClient.isCasAuthExpired(directResp)) {
        const directParsed: GradGradeItem[] | undefined = GradEasService.parseGradesHtml(directResp.body);
        if (directParsed !== undefined &&
          (directParsed.length > 0 || GradEasService.hasExplicitEmptyGradeNotice(directResp.body))) {
          html = directResp.body;
        }
      }
    }

    if (html.length === 0) {
      const entryBody: string = await GradEasService.openGcourseEntry(session, GradEasUrls.YJSGL_GRADE_ENTRY + query);
      const entryParsed: GradGradeItem[] | undefined = GradEasService.parseGradesHtml(entryBody);
      if (entryParsed !== undefined &&
        (entryParsed.length > 0 || GradEasService.hasExplicitEmptyGradeNotice(entryBody))) {
        html = entryBody;
      } else {
        const resp: GradHttpResponse = await GradEasService.requestGcourse(
          GradEasUrls.GCOURSE_GRADE_PAGE + query, session.gcourseCookies, false, GradEasUrls.GCOURSE_GRADE_PAGE
        );
        if (resp.statusCode === 0) {
          throw new GradEasError(GradEasErrorKind.NETWORK, '成绩系统连接失败，请检查网络');
        }
        if (GradHttpClient.isVpnVerifyBounce(resp) || GradHttpClient.isCasAuthExpired(resp)) {
          throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '需要通过网页通道同步成绩系统凭据');
        }
        html = resp.body;
      }
    }

    const parsed: GradGradeItem[] | undefined = GradEasService.parseGradesHtml(html);
    if (parsed === undefined || (parsed.length === 0 && !GradEasService.hasExplicitEmptyGradeNotice(html))) {
      throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '正在通过网页通道读取成绩表');
    }
    const result: GradGradeResult = new GradGradeResult();
    result.fetchedAt = Date.now();
    if (term === undefined || (parsed.length > 0 && parsed.every((g: GradGradeItem): boolean => g.termName.length === 0))) {
      result.includesAllTerms = true;
      result.items = parsed;
      return result;
    }
    const filtered: GradGradeItem[] = [];
    for (let i: number = 0; i < parsed.length; i++) {
      const code: string = GradEasService.normalizeGradeTerm(parsed[i].termName);
      if (code === term.getCode() || code === term.yearCode.substring(0, 4) + term.termCode) {
        filtered.push(parsed[i]);
      }
    }
    result.includesAllTerms = false;
    result.items = filtered;
    return result;
  }

  /**
   * 跨子系统桥接：yjsgl (/yjsgl/outInterface/grkb 或 cjcx) -> gcourse，保留所有 VPN 网关 Cookie。
   */
  static async openGcourseEntry(session: GradSession, entryPath: string): Promise<string> {
    const portalHeaders: Map<string, string> = GradEasService.yjsglHeaders(false, session.yjsglCookies);
    let resp: GradHttpResponse = await GradHttpClient.request(
      GradEasUrls.YJSGL_BASE + entryPath, GradHttpMethod.GET, portalHeaders, '', 20000
    );
    if (resp.statusCode === 0) {
      throw new GradEasError(GradEasErrorKind.NETWORK, '研究生系统连接失败，请检查网络');
    }
    if (GradHttpClient.isCasAuthExpired(resp)) {
      throw new GradEasError(GradEasErrorKind.YJSGL_EXPIRED, '研究生系统登录已过期，请重新登录');
    }
    if (GradHttpClient.isVpnVerifyBounce(resp)) {
      throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, 'VPN 网关需要网页校验以连接课程系统');
    }
    GradHttpClient.mergeSetCookie(session.yjsglCookies, resp.setCookies);

    // 关键修复：从 yjsgl 继承除应用 JSESSIONID 外的全部 VPN 网关 Cookie，同时保留已有 gcourse 网关 Cookie
    const gcourseCookies: Map<string, string> = GradHttpClient.extractGatewayCookies(session.gcourseCookies);
    const yjsglGateway: Map<string, string> = GradHttpClient.extractGatewayCookies(session.yjsglCookies);
    yjsglGateway.forEach((v: string, k: string) => {
      gcourseCookies.set(k, v);
    });

    let currentBase: string = GradEasUrls.YJSGL_BASE;
    const deadline: number = Date.now() + 20000;

    for (let hop: number = 0; hop < 8; hop++) {
      if (hop > 0) {
        if (GradHttpClient.isVpnVerifyBounce(resp)) {
          // 关键修复：gcourse 遇到 VPN 校验跳转时，不要误判 yjsgl 登录过期，而是交由网页通道无感完成！
          throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '课程系统需要完成 VPN 网关验证');
        }
        if (GradHttpClient.isCasAuthExpired(resp)) {
          throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '课程系统票据已过期，需通过网页桥接刷新');
        }
      }

      // 到达目标页面
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        // 检查是否是 HTML/JS 自动跳转至 gcourse
        if (currentBase !== GradEasUrls.GCOURSE_BASE) {
          const jsTarget: string = GradEasService.extractHtmlRedirect(resp.body);
          if (jsTarget.startsWith(GradEasUrls.GCOURSE_BASE + '/')) {
            currentBase = GradEasUrls.GCOURSE_BASE;
            const remain: number = deadline - Date.now();
            if (remain <= 0) {
              break;
            }
            const nextHeaders: Map<string, string> = GradEasService.gcourseHeaders(false, gcourseCookies, '');
            resp = await GradHttpClient.request(jsTarget, GradHttpMethod.GET, nextHeaders, '', remain);
            GradHttpClient.mergeSetCookie(gcourseCookies, resp.setCookies);
            continue;
          }
          throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '未能自动跳转至研究生课程系统');
        }
        if (GradHttpClient.isGcourseNoAuthPage(resp)) {
          // 先核验 yjsgl 主会话是否仍有效：有效则走网页桥接刷新票据，仅当 yjsgl 真失效才报过期
          const profileCheck: GradProfileInfo = await GradEasService.verifyYjsglProfile(session.yjsglCookies, 8000);
          if (profileCheck.valid) {
            throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '课程系统需要通过网页通道刷新身份票据');
          }
          throw new GradEasError(GradEasErrorKind.YJSGL_EXPIRED,
            '研究生系统会话已过期，请重新登录教务（若重登后仍提示则可能为教务系统夜间维护）');
        }
        session.gcourseCookies = gcourseCookies;
        session.gcourseSyncedAtMs = Date.now();
        return resp.body;
      }

      if (resp.statusCode < 300 || resp.statusCode >= 400) {
        break;
      }

      const rawLoc: string = resp.location.trim();
      if (rawLoc.length === 0 || /[\\\x00-\x20]/.test(rawLoc)) {
        break;
      }
      const loc: string = GradEasUrls.secureBenbuVpnUrl(rawLoc);
      let nextUrl: string = '';
      if (loc.startsWith(GradEasUrls.GCOURSE_BASE + '/')) {
        currentBase = GradEasUrls.GCOURSE_BASE;
        nextUrl = loc;
      } else if (loc.startsWith(GradEasUrls.YJSGL_BASE + '/')) {
        currentBase = GradEasUrls.YJSGL_BASE;
        nextUrl = loc;
      } else if (/^\/(?![\/\\])/.test(loc)) {
        nextUrl = currentBase + loc;
      } else {
        break;
      }

      const remaining: number = deadline - Date.now();
      if (remaining <= 0) {
        break;
      }
      const nextCookies: Map<string, string> = currentBase === GradEasUrls.GCOURSE_BASE ?
        gcourseCookies : session.yjsglCookies;
      const nextHeaders: Map<string, string> = currentBase === GradEasUrls.GCOURSE_BASE ?
        GradEasService.gcourseHeaders(false, nextCookies, '') :
        GradEasService.yjsglHeaders(false, nextCookies);
      resp = await GradHttpClient.request(nextUrl, GradHttpMethod.GET, nextHeaders, '', remaining);
      if (currentBase === GradEasUrls.GCOURSE_BASE) {
        GradHttpClient.mergeSetCookie(gcourseCookies, resp.setCookies);
      } else {
        GradHttpClient.mergeSetCookie(session.yjsglCookies, resp.setCookies);
      }
    }

    throw new GradEasError(GradEasErrorKind.GCOURSE_BRIDGE_NEEDED, '原生直连课程系统受限，请使用网页通道同步');
  }

  private static async ensureStudentId(session: GradSession): Promise<string> {
    if (session.studentId.trim().length >= 4) {
      return session.studentId.trim();
    }
    const profile: GradProfileInfo = await GradEasService.verifyYjsglProfile(session.yjsglCookies);
    if (!profile.valid) {
      throw new GradEasError(GradEasErrorKind.YJSGL_EXPIRED, '研究生系统登录已过期，请重新登录');
    }
    session.studentId = profile.studentId;
    if (profile.studentName.length > 0) {
      session.studentName = profile.studentName;
    }
    return profile.studentId;
  }

  private static async requestGcourse(path: string, cookies: Map<string, string>,
    ajax: boolean, refererPath: string): Promise<GradHttpResponse> {
    const headers: Map<string, string> = GradEasService.gcourseHeaders(ajax, cookies, refererPath);
    const resp: GradHttpResponse = await GradHttpClient.request(
      GradEasUrls.GCOURSE_BASE + path, GradHttpMethod.GET, headers, '', 20000
    );
    GradHttpClient.mergeSetCookie(cookies, resp.setCookies);
    return resp;
  }

  private static yjsglHeaders(ajaxPost: boolean, cookies: Map<string, string>): Map<string, string> {
    const h: Map<string, string> = new Map<string, string>();
    h.set('User-Agent', GradEasUrls.DESKTOP_UA);
    h.set('Accept', ajaxPost ? 'application/json, text/plain, */*' : 'text/html,application/xhtml+xml,*/*');
    h.set('Origin', GradEasUrls.YJSGL_BASE);
    h.set('Referer', GradEasUrls.YJSGL_INDEX);
    if (ajaxPost) {
      h.set('X-Requested-With', 'XMLHttpRequest');
      h.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    }
    const ck: string = GradSession.buildCookieHeader(cookies);
    if (ck.length > 0) {
      h.set('Cookie', ck);
    }
    return h;
  }

  private static gcourseHeaders(ajax: boolean, cookies: Map<string, string>, refererPath: string): Map<string, string> {
    const h: Map<string, string> = new Map<string, string>();
    h.set('User-Agent', GradEasUrls.DESKTOP_UA);
    h.set('Accept', ajax ? 'application/json, text/plain, */*' : 'text/html,application/xhtml+xml,*/*');
    if (ajax) {
      h.set('X-Requested-With', 'XMLHttpRequest');
    }
    if (refererPath.length > 0) {
      h.set('Referer', GradEasUrls.GCOURSE_BASE + refererPath);
    }
    const ck: string = GradSession.buildCookieHeader(cookies);
    if (ck.length > 0) {
      h.set('Cookie', ck);
    }
    return h;
  }

  private static extractHtmlRedirect(html: string): string {
    const jsLoc: RegExpExecArray | null =
      /(?:window\.)?location(?:\.href)?\s*=\s*["'](https?:\/\/gcourse-hit-edu-cn\.vpn\.hit\.edu\.cn:1080\/[^"']+)["']/i.exec(html);
    if (jsLoc !== null) {
      return GradEasUrls.secureBenbuVpnUrl(jsLoc[1]);
    }
    const jsCall: RegExpExecArray | null =
      /(?:location\.(?:replace|assign)|window\.open)\s*\(\s*["'](https?:\/\/gcourse-hit-edu-cn\.vpn\.hit\.edu\.cn:1080\/[^"']+)["']/i.exec(html);
    if (jsCall !== null) {
      return GradEasUrls.secureBenbuVpnUrl(jsCall[1]);
    }
    const formAction: RegExpExecArray | null =
      /<form\b[^>]*action\s*=\s*["'](https?:\/\/gcourse-hit-edu-cn\.vpn\.hit\.edu\.cn:1080\/[^"']+)["']/i.exec(html);
    if (formAction !== null) {
      return GradEasUrls.secureBenbuVpnUrl(formAction[1]);
    }
    const meta: RegExpExecArray | null =
      /<meta\b[^>]*content\s*=\s*["'][^"']*url\s*=\s*(https?:\/\/gcourse-hit-edu-cn\.vpn\.hit\.edu\.cn:1080\/[^"';\s]+)/i.exec(html);
    return meta !== null ? GradEasUrls.secureBenbuVpnUrl(meta[1]) : '';
  }

  // ==================== 学期解析 ====================

  static parseTermsJson(body: string): GradTerm[] {
    const out: Map<string, GradTerm> = new Map<string, GradTerm>();
    try {
      GradEasService.collectTerms(JSON.parse(body) as Object, out, 0);
    } catch (_) {
      return [];
    }
    return Array.from(out.values()).sort((a: GradTerm, b: GradTerm): number =>
      a.isCurrent === b.isCurrent ? b.getCode().localeCompare(a.getCode()) : (a.isCurrent ? -1 : 1));
  }

  private static collectTerms(val: Object, out: Map<string, GradTerm>, depth: number): void {
    if (!val || typeof val !== 'object' || depth > 6) {
      return;
    }
    if (Array.isArray(val)) {
      const arr: Object[] = val as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        GradEasService.collectTerms(arr[i], out, depth + 1);
      }
      return;
    }
    const obj: JsonMap = val as JsonMap;
    if (obj['isSuccess'] === false) {
      return;
    }
    const values: Object[] = Object.values(obj);
    let code: string = '';
    for (let i: number = 0; i < values.length; i++) {
      const s: string = String(values[i] ?? '');
      if (/^\d{4}-\d{4}[1-4]$/.test(s)) {
        code = s;
        break;
      }
    }
    if (code.length > 0) {
      const term: GradTerm = new GradTerm();
      term.yearCode = code.substring(0, 9);
      term.termCode = code.substring(9);
      const seasonIdx: number = Number(term.termCode) - 1;
      const seasonName: string = seasonIdx >= 0 && seasonIdx < SEASONS.length ? SEASONS[seasonIdx] : term.termCode;
      term.name = term.yearCode + '学年 ' + seasonName + '季学期';
      const curStr: string = String(obj['current'] ?? obj['isCurrent'] ?? '').toLowerCase();
      term.isCurrent = curStr === 'true' || curStr === '1' ||
        values.some((f: Object): boolean => f === true || (typeof f === 'string' && /当前|本学期/.test(String(f))));
      if (!out.has(code) || term.isCurrent) {
        out.set(code, term);
      }
    }
    for (let i: number = 0; i < values.length; i++) {
      GradEasService.collectTerms(values[i], out, depth + 1);
    }
  }

  static parseTermsFromSelect(html: string, selectName: string): GradTerm[] {
    const selectRe: RegExp = new RegExp('<select\\b[^>]*(?:name|id)\\s*=\\s*["\']?' + selectName +
      '["\']?[^>]*>([\\s\\S]*?)<\\/select>', 'i');
    const selectMatch: RegExpExecArray | null = selectRe.exec(html);
    if (selectMatch === null) {
      return [];
    }
    const body: string = selectMatch[1];
    const optRe: RegExp = /<option\b([^>]*)>([\s\S]*?)<\/option>/gi;
    const out: GradTerm[] = [];
    const seen: Set<string> = new Set<string>();
    let m: RegExpExecArray | null = optRe.exec(body);
    while (m !== null) {
      const attrs: string = m[1];
      const label: string = GradEasService.decodeHtml(m[2].replace(/<[^>]*>/g, '')).trim();
      const valMatch: RegExpExecArray | null = /\bvalue\s*=\s*["']?([^"'\s>]+)/i.exec(attrs);
      const code: string = valMatch !== null ? valMatch[1].trim() : '';
      if (/^\d{4}-\d{4}[1-4]$/.test(code) && !seen.has(code)) {
        seen.add(code);
        const t: GradTerm = new GradTerm();
        t.yearCode = code.substring(0, 9);
        t.termCode = code.substring(9);
        const seasonIdx: number = Number(t.termCode) - 1;
        t.name = label.length > 0 ? label : (t.yearCode + '学年 ' + SEASONS[seasonIdx] + '季学期');
        t.isCurrent = /\bselected\b/i.test(attrs);
        out.push(t);
      }
      m = optRe.exec(body);
    }
    return out;
  }

  // ==================== 课表解析 ====================

  static parseTimetableJson(body: string): GradCourse[] {
    let raw: Object;
    try {
      raw = JSON.parse(body) as Object;
    } catch (_) {
      throw new GradEasError(GradEasErrorKind.PARSE, '课表数据格式无法识别，请稍后重试');
    }
    const rows: Object[] | undefined = GradEasService.extractTimetableRows(raw, 0);
    if (rows === undefined) {
      throw new GradEasError(GradEasErrorKind.PARSE, '课表数据格式无法识别，请稍后重试');
    }
    const courses: GradCourse[] = [];
    const colorMap: Map<string, number> = new Map<string, number>();
    let nextColor: number = 0;

    for (let r: number = 0; r < rows.length; r++) {
      const row: JsonMap = rows[r] as JsonMap;
      if (!row || typeof row !== 'object') {
        continue;
      }
      const period: number[] = GradEasService.parsePeriod(String(row['JCMC'] ?? row['jcmc'] ?? ''));
      if (period.length !== 2) {
        continue;
      }
      for (let d: number = 0; d < DAYS.length; d++) {
        const cell: string = String(row[DAYS[d]] ?? row[DAYS[d].toLowerCase()] ?? '');
        if (cell.trim().length === 0) {
          continue;
        }
        const lines: string[] = cell.split(/<br\s*\/?>/gi);
        for (let l: number = 0; l < lines.length; l++) {
          const content: string = GradEasService.decodeHtml(lines[l].replace(/<[^>]*>/g, ''))
            .trim()
            .replace(/【/g, '[')
            .replace(/】/g, ']');
          if (content.length === 0 || /^(?:-|—|无|暂无)$/.test(content)) {
            continue;
          }
          const parsed: GradCourse[] = GradEasService.parseCourseLine(content, d + 1, period);
          for (let p: number = 0; p < parsed.length; p++) {
            const c: GradCourse = parsed[p];
            if (!colorMap.has(c.name)) {
              colorMap.set(c.name, nextColor % 10);
              nextColor++;
            }
            c.colorIndex = colorMap.get(c.name) ?? 0;
            courses.push(c);
          }
        }
      }
    }
    return courses;
  }

  private static extractTimetableRows(val: Object, depth: number): Object[] | undefined {
    if (!val || typeof val !== 'object' || depth > 3) {
      return undefined;
    }
    if (Array.isArray(val)) {
      return val as Object[];
    }
    const obj: JsonMap = val as JsonMap;
    const keys: string[] = ['data', 'rows', 'content', 'result'];
    for (let i: number = 0; i < keys.length; i++) {
      const nested: Object | undefined = obj[keys[i]];
      if (nested !== undefined && nested !== null) {
        const found: Object[] | undefined = GradEasService.extractTimetableRows(nested, depth + 1);
        if (found !== undefined) {
          return found;
        }
      }
    }
    return undefined;
  }

  private static parseCourseLine(lineInput: string, day: number, period: number[]): GradCourse[] {
    let line: string = lineInput;
    const clock: RegExpExecArray | null = /\[(\d+\s*(?:[-,，]\s*\d+)?)\](?:\s*节)?\s*[^\[\]◇周]*$/.exec(line);
    if (line.includes('◇') && clock !== null) {
      const displayed: number[] = GradEasService.parsePeriod(clock[1]);
      if (displayed.length === 2 && displayed[0] === period[0] && displayed[1] === period[1]) {
        line = line.substring(0, clock.index).trim();
      }
    }
    const open: number = line.indexOf('[');
    if (open <= 0) {
      return [];
    }
    const identity: string[] = line.substring(0, open).split('◇');
    const name: string = identity[0].trim();
    let teacher: string = (identity[1] ?? '').trim();
    const tail: string[] = line.substring(open).split('◇');
    if (name.length === 0) {
      return [];
    }
    const chunks: string[] = tail[0].split(/\[([^\[\]]*周[^\[\]]*)\]/g);
    if (chunks.length < 3) {
      return [];
    }
    const sharedRoom: string = (tail[1] ?? '').trim();
    const out: GradCourse[] = [];
    for (let i: number = 1; i < chunks.length; i += 2) {
      const remaining: string = (chunks[i + 1] ?? '').trim();
      const last: boolean = i + 2 >= chunks.length;
      const divider: number = last ? -1 : Math.max(remaining.lastIndexOf('，'), remaining.lastIndexOf(','));
      let location: string = (divider >= 0 ? remaining.substring(0, divider) : remaining).trim() || sharedRoom;
      const meta: RegExpExecArray | null = last ? /^(.*?)\[([^\[\]]+)\](?:[^[]*)$/.exec(location) : null;
      const course: GradCourse = new GradCourse();
      if (meta !== null) {
        location = meta[1].trim();
        const fields: string[] = meta[2].split(/[,，]/);
        for (let f: number = 0; f < fields.length; f++) {
          const val: string = fields[f].trim();
          if (/必修|选修|限选|任选|学位|公共/.test(val)) {
            course.courseProperty = val;
          } else if (teacher.length === 0) {
            teacher = val;
          }
        }
      }
      const weeks: number[] = GradEasService.parseWeeks(chunks[i]);
      if (weeks.length === 0) {
        continue;
      }
      course.name = name;
      course.teacher = teacher;
      course.classroom = location;
      course.dayOfWeek = day;
      course.beginSection = period[0];
      course.sectionCount = period[1] - period[0] + 1;
      course.weeks = weeks;
      out.push(course);
      if (divider >= 0) {
        const nextTeacher: string = remaining.substring(divider + 1).trim();
        if (nextTeacher.length > 0) {
          teacher = nextTeacher;
        }
      }
    }
    return out;
  }

  static parseWeeks(rawSpec: string): number[] {
    const cleaned: string = rawSpec.replace(/\s/g, '');
    const oddOnly: boolean = cleaned.includes('单');
    const evenOnly: boolean = cleaned.includes('双');
    const parts: string[] = cleaned.replace(/[单双周()（）]/g, '').split(/[,，、]/);
    const set: Set<number> = new Set<number>();
    for (let i: number = 0; i < parts.length; i++) {
      const part: string = parts[i].trim();
      const range: RegExpExecArray | null = /^(\d{1,2})(?:[-~至到](\d{1,2}))?$/.exec(part);
      if (range === null) {
        continue;
      }
      const start: number = Number(range[1]);
      const end: number = range[2] !== undefined ? Number(range[2]) : start;
      for (let w: number = start; w <= end && w <= 34; w++) {
        if (w < 1) {
          continue;
        }
        if (oddOnly && w % 2 === 0) {
          continue;
        }
        if (evenOnly && w % 2 !== 0) {
          continue;
        }
        set.add(w);
      }
    }
    return Array.from(set.values()).sort((a: number, b: number): number => a - b);
  }

  private static parsePeriod(raw: string): number[] {
    const m: RegExpExecArray | null = /^(?:第\s*)?(\d+)(?:\s*[-,，]\s*(\d+))?\s*节?$/.exec(raw.trim());
    if (m === null) {
      return [];
    }
    const first: number = Number(m[1]);
    const last: number = m[2] !== undefined ? Number(m[2]) : first;
    if (first < 1 || last < first || last > 12) {
      return [];
    }
    return [first, last];
  }

  // ==================== 成绩解析与绩点计算 ====================

  static hasExplicitEmptyGradeNotice(html: string): boolean {
    const cleaned: string = html
      .replace(/<!--[\s\S]*?-->/g, '')
      .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
      .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, '')
      .replace(/<[^>]*>/g, ' ');
    return /暂无(?:成绩|数据|记录|已公布)|没有(?:符合|查询到|成绩|数据)|无成绩记录|查询结果为空/.test(cleaned);
  }

  static parseGradesHtml(html: string): GradGradeItem[] | undefined {
    const sanitized: string = html
      .replace(/<!--[\s\S]*?-->/g, '')
      .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
      .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, '');
    const tables: RegExp = /<table\b[^>]*>([\s\S]*?)<\/table>/gi;
    let tableMatch: RegExpExecArray | null = tables.exec(sanitized);
    let best: GradGradeItem[] | undefined = undefined;
    const scoreHeaders: string[] = [
      '最终成绩', '总成绩', '成绩', '总评成绩', '考核成绩', '考试成绩', '百分制成绩', '等级成绩', '总评', '分数'
    ];
    while (tableMatch !== null) {
      const rows: string[][] = GradEasService.extractTableRows(tableMatch[1]);
      let headers: string[] = [];
      let nameIdx: number = -1;
      const items: GradGradeItem[] = [];
      for (let r: number = 0; r < rows.length; r++) {
        const rawCells: string[] = rows[r];
        if (headers.length === 0) {
          const normalized: string[] = rawCells.map((c: string): string => c.replace(/[\s:：]/g, ''));
          const courseIdx: number = normalized.indexOf('课程名称') >= 0 ?
            normalized.indexOf('课程名称') : normalized.indexOf('课程名');
          const hasExactScore: boolean =
            scoreHeaders.some((k: string): boolean => normalized.indexOf(k) >= 0);
          if (courseIdx >= 0 && hasExactScore) {
            headers = normalized;
            nameIdx = courseIdx;
          }
          continue;
        }
        if (rawCells.length <= nameIdx) {
          continue;
        }
        const courseName: string = GradEasService.exactCell(headers, rawCells, ['课程名称', '课程名']);
        if (courseName.length === 0 || courseName === '课程名称' || courseName === '课程名') {
          continue;
        }
        const item: GradGradeItem = new GradGradeItem();
        item.courseName = courseName;
        item.courseCode = GradEasService.exactCell(headers, rawCells, ['课程代码', '课程号', '课程编号', '课号']);
        // 严格精确匹配成绩列，绝不误匹配“成绩学期 / 成绩时间 / 获得成绩时间”
        item.scoreText = GradEasService.exactCell(headers, rawCells, scoreHeaders);
        const numMatch: RegExpExecArray | null = /^(\d+(?:\.\d+)?)$/.exec(item.scoreText.trim());
        if (numMatch !== null) {
          const numVal: number = Number(numMatch[1]);
          item.numericScore = Number.isFinite(numVal) && numVal >= 0 && numVal <= 100 ? numVal : -1;
        } else {
          item.numericScore = -1;
        }
        item.termName = GradEasService.exactCell(headers, rawCells,
          ['学年学期', '开课学期', '学期', '修读学期', '成绩学期', '获得成绩时间']);
        const creditRaw: string = GradEasService.exactCell(headers, rawCells, ['学分', '课程学分']);
        const creditVal: number = Number(creditRaw);
        item.credit = Number.isFinite(creditVal) && creditVal > 0 ? creditVal : 0;
        item.courseProperty = GradEasService.exactCell(headers, rawCells, ['课程性质', '课程类别', '修读方式', '类别']);
        items.push(item);
      }
      if (headers.length > 0 && (best === undefined || items.length > best.length)) {
        best = items;
      }
      tableMatch = tables.exec(sanitized);
    }
    return best;
  }

  private static exactCell(headers: string[], values: string[], names: string[]): string {
    for (let i: number = 0; i < names.length; i++) {
      const idx: number = headers.indexOf(names[i]);
      if (idx >= 0 && idx < values.length) {
        return values[idx].trim();
      }
    }
    return '';
  }

  static computeGradeSummary(items: GradGradeItem[]): GradGradeSummary {
    const summary: GradGradeSummary = new GradGradeSummary();
    summary.totalCourses = items.length;
    let totalCredits: number = 0;
    let numericCredits: number = 0;
    let weightedScoreSum: number = 0;
    let weightedGpaSum: number = 0;
    const seenCredits: Set<string> = new Set<string>();
    for (let i: number = 0; i < items.length; i++) {
      const g: GradGradeItem = items[i];
      const dedupeKey: string = (g.courseCode.trim() || g.courseName.trim()) + '@' + g.termName.trim();
      const passed: boolean = g.numericScore >= 60 ||
        (g.numericScore < 0 && g.scoreText.trim().length > 0 && !/不及格|不通过|缺考|作弊/.test(g.scoreText));
      if (passed && g.credit > 0 && (dedupeKey.length <= 1 || !seenCredits.has(dedupeKey))) {
        if (dedupeKey.length > 1) seenCredits.add(dedupeKey);
        totalCredits += g.credit;
      }
      if (g.numericScore >= 0 && g.credit > 0) {
        numericCredits += g.credit;
        weightedScoreSum += g.numericScore * g.credit;
        weightedGpaSum += GradEasService.scoreToGpa(g.numericScore) * g.credit;
      }
    }
    summary.totalCredits = Math.round(totalCredits * 10) / 10;
    if (numericCredits > 0) {
      summary.weightedAvg = Math.round((weightedScoreSum / numericCredits) * 100) / 100;
      summary.weightedGpa = Math.round((weightedGpaSum / numericCredits) * 100) / 100;
    }
    return summary;
  }

  /** 按课程性质汇总分类已修学分（学位必修 / 专业选修 / 公共必修 / 科研环节等）。 */
  static computeCreditBreakdown(items: GradGradeItem[]): GradCreditCategory[] {
    const map: Map<string, GradCreditCategory> = new Map<string, GradCreditCategory>();
    const palette: string[] = ['#0A4DA2', '#0F766E', '#6D28D9', '#B45309', '#0369A1', '#BE185D'];
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < items.length; i++) {
      const item: GradGradeItem = items[i];
      const dedupeKey: string = (item.courseCode.trim() || item.courseName.trim()) + '@' + item.termName.trim();
      if (dedupeKey.length > 1 && seen.has(dedupeKey)) {
        continue;
      }
      seen.add(dedupeKey);
      const passed: boolean = item.numericScore >= 60 ||
        (item.numericScore < 0 && item.scoreText.trim().length > 0 && !/不及格|不通过|缺考|作弊/.test(item.scoreText));
      if (!passed || item.credit <= 0) {
        continue;
      }
      const categoryName: string = item.courseProperty.trim().length > 0 ? item.courseProperty.trim() : '其他课程';
      const existing: GradCreditCategory | undefined = map.get(categoryName);
      if (existing !== undefined) {
        existing.credits = Math.round((existing.credits + item.credit) * 10) / 10;
        existing.courseCount++;
      } else {
        const color: string = palette[map.size % palette.length];
        map.set(categoryName, new GradCreditCategory(categoryName, Math.round(item.credit * 10) / 10, 1, color));
      }
    }
    return Array.from(map.values()).sort((a: GradCreditCategory, b: GradCreditCategory): number => b.credits - a.credits);
  }

  /** 哈工大常用 4.0 制换算参考 */
  private static scoreToGpa(score: number): number {
    if (score >= 90) return 4.0;
    if (score >= 85) return 3.7;
    if (score >= 82) return 3.3;
    if (score >= 78) return 3.0;
    if (score >= 75) return 2.7;
    if (score >= 72) return 2.3;
    if (score >= 68) return 2.0;
    if (score >= 64) return 1.5;
    if (score >= 60) return 1.0;
    return 0;
  }

  static normalizeGradeTerm(label: string): string {
    const value: string = label.replace(/[\s学年期]/g, '').replace(/[—－–]/g, '-')
      .replace(/^(\d{4})(?=\d{4}[1-4]$)/, '$1-').replace(/寒/g, '冬');
    const code: RegExpExecArray | null = /^(\d{4}(?:-\d{4})?)([1-4])$/.exec(value);
    if (code !== null) {
      return code[1] + code[2];
    }
    const year: RegExpExecArray | null = /^(\d{4}(?:-\d{4})?)/.exec(value);
    if (year === null) {
      return '';
    }
    const season: number = SEASONS.findIndex((s: string): boolean => value.includes(s));
    const ordinal: number = ORDINALS.findIndex((o: string): boolean => value.includes('第' + o));
    const idx: number = season >= 0 ? season : ordinal;
    return idx < 0 ? '' : year[1] + (idx + 1).toString();
  }

  private static extractTableRows(tableHtml: string): string[][] {
    const out: string[][] = [];
    const trRe: RegExp = /<tr\b[^>]*>([\s\S]*?)<\/tr>/gi;
    let tr: RegExpExecArray | null = trRe.exec(tableHtml);
    while (tr !== null) {
      const cells: string[] = [];
      const tdRe: RegExp = /<t[hd]\b[^>]*>([\s\S]*?)<\/t[hd]>/gi;
      let td: RegExpExecArray | null = tdRe.exec(tr[1]);
      while (td !== null) {
        cells.push(GradEasService.decodeHtml(td[1].replace(/<[^>]*>/g, '')).trim());
        td = tdRe.exec(tr[1]);
      }
      if (cells.length > 0) {
        out.push(cells);
      }
      tr = trRe.exec(tableHtml);
    }
    return out;
  }

  private static findColumn(headers: string[], candidates: string[]): number {
    for (let c: number = 0; c < candidates.length; c++) {
      for (let i: number = 0; i < headers.length; i++) {
        if (headers[i].includes(candidates[c])) {
          return i;
        }
      }
    }
    return -1;
  }

  static decodeHtml(raw: string): string {
    return raw
      .replace(/&nbsp;/gi, ' ')
      .replace(/&amp;/gi, '&')
      .replace(/&lt;/gi, '<')
      .replace(/&gt;/gi, '>')
      .replace(/&quot;/gi, '"')
      .replace(/&#0?39;|&apos;/gi, '\'')
      .replace(/\s+/g, ' ');
  }
}
