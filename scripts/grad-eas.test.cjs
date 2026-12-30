const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const ts = require('typescript');

const root = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();
const rcp = {};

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

const { GradSession, GradTerm, GradTimetable } = load('common/model/GradModels.ets');
const { GradTimeUtils } = load('common/util/GradTimeUtils.ets');
const { GradEasUrls } = load('feature/eas/GradEasConfig.ets');
const { GradHttpClient } = load('feature/eas/GradHttpClient.ets');
const { GradEasService, GradEasError, GradEasErrorKind } = load('feature/eas/GradEasService.ets');
const { GradWebLoginMachine, GradLoginStage } = load('feature/eas/GradWebLoginMachine.ets');
const { GradDemoData } = load('feature/demo/GradDemoData.ets');
const { ComplianceConfig, ComplianceContent } = load('common/compliance/ComplianceContent.ets');

test('RFC 6265 parseCookieHeader keeps first (most-specific-path) JSESSIONID without overwriting', () => {
  // Chromium / ArkWeb returns Path=/yjsgl JSESSIONID first, Path=/ JSESSIONID second
  const header = 'JSESSIONID=yjsgl-valid-session; JSESSIONID=root-stale-session; sdp_user_token=vpn-tok; sf_vpn=extra-gw';
  const parsed = GradHttpClient.parseCookieHeader(header);
  assert.equal(parsed.get('JSESSIONID'), 'yjsgl-valid-session');
  assert.equal(parsed.get('sdp_user_token'), 'vpn-tok');
  assert.equal(parsed.get('sf_vpn'), 'extra-gw');
});

test('extractGatewayCookies preserves all non-app-scoped VPN cookies across yjsgl -> gcourse', () => {
  const cookies = new Map([
    ['JSESSIONID', 'yjsgl-app-only'],
    ['sdp_user_token', 'token-123'],
    ['TWFID', 'twf-456'],
    ['sf_gateway_id', 'gw-789'],
    ['route', 'app-route']
  ]);
  const gw = GradHttpClient.extractGatewayCookies(cookies);
  assert.equal(gw.has('JSESSIONID'), false);
  assert.equal(gw.has('route'), false);
  assert.equal(gw.get('sdp_user_token'), 'token-123');
  assert.equal(gw.get('TWFID'), 'twf-456');
  assert.equal(gw.get('sf_gateway_id'), 'gw-789');
});

test('fetchTimetable uses warm gcourseCookies directly without cross-host redirect', async () => {
  const calls = [];
  const sampleRow = {
    JCMC: '5,6',
    MON: '<a>非线性振动</a>◇陈老师[1-8周(单)]正心212，李老师[2-8周(双)]正心305[5,6]节',
    WED: '高等结构动力学[1-12周]格物504[王老师，必修]'
  };
  rcp.Request = class {
    constructor(url, method, headers, content) {
      Object.assign(this, { url, method, headers, content });
    }
  };
  rcp.createSession = ({ requestConfiguration }) => ({
    async fetch(req) {
      calls.push({ url: req.url, cookie: req.headers.Cookie, autoRedirect: requestConfiguration.transfer.autoRedirect });
      if (req.url.includes('/kbgl/queryXsckcb')) {
        return { statusCode: 200, headers: {}, toString: () => JSON.stringify([sampleRow]) };
      }
      throw new Error('Unexpected URL: ' + req.url);
    },
    close() {}
  });

  const session = new GradSession();
  session.studentId = '25S123456';
  session.yjsglCookies.set('JSESSIONID', 'yjsgl-id');
  session.yjsglCookies.set('sdp_user_token', 'vpn-tok');
  session.gcourseCookies.set('JSESSIONID', 'gcourse-warm-id');
  session.gcourseCookies.set('sdp_user_token', 'vpn-tok');

  const term = new GradTerm();
  term.yearCode = '2026-2027';
  term.termCode = '1';
  term.name = '2026-2027学年 秋季学期';
  term.isCurrent = true;

  const courses = await GradEasService.fetchTimetable(session, term);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].autoRedirect, false);
  assert.ok(calls[0].cookie.includes('JSESSIONID=gcourse-warm-id'));
  assert.equal(courses.length, 3);
  assert.equal(courses[0].name, '非线性振动');
  assert.deepEqual(courses[0].weeks, [1, 3, 5, 7]);
  assert.equal(courses[1].teacher, '李老师');
  assert.deepEqual(courses[1].weeks, [2, 4, 6, 8]);
  assert.equal(courses[2].courseProperty, '必修');
});

