const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('typescript');

const ROOT = path.resolve(__dirname, '..');

function loadTsModule(relPath) {
  const full = path.join(ROOT, relPath);
  const src = fs.readFileSync(full, 'utf8');
  const transpiled = ts.transpileModule(src, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020
    }
  }).outputText;
  const mod = { exports: {} };
  const fn = new Function('exports', 'require', 'module', transpiled);
  fn(mod.exports, require, mod);
  return mod.exports;
}

const ResearchHub = loadTsModule('entry/src/main/ets/feature/research/ResearchHubModels.ets');

test('Profile recommendations match HIT PhD, NSEE Special Program & Regional Base rules', () => {
  const { GradProfileConfig, ResearchHubHelper } = ResearchHub;

  const pNseeZz = new GradProfileConfig();
  pNseeZz.track = 'phd_nsee';
  pNseeZz.baseId = 'zhengzhou';

  assert.equal(ResearchHubHelper.recommendedCreditGoal(pNseeZz.track), 14);
  assert.equal(ResearchHubHelper.recommendedTalkTarget(pNseeZz.track), 10);
  assert.equal(ResearchHubHelper.isPhdOrSpecial(pNseeZz.track), true);
  assert.equal(ResearchHubHelper.isRemoteBase(pNseeZz.baseId), true);
  assert.equal(ResearchHubHelper.effectiveWeatherCityKey(pNseeZz), 'zhengzhou');

  const sources = ResearchHubHelper.recommendedMarketSourceIds(pNseeZz);
  assert.ok(sources.includes('col_nsee'));
  assert.ok(sources.includes('hitgs_engdoc'));
  assert.ok(sources.includes('off_zz'));
  assert.ok(sources.includes('off_hitcam'));
  assert.ok(sources.includes('off_cwc'));

  const keywords = ResearchHubHelper.recommendedRadarKeywords(pNseeZz);
  assert.ok(keywords.includes('盲审'));
  assert.ok(keywords.includes('卓越工程师'));
  assert.ok(keywords.includes('补贴'));

  const pDirect = new GradProfileConfig();
  pDirect.track = 'phd_direct';
  pDirect.baseId = 'harbin';
  assert.equal(ResearchHubHelper.recommendedCreditGoal(pDirect.track), 38);
  assert.equal(ResearchHubHelper.isRemoteBase(pDirect.baseId), false);
});

test('Cultivation templates include blind-review checklist and hithesis/Typst references', () => {
  const { ResearchHubHelper } = ResearchHub;
  const phdList = ResearchHubHelper.createDefaultMilestones('phd_academic');
  const nseeList = ResearchHubHelper.createDefaultMilestones('phd_nsee');
  const masterList = ResearchHubHelper.createDefaultMilestones('master_academic');

  assert.equal(phdList.length, 9);
  assert.equal(nseeList.length, 10);
  assert.equal(masterList.length, 6);

  const nseeBlind = nseeList.find((m) => m.id === 'nsee_blind');
  assert.ok(nseeBlind);
  assert.equal(nseeBlind.checklist.length, 6);
  assert.ok(nseeBlind.checklist.some((c) => c.text.includes('基金号')));
  assert.ok(nseeList.some((m) => m.templateUrl.includes('hithesis')));
});

