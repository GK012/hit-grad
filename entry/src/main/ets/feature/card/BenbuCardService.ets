/**
 * BenbuCardService.ets — 哈工大本部校园卡余额、消费统计、近七天趋势与本地持久化账本（移植自 HITA NEXT）。
 *
 * 仅解析门户页面可见的「卡内余额」「编号」与消费流水表格，不触碰密码或敏感凭据；
 * 支持本地示例模式（Demo Mode）离线预览完整校园卡统计、趋势图与消费账本。
 */

export const BENBU_PORTAL_HOME: string = 'https://i.hit.edu.cn/portal/home/';
export const BENBU_CARD_URL: string = 'https://i.hit.edu.cn/portal/card/detail';

const DAY_MS: number = 86400000;
const SHANGHAI_OFFSET_MS: number = 8 * 3600000;
export const CARD_LEDGER_PAGE_SIZE: number = 20;

export class CardBalance {
  amount: string = '';
  status: string = '';
  updatedAt: number = 0;
}

export class CardBillRow {
  effectdate: string = '';
  tranamt: number = 0;
  tranname: string = '';
  mercname: string = '';
}

export class CardTransaction {
  id: string = '';
  time: number = 0;
  cents: number = 0;
  merchant: string = '';
  type: string = '';
}

export class BenbuSpendingSummary {
  count: number = 0;
  skipped: number = 0;
  total: string = '0.00';
  today: string = '0.00';
  yesterday: string = '0.00';
  week: string = '0.00';
  month: string = '0.00';
  daily: number[] = [0, 0, 0, 0, 0, 0, 0];
  rows: CardBillRow[] = [];
}

export class CardSnapshot {
  studentId: string = '';
  balance: CardBalance = new CardBalance();
  spending: BenbuSpendingSummary | undefined = undefined;
  transactions: CardTransaction[] = [];
  updatedAt: number = 0;
}

export enum CardHistoryRange {
  MONTH = 0,
  YEAR = 1,
  ALL = 2
}

export class CardHistoryView {
  range: CardHistoryRange = CardHistoryRange.MONTH;
  year: number = 0;
  month: number = 0;
  years: number[] = [];
  page: number = 1;
  pages: number = 1;
  count: number = 0;
  amount: string = '0.00';
  rows: CardTransaction[] = [];
}

