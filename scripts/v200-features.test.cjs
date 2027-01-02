const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const ts = require('typescript');

const root = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();

global.$r = ref => ref;
global.ClickEffectLevel = { LIGHT: 0, MIDDLE: 1, HEAVY: 2 };

function load(file) {
  file = path.resolve(root, file);
  if (cache.has(file)) return cache.get(file).exports;
  const mod = { exports: {} };
  cache.set(file, mod);
  const req = name => {
    if (name === '@kit.RemoteCommunicationKit') return { rcp: {} };
    if (name === '@kit.BasicServicesKit') return { deviceInfo: { sdkApiVersion: 26 } };
    if (name === '@kit.PerformanceAnalysisKit') return { hilog: { info() {}, warn() {}, error() {} } };
    if (name === '@kit.NetworkKit') return { http: {} };
    if (name === '@kit.ArkUI') {
      return {
        curves: { springMotion: () => ({}), responsiveSpringMotion: () => ({}) },
        uiMaterial: {
          ImmersiveStyle: { ULTRA_THIN: 0, THIN: 1, REGULAR: 2, THICK: 3, ULTRA_THICK: 4 },
          isImmersiveMaterialSupported: () => true,
          ImmersiveMaterial: class {
            constructor(opts) { this.opts = opts; }
          }
        }
      };
    }
    if (name.startsWith('@kit.')) return {};
    return load(path.resolve(path.dirname(file), name + '.ets'));
  };
  const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
  }).outputText;
  new Function('require', 'module', 'exports', js)(req, mod, mod.exports);
  return mod.exports;
}

const { GradCourse, GradExamItem, GradTaskItem, GradTimetable } = load('common/model/GradModels.ets');
const { MarketIntelItem } = load('common/model/MarketModels.ets');
const { CampusLinkEngine } = load('feature/campus/CampusLinkEngine.ets');
const { HitPeopleService, HitPersonCard, HitPersonDetail } = load('feature/campus/HitPeopleService.ets');
const { RainClassroomService } = load('feature/campus/RainClassroomService.ets');
const { GradProfileConfig, ResearchHubHelper } = load('feature/research/ResearchHubModels.ets');

test('CampusLinkEngine matches building-closure notices against course classrooms and ignores stale notices', () => {
  const nowMs = new Date(2027, 0, 2, 10, 0).getTime();
  const c = new GradCourse();
  c.name = '非线性振动';
  c.classroom = '正心212';

  const freshNotice = new MarketIntelItem();
  freshNotice.id = 'n_fresh';
  freshNotice.category = 'urgent';
  freshNotice.title = '关于本周末正心楼封闭管理作为考场的通知';
  freshNotice.publishedAt = '2027-01-01';
  freshNotice.sourceUrl = 'https://today.hit.edu.cn/article/1';

  const staleNotice = new MarketIntelItem();
  staleNotice.id = 'n_stale';
  staleNotice.category = 'urgent';
  staleNotice.title = '去年正心楼封楼通知';
  staleNotice.publishedAt = '2026-11-01';

  const alerts = CampusLinkEngine.matchBuildingAlerts([c], [staleNotice, freshNotice], nowMs);
  assert.equal(alerts.length, 1);
  assert.equal(alerts[0].buildingName, '正心楼');
  assert.equal(alerts[0].noticeTitle, freshNotice.title);
});

test('CampusLinkEngine merges exams, Rain Classroom, research deadlines, and tasks sorted by urgency', () => {
  const nowMs = new Date(2027, 0, 2, 10, 0).getTime();
  const ex = new GradExamItem();
  ex.courseName = '矩阵分析';
  ex.dateText = '2027-01-05';
  const task = new GradTaskItem();
  task.title = '提交实验数据';
  task.dueText = '2027-01-04';
  const dupRainTask = new GradTaskItem();
  dupRainTask.title = '[雨课堂] 重复任务';
  dupRainTask.dueText = '2027-01-03';
  const rain = RainClassroomService.createDemoReport();
  const hub = ResearchHubHelper.createDemoHubState('phd_nsee');

  const ddls = CampusLinkEngine.collectUnifiedDeadlines([ex], [task, dupRainTask], rain, hub, nowMs, 30);
  assert.ok(ddls.length >= 3);
  assert.ok(!ddls.some(d => d.title === '[雨课堂] 重复任务'), 'should skip duplicated [雨课堂] task when rainReport present');
  for (let i = 1; i < ddls.length; i++) {
    assert.ok(ddls[i - 1].daysLeft <= ddls[i].daysLeft, 'deadlines must be sorted ascending by daysLeft');
  }
});

test('CampusLinkEngine computes shuttle countdowns for weekday and weekend', () => {
  const morningMs = new Date(2027, 0, 4, 8, 10).getTime(); // Monday 08:10
  const weekday = CampusLinkEngine.computeShuttleStatuses(morningMs, false);
  assert.equal(weekday.length, 4);
  assert.equal(weekday[0].nextTime, '08:30');
  assert.equal(weekday[0].minutesUntil, 20);

  const weekend = CampusLinkEngine.computeShuttleStatuses(morningMs, true);
  assert.equal(weekend[0].nextTime, '09:00');
  assert.equal(weekend[0].minutesUntil, 50);
});

test('CampusLinkEngine Spotlight searches courses, buildings, notices, and always appends mentor lookup', () => {
  const tt = new GradTimetable();
  const c = new GradCourse();
  c.name = '非线性振动';
  c.classroom = '正心212';
  tt.courses.push(c);

  const n = new MarketIntelItem();
  n.title = '正心楼自习室开放安排';
  n.sourceName = '总务处';

  const hits = CampusLinkEngine.spotlightSearch('正心', tt, [n], []);
  assert.ok(hits.some(h => h.kind === 'course' && h.title === '非线性振动'));
  assert.ok(hits.some(h => h.kind === 'building' && h.title === '正心楼'));
  assert.ok(hits.some(h => h.kind === 'notice'));
  assert.equal(hits[hits.length - 1].kind, 'people');
});

test('CampusLinkEngine generates structured weekly advisor report & compact widget snapshot', () => {
  const nowMs = new Date(2027, 0, 2, 10, 0).getTime();
  const profile = new GradProfileConfig();
  profile.track = 'master_academic';
  profile.schoolAdvisor = '高会军';
  const hub = ResearchHubHelper.createDemoHubState('master_academic');
  const report = CampusLinkEngine.generateWeeklyMeetingReport(profile, hub, [], nowMs);
  assert.ok(report.includes('【科研与学习周报'));
  assert.ok(report.includes('校内导师：高会军'));
  assert.ok(report.includes('一、本周核心进展'));
  assert.ok(report.includes('三、下周计划与临近节点'));

  const snap = CampusLinkEngine.buildWidgetSnapshot(undefined, [], [], undefined, hub, [], undefined, false, nowMs);
  assert.ok(snap.headline.length > 0);
  assert.ok(snap.dateLabel.length > 0);
});

test('HitPeopleService resolves Crossref English author query and returns demo academic profile', () => {
  const card = new HitPersonCard();
  card.name = '高会军';
  card.englishName = 'Huijun Gao';
  card.urlSlug = 'gaohuijun';
  const detail = new HitPersonDetail();
  detail.email = 'hjgao@hit.edu.cn';

  assert.equal(HitPeopleService.resolveAcademicAuthorQuery(card, detail), 'Huijun Gao');
  const demoProf = HitPeopleService.demoAcademicProfile(card);
  assert.ok(demoProf.matchedPaperCount > 0);
  assert.ok(demoProf.yearlyCounts.length === 6);
  assert.ok(demoProf.papers.length >= 2);
});