test('Hero summary prioritizes imminent Rebuttal/Submission DDL over general milestones', () => {
  const { GradProfileConfig, ResearchHubHelper } = ResearchHub;
  const nowMs = new Date(2026, 11, 30, 10, 0, 0).getTime();
  const profile = new GradProfileConfig();
  profile.track = 'phd_nsee';
  profile.baseId = 'suzhou';

  const demoHub = ResearchHubHelper.createDemoHubState('phd_nsee', nowMs);
  const hero = ResearchHubHelper.buildHeroSummary(demoHub, profile, nowMs);

  assert.equal(hero.hasFocus, true);
  assert.equal(hero.targetTab, 'outputs');
  assert.ok(hero.badge.includes('Rebuttal'));
  assert.equal(hero.countdownText, '剩 9 天');
  assert.equal(hero.isUrgent, false);

  // Move rebuttal closer -> becomes urgent
  demoHub.outputs[0].rebuttalDdlYmd = ResearchHubHelper.todayYmd(nowMs + 3 * 86400000);
  const urgentHero = ResearchHubHelper.buildHeroSummary(demoHub, profile, nowMs);
  assert.equal(urgentHero.isUrgent, true);
  assert.equal(urgentHero.countdownText, '剩 3 天');
});

test('Practice Markdown report export & reimbursement summary work accurately', () => {
  const { GradProfileConfig, ResearchHubHelper } = ResearchHub;
  const nowMs = new Date(2026, 11, 30, 10, 0, 0).getTime();
  const profile = new GradProfileConfig();
  profile.track = 'phd_nsee';
  profile.baseId = 'enterprise';
  profile.customBaseName = '航天五院联培基地';
  profile.schoolAdvisor = '张教授';
  profile.enterpriseAdvisor = '李总师';

  const demoHub = ResearchHubHelper.createDemoHubState('phd_nsee', nowMs);
  const md = ResearchHubHelper.exportPracticeReportMarkdown(demoHub.practiceLogs, profile);
  assert.ok(md.includes('航天五院联培基地'));
  assert.ok(md.includes('张教授'));
  assert.ok(md.includes('李总师'));
  assert.ok(md.includes('核心工程进展'));

  const sum = ResearchHubHelper.computeReimbursementSummary(demoHub.reimbursements);
  assert.equal(sum.pendingTotal, 786);
  assert.equal(sum.processingTotal, 1200);
  assert.equal(sum.paidTotal, 0);
  assert.equal(sum.pendingCount, 1);

  const talkTxt = ResearchHubHelper.exportTalksSummaryText(demoHub.talks, 10);
  assert.ok(talkTxt.includes('已累计 2 / 目标 10 次'));
});

