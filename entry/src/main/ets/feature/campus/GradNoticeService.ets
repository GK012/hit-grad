/**
 * GradNoticeService.ets — 哈工大本部研究生院通知、今日哈工大通知与研究生常用入口。
 */
import { http } from '@kit.NetworkKit';
import { GradNoticeItem, GradPortalItem } from '../../common/model/GradModels';
import { GradEasUrls } from '../eas/GradEasConfig';

const TODAY_HIT_BASE: string = 'https://today.hit.edu.cn';
const HITGS_BASE: string = 'https://hitgs.hit.edu.cn';

export class GradNoticeService {
  /** 本部研究生专属常用入口（完全剔除本科与深圳/威海无关链接） */
  static readonly GRADUATE_PORTALS: GradPortalItem[] = [
    new GradPortalItem('研究生管理系统（VPN）', '学籍、培养计划、学期信息与选课入口', GradEasUrls.YJSGL_INDEX, '研究生教务'),
    new GradPortalItem('研究生课程与成绩系统', '个人课表、课程查询与成绩单', GradEasUrls.GCOURSE_BASE + '/', '研究生教务'),
    new GradPortalItem('场地课表 / 空教室查询', '查看本部教学楼教室占用与空闲情况', GradEasUrls.GCOURSE_CLASSROOM_PAGE, '研究生教务'),
    new GradPortalItem('哈工大研究生院官网', '培养方案、学位答辩、奖助学金与重要通知', 'https://hitgs.hit.edu.cn/', '研究生教务'),
    new GradPortalItem('哈工大图书馆', '文献检索、馆藏查询与校外数据库访问', 'http://www.lib.hit.edu.cn/', '学术科研'),
    new GradPortalItem('哈工大教师主页', '导师主页、研究方向与联系方式', 'https://homepage.hit.edu.cn/', '学术科研'),
    new GradPortalItem('哈工大电子邮箱', '校内邮箱 @stu.hit.edu.cn', 'https://mail.hit.edu.cn/', '学术科研'),
    new GradPortalItem('今日哈工大', '校内公告、学术讲座与各学院通知', 'https://today.hit.edu.cn/', '校内服务'),
    new GradPortalItem('校园信息门户', '统一门户与校内业务办理', 'http://i.hit.edu.cn/', '校内服务'),
    new GradPortalItem('校外 VPN 通道', '校外访问校园网与学术资源', 'https://vpn.hit.edu.cn/', '校内服务'),
    new GradPortalItem('后勤网上服务大厅', '报修、宿舍与校车查询', 'http://hqfw.hit.edu.cn/', '校内服务'),
    new GradPortalItem('校园地图', '一校区、二校区及科学园导航', 'http://map.hit.edu.cn/', '校内服务')
  ];

  static async fetchTodayHitNotices(page: number = 0): Promise<GradNoticeItem[]> {
    const url: string = TODAY_HIT_BASE + '/category/10' + (page > 0 ? '?page=' + page.toString() : '');
    const html: string = await GradNoticeService.fetchHtml(url);
    return GradNoticeService.parseTodayHit(html);
  }

  static async fetchGraduateSchoolNotices(): Promise<GradNoticeItem[]> {
    const html: string = await GradNoticeService.fetchHtml(HITGS_BASE + '/tzgg/list.htm');
    return GradNoticeService.parseHitgs(html);
  }

  private static async fetchHtml(url: string): Promise<string> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        header: {
          'User-Agent': GradEasUrls.DESKTOP_UA,
          'Accept': 'text/html,application/xhtml+xml'
        },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 12000,
        readTimeout: 15000,
        usingCache: false
      });
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        return '';
      }
      return resp.result === undefined || resp.result === null ? '' : String(resp.result);
    } catch (_) {
      return '';
    } finally {
      req.destroy();
    }
  }

  static parseTodayHit(html: string): GradNoticeItem[] {
    const out: GradNoticeItem[] = [];
    const seen: Set<string> = new Set<string>();
    const liRe: RegExp = /<li>\s*<div class="pull-right">([\s\S]*?)<\/li>/gi;
    let m: RegExpExecArray | null = liRe.exec(html);
    while (m !== null) {
      const block: string = m[1];
      m = liRe.exec(html);
      const a: RegExpExecArray | null = /<a href="(\/article\/[^"]+)"[^>]*>([\s\S]*?)<\/a>/i.exec(block);
      if (a === null || seen.has(a[1])) {
        continue;
      }
      const title: string = GradNoticeService.clean(a[2]);
      if (title.length === 0) {
        continue;
      }
      seen.add(a[1]);
      const item: GradNoticeItem = new GradNoticeItem();
      item.url = TODAY_HIT_BASE + a[1];
      item.title = title;
      const dept: RegExpExecArray | null = /<a href="\/department\/\d+"[^>]*>([^<]+)<\/a>/i.exec(block);
      item.source = dept !== null ? GradNoticeService.clean(dept[1]) : '今日哈工大';
      const pathDate: RegExpExecArray | null = /\/article\/(\d{4})\/(\d{2})\/(\d{2})\//.exec(a[1]);
      const spanDate: RegExpExecArray | null = /<span class="date">([^<]+)<\/span>/i.exec(block);
      item.date = pathDate !== null ? pathDate[1] + '-' + pathDate[2] + '-' + pathDate[3] :
        (spanDate !== null ? GradNoticeService.clean(spanDate[1]) : '');
      out.push(item);
    }
    return out;
  }

  static parseHitgs(html: string): GradNoticeItem[] {
    const out: GradNoticeItem[] = [];
    const seen: Set<string> = new Set<string>();
    const liRe: RegExp = /<li\b[^>]*>([\s\S]*?)<\/li>/gi;
    let m: RegExpExecArray | null = liRe.exec(html);
    while (m !== null) {
      const block: string = m[1];
      m = liRe.exec(html);
      const link: RegExpExecArray | null = /<a\b[^>]*href=["']([^"']+\/page\.htm[^"']*)["'][^>]*>([\s\S]*?)<\/a>/i.exec(block);
      if (link === null) {
        continue;
      }
      const href: string = link[1].trim();
      const fullUrl: string = href.startsWith('http') ? href : HITGS_BASE + (href.startsWith('/') ? href : '/' + href);
      const titleAttr: RegExpExecArray | null = /\btitle=["']([^"']+)["']/i.exec(link[0]);
      const title: string = GradNoticeService.clean(titleAttr !== null ? titleAttr[1] : link[2]);
      if (title.length < 4 || seen.has(fullUrl)) {
        continue;
      }
      seen.add(fullUrl);
      const dateMatch: RegExpExecArray | null = /(\d{4}[-/.]\d{1,2}[-/.]\d{1,2})/.exec(block);
      const item: GradNoticeItem = new GradNoticeItem();
      item.title = title;
      item.url = fullUrl;
      item.source = '研究生院';
      item.date = dateMatch !== null ? dateMatch[1].replace(/[/.]/g, '-') : '';
      out.push(item);
    }
    return out;
  }

  private static clean(raw: string): string {
    return raw.replace(/<[^>]+>/g, '')
      .replace(/&nbsp;/gi, ' ')
      .replace(/&amp;/gi, '&')
      .replace(/&lt;/gi, '<')
      .replace(/&gt;/gi, '>')
      .replace(/&quot;/gi, '"')
      .replace(/\s+/g, ' ')
      .trim();
  }
}
