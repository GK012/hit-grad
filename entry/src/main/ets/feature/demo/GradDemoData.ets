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
}