test('Verified GitHub portals and regional institute official sites are wired in source files', () => {
  const noticeSvc = fs.readFileSync(
    path.join(ROOT, 'entry/src/main/ets/feature/campus/GradNoticeService.ets'),
    'utf8'
  );
  assert.ok(noticeSvc.includes('https://cwc.hit.edu.cn/WFManager/home3.jsp'));
  assert.ok(noticeSvc.includes('https://ivpn.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('http://hitcam.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('https://wsfwzx.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('https://xg.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('https://git.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('https://pan.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('https://zb.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('https://zri.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('https://cri.hit.edu.cn/'));
  assert.ok(noticeSvc.includes('https://sri.hit.edu.cn/'));

  const marketModels = fs.readFileSync(
    path.join(ROOT, 'entry/src/main/ets/common/model/MarketModels.ets'),
    'utf8'
  );
  assert.ok(marketModels.includes("'https://zri.hit.edu.cn/'"));
  assert.ok(marketModels.includes("'https://cri.hit.edu.cn/'"));
  assert.ok(marketModels.includes("'https://sri.hit.edu.cn/'"));

  const weatherSvc = fs.readFileSync(
    path.join(ROOT, 'entry/src/main/ets/feature/campus/HitWeatherService.ets'),
    'utf8'
  );
  assert.ok(weatherSvc.includes('zhengzhou'));
  assert.ok(weatherSvc.includes('chongqing'));
  assert.ok(weatherSvc.includes('suzhou'));
  assert.ok(weatherSvc.includes('beijing'));
});

test('HitPeopleService decodes reversed EmailText, parses homepage JSON/HTML & AI reports', () => {
  const srcPath = path.join(ROOT, 'entry/src/main/ets/feature/campus/HitPeopleService.ets');
  const rawSrc = fs.readFileSync(srcPath, 'utf8')
    .replace(/import\s+\{[^}]*\}\s+from\s+['"]@kit\.[^'"]+['"];?\r?\n/g, '')
    .replace(/import\s+\{[^}]*\}\s+from\s+['"]\.\.[^'"]+['"];?\r?\n/g, '');
  const stubPrefix = `
    const hilog = { warn() {}, info() {} };
    const rcp = {};
    const MarketIntelService = {
      extractJsonFromAiReply(s) {
        const cleaned = String(s || '').replace(/<think>[\\s\\S]*?<\\/think>/gi, '').trim();
        const m = /\`\`\`(?:json)?\\s*([\\s\\S]*?)\`\`\`/i.exec(cleaned);
        if (m) return m[1].trim();
        const a = cleaned.indexOf('{');
        const b = cleaned.lastIndexOf('}');
        return a >= 0 && b > a ? cleaned.slice(a, b + 1) : cleaned;
      }
    };
  `;
  const transpiled = ts.transpileModule(stubPrefix + rawSrc, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
  }).outputText;
  const mod = { exports: {} };
  new Function('exports', 'require', 'module', transpiled)(mod.exports, require, mod);
  const { HitPeopleService, HitPersonDetail, HitPersonCard } = mod.exports;

  // Reversed HIT homepage email decoding
  assert.equal(HitPeopleService.decodeHomepageEmail('nc.ude.tih@gnahzcz'), 'zczhang@hit.edu.cn');
  assert.equal(HitPeopleService.decodeHomepageEmail('normal@hit.edu.cn'), 'normal@hit.edu.cn');

  // Search JSON parsing
  const cards = HitPeopleService.parseSearchResponse(JSON.stringify({
    code: '200',
    rows: [{
      id: '2069',
      userName: '张志春',
      department: '航天学院',
      url: 'zhangzhichun',
      englishName: 'Zhang Zhichun',
      deptId: '000001',
      browse: '11707',
      browsemonth: '360'
    }]
  }));
  assert.equal(cards.length, 1);
  assert.equal(cards[0].homepageUrl, 'https://homepage.hit.edu.cn/zhangzhichun');
  assert.equal(cards[0].browseCount, 11707);

  // Contact HTML extraction + teacherBody section parsing
  const detail = new HitPersonDetail();
  detail.card = cards[0];
  HitPeopleService.extractProfileContactFromHtml(
    '<div>教授，博士生导师</div><em>邮箱</em><div><p class="EmailText">nc.ude.tih@gnahzcz</p></div><em>地址</em><div><p>科学园2H栋</p></div>',
    detail
  );
  assert.equal(detail.email, 'zczhang@hit.edu.cn');
  assert.equal(detail.office, '科学园2H栋');
  assert.ok(detail.title.includes('博士生导师'));

  const sections = HitPeopleService.parseTeacherBodyHtml(JSON.stringify(
    '<div>基本信息</div><div>张志春，航天学院博士生导师。</div><div>研究领域</div><div>智能材料与结构；结构健康监测</div>'
  ));
  assert.ok(sections.some((s) => s.title === '研究领域' && s.content.includes('结构健康监测')));

  // AI JSON report parsing
  const rep = HitPeopleService.parseAiReportJson(
    '<think>ok</think>```json\n{"oneLineTag":"航天学院智能材料学者","researchFocus":["智能材料","结构健康监测"],"highlights":["长期深耕航天复合材料"],"advisorFit":"适合力学与航空宇航博士合作","contactAdvice":"建议附简历邮件联系"}\n```',
    'deepseek-chat'
  );
  assert.equal(rep.aiGenerated, true);
  assert.equal(rep.oneLineTag, '航天学院智能材料学者');
  assert.equal(rep.researchFocus.length, 2);

  // 360So & TodayHIT web/campus/reputation parsing
  const soItems = HitPeopleService.parseSo360SearchHtml(
    '<li class="res-list"><h3 class="res-title"><a href="https://www.so.com/link?m=1" data-mdurl="https://zhuanlan.zhihu.com/p/123">哈工大<em>秦兵</em>教授导师风评</a></h3><span class="g-c-gray">2025年09月10日 - </span><span class="res-list-summary"><em>秦兵</em>课题组氛围好，学术指导扎实</span><cite>zhuanlan.zhihu.com</cite></li>',
    '秦兵',
    'reputation'
  );
  assert.equal(soItems.length, 1);
  assert.equal(soItems[0].url, 'https://zhuanlan.zhihu.com/p/123');
  assert.ok(soItems[0].snippet.includes('课题组氛围好'));

  const todayItems = HitPeopleService.parseTodayHitPersonHtml(
    '<a href="/article/2026/10/30/114507">杜善义院士未来技术讲坛预告</a>',
    '杜善义'
  );
  assert.equal(todayItems.length, 1);
  assert.equal(todayItems[0].dateText, '2026-10-30');

  const webRep = HitPeopleService.parseWebIntelAiJson(
    '{"backgroundSummary":"深耕自然语言处理[1]","latestUpdates":["[2026] 获国家级教学成果"],"reputationSummary":"公开评价反馈指导耐心[1]","overallAdvice":"建议提前阅读近期ACL论文"}',
    soItems,
    'deepseek-chat'
  );
  assert.equal(webRep.aiGenerated, true);
  assert.equal(webRep.citations.length, 1);
  assert.ok(webRep.reputationSummary.includes('指导耐心'));
});