test('gcourse VPN verify bounce raises GCOURSE_BRIDGE_NEEDED instead of YJSGL_EXPIRED', async () => {
  rcp.Request = class {
    constructor(url, method, headers) { Object.assign(this, { url, method, headers }); }
  };
  rcp.createSession = () => ({
    async fetch(req) {
      if (req.url.endsWith('/yjsgl/outInterface/grkb')) {
        return {
          statusCode: 302,
          headers: { Location: GradEasUrls.GCOURSE_BASE + '/sso?ticket=abc' },
          toString: () => ''
        };
      }
      return {
        statusCode: 302,
        headers: { Location: 'https://ivpn.hit.edu.cn:443/controller/v1/public/verify?t=123' },
        toString: () => ''
      };
    },
    close() {}
  });

  const session = new GradSession();
  session.studentId = '25S123456';
  session.yjsglCookies.set('JSESSIONID', 'yjsgl-ok');
  session.yjsglCookies.set('sdp_user_token', 'vpn-tok');

  const term = new GradTerm();
  term.yearCode = '2026-2027';
  term.termCode = '1';
  term.isCurrent = true;

  await assert.rejects(
    GradEasService.fetchTimetable(session, term),
    err => err instanceof GradEasError && err.kind === GradEasErrorKind.GCOURSE_BRIDGE_NEEDED
  );
});

test('GradWebLoginMachine completes 3-step portal -> yjsgl -> gcourse pre-bridge and stores dual sessions', async () => {
  const navigated = [];
  const finished = [];
  const stages = [];
  const machine = new GradWebLoginMachine({
    loadUrl: url => navigated.push(url),
    fetchCookies: async url => {
      if (url.includes('yjsgl')) {
        return 'JSESSIONID=yjsgl-real; JSESSIONID=root-old; sdp_user_token=gw-tok; sf_vpn=extra';
      }
      if (url.includes('gcourse')) {
        return 'JSESSIONID=gcourse-real; sdp_user_token=gw-tok';
      }
      return '';
    },
    verifyProfile: async cookies => {
      assert.equal(cookies.get('JSESSIONID'), 'yjsgl-real');
      return { studentId: '25S001002', studentName: '示例研究生', valid: true };
    }
  });
  machine.onStageChanged = stage => stages.push(stage);
  machine.onFinished = s => finished.push(s);

  machine.start();
  await machine.notifyPageEnd(GradEasUrls.PORTAL_HOME);
  assert.equal(navigated[0], GradEasUrls.YJSGL_CAS_LOGIN);

  await machine.notifyPageEnd(GradEasUrls.YJSGL_INDEX);
  assert.equal(navigated[1], GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_TIMETABLE_ENTRY);
  assert.ok(stages.includes(GradLoginStage.GCOURSE_BRIDGE));

  await machine.notifyPageEnd(GradEasUrls.GCOURSE_BASE + '/kbgl/queryxskbxsy');
  assert.equal(finished.length, 1);
  assert.equal(finished[0].studentId, '25S001002');
  assert.equal(finished[0].yjsglCookies.get('JSESSIONID'), 'yjsgl-real');
  assert.equal(finished[0].gcourseCookies.get('JSESSIONID'), 'gcourse-real');
  assert.equal(finished[0].gcourseCookies.get('sf_vpn'), 'extra');
});

