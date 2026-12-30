/**
 * HitLibraryService.ets — 哈工大本部图书馆开放时间、馆内公告解析、馆藏检索与常用服务（移植自 HITA NEXT）。
 */
import { http } from '@kit.NetworkKit';

export class LibraryLine {
  title: string = '';
  detail: string = '';
  url: string = '';

  constructor(title: string = '', detail: string = '', url: string = '') {
    this.title = title;
    this.detail = detail;
    this.url = url;
  }
}

export class LibraryPortalLink {
  title: string = '';
  subtitle: string = '';
  url: string = '';

  constructor(title: string, subtitle: string, url: string) {
    this.title = title;
    this.subtitle = subtitle;
    this.url = url;
  }
}

export class HitLibraryService {
  static readonly SITE_URL: string = 'https://lib.hit.edu.cn/';
  static readonly OPAC_SEARCH_URL: string = 'https://opac.lib.hit.edu.cn/space/searchList';
  static readonly MY_LIBRARY_URL: string = 'https://opac.lib.hit.edu.cn/space/login';
  static readonly SEAT_BOOKING_URL: string = 'http://ic.lib.hit.edu.cn/';
  static readonly HOURS_URL: string = 'https://lib.hit.edu.cn/14763/list.htm';
  static readonly NOTICES_URL: string = 'https://lib.hit.edu.cn/14793/list.htm';
  static readonly DATABASES_URL: string = 'https://lib.hit.edu.cn/14782/list.htm';

  static readonly GUIDE_LINKS: LibraryPortalLink[] = [
    new LibraryPortalLink('馆藏布局', '各校区阅览室与书库楼层分布', 'https://lib.hit.edu.cn/14765/list.htm'),
    new LibraryPortalLink('借阅服务', '硕博借书册数、借期与续借规则', 'https://lib.hit.edu.cn/14746/list.htm'),
    new LibraryPortalLink('空间设施介绍', '研讨间、静音舱与自习区预约说明', 'https://lib.hit.edu.cn/kjssjs/list.htm'),
    new LibraryPortalLink('学术数据库导航', 'IEEE / Elsevier / CNKI / Web of Science', 'https://lib.hit.edu.cn/14782/list.htm'),
    new LibraryPortalLink('图书馆官网首页', '访问 lib.hit.edu.cn 全部服务', 'https://lib.hit.edu.cn/')
  ];

  static buildSearchUrl(keyword: string): string {
    const text: string = encodeURIComponent(keyword.trim());
    return HitLibraryService.OPAC_SEARCH_URL + '?strSearchType=keyword&strText=' + text;
  }

  private static cleanHtml(value: string): string {
    return value
      .replace(/<\/p>/gi, ' ')
      .replace(/<br\s*\/?>/gi, ' ')
      .replace(/<[^>]*>/g, '')
      .replace(/&nbsp;|&#160;/gi, ' ')
      .replace(/&amp;/g, '&')
      .replace(/&quot;/g, '"')
      .replace(/&#39;/g, "'")
      .replace(/\s+/g, ' ')
      .trim();
  }

  static parseBenbuHours(html: string): LibraryLine[] {
    const body: string = html.split('class="wp_articlecontent">')[1]?.split('</div>')[0] ?? html;
    const rows: LibraryLine[] = [];
    const trMatches: RegExpMatchArray | null = body.match(/<tr\b[^>]*>[\s\S]*?<\/tr>/gi);
    if (trMatches === null) {
      return rows;
    }
    for (let i: number = 0; i < trMatches.length; i++) {
      const tdMatches: RegExpMatchArray | null = trMatches[i].match(/<td\b[^>]*>[\s\S]*?<\/td>/gi);
      if (tdMatches === null || tdMatches.length < 3) {
        continue;
      }
      const c0: string = HitLibraryService.cleanHtml(tdMatches[0]);
      const c1: string = HitLibraryService.cleanHtml(tdMatches[1]);
      const c2: string = HitLibraryService.cleanHtml(tdMatches[2]);
      if (/\d+[:：]\d+/.test(c2)) {
        rows.push(new LibraryLine(c0 + (c1.length > 0 ? ' · ' + c1 : ''), c2, ''));
      }
    }
    return rows;
  }

  static parseBenbuNotices(html: string): LibraryLine[] {
    const regex: RegExp = /<a\b[^>]*\bhref=['"]\/(\d{4})\/(\d{4})\/(c\d+a\d+)\/page\.htm['"][^>]*>([\s\S]*?)<\/a>/gi;
    const rows: LibraryLine[] = [];
    let match: RegExpExecArray | null = regex.exec(html);
    while (match !== null && rows.length < 20) {
      if (match[3].startsWith('c14793a')) {
        const url: string = HitLibraryService.SITE_URL + match[1] + '/' + match[2] + '/' + match[3] + '/page.htm';
        const rawInner: string = match[4].trim();
        const titleSegment: string = rawInner.startsWith('<span') ?
          rawInner.split('</span>')[0] : rawInner.split(/<span\b/i)[0];
        const title: string = HitLibraryService.cleanHtml(titleSegment);
        const date: string = match[1] + '-' + match[2].slice(0, 2) + '-' + match[2].slice(2);
        if (title.length > 0 && !rows.some((item: LibraryLine): boolean => item.url === url)) {
          rows.push(new LibraryLine(title, date, url));
        }
      }
      match = regex.exec(html);
    }
    return rows;
  }

  static demoHours(): LibraryLine[] {
    return [
      new LibraryLine('一校区图书馆 · 自习区', '周一至周日 07:30–22:30', ''),
      new LibraryLine('一校区图书馆 · 图书借阅区', '周一至周日 08:00–22:00', ''),
      new LibraryLine('二校区图书馆 · 自习与借阅', '周一至周日 07:30–22:30', ''),
      new LibraryLine('建筑分馆 · 阅览空间', '周一至周日 08:00–22:00', '')
    ];
  }

  static demoNotices(): LibraryLine[] {
    return [
      new LibraryLine('关于本学期一校区图书馆期末延长开放时间的通知（示例）', '2026-12-18', ''),
      new LibraryLine('关于开通 IEEE / Springer 校外统一认证直连访问的说明（示例）', '2026-12-12', ''),
      new LibraryLine('研究生论文查重与科技查新线上预约服务指南（示例）', '2026-12-05', '')
    ];
  }

  static async fetchHtml(url: string): Promise<string> {
    const client: http.HttpRequest = http.createHttp();
    try {
      const response: http.HttpResponse = await client.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        maxRedirects: 2,
        connectTimeout: 7000,
        readTimeout: 9000,
        usingCache: false
      });
      if (response.responseCode !== 200 || typeof response.result !== 'string') {
        throw new Error('图书馆网页加载失败');
      }
      return response.result;
    } finally {
      client.destroy();
    }
  }
}
