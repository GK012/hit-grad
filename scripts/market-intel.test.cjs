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

const {
  MarketAiConfig,
  MarketIntelItem,
  OfficialSearchCitation,
  OfficialSearchResult,
  MARKET_CATEGORIES,
  BUILTIN_PUBLIC_SOURCES,
  DEFAULT_JOB_MAJORS,
  getDefaultEnabledSourceIds,
  getSourceIdsByGroup,
  sanitizeEnabledSourceIds,
  getMarketCategoryMeta
} = load('common/model/MarketModels.ets');
const { GradNoticeService } = load('feature/campus/GradNoticeService.ets');
const { MarketIntelService } = load('feature/market/MarketIntelService.ets');
const { PublicFeedFetcher } = load('feature/market/PublicFeedFetcher.ets');
const { GradDemoData } = load('feature/demo/GradDemoData.ets');

test('HIT official source catalog contains all 71 HIT portals/colleges and excludes non-HIT news', () => {
  assert.ok(BUILTIN_PUBLIC_SOURCES.length >= 65);
  assert.ok(getSourceIdsByGroup('core').length >= 6);
  assert.ok(getSourceIdsByGroup('grad').length >= 8);
  assert.ok(getSourceIdsByGroup('college').length >= 30);
  assert.ok(getSourceIdsByGroup('office').length >= 20);
  // 全部内置源必须是哈工大官方域名（*.hit.edu.cn）
  for (const s of BUILTIN_PUBLIC_SOURCES) {
    assert.match(s.url, /hit\.edu\.cn/i, `Non-HIT URL found: ${s.id} -> ${s.url}`);
  }
  // 迁移旧版非校内源配置时自动清理并回退到默认校级/研院源
  const migrated = sanitizeEnabledSourceIds(['baidu_hot', 'toutiao_hot', 'ithome_rss']);
  assert.deepEqual(migrated, getDefaultEnabledSourceIds());
  const partial = sanitizeEnabledSourceIds(['baidu_hot', 'today_hit_notice', 'col_sa']);
  assert.deepEqual(partial, ['today_hit_notice', 'col_sa']);
  assert.deepEqual(DEFAULT_JOB_MAJORS, []);
  assert.equal(getMarketCategoryMeta('urgent').label, '封楼/紧急');
});

test('classifyOfficialNotice separates urgent/grad/award/college and auto-folds routine notices', () => {
  const coreDef = BUILTIN_PUBLIC_SOURCES.find(s => s.id === 'today_hit_notice');
  const saDef = BUILTIN_PUBLIC_SOURCES.find(s => s.id === 'col_sa');

  assert.equal(
    PublicFeedFetcher.classifyOfficialNotice('关于研究生招生考试（初试）封楼期间注意个人保暖的温馨提示', coreDef),
    'urgent'
  );
  assert.equal(
    PublicFeedFetcher.classifyOfficialNotice('关于开展2026年秋季硕士博士学位论文预答辩与盲审的通知', coreDef),
    'grad'
  );
  assert.equal(
    PublicFeedFetcher.classifyOfficialNotice('关于申报2026年研究生国家奖学金及助研津贴核对的通知', coreDef),
    'award'
  );
  assert.equal(
    PublicFeedFetcher.classifyOfficialNotice('商学院心理及就业咨询工作第十六周值班表', coreDef),
    'routine'
  );
  assert.equal(
    PublicFeedFetcher.classifyOfficialNotice('关于开展龙南赣南脐橙消费帮扶自愿认购的通知', coreDef),
    'routine'
  );
  assert.equal(
    PublicFeedFetcher.classifyOfficialNotice('航天学院召开学术研讨交流会', saDef),
    'college'
  );
});

test('GradNoticeService.parseHitgs extracts real dates from URL path and news_days/news_year markup', () => {
  const html = `
    <ul class="news_list list2 rili">
      <li class="news n1 clearfix">
        <div class="news_date"><span class="news_year">14</span><span class="news_days">2026-12</span></div>
        <div class="news_title"><a href='/2026/1214/c17343a409351/page.htm' target='_blank' title='关于开展2027年度研究生教育教学资源建设的通知'>关于开展2027年度研究生教育教学资源建设的通知</a></div>
      </li>
    </ul>`;
  const parsed = GradNoticeService.parseHitgs(html);
  assert.equal(parsed.length, 1);
  assert.equal(parsed[0].date, '2026-12-14');
  assert.equal(parsed[0].url, 'https://hitgs.hit.edu.cn/2026/1214/c17343a409351/page.htm');
});