test('parseGradesHtml and computeGradeSummary compute credits, weighted avg, and GPA', () => {
  const html = `
    <table>
      <tr><th>课程名称</th><th>学年学期</th><th>学分</th><th>总成绩</th><th>课程性质</th></tr>
      <tr><td>高等结构动力学</td><td>2026-2027学年秋季学期</td><td>3</td><td>92</td><td>学位必修</td></tr>
      <tr><td>有限元法</td><td>2026-2027学年秋季学期</td><td>2</td><td>86</td><td>学位必修</td></tr>
      <tr><td>学术规范</td><td>2026-2027学年秋季学期</td><td>1</td><td>合格</td><td>公共课</td></tr>
    </table>`;
  const items = GradEasService.parseGradesHtml(html);
  assert.equal(items.length, 3);
  const summary = GradEasService.computeGradeSummary(items);
  assert.equal(summary.totalCourses, 3);
  assert.equal(summary.totalCredits, 6);
  // (92*3 + 86*2) / 5 = 448 / 5 = 89.6
  assert.equal(summary.weightedAvg, 89.6);
  // (4.0*3 + 3.7*2) / 5 = 19.4 / 5 = 3.88
  assert.equal(summary.weightedGpa, 3.88);
});

test('ICS export generates valid VCALENDAR events for graduate courses', () => {
  const tt = new GradTimetable();
  tt.name = '2026秋研究生课表';
  tt.startTimeMs = new Date(2026, 8, 7).getTime(); // Monday
  const courses = GradEasService.parseTimetableJson(JSON.stringify([{
    JCMC: '1,2',
    MON: '非线性振动[1-2周]正心212[陈老师，必修]'
  }]));
  tt.courses = courses;
  const ics = GradTimeUtils.exportToIcs(tt);
  assert.ok(ics.includes('BEGIN:VCALENDAR'));
  assert.ok(ics.includes('SUMMARY:非线性振动'));
  assert.ok(ics.includes('LOCATION:正心212'));
  assert.ok(ics.includes('END:VCALENDAR'));
});

test('Demo mode never makes network requests and returns valid synthetic graduate data', async () => {
  let networkCalled = false;
  rcp.createSession = () => {
    networkCalled = true;
    throw new Error('Demo mode must never hit network');
  };
  const demoSession = GradDemoData.createDemoSession();
  assert.equal(demoSession.demoMode, true);
  assert.equal(demoSession.isLoggedIn(), true);
  assert.equal(demoSession.hasGcourseSession(), true);

  const terms = await GradEasService.fetchTerms(demoSession);
  assert.equal(terms.length, 1);
  const courses = await GradEasService.fetchTimetable(demoSession, terms[0]);
  assert.ok(courses.length >= 6);
  const grades = await GradEasService.fetchGrades(demoSession, terms[0]);
  assert.ok(grades.items.length >= 4);
  const summary = GradEasService.computeGradeSummary(grades.items);
  assert.ok(summary.weightedAvg > 80);
  assert.equal(networkCalled, false);
});

test('Compliance content includes unofficial disclaimer, privacy sections, and bundle id', () => {
  assert.equal(ComplianceConfig.BUNDLE_NAME, 'com.gongz.hitgrad');
  assert.ok(ComplianceContent.CONSENT_SUMMARY.includes('非官方'));
  assert.ok(ComplianceContent.PRIVACY_SECTIONS.length >= 5);
  assert.ok(ComplianceContent.USER_AGREEMENT_SECTIONS.length >= 3);
});

