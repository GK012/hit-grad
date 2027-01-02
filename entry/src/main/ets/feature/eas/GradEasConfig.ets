/**
 * GradEasConfig.ets — 哈工大本部研究生双教务系统 URL 与认证常量。
 */

export class GradEasUrls {
  /** 本部校园门户（VPN，已迁移至 HTTPS） */
  static readonly PORTAL_BASE: string = 'https://i-hit-edu-cn.vpn.hit.edu.cn:1080';
  static readonly PORTAL_HOME: string = 'https://i-hit-edu-cn.vpn.hit.edu.cn:1080/portal/home/';

  /** 本部研究生管理系统（yjsgl） */
  static readonly YJSGL_BASE: string = 'https://yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080';
  static readonly YJSGL_CAS_LOGIN: string = 'https://yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080/common/casLogin';
  static readonly YJSGL_INDEX: string = 'https://yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080/xs/index';
  static readonly YJSGL_PROFILE_PATH: string = '/yjsgl/common/getXsJbxx?sf_request_type=ajax';
  static readonly YJSGL_SEMESTER_PATH: string = '/yjsgl/common/getSemester';
  static readonly YJSGL_TIMETABLE_ENTRY: string = '/yjsgl/outInterface/grkb';
  static readonly YJSGL_GRADE_ENTRY: string = '/yjsgl/outInterface/cjcx';

  /** 本部研究生课程与成绩系统（gcourse） */
  static readonly GCOURSE_BASE: string = 'https://gcourse-hit-edu-cn.vpn.hit.edu.cn:1080';
  static readonly GCOURSE_TIMETABLE_CURRENT: string = '/kbgl/queryXsckcb';
  static readonly GCOURSE_TIMETABLE_HISTORY: string = '/kbgl/queryXsckcbyy';
  static readonly GCOURSE_TIMETABLE_REFERER: string = '/kbgl/queryxskbxsy';
  static readonly GCOURSE_GRADE_PAGE: string = '/xscjb/queryXscjbByXh';
  static readonly GCOURSE_CLASSROOM_PAGE: string = 'https://yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080/yjsgl/outInterface/cdkb';

  /** 桌面浏览器 UA，确保教务返回完整桌面端 HTML/JSON */
  static readonly DESKTOP_UA: string =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15';

  /** ArkWeb ITP 放行域名列表，防止跨站 Cookie 与校内支付页被拦截 */
  static readonly ITP_BYPASS_HOSTS: string[] = [
    'ids.hit.edu.cn',
    'hit.edu.cn',
    'i.hit.edu.cn',
    'xyk.hit.edu.cn',
    'vpn.hit.edu.cn',
    'ivpn.hit.edu.cn',
    'i-hit-edu-cn.vpn.hit.edu.cn',
    'yjsgl-hit-edu-cn.vpn.hit.edu.cn',
    'gcourse-hit-edu-cn.vpn.hit.edu.cn',
    'alipay.com',
    'mclient.alipay.com',
    'openapi.alipay.com',
    'wappaygw.alipay.com',
    'tenpay.com',
    'wx.tenpay.com'
  ];

  /** 将校方历史返回或旧重定向中的 http://*.vpn.hit.edu.cn:1080 自动升级为 https://。 */
  static secureBenbuVpnUrl(url: string): string {
    return /^http:\/\/[a-z0-9-]+\.vpn\.hit\.edu\.cn:1080(?:[/?#;]|$)/i.test(url) ?
      'https://' + url.substring('http://'.length) : url;
  }

  static isBenbuGradHost(url: string): boolean {
    const normalized: string = GradEasUrls.secureBenbuVpnUrl(url);
    return normalized.startsWith(GradEasUrls.YJSGL_BASE + '/') ||
      normalized === GradEasUrls.YJSGL_BASE ||
      normalized.startsWith(GradEasUrls.GCOURSE_BASE + '/') ||
      normalized === GradEasUrls.GCOURSE_BASE ||
      normalized.startsWith(GradEasUrls.PORTAL_BASE + '/') ||
      normalized === GradEasUrls.PORTAL_BASE;
  }

  static hostOf(url: string): string {
    const clean: string = url.split('#')[0].split('?')[0];
    const m: RegExpExecArray | null = /^[a-zA-Z][a-zA-Z0-9+.-]*:\/\/([^\/:?#]+)/.exec(clean);
    return m === null ? '' : m[1].toLowerCase();
  }

  static pathOf(url: string): string {
    const clean: string = url.split('#')[0].split('?')[0];
    const m: RegExpExecArray | null = /^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.exec(clean);
    if (m === null) {
      return clean.toLowerCase();
    }
    const rest: string = clean.substring(m[0].length);
    const slash: number = rest.indexOf('/');
    return slash < 0 ? '' : rest.substring(slash).toLowerCase();
  }
}
