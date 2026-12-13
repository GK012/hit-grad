/**
 * GradHttpClient.ets — 本部研究生专用 HTTP 客户端。
 *
 * 关键修复：
 *  1. 使用 RemoteCommunicationKit (rcp) 且 autoRedirect=false，彻底避免 NetworkKit maxRedirects=0 抛 2300047。
 *  2. RFC 6265 最长路径优先解析 Cookie（保留首次出现的值），避免 Path=/ 的旧 JSESSIONID 覆盖 Path=/yjsgl 的有效会话。
 *  3. 跨子系统桥接时保留除应用会话外的所有 VPN 网关 Cookie（不仅限于 sdp_user_token）。
 *  4. 准确区分“VPN 主机验证跳转 (ivpn verify / shortcut_main.js)”与“CAS 真正登录失效”。
 */
import { rcp } from '@kit.RemoteCommunicationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { GradEasUrls } from './GradEasConfig';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradHttp';

export enum GradHttpMethod {
  GET = 'GET',
  POST = 'POST'
}

export class GradHttpResponse {
  statusCode: number = 0;
  body: string = '';
  location: string = '';
  setCookies: string = '';
}

const APP_SCOPED_COOKIES: Set<string> = new Set<string>([
  'jsessionid', 'session', 'phpsessid', 'asp.net_sessionid', 'route', 'serverid'
]);

const COOKIE_ATTRS: Set<string> = new Set<string>([
  'path', 'domain', 'expires', 'max-age', 'samesite', 'secure', 'httponly', 'priority', 'partitioned'
]);

