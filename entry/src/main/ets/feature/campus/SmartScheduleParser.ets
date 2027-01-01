/**
 * SmartScheduleParser.ets — 一句话 / 粘贴通知智能录入引擎（考试 & 科研待办）。
 *
 * 双模设计：
 *  1. 零 Key 本地引擎（parseLocally）：纯离线正则解析中文自然语言（日期、相对星期、时段/节次、哈工大教学楼、座位号、类别）；
 *  2. 可选 BYOK AI 增强（parseWithAiOrLocal）：当用户已填写 OpenAI 兼容 API Key 时，优先走大模型做精准结构化抽取，失败自动降级本地引擎。
 */
import { rcp } from '@kit.RemoteCommunicationKit';
import { MarketAiConfig } from '../../common/model/MarketModels';
import { defaultBenbuGradSchedule, BellPeriod } from '../../common/model/GradModels';
import { HitCampusMap, HitBuildingInfo } from './HitCampusMap';

export class SmartScheduleDraft {
  /** 'exam' | 'task' */
  kind: string = 'task';
  title: string = '';
  category: string = '科研';
  dateText: string = '';
  timeText: string = '';
  location: string = '';
  seat: string = '';
  note: string = '';
  usedAi: boolean = false;
  summaryTip: string = '';
}

export class SmartScheduleParser {
  /**
   * 纯本地零 Key 智能解析：支持粘贴导师/学院/课程群通知或口语化日程。
   */
  static parseLocally(rawText: string, nowMs: number = Date.now(), preferredKind: string = ''): SmartScheduleDraft {
    const out: SmartScheduleDraft = new SmartScheduleDraft();
    const text: string = rawText.replace(/\r/g, '\n').trim();
    if (text.length === 0) {
      return out;
    }

    // 1. 判断类型（考试 vs 科研/学习待办）
    const isExamKeyword: boolean = /(考试|期末考|期中考|闭卷|开卷|考场|座位|补考|缓考|机考|笔试)/.test(text);
    if (preferredKind === 'exam' || (preferredKind.length === 0 && isExamKeyword)) {
      out.kind = 'exam';
      out.category = '考试';
    } else {
      out.kind = 'task';
      out.category = SmartScheduleParser.detectCategory(text);
    }

    // 2. 提取日期（支持 YYYY-MM-DD、M月D日、M/D、今天/明天/后天、本周X/下周X）
    out.dateText = SmartScheduleParser.extractDate(text, nowMs);

    // 3. 提取时间（支持 HH:MM-HH:MM、晚6:30、下午2点半、第9-11节）
    out.timeText = SmartScheduleParser.extractTime(text);

    // 4. 提取地点（优先匹配哈工大教学楼+房间号）
    out.location = SmartScheduleParser.extractLocation(text);

    // 5. 提取座位号
    const seatMatch: RegExpExecArray | null = /(?:座位号?|座号|座)[:：\s]*([A-Za-z]?\d{1,4}号?)/.exec(text);
    if (seatMatch !== null) {
      out.seat = seatMatch[1].replace(/号$/, '');
    }

    // 6. 提取备注要点（闭卷/开卷/带计算器/带PPT等）
    const notes: string[] = [];
    if (text.includes('闭卷')) notes.push('闭卷');
    if (text.includes('开卷')) notes.push('开卷');
    if (text.includes('计算器')) notes.push('可带计算器');
    if (text.includes('PPT') || text.includes('ppt')) notes.push('需准备 PPT');
    if (text.includes('准考证') || text.includes('一卡通') || text.includes('学生证')) notes.push('记得带证件');
    out.note = notes.join(' · ');

    // 7. 清洗提炼标题 / 科目名
    out.title = SmartScheduleParser.extractTitle(text, out);
    out.usedAi = false;
    out.summaryTip = '本地智能规则已自动提取关键字段，可直接核对保存';
    return out;
  }