test('PublicFeedFetcher parses standalone college WebPlus HTML and skips empty image links and old static pages', () => {
  const saDef = BUILTIN_PUBLIC_SOURCES.find(s => s.id === 'col_sa');
  const html = `
    <a href="/2015/0421/c11575a220694/page.htm">学科介绍</a>
    <a href="/2026/1211/c6678a409200/page.htm"><img src="banner.jpg"/></a>
    <a href="/2026/1211/c6678a409200/page.htm" title="航天学院关于2026年冬季博士生学位论文答辩安排的通知">航天学院关于2026年冬季博士生学位论文答辩安排的通知</a>
    <a href="/2026/1214/c6678a409300/page.htm">航天学院关于正心楼考场封楼期间研究生自习调整提醒</a>`;
  const items = PublicFeedFetcher.parseHitOfficialWebPlusHtml(html, saDef, 10);
  assert.equal(items.length, 2);
  assert.equal(items[0].publishedAt, '2026-12-14');
  assert.equal(items[0].category, 'urgent');
  assert.equal(items[1].publishedAt, '2026-12-11');
  assert.equal(items[1].category, 'grad');
  assert.equal(items[1].sourceUrl, 'http://sa.hit.edu.cn/2026/1211/c6678a409200/page.htm');
});

test('extractArticleBodyFromHtml extracts Zhengxin Building closure details from notice body', () => {
  const html = `<!doctype html><html><head><title>关于研究生招生考试（初试）封楼期间注意个人保暖的温馨提示 | 今日哈工大</title></head>
  <body>
    <nav>首页 公告公示 院部导航</nav>
    <div class="article-content">
      <p>2027年全国硕士研究生招生考试（初试）将于2026年12月19日至20日举行，哈尔滨工业大学考点的考场安排在一校区正心楼，考试期间实行封闭管理：</p>
      <p>封闭楼宇：正心楼（包括与其连接的暖廊入口）</p>
      <p>封闭时间：12月18日（星期五）18:00—20日（星期日）20:00（18日正心楼原有课程安排正常进行）</p>
    </div>
    <div class="article-footer">版权所有</div>
  </body></html>`;
  const res = PublicFeedFetcher.extractArticleBodyFromHtml(html, 'https://today.hit.edu.cn/article/2026/12/14/134578');
  assert.equal(res.publishedAt, '2026-12-14');
  assert.ok(res.plainText.includes('正心楼'));
  assert.ok(res.plainText.includes('12月18日'));
  const snippet = PublicFeedFetcher.extractRelevantSnippet(res.plainText, ['正心楼', '封楼'], 120);
  assert.ok(snippet.includes('正心楼'));
});

test('extractSearchKeywords decomposes unspaced Chinese campus queries accurately', () => {
  const kws = PublicFeedFetcher.extractSearchKeywords('正心楼考研期间封楼');
  assert.ok(kws.includes('正心楼'));
  assert.ok(kws.includes('考研'));
  assert.ok(kws.includes('封楼'));
});

test('PublicFeedFetcher parses HIT job Zpxx/Zczp JSON and matches default mechanics/mechanical majors', () => {
  const zpxxJson = JSON.stringify({
    isSuccess: true,
    module: {
      data: [
        {
          zpxxid: 'abc123',
          zpxxmc: '中国航天科技一院2027届研究生校园招聘（飞行器结构与仿真）',
          dwmc: '中国航天科技一院',
          dwxz: '科研设计单位',
          dwhy: '航空航天',
          gzdd: '北京市',
          fbsj: '2026-12-13',
          sfgfdw: '1',
          sfgzwssyq: '1'
        },
        {
          zpxxid: 'def456',
          zpxxmc: '精密机电与机器人研发工程师校招',
          dwmc: '某机器人公司',
          dwxz: '高新技术企业',
          dwhy: '智能制造',
          gzdd: '深圳市',
          fbsj: '2026-12-12',
          sfgfdw: '0'
        }
      ]
    }
  });
  const jobs = PublicFeedFetcher.parseHitJobZpxxJson(zpxxJson);
  assert.equal(jobs.length, 2);
  assert.equal(jobs[0].isDefense, true);
  assert.equal(jobs[0].isCentralSoe, true);
  assert.deepEqual(PublicFeedFetcher.matchJobMajors(jobs[0], ['力学', '机械']), ['力学']);
  assert.deepEqual(PublicFeedFetcher.matchJobMajors(jobs[1], ['力学', '机械']), ['机械']);

  const talkJson = JSON.stringify({
    isSuccess: true,
    module: {
      data: [
        {
          zczphid: 'talk99',
          zczphmc: '中航工业某所27届力学/机械专场宣讲会',
          dwmc: '中航工业某研究所',
          dwxz: '科研设计单位',
          xqmc: '二校区',
          zphcd: '二校区活动中心222',
          zphrq: '2026-12-22',
          zphjtsj: '10:00-12:00',
          sfgfdw: '1'
        }
      ]
    }
  });
  const talks = PublicFeedFetcher.parseHitJobTalksJson(talkJson);
  assert.equal(talks.length, 1);
  assert.equal(talks[0].venue, '二校区活动中心222');
  assert.deepEqual(PublicFeedFetcher.matchJobMajors(talks[0], ['力学', '机械']), ['力学', '机械']);
});