export class GradHttpClient {
  /**
   * 发起单跳 HTTP 请求（不自动跟随重定向），支持 http://*.vpn.hit.edu.cn:1080 明文请求。
   */
  static async request(url: string, method: GradHttpMethod, headers: Map<string, string>,
    body: string = '', timeoutMs: number = 20000): Promise<GradHttpResponse> {
    const out: GradHttpResponse = new GradHttpResponse();
    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: false,
            timeout: {
              connectMs: timeoutMs,
              transferMs: timeoutMs
            }
          }
        }
      });
      const reqHeaders: rcp.RequestHeaders = {};
      headers.forEach((value: string, key: string) => {
        reqHeaders[key] = value;
      });
      const req: rcp.Request = new rcp.Request(url, method, reqHeaders, body.length > 0 ? body : undefined);
      const resp: rcp.Response = await session.fetch(req);
      out.statusCode = resp.statusCode;
      out.body = resp.toString() ?? '';
      out.location = GradHttpClient.readHeader(resp.headers, 'location');
      out.setCookies = GradHttpClient.readHeader(resp.headers, 'set-cookie');
    } catch (e) {
      const code: number = (e as BusinessError)?.code ?? 0;
      hilog.warn(DOMAIN, TAG, 'rcp fetch failed method=%{public}s host=%{public}s code=%{public}d',
        method, GradEasUrls.hostOf(url), code);
    } finally {
      if (session !== undefined) {
        try {
          session.close();
        } catch (_) {
        }
      }
    }
    return out;
  }

  /**
   * RFC 6265 最长路径优先解析 Cookie 字符串（ArkWeb WebCookieManager.fetchCookie 输出）：
   * 同名 Cookie（如 Path=/yjsgl 与 Path=/ 两个 JSESSIONID）排在前面的是更精确路径，
   * 必须保留首次出现的值，绝不能被后面较浅路径的旧 Cookie 覆盖！
   */
  static parseCookieHeader(header: string): Map<string, string> {
    const out: Map<string, string> = new Map<string, string>();
    if (header === undefined || header === null || header.trim().length === 0) {
      return out;
    }
    const parts: string[] = header.split(';');
    for (let i: number = 0; i < parts.length; i++) {
      const seg: string = parts[i].trim();
      if (seg.length === 0) {
        continue;
      }
      const eq: number = seg.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const k: string = seg.substring(0, eq).trim();
      const v: string = seg.substring(eq + 1).trim();
      if (k.length === 0 || v.length === 0 || COOKIE_ATTRS.has(k.toLowerCase())) {
        continue;
      }
      // 关键修复：首个（最精确路径）优先，不被后续同名 Cookie 覆盖
      if (!out.has(k)) {
        out.set(k, v);
      }
    }
    return out;
  }

  /**
   * 将响应的 Set-Cookie（可能为多行或 Netscape 制表符格式）合并进目标 Cookie Map。
   */
  static mergeSetCookie(target: Map<string, string>, raw: string): void {
    if (raw === undefined || raw === null || raw.trim().length === 0) {
      return;
    }
    const lines: string[] = raw.split(/\r?\n/);
    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line.length === 0) {
        continue;
      }
      // Netscape cookie 行格式：domain \t flag \t path \t secure \t exp \t name \t value
      if (line.indexOf('\t') >= 0) {
        const cols: string[] = line.split('\t');
        if (cols.length >= 7) {
          const name: string = cols[5].trim();
          const val: string = cols[6].trim();
          if (name.length > 0 && val.length > 0) {
            target.set(name, val);
          }
        }
        continue;
      }
      // 标准 Set-Cookie: NAME=VALUE; Path=/; HttpOnly
      const firstSeg: string = line.split(';')[0].trim();
      const eq: number = firstSeg.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const name: string = firstSeg.substring(0, eq).trim();
      const val: string = firstSeg.substring(eq + 1).trim();
      if (name.length > 0 && val.length > 0 && !COOKIE_ATTRS.has(name.toLowerCase())) {
        target.set(name, val);
      }
    }
  }

  /**
   * 从源会话中提取除应用级 Session 之外的全部 VPN 网关凭据（sdp_user_token 及其他网关字段）。
   */
  static extractGatewayCookies(source: Map<string, string>): Map<string, string> {
    const out: Map<string, string> = new Map<string, string>();
    source.forEach((value: string, key: string) => {
      if (key.trim().length > 0 && value.trim().length > 0 && !APP_SCOPED_COOKIES.has(key.toLowerCase())) {
        out.set(key, value);
      }
    });
    return out;
  }

  /**
   * 判断响应是否属于“深信服 VPN / SDP 要求主机级二次校验”（不是 CAS 账号密码过期！）。
   * 例如访问 gcourse-hit-edu-cn.vpn.hit.edu.cn 时返回 302 -> ivpn.hit.edu.cn/controller/v1/public/verify
   * 或 200 返回 shortcut_api.js + shortcut_main.js 引导页。
   */
  static isVpnVerifyBounce(resp: GradHttpResponse): boolean {
    if (resp.statusCode >= 300 && resp.statusCode < 400) {
      const loc: string = resp.location.trim();
      if (/^https?:\/\/(?:ivpn|vpn)\.hit\.edu\.cn(?::\d+)?\/controller\/v1\/public\/verify(?:[/?#]|$)/i.test(loc)) {
        return true;
      }
      if (/^https?:\/\/(?:ivpn|vpn)\.hit\.edu\.cn(?::\d+)?\/portal\/shortcut/i.test(loc)) {
        return true;
      }
    }
    if (resp.statusCode === 200) {
      const html: string = resp.body;
      if (/\/old\/jssdk\/shortcut_api\.js/i.test(html) && /\/old\/shortcut_main\.js/i.test(html)) {
        return true;
      }
      if (/https?:\/\/(?:ivpn|vpn)\.hit\.edu\.cn(?::\d+)?\/controller\/v1\/public\/verify/i.test(html) &&
        /location\s*\.\s*(?:replace|assign|href)/i.test(html)) {
        return true;
      }
    }
    return false;
  }

  /**
   * 判断响应是否属于 gcourse 未认证欢迎页（/to-welcome，提示“SORRY 您当前没有参与研究生教学工作”）。
   * 当 yjsgl 会话过期、跨站票据失效或未通过 yjsgl 正常桥接进入 gcourse 时会出现该页面。
   */
  static isGcourseNoAuthPage(resp: GradHttpResponse): boolean {
    if (resp.statusCode >= 300 && resp.statusCode < 400) {
      const loc: string = resp.location.trim().toLowerCase();
      if (loc.includes('/to-welcome')) {
        return true;
      }
    }
    if (resp.statusCode === 200) {
      const body: string = resp.body;
      if (body.includes('没有参与研究生教学工作') || body.includes('/to-welcome')) {
        return true;
      }
    }
    return false;
  }

  /**
   * 判断响应是否属于真正的 CAS / 教务会话失效。
   */
  static isCasAuthExpired(resp: GradHttpResponse): boolean {
    if (resp.statusCode === 401) {
      return true;
    }
    if (resp.statusCode >= 300 && resp.statusCode < 400) {
      const loc: string = resp.location.trim();
      if (/^https?:\/\/(?:ids\.hit\.edu\.cn|ids-hit-edu-cn\.vpn\.hit\.edu\.cn(?::\d+)?)\/authserver\/login(?:[/?#;]|$)/i.test(loc)) {
        return true;
      }
      if (/^https?:\/\/(?:ivpn|vpn)\.hit\.edu\.cn(?::\d+)?\/.*(?:login|auth)/i.test(loc)) {
        return true;
      }
      let path: string = loc;
      if (loc.startsWith(GradEasUrls.YJSGL_BASE + '/')) {
        path = loc.substring(GradEasUrls.YJSGL_BASE.length);
      } else if (loc.startsWith(GradEasUrls.GCOURSE_BASE + '/')) {
        path = loc.substring(GradEasUrls.GCOURSE_BASE.length);
      }
      if (/^\/(?:yjsgl\/)?(?:common\/(?:login|casLogin)|xs\/login|authserver\/login)(?:[/?#;]|$)/i.test(path)) {
        return true;
      }
    }
    if (resp.statusCode === 200) {
      const body: string = resp.body.trim();
      if (body.startsWith('{')) {
        try {
          const obj: Record<string, Object> = JSON.parse(body) as Record<string, Object>;
          const code: string = String(obj['code'] ?? obj['status'] ?? '');
          const msg: string = String(obj['msg'] ?? obj['message'] ?? obj['errorMsg'] ?? '');
          if (code === '401' || /^(?:UNAUTHORIZED|LOGIN_EXPIRED|NOT_LOGIN)$/i.test(code)) {
            return true;
          }
          if (/未登[录陆]|请(?:先|重新)登[录陆]|会话(?:已)?(?:失效|过期|超时)|身份(?:已)?失效/i.test(msg)) {
            return true;
          }
        } catch (_) {
        }
        return false;
      }
      if (/<input\b[^>]*(?:type\s*=\s*["']?password\b|name\s*=\s*["']?(?:password|mm)\b)/i.test(body)) {
        return true;
      }
      if (/<form\b[^>]*action\s*=\s*["'][^"']*(?:authserver\/login|common\/login)/i.test(body)) {
        return true;
      }
    }
    return false;
  }

  static readHeader(headers: Object | undefined, lowerName: string): string {
    if (headers === undefined || headers === null) {
      return '';
    }
    const fields: Record<string, string | string[]> = headers as Record<string, string | string[]>;
    const keys: string[] = Object.keys(fields);
    for (let i: number = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === lowerName) {
        const val: string | string[] = fields[keys[i]];
        if (Array.isArray(val)) {
          return (val as string[]).join('\n');
        }
        return val === undefined || val === null ? '' : String(val);
      }
    }
    return '';
  }
}
