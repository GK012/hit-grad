const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const ts = require('typescript');

const root = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();
const rcp = {};

global.$r = ref => ref;

function load(file) {
  file = path.resolve(root, file);
  if (cache.has(file)) return cache.get(file).exports;
  const mod = { exports: {} };
  cache.set(file, mod);
  const req = name => {
    if (name === '@kit.RemoteCommunicationKit') return { rcp };
    if (name === '@kit.PerformanceAnalysisKit') return { hilog: { info() {}, warn() {}, error() {} } };
    if (name.startsWith('@kit.')) return {};
    return load(path.resolve(path.dirname(file), name + '.ets'));
  };
  const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
  }).outputText;
  new Function('require', 'module', 'exports', js)(req, mod, mod.exports);
  return mod.exports;
}

const { GradAppearanceConfig, GradCourse, GradTimetable } = load('common/model/GradModels.ets');
const { GradTheme } = load('common/theme/GradTheme.ets');
const { GradTimeUtils } = load('common/util/GradTimeUtils.ets');
const { HitCampusMap } = load('feature/campus/HitCampusMap.ets');
const { HitWeatherService } = load('feature/campus/HitWeatherService.ets');
const { SmartScheduleParser } = load('feature/campus/SmartScheduleParser.ets');

test('HitCampusMap matches HIT Main Campus buildings and prioritizes longer aliases', () => {
  const cy = HitCampusMap.matchBuilding('诚意208');
  assert.ok(cy);
  assert.equal(cy.name, '诚意楼');
  assert.equal(cy.campus, '哈工大一校区');

  const erqu = HitCampusMap.matchBuilding('二区主楼B302');
  assert.ok(erqu);
  assert.equal(erqu.name, '二校区主楼');

  const kxy = HitCampusMap.matchBuilding('科学园2H栋305');
  assert.ok(kxy);
  assert.equal(kxy.name, '科学园');

  const url = HitCampusMap.buildAmapWebUrl(cy, '诚意208');
  assert.ok(url.startsWith('https://uri.amap.com/marker?position='));
});

test('HitWeatherService parses Open-Meteo JSON, builds class start/end weather, and stays offline in demo mode', async () => {
  let networkHit = false;
  rcp.createSession = () => {
    networkHit = true;
    throw new Error('demo weather must stay offline');
  };
  const demo = await HitWeatherService.fetchHarbinCampusWeather(true, true);
  assert.ok(demo);
  assert.equal(demo.isDemo, true);
  assert.equal(networkHit, false);

  const sampleJson = JSON.stringify({
    current: { temperature_2m: -8.6, weather_code: 0 },
    hourly: {
      time: ['2026-12-15T18:00', '2026-12-15T21:00'],
      temperature_2m: [-11.2, -16.4],
      precipitation_probability: [5, 10],
      uv_index: [0.3, 0.0],
      weather_code: [0, 2]
    }
  });
  const parsed = HitWeatherService.parseOpenMeteoJson(sampleJson, Date.now());
  assert.ok(parsed);
  assert.equal(parsed.currentTempC, -9);
  assert.equal(parsed.currentDesc, '晴');

  const clsW = HitWeatherService.buildClassWeather(parsed, '2026-12-15', 18, '18:45', 21, '21:35');
  assert.equal(clsW.available, true);
  assert.equal(clsW.startTempText, '-11°C');
  assert.equal(clsW.endTempText, '-16°C');
  assert.equal(clsW.endPrecipText, '降水 10%');
  assert.ok(clsW.advice.includes('-16°C'));
});

test('GradTimeUtils.importFromIcs round-trips exported graduate timetable accurately', () => {
  const tt = new GradTimetable();
  tt.name = '2026秋研究生课表';
  tt.startTimeMs = new Date(2026, 8, 7).getTime(); // 2026-09-07 Monday
  const c = new GradCourse();
  c.id = 'c1';
  c.name = '非线性振动';
  c.classroom = '诚意208';
  c.teacher = '侯老师';
  c.dayOfWeek = 2;
  c.beginSection = 9;
  c.sectionCount = 3;
  c.weeks = [1, 2, 3, 4];
  tt.courses = [c];

  const ics = GradTimeUtils.exportToIcs(tt);
  const imported = GradTimeUtils.importFromIcs(ics);
  assert.equal(imported.name, '2026秋研究生课表');
  assert.equal(imported.courses.length, 1);
  assert.equal(imported.courses[0].name, '非线性振动');
  assert.equal(imported.courses[0].classroom, '诚意208');
  assert.equal(imported.courses[0].teacher, '侯老师');
  assert.equal(imported.courses[0].dayOfWeek, 2);
  assert.equal(imported.courses[0].beginSection, 9);
  assert.equal(imported.courses[0].sectionCount, 3);
  assert.deepEqual(imported.courses[0].weeks, [1, 2, 3, 4]);
});

test('SmartScheduleParser extracts exam and group meeting fields locally without API key', () => {
  // 2026-12-15 is Tuesday
  const nowMs = new Date(2026, 11, 15, 13, 0, 0).getTime();
  const examDraft = SmartScheduleParser.parseLocally(
    '下周三晚 18:30-20:30 诚意208 非线性振动闭卷考，座位18号，可带计算器',
    nowMs
  );
  assert.equal(examDraft.kind, 'exam');
  assert.equal(examDraft.dateText, '2026-12-23');
  assert.equal(examDraft.timeText, '18:30-20:30');
  assert.equal(examDraft.location, '诚意208');
  assert.equal(examDraft.seat, '18');
  assert.ok(examDraft.title.includes('非线性振动'));
  assert.ok(examDraft.note.includes('闭卷'));
  assert.ok(examDraft.note.includes('计算器'));

  const taskDraft = SmartScheduleParser.parseLocally(
    '本周五 第9-11节 格物504 课题组组会汇报仿真结果，准备PPT',
    nowMs
  );
  assert.equal(taskDraft.kind, 'task');
  assert.equal(taskDraft.category, '组会');
  assert.equal(taskDraft.dateText, '2026-12-18');
  assert.equal(taskDraft.timeText, '18:45-21:35');
  assert.equal(taskDraft.location, '格物504');
  assert.ok(taskDraft.note.includes('PPT'));
});

test('GradTheme computes course progress ring and resolves capsule palettes & light/dark mode', () => {
  const c = new GradCourse();
  c.name = '高等结构动力学';
  c.weeks = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16];
  const prog = GradTheme.courseProgress(c, 13);
  assert.equal(prog.current, 13);
  assert.equal(prog.total, 16);
  assert.equal(prog.label, '13/16');

  const cap = GradTheme.capsuleStyle(c.name, 0, 0);
  assert.ok(cap.bgTop.startsWith('#'));
  assert.ok(cap.titleColor.startsWith('#'));
  assert.equal(new GradAppearanceConfig().themeMode, 'light');
});