export function isBenbuCardPage(url: string): boolean {
  return /^https:\/\/i\.hit\.edu\.cn(?::443)?\/portal\/card\/detail\/?(?:[?#].*)?$/.test(url);
}

export function isBenbuHome(url: string): boolean {
  return /^https:\/\/i\.hit\.edu\.cn(?::443)?\/portal(?:\/home)?\/?(?:[?#].*)?$/.test(url);
}

export function normalizeCardReply(raw: string): string {
  if (!raw || raw === '""') {
    return '';
  }
  if (raw === '"missing"') {
    return 'missing';
  }
  if (raw === '"failed"') {
    return 'failed';
  }
  return raw;
}

/** 仅读取本部综合门户校园卡页可见的余额与学号字段。 */
export const BENBU_CARD_SCRIPT: string = `(function () {
  if (location.origin !== 'https://i.hit.edu.cn' ||
      !['/portal/card/detail', '/portal/card/detail/'].includes(location.pathname)) return '';
  for (const label of document.querySelectorAll('[class*="statistic-title"]')) {
    if (label.innerText.trim() !== '卡内余额' || !label.getClientRects().length) continue;
    const amount = label.nextElementSibling;
    const card = label.closest('[class*="card-body"]');
    if (!amount || !card || !amount.getClientRects().length || card.querySelector('[class*="skeleton"]')) continue;
    for (const key of card.querySelectorAll('span')) {
      if (key.innerText.trim() !== '编号' || !key.getClientRects().length) continue;
      const value = key.parentElement.nextElementSibling;
      if (!value || !value.getClientRects().length) continue;
      const id = value.innerText.trim();
      if (id && amount.innerText.trim()) return JSON.stringify([id, amount.innerText.trim()]);
    }
  }
  return '';
})()`;

/** 解析本部校园卡余额脚本返回值，并校验学号一致性。 */
export function parseBenbuCard(raw: string, studentId: string): CardBalance | undefined {
  if (!raw) {
    return undefined;
  }
  let data: Object;
  try {
    data = JSON.parse(raw) as Object;
    if (typeof data === 'string') {
      data = JSON.parse(data as string) as Object;
    }
  } catch (_) {
    return undefined;
  }
  if (!Array.isArray(data) || data.length !== 2) {
    return undefined;
  }
  const fields: string[] = data as string[];
  if (typeof fields[0] !== 'string' || typeof fields[1] !== 'string' || !fields[0].trim()) {
    return undefined;
  }
  if (studentId.trim().length > 0 && fields[0].trim() !== studentId.trim()) {
    throw new Error('门户账号与当前教务学号不一致，请切换账号');
  }
  const value: string = fields[1].trim();
  if (!/^[¥￥]?\s*-?(?:\d{1,9}|\d{1,3}(?:,\d{3}){1,2})(?:\.\d{1,2})?\s*元?$/.test(value)) {
    return undefined;
  }
  const yuan: number = Number(value.replace(/[¥￥,\s元]/g, ''));
  const bal: CardBalance = new CardBalance();
  bal.amount = yuan.toFixed(2);
  bal.status = studentId.trim().length > 0 ? '本部校园卡' : '当前门户账号';
  bal.updatedAt = Date.now();
  return bal;
}

/** 抓取本部校园卡近一个月消费流水，在门户页内统计今日/昨日/本周/本月、近七天趋势与消费明细。 */
export function benbuSpendingScript(revision: number, includeRows: boolean = true): string {
  return `(function () {
    if (location.origin !== 'https://i.hit.edu.cn' ||
        !['/portal/card/detail','/portal/card/detail/'].includes(location.pathname)) return 'route';
    const key = Symbol.for('hitgrad.benbu.spending');
    const previous = window[key];
    if (previous && previous.id === ${revision}) {
      if (previous.result) delete window[key];
      return previous.result;
    }
    if (previous) previous.controller.abort();
    const controller = new AbortController();
    const job = {id: ${revision}, controller, result: ''};
    window[key] = job;
    const timer = setTimeout(() => controller.abort(), 27000);
    (async () => {
      const now = Date.now() + 28800000;
      const days = Array.from({length:7}, (_,i) =>
        new Date(now - (6-i)*86400000).toISOString().slice(0,10).replace(/-/g,''));
      const daily = Array(7).fill(0);
      const ledger = ${includeRows ? '[]' : 'null'};
      const monday = days[6 - (new Date(now).getUTCDay()+6)%7];
      let month = 0, week = 0;
      let skipped = 0, reason = "", count = 0, total = 0, today = 0, seen = 0, expected = -1;
      const pause = () => new Promise(resolve => setTimeout(resolve, 160));
      const queryCount = () => performance.getEntriesByType('resource').filter(item =>
        item.name.split('?')[0].endsWith('/portal_api/ykt/query_trans')).length;
      const findRange = text => Array.from(document.querySelectorAll('label')).find(el =>
        el.textContent.trim() === text && el.querySelector('input[type=radio]'));
      const alive = () => !controller.signal.aborted && window[key] === job;
      const change = async element => {
        if (!element || !alive()) return false;
        const completed = queryCount();
        element.click();
        while (alive() && queryCount() <= completed) await pause();
        await pause();
        return alive();
      };
      while (alive() && !findRange('近一个月')) await pause();
      if (!alive()) return 'timeout';
      const monthOption = findRange('近一个月');
      if (monthOption.querySelector('input').checked) {
        if (!await change(findRange('近一周'))) return 'timeout';
      }
      if (!await change(monthOption)) return 'timeout';
      for (let current = 1; current <= 25; current++) {
        if (!alive()) return 'timeout';
        const table = Array.from(document.querySelectorAll('table')).find(el =>
          el.querySelector('thead')?.textContent.includes('消费金额'));
        if (!table) return 'rows';
        const headers = Array.from(table.querySelectorAll('thead th')).map(el => el.textContent.trim());
        const indexes = ['交易名称','交易时间','消费金额'].map(name => headers.indexOf(name));
        if (indexes.includes(-1)) return 'rows';
        const shop = headers.findIndex(h => /^(商户名称|商户名|消费地点|交易地点|商户|交易商户)$/.test(h));
        const cells = Array.from(table.querySelectorAll('tbody tr')).filter(tr =>
          tr.cells.length >= headers.length && !tr.className.includes('measure'));
        const rows = cells.map(tr => ({
          merchant: shop < 0 ? '' : tr.cells[shop].textContent.trim().slice(0,80),
          tranname: tr.cells[indexes[0]].textContent,
          occtime: tr.cells[indexes[1]].textContent,
          tranamt: tr.cells[indexes[2]].textContent
        }));
        const pagination = document.querySelector('[class*="pagination-total-text"]');
        const match = pagination?.textContent.match(/[0-9]+/);
        if (!match && !rows.length && !table.querySelector('[class*="empty"]')) return 'rows';
        if (!match && rows.length >= 20) return 'records';
        const records = match ? Number(match[0]) : rows.length;
        if (current === 1) expected = records;
        if (records > 500) return 'limit';
        if (records !== expected) return 'changed';
        if (!Array.isArray(rows) || seen + rows.length > expected) return 'rows';
        for (const row of rows) {
          const name = String(row?.tranname || '').trim();
          if (/充值|补贴|退款|退费|撤销|冲正|冲销|转账|圈存|存款|返还/.test(name)) continue;
          const value = String(row?.tranamt ?? '').replace(/[￥¥元 ]/g,'').replace(/^−/,'-');
          if (!/^[+-]?(?:[0-9]{1,8}|[0-9]{1,3}(?:,[0-9]{3}){1,2})([.][0-9]{1,2})?$/.test(value)) {
            skipped++; reason = 'amount'; continue;
          }
          const amount = Number(value.replace(/,/g,''));
          if (!/消费|扣款|支付|餐费|扣费|购餐|购物/.test(name) && amount > 0) {
            skipped++; reason = 'type'; continue;
          }
          if (amount === 0) continue;
          const time = String(row.occtime || '').trim();
          const parts = /^(20[0-9]{2})[-/.年]([0-9]{1,2})[-/.月]([0-9]{1,2})/.exec(time);
          let day = parts ? parts[1]+parts[2].padStart(2,'0')+parts[3].padStart(2,'0') : time.slice(0,8);
          if (/^[0-9]{10}$|^[0-9]{13}$/.test(time)) {
            day = new Date(Number(time)*(time.length===10?1000:1)+28800000).toISOString().slice(0,10).replace(/-/g,'');
          }
          if (!/^20[0-9]{2}(0[1-9]|1[012])(0[1-9]|[12][0-9]|3[01])$/.test(day)) {
            skipped++; reason = 'date'; continue;
          }
          const cents = Math.round(Math.abs(amount) * 100);
          if (!cents) continue;
          if (day > days[6]) continue;
          if (ledger) {
            const clock = time.match(/(?:[ T]|^\\d{8})([0-9]{2}):?([0-9]{2})(?::?([0-9]{2}))?/);
            const stamp = /^[0-9]{10}$|^[0-9]{13}$/.test(time) ? time :
              day + (clock ? clock[1]+clock[2]+(clock[3]||'00') : '');
            ledger.push({effectdate:stamp,tranamt:-cents,tranname:name.slice(0,64),mercname:row.merchant});
          }
          if (day.slice(0,6) === days[6].slice(0,6)) month += cents;
          if (day >= monday) week += cents;
          const index = days.indexOf(day);
          if (index < 0) continue;
          daily[index] += cents;
          count++;
          total += cents;
          if (index === 6) today += cents;
        }
        seen += rows.length;
        if (seen === expected) {
          if (!count && !month && skipped) return reason;
          const summary = [count,total,today,skipped,week,month,...daily];
          if (ledger) summary.push(ledger);
          return JSON.stringify(summary);
        }
        if (!rows.length) return 'incomplete';
        const next = document.querySelector('li[class*="pagination-next"] button');
        if (!next || next.disabled || !await change(next)) return 'incomplete';
      }
      return 'incomplete';
    })().then(result => { job.result = result; }).catch(() => { job.result = controller.signal.aborted ? 'timeout' : 'network'; })
      .finally(() => clearTimeout(timer));
    return '';
  })()`;
}

export function parseBenbuSpending(raw: string): BenbuSpendingSummary | undefined {
  try {
    let data: Object = JSON.parse(raw) as Object;
    if (typeof data === 'string') {
      data = JSON.parse(data as string) as Object;
    }
    if (!Array.isArray(data) || (data.length !== 13 && data.length !== 14)) {
      return undefined;
    }
    const fields: number[] = (data as Object[]).slice(0, 13) as number[];
    for (let i: number = 0; i < fields.length; i++) {
      if (!Number.isSafeInteger(fields[i]) || fields[i] < 0) {
        return undefined;
      }
    }
    if (fields[2] > fields[1] || fields[0] + fields[3] > 500 || (fields[0] === 0) !== (fields[1] === 0)) {
      return undefined;
    }
    const daily: number[] = fields.slice(6);
    let dailySum: number = 0;
    for (let i: number = 0; i < daily.length; i++) {
      dailySum += daily[i];
    }
    if (daily[6] !== fields[2] || dailySum !== fields[1] || fields[4] > fields[1]) {
      return undefined;
    }

    const parsedRows: CardBillRow[] = [];
    if (data.length === 14) {
      const rawRows: Object = (data as Object[])[13];
      if (!Array.isArray(rawRows) || rawRows.length > 500) {
        return undefined;
      }
      const arr: Object[] = rawRows as Object[];
      for (let i: number = 0; i < arr.length; i++) {
        const rec: Record<string, Object> = arr[i] as Record<string, Object>;
        const amt: number = Number(rec['tranamt']);
        if (!Number.isSafeInteger(amt) || amt >= 0 ||
          typeof rec['effectdate'] !== 'string' ||
          typeof rec['mercname'] !== 'string' ||
          typeof rec['tranname'] !== 'string') {
          return undefined;
        }
        const row: CardBillRow = new CardBillRow();
        row.effectdate = String(rec['effectdate']);
        row.tranamt = amt;
        row.mercname = String(rec['mercname']);
        row.tranname = String(rec['tranname']);
        parsedRows.push(row);
      }
    }

    const out: BenbuSpendingSummary = new BenbuSpendingSummary();
    out.count = fields[0];
    out.total = (fields[1] / 100).toFixed(2);
    out.today = (fields[2] / 100).toFixed(2);
    out.yesterday = (daily[5] / 100).toFixed(2);
    out.skipped = fields[3];
    out.week = (fields[4] / 100).toFixed(2);
    out.month = (fields[5] / 100).toFixed(2);
    out.daily = daily;
    out.rows = parsedRows;
    return out;
  } catch (_) {
    return undefined;
  }
}

export function spendingErrorMessage(raw: string): string {
  const code: string = raw.replace(/^"|"$/g, '');
  if (/^http-[0-9]{3}$/.test(code)) {
    return '流水请求失败（HTTP ' + code.slice(5) + '）';
  }
  switch (code) {
    case 'route': return '门户页面已切换，请刷新校园卡';
    case 'response': return '门户未返回流水数据，请刷新校园卡';
    case 'portal': return '门户返回流水查询错误';
    case 'records': return '未获取到流水总笔数';
    case 'rows': return '流水列表格式异常';
    case 'limit': return '近一个月流水超过 500 笔';
    case 'changed': return '查询期间流水有变动，请重试';
    case 'incomplete': return '流水分页不完整，请重试';
    case 'amount': return '无法识别流水金额';
    case 'type': return '无法识别流水交易类型';
    case 'date': return '无法识别流水日期';
    case 'timeout': return '流水请求超时，请检查校园网或 VPN 后重试';
    case 'network': return '流水请求未完成，请检查网络或刷新校园卡';
    default: return '未取得有效消费统计结果，请点击重试';
  }
}

/** 将时间戳格式化为北京时间 YYYY-MM-DD HH:mm。 */
export function formatShanghaiTime(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) {
    return '';
  }
  const d: Date = new Date(ms + SHANGHAI_OFFSET_MS);
  const y: string = d.getUTCFullYear().toString();
  const m: string = (d.getUTCMonth() + 1).toString().padStart(2, '0');
  const day: string = d.getUTCDate().toString().padStart(2, '0');
  const h: string = d.getUTCHours().toString().padStart(2, '0');
  const min: string = d.getUTCMinutes().toString().padStart(2, '0');
  return y + '-' + m + '-' + day + ' ' + h + ':' + min;
}

function parseBillTimestamp(raw: string): number {
  const text: string = raw.trim();
  if (/^\d{10}$/.test(text)) {
    return Number(text) * 1000;
  }
  if (/^\d{13}$/.test(text)) {
    return Number(text);
  }
  const m: RegExpExecArray | null =
    /^(\d{4})[-/.年]?(\d{1,2})[-/.月]?(\d{1,2})日?(?:[ T]?(\d{2}):?(\d{2})(?::?(\d{2}))?)?$/.exec(text);
  if (m === null) {
    return 0;
  }
  const y: number = Number(m[1]);
  const mo: number = Number(m[2]);
  const d: number = Number(m[3]);
  const h: number = Number(m[4] ?? 0);
  const min: number = Number(m[5] ?? 0);
  const s: number = Number(m[6] ?? 0);
  if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || min > 59 || s > 59) {
    return 0;
  }
  return Date.UTC(y, mo - 1, d, h, min, s) - SHANGHAI_OFFSET_MS;
}

function txSignature(tx: CardTransaction): string {
  return tx.time.toString() + '|' + tx.cents.toString() + '|' + tx.merchant + '|' + tx.type;
}

/**
 * 将新抓取的近一个月流水合并到已有本地账本中：
 * - 同一批次中完全相同的两笔消费按序号分别保留；
 * - 重复抓取同一月份时自动按 signature+序号 去重，同时永久保留更早月份的历史记录。
 */
export function mergeCardTransactions(existing: CardTransaction[], rows: CardBillRow[]): CardTransaction[] {
  const map: Map<string, CardTransaction> = new Map<string, CardTransaction>();
  for (let i: number = 0; i < existing.length; i++) {
    const item: CardTransaction = existing[i];
    if (item.id.length > 0) {
      map.set(item.id, item);
    }
  }
  const batchCounts: Map<string, number> = new Map<string, number>();
  for (let i: number = 0; i < rows.length; i++) {
    const r: CardBillRow = rows[i];
    const timeMs: number = parseBillTimestamp(r.effectdate);
    if (timeMs <= 0 || !Number.isSafeInteger(r.tranamt) || r.tranamt === 0) {
      continue;
    }
    const tx: CardTransaction = new CardTransaction();
    tx.time = timeMs;
    tx.cents = r.tranamt;
    tx.merchant = r.mercname.trim();
    tx.type = r.tranname.trim();
    const sig: string = txSignature(tx);
    const seq: number = batchCounts.get(sig) ?? 0;
    batchCounts.set(sig, seq + 1);
    tx.id = sig + ':' + seq.toString();
    map.set(tx.id, tx);
  }
  return Array.from(map.values()).sort((a: CardTransaction, b: CardTransaction): number =>
    b.time - a.time || a.id.localeCompare(b.id));
}

/** 构建消费账本分页视图（按月 / 按年 / 全部）。 */
export function buildCardHistoryView(
  transactions: CardTransaction[],
  range: CardHistoryRange,
  year: number,
  month: number,
  page: number,
  nowMs: number = Date.now()
): CardHistoryView {
  const nowDate: Date = new Date(nowMs + SHANGHAI_OFFSET_MS);
  const yearSet: Set<number> = new Set<number>();
  for (let i: number = 0; i < transactions.length; i++) {
    const d: Date = new Date(transactions[i].time + SHANGHAI_OFFSET_MS);
    yearSet.add(d.getUTCFullYear());
  }
  const years: number[] = Array.from(yearSet.values()).sort((a: number, b: number): number => b - a);
  const targetYear: number = year > 0 ? year : (years.length > 0 ? years[0] : nowDate.getUTCFullYear());
  const targetMonth: number = month >= 1 && month <= 12 ? month : (nowDate.getUTCMonth() + 1);

  const filtered: CardTransaction[] = transactions.filter((tx: CardTransaction): boolean => {
    if (range === CardHistoryRange.ALL) {
      return true;
    }
    const d: Date = new Date(tx.time + SHANGHAI_OFFSET_MS);
    if (range === CardHistoryRange.YEAR) {
      return d.getUTCFullYear() === targetYear;
    }
    return d.getUTCFullYear() === targetYear && (d.getUTCMonth() + 1) === targetMonth;
  });

  let totalCents: number = 0;
  for (let i: number = 0; i < filtered.length; i++) {
    totalCents += Math.abs(filtered[i].cents);
  }
  const totalPages: number = Math.max(1, Math.ceil(filtered.length / CARD_LEDGER_PAGE_SIZE));
  const safePage: number = Math.max(1, Math.min(totalPages, page));
  const startIdx: number = (safePage - 1) * CARD_LEDGER_PAGE_SIZE;

  const view: CardHistoryView = new CardHistoryView();
  view.range = range;
  view.year = targetYear;
  view.month = targetMonth;
  view.years = years;
  view.page = safePage;
  view.pages = totalPages;
  view.count = filtered.length;
  view.amount = (totalCents / 100).toFixed(2);
  view.rows = filtered.slice(startIdx, startIdx + CARD_LEDGER_PAGE_SIZE);
  return view;
}

/** 生成本地示例模式下的本部校园卡模拟数据（绝不发起网络请求）。 */
export function createDemoCardSnapshot(nowMs: number = Date.now()): CardSnapshot {
  const snap: CardSnapshot = new CardSnapshot();
  snap.studentId = 'DEMO2026001';
  snap.updatedAt = nowMs;
  snap.balance.amount = '186.50';
  snap.balance.status = '本地示例数据';
  snap.balance.updatedAt = nowMs;

  const daily: number[] = [2450, 3100, 1850, 2700, 3400, 2250, 1650];
  let sum: number = 0;
  for (let i: number = 0; i < daily.length; i++) {
    sum += daily[i];
  }
  const spending: BenbuSpendingSummary = new BenbuSpendingSummary();
  spending.daily = daily;
  spending.today = (daily[6] / 100).toFixed(2);
  spending.yesterday = (daily[5] / 100).toFixed(2);
  spending.week = ((daily[4] + daily[5] + daily[6]) / 100).toFixed(2);
  spending.month = ((sum + 18600) / 100).toFixed(2);
  spending.total = (sum / 100).toFixed(2);
  spending.count = 14;
  spending.skipped = 0;
  snap.spending = spending;

  const demoRows: CardTransaction[] = [];
  const merchants: string[] = [
    '学苑楼一楼食堂', '学士楼二楼自选餐', '友来餐厅', '一校区超市', '学苑楼咖啡角', '正心楼自助打印'
  ];
  const amounts: number[] = [-1650, -1200, -1050, -1850, -1400, -850, -1550, -1100];
  for (let i: number = 0; i < amounts.length; i++) {
    const tx: CardTransaction = new CardTransaction();
    tx.id = 'demo_tx_' + i.toString();
    tx.time = nowMs - i * Math.floor(DAY_MS / 2) - 3600000;
    tx.cents = amounts[i];
    tx.merchant = merchants[i % merchants.length];
    tx.type = '持卡人消费';
    demoRows.push(tx);
  }
  snap.transactions = demoRows;
  return snap;
}
