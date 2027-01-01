/**
 * GradNoticeService.ets — 哈工大本部研究生院通知、今日哈工大通知与研究生常用入口。
 */
import { http } from '@kit.NetworkKit';
import { GradNoticeItem, GradPortalItem } from '../../common/model/GradModels';
import { GradEasUrls } from '../eas/GradEasConfig';

const TODAY_HIT_BASE: string = 'https://today.hit.edu.cn';
const HITGS_BASE: string = 'https://hitgs.hit.edu.cn';

export class GradNoticeService {
  /** 本部与异地基地硕博专属常用官方入口（吸收 hitlug/hit-network-resources 实测清单） */
  static readonly GRADUATE_PORTALS: GradPortalItem[] = [
    // 1. 硕博教务与培养
    new GradPortalItem('研究生管理系统（VPN）', '学籍、培养计划、开题中期与选课入口', GradEasUrls.YJSGL_INDEX, '硕博教务与培养', true),
    new GradPortalItem('研究生课程与成绩系统', '个人课表、课程查询、成绩单与期末教学评价', GradEasUrls.GCOURSE_BASE + '/', '硕博教务与培养', true),
    new GradPortalItem('长江雨课堂（网页端）', '课程课件、随堂测验、线上作业与考试', 'https://changjiang.yuketang.cn/web', '硕博教务与培养'),
    new GradPortalItem('场地课表 / 空教室查询', '查看本部教学楼教室占用与空闲情况', GradEasUrls.GCOURSE_CLASSROOM_PAGE, '硕博教务与培养', true),
    new GradPortalItem('哈工大研究生院官网', '培养方案、博士盲审答辩、奖助学金与重要通知', 'https://hitgs.hit.edu.cn/', '硕博教务与培养'),
    new GradPortalItem('国家卓越工程师学院', '工程硕博培养改革专项、校企联培与实践政策', 'http://nsee.hit.edu.cn/', '硕博教务与培养'),
    new GradPortalItem('哈工大官方校历', '教学周次、法定节假日与寒暑假安排', 'https://www.hit.edu.cn/xl/list.htm', '硕博教务与培养'),
    new GradPortalItem('hithesis 学位论文 LaTeX 模板', 'GitHub 开源 · 覆盖开题/中期/硕博毕业论文规范', 'https://github.com/hithesis/hithesis', '硕博教务与培养'),

    // 2. 科研实验与文献
    new GradPortalItem('分析测试中心', '电镜、XRD、光谱等大型仪器表征预约与测试费', 'http://hitcam.hit.edu.cn/', '科研实验与文献'),
    new GradPortalItem('哈工大图书馆', '文献检索、馆藏查询与校外数据库访问', 'http://www.lib.hit.edu.cn/', '科研实验与文献'),
    new GradPortalItem('校内 GitLab 代码托管', '课题组私有仓库与实验代码协作管理', 'https://git.hit.edu.cn/', '科研实验与文献', true),
    new GradPortalItem('哈工大校内云盘（100GB）', '实验数据备份、组会材料与大文件传输', 'https://pan.hit.edu.cn/', '科研实验与文献'),
    new GradPortalItem('正版软件平台', 'MATLAB / Office / Windows 校园正版激活', 'https://zb.hit.edu.cn/', '科研实验与文献', true),
    new GradPortalItem('哈工大教师主页', '导师主页、研究方向与联系方式', 'https://homepage.hit.edu.cn/', '科研实验与文献'),
    new GradPortalItem('哈工大电子邮箱', '校内邮箱 @stu.hit.edu.cn（投稿与审稿通信）', 'https://mail.hit.edu.cn/', '科研实验与文献'),

    // 3. 财务、奖助与行政
    new GradPortalItem('计划财务处信息门户', '查助学金/副食补助/酬金发放、科研与差旅报销', 'https://cwc.hit.edu.cn/WFManager/home3.jsp', '财务、奖助与行政', true),
    new GradPortalItem('校园卡官方服务大厅', '统一认证免登：校园卡充值、挂失解挂与缴网费', 'https://xyk.hit.edu.cn/cassyno/index', '财务、奖助与行政'),
    new GradPortalItem('网上服务中心', '在读证明、线上事务审批与办理进度追踪', 'https://wsfwzx.hit.edu.cn/', '财务、奖助与行政'),
    new GradPortalItem('校长信箱 / 师生建言', '向学校反映校园生活、教学与科研保障建议', 'http://xxb.hit.edu.cn/', '财务、奖助与行政'),
    new GradPortalItem('学工平台（离校与请销假）', '异地实践/寒暑假离校备案、助学金与请销假', 'https://xg.hit.edu.cn/', '财务、奖助与行政'),
    new GradPortalItem('校园统一缴费平台', '学费、住宿费、网费线上缴费入口', 'https://payment.hit.edu.cn/', '财务、奖助与行政'),
    new GradPortalItem('校园信息门户', '统一身份门户与全校业务聚合入口', 'http://i.hit.edu.cn/', '财务、奖助与行政'),
    new GradPortalItem('后勤网上服务大厅', '宿舍报修、电控查询与校车班次', 'http://hqfw.hit.edu.cn/', '财务、奖助与行政'),
    new GradPortalItem('校园地图', '一校区、二校区及科学园楼宇导航', 'http://map.hit.edu.cn/', '财务、奖助与行政'),

    // 4. 异地基地与校外直连
    new GradPortalItem('深信服 WebVPN 快速通道', '异地研究院/企业基地直连校内数据库与财务系统首选', 'https://ivpn.hit.edu.cn/', '异地基地与校外直连'),
    new GradPortalItem('校外统一 VPN 入口', '校外访问校园网与教务系统', 'https://vpn.hit.edu.cn/', '异地基地与校外直连'),
    new GradPortalItem('郑州高等研究院官网', '学生培养部公告、月度补贴发放与基地办事指南', 'https://zri.hit.edu.cn/', '异地基地与校外直连'),
    new GradPortalItem('重庆研究院官网', '教育中心公告、联培基地管理与生活服务', 'https://cri.hit.edu.cn/', '异地基地与校外直连'),
    new GradPortalItem('苏州高等研究院官网', '长三角研究生部通知、财务服务与报销指南', 'https://sri.hit.edu.cn/', '异地基地与校外直连'),
    new GradPortalItem('北京研究院通知专栏', '今日哈工大北京研究院官方动态与培养通知', 'https://today.hit.edu.cn/taxonomy/term/40662', '异地基地与校外直连')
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
      const item: GradNoticeItem = new GradNoticeItem();
      item.title = title;
      item.url = fullUrl;
      item.source = '研究生院';
      item.date = GradNoticeService.extractHitgsDate(fullUrl, block);
      out.push(item);
    }
    return out;
  }

  static extractHitgsDate(url: string, block: string): string {
    const urlDate: RegExpExecArray | null = /\/(20\d{2})\/(\d{2})(\d{2})\//.exec(url);
    if (urlDate !== null) {
      return urlDate[1] + '-' + urlDate[2] + '-' + urlDate[3];
    }
    const stdDate: RegExpExecArray | null = /(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})/.exec(block);
    if (stdDate !== null) {
      const m: string = stdDate[2].length === 1 ? '0' + stdDate[2] : stdDate[2];
      const d: string = stdDate[3].length === 1 ? '0' + stdDate[3] : stdDate[3];
      return stdDate[1] + '-' + m + '-' + d;
    }
    const ymMatch: RegExpExecArray | null = /news_days[^>]*>\s*(20\d{2}-\d{2})\s*</i.exec(block);
    const dayMatch: RegExpExecArray | null = /news_year[^>]*>\s*(\d{1,2})\s*</i.exec(block);
    if (ymMatch !== null && dayMatch !== null) {
      const dd: string = dayMatch[1].length === 1 ? '0' + dayMatch[1] : dayMatch[1];
      return ymMatch[1] + '-' + dd;
    }
    return '';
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
