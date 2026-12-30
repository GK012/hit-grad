const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const ts = require('typescript');

const root = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();

global.$r = ref => ref;

function load(file) {
  file = path.resolve(root, file);
  if (cache.has(file)) return cache.get(file).exports;
  const mod = { exports: {} };
  cache.set(file, mod);
  const req = name => {
    if (name.startsWith('@kit.')) return { http: { createHttp: () => ({ request: async () => ({}), destroy() {} }) } };
    return load(path.resolve(path.dirname(file), name + '.ets'));
  };
  const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
  }).outputText;
  new Function('require', 'module', 'exports', js)(req, mod, mod.exports);
  return mod.exports;
}

const { GradAppearanceConfig, GradCourse, GradGradeItem, GradTimetable } = load('common/model/GradModels.ets');
const { GradEasUrls } = load('feature/eas/GradEasConfig.ets');
const { GradEasService } = load('feature/eas/GradEasService.ets');
const {
  BENBU_CARD_URL,
  buildCardHistoryView,
  CardBillRow,
  CardHistoryRange,
  createDemoCardSnapshot,
  isBenbuCardPage,
  isBenbuHome,
  mergeCardTransactions,
  parseBenbuCard,
  parseBenbuSpending
} = load('feature/card/BenbuCardService.ets');
const { HitLibraryService } = load('feature/campus/HitLibraryService.ets');
const { GradFriendProtocol } = load('feature/friends/GradFriendProtocol.ets');

test('Benbu VPN :1080 endpoints use HTTPS and secureBenbuVpnUrl upgrades legacy HTTP redirects', () => {
  assert.ok(GradEasUrls.PORTAL_BASE.startsWith('https://'));
  assert.ok(GradEasUrls.YJSGL_BASE.startsWith('https://'));
  assert.ok(GradEasUrls.GCOURSE_BASE.startsWith('https://'));
  assert.ok(GradEasUrls.GCOURSE_CLASSROOM_PAGE.startsWith('https://'));

  assert.equal(
    GradEasUrls.secureBenbuVpnUrl('http://gcourse-hit-edu-cn.vpn.hit.edu.cn:1080/kbgl/queryXsckcb'),
    'https://gcourse-hit-edu-cn.vpn.hit.edu.cn:1080/kbgl/queryXsckcb'
  );
  assert.equal(
    GradEasUrls.secureBenbuVpnUrl('http://example.com/test'),
    'http://example.com/test'
  );
  assert.equal(GradEasUrls.isBenbuGradHost('http://yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080/xs/index'), true);
});

test('BenbuCardService parses balance, validates studentId, parses spending and merges local ledger', () => {
  assert.equal(isBenbuCardPage(BENBU_CARD_URL), true);
  assert.equal(isBenbuHome('https://i.hit.edu.cn/portal/home/'), true);

  const bal = parseBenbuCard('["26S001001","¥ 128.50 元"]', '26S001001');
  assert.ok(bal);
  assert.equal(bal.amount, '128.50');

  assert.throws(() => parseBenbuCard('["26S001002","100.00"]', '26S001001'), /不一致/);

  const rawSpending = JSON.stringify([
    3, 4500, 1500, 0, 3000, 9000,
    0, 0, 1000, 500, 500, 1000, 1500,
    [
      { effectdate: '20261229120500', tranamt: -1500, tranname: '持卡人消费', mercname: '学苑楼食堂' },
      { effectdate: '20261228180000', tranamt: -1000, tranname: '持卡人消费', mercname: '学士楼食堂' }
    ]
  ]);
  const sp = parseBenbuSpending(rawSpending);
  assert.ok(sp);
  assert.equal(sp.count, 3);
  assert.equal(sp.today, '15.00');
  assert.equal(sp.yesterday, '10.00');
  assert.equal(sp.week, '30.00');
  assert.equal(sp.month, '90.00');
  assert.equal(sp.rows.length, 2);

  // Merge twice: identical re-fetch deduplicates without doubling count
  const merged1 = mergeCardTransactions([], sp.rows);
  assert.equal(merged1.length, 2);
  const merged2 = mergeCardTransactions(merged1, sp.rows);
  assert.equal(merged2.length, 2);

  // Two identical purchases inside one snapshot remain distinct
  const dup = new CardBillRow();
  dup.effectdate = '20261229120500';
  dup.tranamt = -1500;
  dup.tranname = '持卡人消费';
  dup.mercname = '学苑楼食堂';
  const mergedDup = mergeCardTransactions(merged2, [sp.rows[0], dup]);
  assert.equal(mergedDup.length, 3);

  const view = buildCardHistoryView(mergedDup, CardHistoryRange.ALL, 2026, 12, 1);
  assert.equal(view.count, 3);
  assert.equal(view.amount, '40.00');

  const demo = createDemoCardSnapshot(Date.now());
  assert.equal(demo.balance.amount, '186.50');
  assert.ok(demo.transactions.length >= 6);
});