test('parseGradesHtml never mistakes 成绩学期 (2026秋季) for 成绩 and handles ungraded rows', () => {
  const html = `
    <table>
      <tr><th colspan="6">研究生个人成绩单</th></tr>
      <tr><th>课程代码</th><th>课程名称</th><th>学分</th><th>成绩学期</th><th>成绩</th><th>课程性质</th></tr>
      <tr><td>G001</td><td>研究生实用英语</td><td>2</td><td>2026秋季</td><td>免修</td><td>公共必修</td></tr>
      <tr><td>G002</td><td>数理方程</td><td>3</td><td>2026秋季</td><td>91</td><td>学位必修</td></tr>
      <tr><td>G003</td><td>非线性振动</td><td>2</td><td></td><td></td><td>专业选修</td></tr>
    </table>`;
  const items = GradEasService.parseGradesHtml(html);
  assert.equal(items.length, 3);
  assert.equal(items[0].scoreText, '免修');
  assert.equal(items[0].termName, '2026秋季');
  assert.equal(items[0].credit, 2);
  assert.equal(items[1].scoreText, '91');
  assert.equal(items[1].numericScore, 91);
  assert.equal(items[1].termName, '2026秋季');
  assert.equal(items[2].scoreText, '');
  assert.equal(items[2].numericScore, -1);
  assert.equal(GradEasUrls.GCOURSE_CLASSROOM_PAGE, 'https://yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080/yjsgl/outInterface/cdkb');
});

test('parseGradesHtml tolerates short rows, script tags, and detects explicit empty grade notice', () => {
  const html = `
    <table>
      <script>var bad = "<tr><td>fake</td></tr>";</script>
      <tr><th>课程代码</th><th>课程名称</th><th>学分</th><th>考核成绩</th><th>备注</th></tr>
      <tr><td>G101</td><td>矩阵分析</td><td>3</td><td>94</td></tr>
    </table>`;
  const items = GradEasService.parseGradesHtml(html);
  assert.equal(items.length, 1);
  assert.equal(items[0].courseName, '矩阵分析');
  assert.equal(items[0].scoreText, '94');
  assert.equal(items[0].numericScore, 94);
  assert.equal(GradEasService.hasExplicitEmptyGradeNotice('<div>暂无已公布成绩记录</div>'), true);
  assert.equal(GradEasService.hasExplicitEmptyGradeNotice('<table><tr><th>课程名称</th><th>成绩</th></tr></table>'), false);
});

test('isGcourseNoAuthPage and fetchTerms classify /to-welcome and stale yjsgl as YJSGL_EXPIRED instead of PARSE', async () => {
  assert.equal(GradHttpClient.isGcourseNoAuthPage({
    statusCode: 200,
    body: '<html><body>SORRY 您当前没有参与研究生教学工作</body></html>',
    location: '',
    setCookies: ''
  }), true);
  // 302 -> /to-welcome?credential=... 是正常 SSO 票据交接，绝不可误判为失效
  assert.equal(GradHttpClient.isGcourseNoAuthPage({
    statusCode: 302,
    body: '',
    location: 'https://gcourse-hit-edu-cn.vpn.hit.edu.cn:1080/to-welcome?credential=abc123',
    setCookies: ''
  }), false);
  assert.equal(GradHttpClient.isCasAuthExpired({
    statusCode: 302,
    body: '',
    location: 'http://ids-hit-edu-cn.vpn.hit.edu.cn:1080/authserver/login?service=abc',
    setCookies: ''
  }), true);

  rcp.Request = class {
    constructor(url, method, headers, content) {
      Object.assign(this, { url, method, headers, content });
    }
  };
  rcp.createSession = () => ({
    async fetch(req) {
      if (req.url.includes('/yjsgl/common/getSemester')) {
        return { statusCode: 200, headers: {}, toString: () => '{"isSuccess":false,"module":null}' };
      }
      if (req.url.includes('/yjsgl/common/getXsJbxx')) {
        return { statusCode: 200, headers: {}, toString: () => '{"isSuccess":false,"module":null}' };
      }
      throw new Error('Unexpected URL: ' + req.url);
    },
    close() {}
  });

  const session = new GradSession();
  session.studentId = '24S000001';
  session.yjsglCookies.set('JSESSIONID', 'stale-yjsgl');
  session.gcourseCookies.set('JSESSIONID', 'stale-gcourse');

  await assert.rejects(
    GradEasService.fetchTerms(session),
    err => err instanceof GradEasError && err.kind === GradEasErrorKind.YJSGL_EXPIRED
  );
});
