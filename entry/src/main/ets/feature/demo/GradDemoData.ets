/**
 * GradDemoData.ets — 仅用于无学号体验与华为应用市场审核的纯本地合成示例数据。
 *
 * 严格离线：不向任何 *.hit.edu.cn 域名发起请求，所有数据均为虚构教学示例。
 */
import {
  generateId,
  GradCourse,
  GradExamItem,
  GradGradeItem,
  GradGradeResult,
  GradSession,
  GradTaskItem,
  GradTerm,
  GradTimetable
} from '../../common/model/GradModels';
import { MarketFeedMeta, MarketIntelItem } from '../../common/model/MarketModels';
import { GradTimeUtils } from '../../common/util/GradTimeUtils';

export class GradDemoData {
  static createDemoSession(): GradSession {
    const s: GradSession = new GradSession();
    s.demoMode = true;
    s.studentId = 'DEMO2026001';
    s.studentName = '示例研究生';
    s.loginTimeMs = Date.now();
    s.gcourseSyncedAtMs = Date.now();
    return s;
  }

  static createDemoTerms(): GradTerm[] {
    const t: GradTerm = new GradTerm();
    t.yearCode = '2026-2027';
    t.termCode = '1';
    t.name = '2026-2027学年 秋季学期（示例）';
    t.isCurrent = true;
    return [t];
  }

  static createDemoTimetable(): GradTimetable {
    const tt: GradTimetable = new GradTimetable();
    tt.id = 'demo_tt_2026_1';
    tt.name = '2026-2027学年 秋季学期（示例）';
    tt.termCode = 'DEMO:2026-20271';
    // 将第 1 周周一设在今天所在周的前两周，确保“今日”与“课表”立即可见课程
    const thisMonday: number = GradTimeUtils.mondayMsOf(Date.now());
    tt.startTimeMs = thisMonday - 14 * 24 * 60 * 60 * 1000;
    tt.totalWeeks = 16;
    tt.updatedAt = Date.now();
    tt.courses = GradDemoData.createDemoCourses();
    return tt;
  }

  static createDemoCourses(): GradCourse[] {
    const allWeeks: number[] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16];
    const oddWeeks: number[] = [1, 3, 5, 7, 9, 11, 13, 15];
    const list: GradCourse[] = [];

    const add = (name: string, teacher: string, room: string, prop: string,
      day: number, begin: number, count: number, weeks: number[], color: number): void => {
      const c: GradCourse = new GradCourse();
      c.id = generateId('demo_c');
      c.name = name;
      c.teacher = teacher;
      c.classroom = room;
      c.courseProperty = prop;
      c.dayOfWeek = day;
      c.beginSection = begin;
      c.sectionCount = count;
      c.weeks = weeks;
      c.colorIndex = color;
      list.push(c);
    };