test('AppGallery compliance: no third-party payment jumps, no querySchemes, pre-consent network gated', () => {
  const modJson = JSON.parse(fs.readFileSync(path.join(ROOT, 'entry/src/main/module.json5'), 'utf8'));
  assert.equal(modJson.module.querySchemes, undefined);

  const cardPage = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/pages/CampusCardPage.ets'), 'utf8');
  assert.ok(!cardPage.includes('weixin://'));
  assert.ok(!cardPage.includes('alipays://'));
  assert.ok(cardPage.includes('https://xyk.hit.edu.cn/cassyno/index'));
  assert.ok(cardPage.includes('pendingRechargeRefresh'));

  const webPage = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/pages/WebBrowserPage.ets'), 'utf8');
  assert.ok(!webPage.includes('weixin://'));
  assert.ok(!webPage.includes('alipays://'));
  assert.ok(!webPage.includes('upwrp://'));

  const homePage = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/pages/Home.ets'), 'utf8');
  assert.ok(homePage.includes('if (this.privacyAccepted)'));
});

test('HarmonyOS API 23/24 phone & PC compatibility: no direct API 26 modifier calls outside GradTheme', () => {
  const etsRoot = path.join(ROOT, 'entry/src/main/ets');
  const walk = (dir) => {
    let out = [];
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) out = out.concat(walk(full));
      else if (ent.name.endsWith('.ets')) out.push(full);
    }
    return out;
  };
  for (const file of walk(etsRoot)) {
    if (file.endsWith('GradTheme.ets')) continue;
    const src = fs.readFileSync(file, 'utf8');
    assert.ok(!src.includes('.barFloatingStyle('), `${file} must not call API 26 .barFloatingStyle() directly`);
    assert.ok(!src.includes('.systemMaterial('), `${file} must not call API 26 .systemMaterial() directly`);
    assert.ok(!src.includes('uiMaterial.ImmersiveStyle.'), `${file} must not touch uiMaterial.ImmersiveStyle directly`);
  }
  const gradTheme = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/common/theme/GradTheme.ets'), 'utf8');
  assert.ok(gradTheme.includes('deviceInfo.sdkApiVersion >= 26'));
  assert.ok(gradTheme.includes('FloatingTabsModifier'));
  assert.ok(gradTheme.includes('SafeSystemMaterialModifier'));
});
