/**
 * GradeAnalysis.ets — 研究生成绩分布、跨学期加权均分趋势与学业变动检测。
 *
 * 借鉴 HITA NEXT 1.1.4/1.1.5 的成绩分布与变动检测思路，并针对本部研究生培养体系定制：
 *  - 分数段分布（<60、[60,80)、[80,90)、≥90），支持点选分数段筛选课程；
 *  - 按自然学期时间顺序汇总每学期加权均分与算术均分趋势；
 *  - 与上次缓存对比自动标出「新成绩」与「成绩更正（旧分 → 新分）」。
 */
import { GradGradeItem } from '../../common/model/GradModels';

export class ScoreBandBucket {
  index: number;
  label: string;
  color: string;
  count: number = 0;

  constructor(index: number, label: string, color: string) {
    this.index = index;
    this.label = label;
    this.color = color;
  }
}

export class GradeDistribution {
  bands: ScoreBandBucket[] = [
    new ScoreBandBucket(0, '<60', '#DC2626'),
    new ScoreBandBucket(1, '60-79', '#D97706'),
    new ScoreBandBucket(2, '80-89', '#0284C7'),
    new ScoreBandBucket(3, '≥90', '#0F766E')
  ];
  counted: number = 0;
  excluded: number = 0;
  maxCount: number = 1;
}

export class TermTrendPoint {
  termKey: string;
  shortLabel: string;
  order: number;
  weightedAvg: number;
  arithmeticAvg: number;
  courseCount: number;
  totalCredits: number;

  constructor(termKey: string, shortLabel: string, order: number,
    weightedAvg: number, arithmeticAvg: number, courseCount: number, totalCredits: number) {
    this.termKey = termKey;
    this.shortLabel = shortLabel;
    this.order = order;
    this.weightedAvg = weightedAvg;
    this.arithmeticAvg = arithmeticAvg;
    this.courseCount = courseCount;
    this.totalCredits = totalCredits;
  }
}

export class GradeChangeItem {
  courseKey: string;
  courseName: string;
  termName: string;
  label: string; // '新成绩' | '成绩更正'
  detail: string;

  constructor(courseKey: string, courseName: string, termName: string, label: string, detail: string) {
    this.courseKey = courseKey;
    this.courseName = courseName;
    this.termName = termName;
    this.label = label;
    this.detail = detail;
  }
}

export class GradeAnalysis {
  static bandIndexOf(item: GradGradeItem): number {
    const v: number = item.numericScore;
    if (!Number.isFinite(v) || v < 0) return -1;
    if (v < 60) return 0;
    if (v < 80) return 1;
    if (v < 90) return 2;
    return 3;
  }

  static computeDistribution(items: GradGradeItem[]): GradeDistribution {
    const dist: GradeDistribution = new GradeDistribution();
    for (let i: number = 0; i < items.length; i++) {
      const b: number = GradeAnalysis.bandIndexOf(items[i]);
      if (b < 0) {
        dist.excluded++;
      } else {
        dist.counted++;
        dist.bands[b].count++;
      }
    }
    let maxC: number = 1;
    for (let i: number = 0; i < dist.bands.length; i++) {
      if (dist.bands[i].count > maxC) maxC = dist.bands[i].count;
    }
    dist.maxCount = maxC;
    return dist;
  }

  /** 将常见学期写法（2026-2027秋 / 2026秋 / 2026-2027-1 / 2026-09）转为可排序整数与短标签。 */
  static termOrderAndLabel(termName: string): [number, string] {
    const raw: string = termName.trim();
    if (raw.length === 0) return [0, '未知'];
    const ym: RegExpExecArray | null = /(20\d{2})\s*[-－/]\s*(20\d{2})?/.exec(raw);
    const singleY: RegExpExecArray | null = /(20\d{2})/.exec(raw);
    const y1: number = ym !== null ? Number(ym[1]) : (singleY !== null ? Number(singleY[1]) : 0);
    if (y1 <= 0) return [0, raw.slice(0, 6)];
    const y2: number = ym !== null && ym[2] !== undefined && ym[2].length === 4 ? Number(ym[2]) : y1 + 1;

    let seasonIdx: number = 3; // 0冬 1春 2夏 3秋
    let seasonChar: string = '秋';
    if (raw.includes('春') || /[-－]2\b|第二学期/.test(raw)) {
      seasonIdx = 1;
      seasonChar = '春';
    } else if (raw.includes('夏') || /[-－]3\b|第三学期/.test(raw)) {
      seasonIdx = 2;
      seasonChar = '夏';
    } else if (raw.includes('冬') || raw.includes('寒') || /[-－]4\b/.test(raw)) {
      seasonIdx = 0;
      seasonChar = '冬';
    } else {
      seasonIdx = 3;
      seasonChar = '秋';
    }
    const calYear: number = seasonChar === '秋' ? y1 : (ym !== null && ym[2] !== undefined ? y2 : y1);
    const shortY: string = (calYear % 100).toString().padStart(2, '0');
    return [calYear * 10 + seasonIdx, shortY + seasonChar];
  }