    add('矩阵分析', '张教授', '正心楼 212', '学位必修', 1, 1, 2, allWeeks, 0);
    add('高等结构动力学', '李教授', '格物楼 504', '学位必修', 1, 5, 2, allWeeks, 1);
    add('非线性振动', '王教授', '致知楼 301', '专业选修', 2, 3, 2, allWeeks, 2);
    add('有限元仿真与工程应用', '陈副教授', '科学园 2H-408', '专业选修', 3, 5, 2, allWeeks, 3);
    add('研究生学术英语写作', '刘老师', '正心楼 108', '公共必修', 4, 1, 2, allWeeks, 4);
    add('课题组学术研讨会', '导师组', '实验楼 B305', '科研环节', 5, 5, 2, allWeeks, 5);
    add('数值计算方法前沿', '赵教授', '格物楼 302', '选修课', 6, 3, 2, oddWeeks, 6);
    add('文献精读与论文写作研讨', '导师组', '图书馆研讨室 402', '科研环节', 7, 5, 2, allWeeks, 7);
    return list;
  }

  static createDemoGrades(): GradGradeResult {
    const res: GradGradeResult = new GradGradeResult();
    res.includesAllTerms = false;
    res.fetchedAt = Date.now();
    const rows: GradGradeItem[] = [];
    const add = (name: string, term: string, credit: number, score: string, num: number, prop: string): void => {
      const g: GradGradeItem = new GradGradeItem();
      g.courseName = name;
      g.termName = term;
      g.credit = credit;
      g.scoreText = score;
      g.numericScore = num;
      g.courseProperty = prop;
      rows.push(g);
    };
    add('矩阵分析', '2026-2027学年秋季学期', 3, '93', 93, '学位必修');
    add('高等结构动力学', '2026-2027学年秋季学期', 3, '90', 90, '学位必修');
    add('非线性振动', '2026-2027学年秋季学期', 2, '88', 88, '专业选修');
    add('有限元仿真与工程应用', '2026-2027学年秋季学期', 2, '95', 95, '专业选修');
    add('自然辩证法概论', '2026-2027学年秋季学期', 1, '优秀', -1, '公共必修');
    res.items = rows;
    return res;
  }

  static createDemoTasks(): GradTaskItem[] {
    const t1: GradTaskItem = new GradTaskItem();
    t1.id = 'demo_task_1';
    t1.title = '整理本周组会汇报 PPT 与仿真对比图';
    t1.category = '组会';
    t1.dueText = '本周五 14:00';
    t1.note = '重点补充网格无关性验证结果';

    const t2: GradTaskItem = new GradTaskItem();
    t2.id = 'demo_task_2';
    t2.title = '完成高等结构动力学第三章习题';
    t2.category = '作业';
    t2.dueText = '下周一上课前';
    t2.note = '';
    return [t1, t2];
  }

  static createDemoExams(): GradExamItem[] {
    const e1: GradExamItem = new GradExamItem();
    e1.id = 'demo_exam_1';
    e1.courseName = '矩阵分析（期末考试）';
    e1.dateText = '2027-01-08';
    e1.timeText = '08:30-10:30';
    e1.location = '正心楼 212';
    e1.seat = 'A-18';
    e1.timestampMs = Date.now() + 20 * 24 * 60 * 60 * 1000;
    return [e1];
  }

  static createDemoMarketMeta(): MarketFeedMeta {
    const meta: MarketFeedMeta = new MarketFeedMeta();
    meta.digestSummary = '示例简报：一校区食堂新开窗口引发热议，有毕业师兄低价出 27 寸显示器，研究生院本周五开放学术讲座打卡与补贴申领，另有两条硕士同届交友帖。';
    meta.updatedAt = Date.now();
    meta.sourceLabel = '本地示例预览';
    return meta;
  }

  static createDemoMarketItems(): MarketIntelItem[] {
    const now: number = Date.now();
    const list: MarketIntelItem[] = [];
    const add = (id: string, category: string, title: string, summary: string,
      highlights: string[], tags: string[], publishedAt: string, heatScore: number, offset: number): void => {
      const item: MarketIntelItem = new MarketIntelItem();
      item.id = id;
      item.category = category;
      item.title = title;
      item.summary = summary;
      item.highlights = highlights;
      item.tags = tags;
      item.sourceName = '示例校园情报';
      item.sourceUrl = '';
      item.publishedAt = publishedAt;
      item.heatScore = heatScore;
      item.createdAt = now - offset * 60000;
      list.push(item);
    };

    add(
      'demo_intel_gossip_1',
      'gossip',
      '学苑楼二楼新窗口排长队，大家实测褒贬不一',
      '多位同学发帖讨论学苑二楼新开的铁板烧和砂锅窗口，普遍认为分量较足但晚饭高峰排队超过 20 分钟，评论区推荐错峰 17:10 前去吃。',
      ['📍 一校区学苑楼', '💬 评论区热议', '⏰ 17:10 前可错峰'],
      ['食堂测评', '热议'],
      '今天 18:20',
      92,
      1
    );
    add(
      'demo_intel_trade_1',
      'trade',
      '出 27 寸 2K 护眼显示器 + 人体工学支架（毕业清仓）',
      '研三师兄即将离校，九成新 27 寸 IPS 2K 显示器带 Type-C 反向供电，无坏点，连同桌面夹持支架打包出，支持科学园或 A18 宿舍楼下当面验机。',
      ['💰 520 元（打包）', '📍 科学园 / 一校区', '✨ 九成新支持验机'],
      ['数码外设', '毕业出物'],
      '今天 16:45',
      86,
      2
    );
    add(
      'demo_intel_perk_1',
      'perk',
      '研究生院创新学术论坛开放报名，现场打卡计学术报告次数',
      '本周五下午在活动中心 201 举行交叉学科前沿讲座，提前扫码报名可领定制帆布袋，到场签到可计入硕士/博士学术报告要求次数。',
      ['🎁 计学术报告次数', '📍 活动中心 201', '⏰ 周五 14:00 截止'],
      ['学术讲座', '研院福利'],
      '今天 14:10',
      88,
      3
    );
    add(
      'demo_intel_dating_1',
      'dating',
      '研二理工男诚觅校园搭子/对象：爱羽毛球与摄影',
      '99 年研二在读，身高 180，平时在科学园做仿真科研，周末常在正心体育馆打羽毛球、偶尔拍胶片，希望认识三观合、性格开朗的同城或同校同学。',
      ['🎓 研二在读', '🏸 羽毛球 / 摄影', '📍 本部科学园'],
      ['脱单征友', '羽毛球搭子'],
      '今天 12:30',
      78,
      4
    );
    add(
      'demo_intel_trade_2',
      'trade',
      '求购九成新通勤山地车，预算 300-450 元',
      '一校区往返科学园通勤用，要求刹车变速完好、带后座或车筐优先，本周内可随时当面看车交易。',
      ['💰 预算 300-450 元', '📍 一校区 ↔ 科学园', '🚲 需刹车完好'],
      ['求购', '自行车'],
      '昨天 21:15',
      72,
      5
    );
    return list;
  }
}