  /**
   * 优先调用用户 BYOK AI（已配置时），否则或出错时无缝降级至本地解析。
   */
  static async parseWithAiOrLocal(rawText: string, config: MarketAiConfig | undefined,
    nowMs: number = Date.now(), preferredKind: string = ''): Promise<SmartScheduleDraft> {
    const localDraft: SmartScheduleDraft = SmartScheduleParser.parseLocally(rawText, nowMs, preferredKind);
    if (config === undefined || !config.hasAiReady() || rawText.trim().length < 4) {
      return localDraft;
    }

    const todayStr: string = SmartScheduleParser.formatYmd(new Date(nowMs));
    const weekdays: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
    const todayDow: string = weekdays[new Date(nowMs).getDay()];
    const sysPrompt: string =
      '你是哈工大研究生日程解析助手。今天是 ' + todayStr + '（' + todayDow + '）。' +
      '请把用户输入的一段校园通知/口语日程提取为严格 JSON 对象（不要输出任何额外文字）：' +
      '{"kind":"exam或task","title":"简短课程名或待办标题","category":"科研/组会/论文/作业/考试之一",' +
      '"dateText":"YYYY-MM-DD或空","timeText":"HH:MM-HH:MM或HH:MM或空","location":"教学楼教室或空","seat":"座位号或空","note":"补充要点如闭卷/带计算器或空"}';

    const cleanBase: string = config.baseUrl.trim().replace(/\/+$/, '');
    const endpoint: string = cleanBase.endsWith('/chat/completions') ? cleanBase : cleanBase + '/chat/completions';

    const messages: Record<string, string>[] = [
      { 'role': 'system', 'content': sysPrompt },
      { 'role': 'user', 'content': rawText.trim().substring(0, 1200) }
    ];
    const payload: Record<string, Object> = {
      'model': config.model.trim(),
      'temperature': 0.1,
      'messages': messages
    };

    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 12000, transferMs: 15000 }
          }
        }
      });
      const headers: rcp.RequestHeaders = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ' + config.apiKey.trim()
      };
      const req: rcp.Request = new rcp.Request(endpoint, 'POST', headers, JSON.stringify(payload));
      const resp: rcp.Response = await session.fetch(req);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        const body: string = resp.toString() ?? '';
        const aiDraft: SmartScheduleDraft | undefined = SmartScheduleParser.parseAiReply(body, localDraft, preferredKind);
        if (aiDraft !== undefined) {
          return aiDraft;
        }
      }
    } catch (_) {
    } finally {
      if (session !== undefined) {
        try {
          session.close();
        } catch (_) {
        }
      }
    }
    return localDraft;
  }

  static parseAiReply(respBody: string, fallback: SmartScheduleDraft,
    preferredKind: string = ''): SmartScheduleDraft | undefined {
    try {
      const root: Record<string, Object> = JSON.parse(respBody) as Record<string, Object>;
      const choices: Object | undefined = root['choices'];
      if (!Array.isArray(choices) || (choices as Object[]).length === 0) {
        return undefined;
      }
      const first: Record<string, Object> = (choices as Object[])[0] as Record<string, Object>;
      const msg: Record<string, Object> | undefined = first['message'] as Record<string, Object> | undefined;
      let content: string = msg !== undefined && msg !== null ? String(msg['content'] ?? '') : '';
      content = content.replace(/<think>[\s\S]*?<\/think>/gi, '').trim();
      const fence: RegExpExecArray | null = /```(?:json)?\s*([\s\S]*?)```/i.exec(content);
      if (fence !== null) {
        content = fence[1].trim();
      }
      const sIdx: number = content.indexOf('{');
      const eIdx: number = content.lastIndexOf('}');
      if (sIdx < 0 || eIdx <= sIdx) {
        return undefined;
      }
      const rec: Record<string, Object> = JSON.parse(content.substring(sIdx, eIdx + 1)) as Record<string, Object>;
      const out: SmartScheduleDraft = new SmartScheduleDraft();
      const rawKind: string = String(rec['kind'] ?? '').trim().toLowerCase();
      out.kind = preferredKind.length > 0 ? preferredKind : (rawKind === 'exam' ? 'exam' : 'task');
      out.title = String(rec['title'] ?? '').trim() || fallback.title;
      const cat: string = String(rec['category'] ?? '').trim();
      out.category = ['科研', '组会', '论文', '作业', '考试'].includes(cat) ? cat : fallback.category;
      out.dateText = String(rec['dateText'] ?? '').trim() || fallback.dateText;
      out.timeText = String(rec['timeText'] ?? '').trim() || fallback.timeText;
      out.location = String(rec['location'] ?? '').trim() || fallback.location;
      out.seat = String(rec['seat'] ?? '').trim() || fallback.seat;
      out.note = String(rec['note'] ?? '').trim() || fallback.note;
      out.usedAi = true;
      out.summaryTip = 'BYOK AI 已智能提炼字段，请核对后保存';
      return out;
    } catch (_) {
      return undefined;
    }
  }

  private static detectCategory(text: string): string {
    if (/(组会|例会|讨论班|汇报|seminar)/i.test(text)) return '组会';
    if (/(论文|开题|中期|答辩|投稿|审稿|文献|期刊|会议)/.test(text)) return '论文';
    if (/(作业|大作业|实验报告|习题|ddl|截止)/i.test(text)) return '作业';
    if (/(考试|期末|期中|考场)/.test(text)) return '考试';
    return '科研';
  }

  private static extractDate(text: string, nowMs: number): string {
    const now: Date = new Date(nowMs);
    const fullMatch: RegExpExecArray | null = /(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})日?/.exec(text);
    if (fullMatch !== null) {
      return fullMatch[1] + '-' + fullMatch[2].padStart(2, '0') + '-' + fullMatch[3].padStart(2, '0');
    }
    const mdMatch: RegExpExecArray | null = /(\d{1,2})月(\d{1,2})[日号]?/.exec(text);
    if (mdMatch !== null) {
      const m: number = Number(mdMatch[1]);
      const d: number = Number(mdMatch[2]);
      let y: number = now.getFullYear();
      if (m < now.getMonth() + 1 - 6) {
        y += 1;
      }
      return y.toString() + '-' + m.toString().padStart(2, '0') + '-' + d.toString().padStart(2, '0');
    }
    if (text.includes('今天') || text.includes('今晚')) {
      return SmartScheduleParser.formatYmd(now);
    }
    if (text.includes('明天') || text.includes('明晚')) {
      return SmartScheduleParser.formatYmd(new Date(nowMs + 86400000));
    }
    if (text.includes('后天')) {
      return SmartScheduleParser.formatYmd(new Date(nowMs + 2 * 86400000));
    }
    const relWeek: RegExpExecArray | null = /(本|这|下)?(?:周|星期)([一二三四五六日天])/.exec(text);
    if (relWeek !== null) {
      const prefix: string = relWeek[1] ?? '';
      const dayChar: string = relWeek[2];
      const map: Record<string, number> = { '一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '日': 7, '天': 7 };
      const targetDow: number = map[dayChar] ?? 1;
      const curDow: number = now.getDay() === 0 ? 7 : now.getDay();
      let delta: number = targetDow - curDow;
      if (prefix === '下') {
        delta += 7;
      } else if (prefix.length === 0 && delta < 0) {
        delta += 7;
      }
      return SmartScheduleParser.formatYmd(new Date(nowMs + delta * 86400000));
    }
    return '';
  }

  private static extractTime(text: string): string {
    const rangeMatch: RegExpExecArray | null = /(\d{1,2})[:：](\d{2})\s*[-~至到]\s*(\d{1,2})[:：](\d{2})/.exec(text);
    if (rangeMatch !== null) {
      return rangeMatch[1].padStart(2, '0') + ':' + rangeMatch[2] + '-' +
        rangeMatch[3].padStart(2, '0') + ':' + rangeMatch[4];
    }
    const secMatch: RegExpExecArray | null = /第?\s*(\d{1,2})\s*[-~至,，]\s*(\d{1,2})\s*节/.exec(text);
    if (secMatch !== null) {
      const periods: BellPeriod[] = defaultBenbuGradSchedule();
      const s: number = Math.max(1, Math.min(12, Number(secMatch[1])));
      const e: number = Math.max(s, Math.min(12, Number(secMatch[2])));
      return periods[s - 1].startLabel() + '-' + periods[e - 1].endLabel();
    }
    const singleColon: RegExpExecArray | null = /(上午|下午|晚上|晚|中午)?\s*(\d{1,2})[:：](\d{2})/.exec(text);
    if (singleColon !== null) {
      let h: number = Number(singleColon[2]);
      const p: string = singleColon[1] ?? '';
      if ((p === '下午' || p === '晚上' || p === '晚') && h >= 1 && h <= 11) {
        h += 12;
      }
      return h.toString().padStart(2, '0') + ':' + singleColon[3];
    }
    const cnTime: RegExpExecArray | null = /(上午|下午|晚上|晚|中午)?\s*(\d{1,2})点(半|\d{1,2}分?)?/.exec(text);
    if (cnTime !== null) {
      let h: number = Number(cnTime[2]);
      const p: string = cnTime[1] ?? '';
      if ((p === '下午' || p === '晚上' || p === '晚') && h >= 1 && h <= 11) {
        h += 12;
      }
      let m: string = '00';
      if (cnTime[3] === '半') {
        m = '30';
      } else if (cnTime[3] !== undefined && cnTime[3].length > 0) {
        m = cnTime[3].replace('分', '').padStart(2, '0');
      }
      return h.toString().padStart(2, '0') + ':' + m;
    }
    return '';
  }

  private static extractLocation(text: string): string {
    const roomRegex: RegExp = /((?:一区|一校区|二区|二校区)?(?:正心|诚意|致知|格物|明德|理学|电机|主楼|新技术|制造|机械|材料|动力|交通|土木|市政|环境|活动中心|图书馆|科学园|建筑馆)楼?[A-Za-z0-9\-栋室]{0,8})/;
    const m: RegExpExecArray | null = roomRegex.exec(text);
    if (m !== null) {
      return m[1].trim();
    }
    const matched: HitBuildingInfo | undefined = HitCampusMap.matchBuilding(text);
    if (matched !== undefined) {
      return matched.name;
    }
    return '';
  }

  private static extractTitle(text: string, draft: SmartScheduleDraft): string {
    // 若有书名号或引号直接优先提取
    const quoted: RegExpExecArray | null = /[《「【]([^》」】]{2,26})[》」】]/.exec(text);
    if (quoted !== null) {
      return quoted[1].trim();
    }
    let cleaned: string = text
      .replace(/20\d{2}[-/.年]\d{1,2}[-/.月]\d{1,2}日?/g, ' ')
      .replace(/\d{1,2}月\d{1,2}[日号]?/g, ' ')
      .replace(/(?:本|这|下)?(?:周|星期)[一二三四五六日天]/g, ' ')
      .replace(/(?:今天|今晚|明天|明晚|后天)/g, ' ')
      .replace(/\d{1,2}[:：]\d{2}\s*[-~至到]\s*\d{1,2}[:：]\d{2}/g, ' ')
      .replace(/(?:上午|下午|晚上|晚|中午)?\s*\d{1,2}[:：]\d{2}/g, ' ')
      .replace(/(?:上午|下午|晚上|晚|中午)?\s*\d{1,2}点(?:半|\d{1,2}分?)?/g, ' ')
      .replace(/第?\s*\d{1,2}\s*[-~至,，]\s*\d{1,2}\s*节/g, ' ')
      .replace(/(?:座位号?|座号|座)[:：\s]*[A-Za-z]?\d{1,4}号?/g, ' ')
      .replace(/(?:地点|考场|教室|时间)[:：]?/g, ' ');
    if (draft.location.length > 0) {
      cleaned = cleaned.replace(draft.location, ' ');
    }
    cleaned = cleaned.replace(/[，,。；;、\s]+/g, ' ').trim();
    if (cleaned.length > 28) {
      cleaned = cleaned.substring(0, 28);
    }
    return cleaned.length > 0 ? cleaned : text.substring(0, Math.min(24, text.length));
  }

  private static formatYmd(d: Date): string {
    return d.getFullYear().toString() + '-' +
      (d.getMonth() + 1).toString().padStart(2, '0') + '-' +
      d.getDate().toString().padStart(2, '0');
  }

  /**
   * 多条目批量智能解析（本地拆分）：支持一次性粘贴包含多场考试/多个组会/多个作业 DDL 的群聊长通知。
   */
  static parseBatchLocally(rawText: string, nowMs: number = Date.now()): SmartScheduleDraft[] {
    const normalized: string = rawText.replace(/\r/g, '\n').trim();
    if (normalized.length === 0) return [];
    const lines: string[] = normalized
      .split(/\n+/)
      .map((l: string): string => l.replace(/^\s*(?:[0-9]{1,2}[.、)）]|[-•·*])\s*/, '').trim())
      .filter((l: string): boolean => l.length >= 4);
    if (lines.length <= 1) {
      const single: SmartScheduleDraft = SmartScheduleParser.parseLocally(normalized, nowMs);
      return single.title.length > 0 ? [single] : [];
    }
    const drafts: SmartScheduleDraft[] = [];
    for (let i: number = 0; i < Math.min(lines.length, 10); i++) {
      const d: SmartScheduleDraft = SmartScheduleParser.parseLocally(lines[i], nowMs);
      if (d.title.length > 0 && (d.dateText.length > 0 || d.timeText.length > 0 || d.location.length > 0 || lines.length <= 4)) {
        drafts.push(d);
      }
    }
    if (drafts.length === 0) {
      const fallback: SmartScheduleDraft = SmartScheduleParser.parseLocally(normalized, nowMs);
      return fallback.title.length > 0 ? [fallback] : [];
    }
    return drafts;
  }

  /**
   * 多条目批量 AI 解析（优先 BYOK AI 抽取数组，失败自动降级本地多行拆分）。
   */
  static async parseBatchWithAiOrLocal(rawText: string, config: MarketAiConfig | undefined,
    nowMs: number = Date.now()): Promise<SmartScheduleDraft[]> {
    const localList: SmartScheduleDraft[] = SmartScheduleParser.parseBatchLocally(rawText, nowMs);
    if (config === undefined || !config.hasAiReady() || rawText.trim().length < 4) {
      return localList;
    }

    const todayStr: string = SmartScheduleParser.formatYmd(new Date(nowMs));
    const weekdays: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
    const todayDow: string = weekdays[new Date(nowMs).getDay()];
    const sysPrompt: string =
      '你是哈工大研究生日程批量解析助手。今天是 ' + todayStr + '（' + todayDow + '）。' +
      '请把用户粘贴的一段群聊/学院/导师通知中的所有考试、作业截止、组会或日程提取为严格 JSON 数组（不要输出任何额外文字）：' +
      '[{"kind":"exam或task","title":"简短标题","category":"科研/组会/论文/作业/考试之一",' +
      '"dateText":"YYYY-MM-DD或空","timeText":"HH:MM-HH:MM或HH:MM或空","location":"地点或空","seat":"座位号或空","note":"补充要点或空"}]';

    const cleanBase: string = config.baseUrl.trim().replace(/\/+$/, '');
    const endpoint: string = cleanBase.endsWith('/chat/completions') ? cleanBase : cleanBase + '/chat/completions';
    const batchMessages: Record<string, string>[] = [
      { 'role': 'system', 'content': sysPrompt },
      { 'role': 'user', 'content': rawText.trim().substring(0, 2000) }
    ];
    const payload: Record<string, Object> = {
      'model': config.model.trim(),
      'temperature': 0.1,
      'messages': batchMessages
    };

    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 12000, transferMs: 18000 }
          }
        }
      });
      const headers: rcp.RequestHeaders = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ' + config.apiKey.trim()
      };
      const req: rcp.Request = new rcp.Request(endpoint, 'POST', headers, JSON.stringify(payload));
      const resp: rcp.Response = await session.fetch(req);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        const body: string = resp.toString() ?? '';
        const parsed: SmartScheduleDraft[] = SmartScheduleParser.parseAiBatchReply(body);
        if (parsed.length > 0) {
          return parsed;
        }
      }
    } catch (_) {
    } finally {
      if (session !== undefined) {
        try {
          session.close();
        } catch (_) {
        }
      }
    }
    return localList;
  }

  private static parseAiBatchReply(respBody: string): SmartScheduleDraft[] {
    try {
      const root: Record<string, Object> = JSON.parse(respBody) as Record<string, Object>;
      const choices: Object | undefined = root['choices'];
      if (!Array.isArray(choices) || (choices as Object[]).length === 0) return [];
      const first: Record<string, Object> = (choices as Object[])[0] as Record<string, Object>;
      const msg: Record<string, Object> | undefined = first['message'] as Record<string, Object> | undefined;
      let content: string = msg !== undefined && msg !== null ? String(msg['content'] ?? '') : '';
      content = content.replace(/<think>[\s\S]*?<\/think>/gi, '').trim();
      const fence: RegExpExecArray | null = /```(?:json)?\s*([\s\S]*?)```/i.exec(content);
      if (fence !== null) content = fence[1].trim();
      const sArr: number = content.indexOf('[');
      const eArr: number = content.lastIndexOf(']');
      if (sArr < 0 || eArr <= sArr) return [];
      const arr: Object[] = JSON.parse(content.substring(sArr, eArr + 1)) as Object[];
      if (!Array.isArray(arr)) return [];
      const out: SmartScheduleDraft[] = [];
      for (let i: number = 0; i < Math.min(arr.length, 12); i++) {
        const rec: Record<string, Object> = arr[i] as Record<string, Object>;
        if (rec === null || typeof rec !== 'object') continue;
        const title: string = String(rec['title'] ?? '').trim();
        if (title.length === 0) continue;
        const d: SmartScheduleDraft = new SmartScheduleDraft();
        d.kind = String(rec['kind'] ?? '').trim().toLowerCase() === 'exam' ? 'exam' : 'task';
        d.title = title;
        const cat: string = String(rec['category'] ?? '').trim();
        d.category = ['科研', '组会', '论文', '作业', '考试'].includes(cat) ? cat : (d.kind === 'exam' ? '考试' : '科研');
        d.dateText = String(rec['dateText'] ?? '').trim();
        d.timeText = String(rec['timeText'] ?? '').trim();
        d.location = String(rec['location'] ?? '').trim();
        d.seat = String(rec['seat'] ?? '').trim();
        d.note = String(rec['note'] ?? '').trim();
        d.usedAi = true;
        d.summaryTip = 'BYOK AI 已批量提炼';
        out.push(d);
      }
      return out;
    } catch (_) {
      return [];
    }
  }
}