  static computeTermTrend(items: GradGradeItem[]): TermTrendPoint[] {
    const grouped: Map<string, GradGradeItem[]> = new Map<string, GradGradeItem[]>();
    for (let i: number = 0; i < items.length; i++) {
      const g: GradGradeItem = items[i];
      if (g.numericScore < 0) continue;
      const key: string = g.termName.trim() || '未分学期';
      const arr: GradGradeItem[] = grouped.get(key) ?? [];
      arr.push(g);
      grouped.set(key, arr);
    }

    const points: TermTrendPoint[] = [];
    grouped.forEach((list: GradGradeItem[], key: string) => {
      let weightedSum: number = 0;
      let weightTotal: number = 0;
      let arithSum: number = 0;
      let creditsSum: number = 0;
      for (let i: number = 0; i < list.length; i++) {
        const g: GradGradeItem = list[i];
        const w: number = g.credit > 0 ? g.credit : 1;
        weightedSum += g.numericScore * w;
        weightTotal += w;
        arithSum += g.numericScore;
        if (g.credit > 0) creditsSum += g.credit;
      }
      const ol: [number, string] = GradeAnalysis.termOrderAndLabel(key);
      points.push(new TermTrendPoint(
        key,
        ol[1],
        ol[0],
        weightTotal > 0 ? Math.round((weightedSum / weightTotal) * 100) / 100 : 0,
        list.length > 0 ? Math.round((arithSum / list.length) * 100) / 100 : 0,
        list.length,
        Math.round(creditsSum * 10) / 10
      ));
    });

    points.sort((a: TermTrendPoint, b: TermTrendPoint): number => a.order - b.order);
    return points;
  }

  static courseIdentity(g: GradGradeItem): string {
    const code: string = g.courseCode.trim().toUpperCase();
    const name: string = g.courseName.trim();
    const term: string = g.termName.trim();
    return term + '|' + (code.length > 0 ? code : name);
  }

  static normalizeScoreText(g: GradGradeItem): string {
    const raw: string = g.scoreText.trim();
    if (raw.length === 0 || /^[-—–]+|待定|暂无|未公布$/.test(raw)) return '';
    return raw;
  }

  /** 对比新旧成绩单，输出新出成绩与成绩更正条目。 */
  static diffGrades(before: GradGradeItem[], after: GradGradeItem[]): GradeChangeItem[] {
    if (before.length === 0 || after.length === 0) return [];
    const prevMap: Map<string, string> = new Map<string, string>();
    for (let i: number = 0; i < before.length; i++) {
      prevMap.set(GradeAnalysis.courseIdentity(before[i]), GradeAnalysis.normalizeScoreText(before[i]));
    }
    const changes: GradeChangeItem[] = [];
    for (let i: number = 0; i < after.length; i++) {
      const g: GradGradeItem = after[i];
      const key: string = GradeAnalysis.courseIdentity(g);
      const cur: string = GradeAnalysis.normalizeScoreText(g);
      if (cur.length === 0) continue;
      if (!prevMap.has(key)) {
        changes.push(new GradeChangeItem(key, g.courseName, g.termName, '新成绩', cur));
      } else {
        const oldVal: string = prevMap.get(key) ?? '';
        if (oldVal.length === 0) {
          changes.push(new GradeChangeItem(key, g.courseName, g.termName, '新成绩', cur));
        } else if (oldVal !== cur) {
          changes.push(new GradeChangeItem(key, g.courseName, g.termName, '成绩更正', oldVal + ' → ' + cur));
        }
      }
    }
    return changes;
  }
}