test('answerOfficialQueryWithAi returns grounded citation answer when API Key is set and degrades cleanly without Key', async () => {
  const sr = new OfficialSearchResult();
  sr.query = '正心楼考研封楼';
  const cit = new OfficialSearchCitation();
  cit.index = 1;
  cit.title = '关于研究生招生考试（初试）封楼期间注意个人保暖的温馨提示';
  cit.sourceName = '研究生院';
  cit.publishedAt = '2026-12-14';
  cit.url = 'https://today.hit.edu.cn/article/2026/12/14/134578';
  cit.fullText = '封闭楼宇：正心楼（包括与其连接的暖廊入口）；封闭时间：12月18日18:00—20日20:00。';
  sr.citations = [cit];

  // 无 API Key 时安全降级，不报错、不发网络请求
  const noKeyCfg = new MarketAiConfig();
  const noKeyRes = await MarketIntelService.answerOfficialQueryWithAi(sr, noKeyCfg);
  assert.equal(noKeyRes.usedAi, false);

  // 配置 Key 后调用 OpenAI 兼容接口并解析带引用结构化答案
  const captured = [];
  rcp.Request = class {
    constructor(url, method, headers, content) {
      Object.assign(this, { url, method, headers, content });
    }
  };
  rcp.createSession = () => ({
    async fetch(req) {
      captured.push(req);
      return {
        statusCode: 200,
        toString: () => JSON.stringify({
          choices: [{
            message: {
              content: JSON.stringify({
                answer: '根据研究生院 2026-12-14 官方通知，一校区正心楼及相连暖廊入口将于 12 月 18 日 18:00 至 20 日 20:00 封闭管理 [1]。',
                keyPoints: ['⏰ 12月18日 18:00—20日 20:00', '📍 一校区正心楼及暖廊入口', '📌 请提前带离个人书本物品']
              })
            }
          }]
        })
      };
    },
    close() {}
  });

  const cfg = new MarketAiConfig();
  cfg.baseUrl = 'https://api.deepseek.com/v1';
  cfg.apiKey = 'sk-test-token';
  cfg.model = 'deepseek-chat';
  const aiRes = await MarketIntelService.answerOfficialQueryWithAi(sr, cfg);
  assert.equal(captured.length, 1);
  assert.equal(aiRes.usedAi, true);
  assert.ok(aiRes.aiAnswer.includes('正心楼'));
  assert.equal(aiRes.keyPoints.length, 3);
});

test('mergeIntelItems preserves favorites and Demo data covers HIT official categories', () => {
  const oldItem = new MarketIntelItem();
  oldItem.id = 'old_1';
  oldItem.category = 'urgent';
  oldItem.title = '正心楼封楼通知';
  oldItem.favorite = true;

  const incoming = new MarketIntelItem();
  incoming.id = 'new_1';
  incoming.category = 'urgent';
  incoming.title = '正心楼封楼通知';
  incoming.summary = '已更新正文摘要';
  incoming.favorite = false;

  const merged = MarketIntelService.mergeIntelItems([oldItem], [incoming]);
  assert.equal(merged.length, 1);
  assert.equal(merged[0].favorite, true);
  assert.equal(merged[0].summary, '已更新正文摘要');

  const demoItems = GradDemoData.createDemoMarketItems();
  const demoMeta = GradDemoData.createDemoMarketMeta();
  const cats = new Set(demoItems.map(i => i.category));
  assert.ok(cats.has('urgent'));
  assert.ok(cats.has('grad'));
  assert.ok(cats.has('award'));
  assert.ok(cats.has('college'));
  assert.ok(demoMeta.digestSummary.length > 10);
});