test('HitLibraryService parses Benbu library hours, notices, and search URL', () => {
  const url = HitLibraryService.buildSearchUrl('有限元');
  assert.ok(url.includes('opac.lib.hit.edu.cn/space/searchList'));
  assert.ok(url.includes(encodeURIComponent('有限元')));

  const hoursHtml = `<div class="wp_articlecontent"><table><tr><td>一校区图书馆</td><td>自习区</td><td>07:30-22:30</td></tr></table></div>`;
  const hours = HitLibraryService.parseBenbuHours(hoursHtml);
  assert.equal(hours.length, 1);
  assert.equal(hours[0].title, '一校区图书馆 · 自习区');
  assert.equal(hours[0].detail, '07:30-22:30');

  const noticesHtml = `<a href="/2026/1220/c14793a99999/page.htm">关于期末延长开放时间的通知<span>2026-12-20</span></a>`;
  const notices = HitLibraryService.parseBenbuNotices(noticesHtml);
  assert.equal(notices.length, 1);
  assert.equal(notices[0].title, '关于期末延长开放时间的通知');
  assert.equal(notices[0].detail, '2026-12-20');
});

test('GradFriendProtocol round-trips HITA1 wire JSON and computes multi-person free slots', () => {
  const monday = Date.UTC(2026, 8, 7) - 8 * 3600000; // 2026-09-07 00:00 Asia/Shanghai
  const tt1 = new GradTimetable();
  tt1.name = '2026秋研究生课表';
  tt1.termCode = '2026-20271';
  tt1.startTimeMs = monday;
  tt1.totalWeeks = 16;
  const c1 = new GradCourse();
  c1.name = '矩阵分析';
  c1.classroom = '正心212';
  c1.dayOfWeek = 1;
  c1.beginSection = 1;
  c1.sectionCount = 2;
  c1.weeks = [1, 2];
  tt1.courses = [c1];

  const tt2 = new GradTimetable();
  tt2.name = '同门课表';
  tt2.termCode = '2026-20271';
  tt2.startTimeMs = monday;
  tt2.totalWeeks = 16;
  const c2 = new GradCourse();
  c2.name = '非线性振动';
  c2.classroom = '诚意208';
  c2.dayOfWeek = 1;
  c2.beginSection = 3;
  c2.sectionCount = 2;
  c2.weeks = [1, 2];
  tt2.courses = [c2];

  const own = GradFriendProtocol.fromGradTimetable(tt1, '我', true);
  const friendBusy = GradFriendProtocol.fromGradTimetable(tt2, '同门小李', false);
  const wire = GradFriendProtocol.serializeWireJson(friendBusy);
  const restored = GradFriendProtocol.deserializeWireJson(wire);
  assert.equal(restored.nickname, '同门小李');
  assert.equal(restored.mode, 'busy');
  assert.equal(restored.courses.length, 0);

  const slots = GradFriendProtocol.compareWeek(own, [restored], 1);
  // Monday period 1: own busy; Monday period 3: friend busy; Monday period 5-6: both free!
  const monP1 = slots.find(s => s.day === 1 && s.period === 1);
  const monP3 = slots.find(s => s.day === 1 && s.period === 3);
  const monP5 = slots.find(s => s.day === 1 && s.period === 5);
  assert.equal(monP1.free, false);
  assert.deepEqual(monP1.busy, ['我']);
  assert.equal(monP3.free, false);
  assert.deepEqual(monP3.busy, ['同门小李']);
  assert.equal(monP5.free, true);

  const chain = GradFriendProtocol.consecutiveFree(slots, monP5.from);
  assert.ok(chain.length >= 2);

  assert.equal(
    GradFriendProtocol.extractToken('我的课表口令：HITA1:H4sIAAAAAAAA_test123 请复制到HITA导入'),
    'HITA1:H4sIAAAAAAAA_test123'
  );
});

test('GradEasService.computeCreditBreakdown groups passed credits and GradAppearanceConfig defaults follow HIG', () => {
  const g1 = new GradGradeItem();
  g1.courseName = '矩阵分析';
  g1.termName = '2026秋';
  g1.credit = 3;
  g1.numericScore = 92;
  g1.scoreText = '92';
  g1.courseProperty = '学位必修';

  const g2 = new GradGradeItem();
  g2.courseName = '非线性振动';
  g2.termName = '2026秋';
  g2.credit = 2;
  g2.numericScore = 88;
  g2.scoreText = '88';
  g2.courseProperty = '专业选修';

  const g3 = new GradGradeItem();
  g3.courseName = '自然辩证法';
  g3.termName = '2026秋';
  g3.credit = 1;
  g3.numericScore = -1;
  g3.scoreText = '优秀';
  g3.courseProperty = '学位必修';

  const cats = GradEasService.computeCreditBreakdown([g1, g2, g3]);
  assert.equal(cats.length, 2);
  assert.equal(cats[0].name, '学位必修');
  assert.equal(cats[0].credits, 4);
  assert.equal(cats[0].courseCount, 2);
  assert.equal(cats[1].name, '专业选修');
  assert.equal(cats[1].credits, 2);

  const cfg = new GradAppearanceConfig();
  assert.equal(cfg.themeMode, 'system');
  assert.equal(cfg.creditGoal, 32);
});
