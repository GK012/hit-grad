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
  HitJobItem,
  MARKET_CATEGORIES,
  BUILTIN_PUBLIC_SOURCES,
  DEFAULT_JOB_MAJORS,
  getMarketCategoryMeta
} = load('common/model/MarketModels.ets');
const { MarketIntelService } = load('feature/market/MarketIntelService.ets');
const { PublicFeedFetcher } = load('feature/market/PublicFeedFetcher.ets');
const { GradDemoData } = load('feature/demo/GradDemoData.ets');

test('normalizeCategory maps multi-column Chinese and English labels accurately', () => {
  assert.equal(MarketIntelService.normalizeCategory('校园八卦'), 'gossip');
  assert.equal(MarketIntelService.normalizeCategory('吃瓜树洞'), 'gossip');
  assert.equal(MarketIntelService.normalizeCategory('研究院/联培'), 'lianpei');
  assert.equal(MarketIntelService.normalizeCategory('导师避雷'), 'mentor');
  assert.equal(MarketIntelService.normalizeCategory('实习避雷'), 'avoid');
  assert.equal(MarketIntelService.normalizeCategory('校内动态'), 'campus');
  assert.equal(MarketIntelService.normalizeCategory('全网热议'), 'hot');
  assert.equal(MarketIntelService.normalizeCategory('科技AI'), 'tech');
  assert.equal(MarketIntelService.normalizeCategory('二手买卖'), 'trade');
  assert.equal(MarketIntelService.normalizeCategory('校园福利/补贴'), 'perk');
  assert.equal(MarketIntelService.normalizeCategory('婚恋脱单'), 'dating');
  assert.equal(MarketIntelService.normalizeCategory('unknown'), 'other');
  assert.ok(MARKET_CATEGORIES.length >= 10);
  assert.equal(getMarketCategoryMeta('lianpei').label, '研究院/联培');
  assert.deepEqual(DEFAULT_JOB_MAJORS, ['力学', '机械']);
  assert.ok(BUILTIN_PUBLIC_SOURCES.length >= 15);
});

test('extractJsonFromAiReply strips <think> blocks and markdown fences cleanly', () => {
  const reply = `<think>先分析一下有哪些二手和八卦帖子...</think>
好的，以下是整理结果：
\`\`\`json
{"digestSummary":"今日概要","items":[{"category":"二手","title":"出显示器","summary":"27寸2K","highlights":["500元"],"heatScore":88}]}
\`\`\`
祝使用愉快！`;
  const extracted = MarketIntelService.extractJsonFromAiReply(reply);
  const parsed = MarketIntelService.parseFeedJson(extracted, '测试源', 'https://example.com');
  assert.equal(parsed.digestSummary, '今日概要');
  assert.equal(parsed.items.length, 1);
  assert.equal(parsed.items[0].category, 'trade');
  assert.equal(parsed.items[0].title, '出显示器');
  assert.equal(parsed.items[0].sourceUrl, 'https://example.com');
  assert.equal(parsed.items[0].heatScore, 88);
});

test('mergeIntelItems deduplicates by category+title while preserving favorites', () => {
  const oldItem = new MarketIntelItem();
  oldItem.id = 'old_1';
  oldItem.category = 'trade';
  oldItem.title = '出 27 寸显示器';
  oldItem.summary = '旧摘要';
  oldItem.favorite = true;

  const newDup = new MarketIntelItem();
  newDup.id = 'new_1';
  newDup.category = 'trade';
  newDup.title = '出27寸显示器';
  newDup.summary = '更新后的摘要';
  newDup.favorite = false;

  const newUnique = new MarketIntelItem();
  newUnique.id = 'new_2';
  newUnique.category = 'perk';
  newUnique.title = '研院讲座打卡';
  newUnique.summary = '周五下午 2 点';

  const merged = MarketIntelService.mergeIntelItems([oldItem], [newDup, newUnique]);
  assert.equal(merged.length, 2);
  assert.equal(merged[0].summary, '更新后的摘要');
  assert.equal(merged[0].favorite, true);
  assert.equal(merged[1].category, 'perk');
});

test('matchWatchKeywords and parseKeywordsInput detect radar hits across title/summary/highlights', () => {
  const keywords = MarketIntelService.parseKeywordsInput('显示器, 补贴，羽毛球; 显示器');
  assert.deepEqual(keywords, ['显示器', '补贴', '羽毛球']);

  const item = new MarketIntelItem();
  item.title = '毕业出 27 寸 IPS 显示器';
  item.summary = '科学园自提';
  item.highlights = ['附赠羽毛球拍一只'];

  const hits = MarketIntelService.matchWatchKeywords(item, keywords);
  assert.deepEqual(hits, ['显示器', '羽毛球']);
});

test('PublicFeedFetcher parses RSS 2.0 and Atom XML feeds cleanly', () => {
  const rss = `<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel>
    <item><title><![CDATA[AI 模型推理提速 3 倍]]></title><link>https://example.com/a1</link>
    <description><![CDATA[<p>最新开源推理框架发布</p>]]></description><pubDate>Sun, 13 Dec 2026 12:00:00 GMT</pubDate></item>
  </channel></rss>`;
  const items = PublicFeedFetcher.parseRssOrAtomXml(rss, '量子位 AI', 'tech');
  assert.equal(items.length, 1);
  assert.equal(items[0].title, 'AI 模型推理提速 3 倍');
  assert.equal(items[0].sourceUrl, 'https://example.com/a1');
  assert.equal(items[0].category, 'tech');

  const atom = `<?xml version="1.0"?><feed><entry><title>科技周刊第 380 期</title>
    <link href="https://example.com/w380"/><summary>本周开源工具推荐</summary>
    <updated>2026-12-13T10:00:00Z</updated></entry></feed>`;
  const atomItems = PublicFeedFetcher.parseRssOrAtomXml(atom, '阮一峰周刊', 'tech');
  assert.equal(atomItems.length, 1);
  assert.equal(atomItems[0].sourceUrl, 'https://example.com/w380');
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
  assert.equal(jobs[0].url, 'https://job.hit.edu.cn/zhxy-xszyfzpt/zpxx/zpxxxq?id=abc123');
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
  assert.equal(talks[0].kind, 'talk');
  assert.equal(talks[0].venue, '二校区活动中心222');
  assert.deepEqual(PublicFeedFetcher.matchJobMajors(talks[0], ['力学', '机械']), ['力学', '机械']);
});

test('PublicFeedFetcher parses HIT campus gossip & lianpei community discussions and filters non-HIT noise', () => {
  const biliJson = JSON.stringify({
    code: 0,
    data: {
      result: [
        {
          bvid: 'BV1hitlianpei',
          title: '<em>哈工大</em>郑州研究院联培真实体验与避雷',
          description: '分享一下郑州基地宿舍、补助和课题组日常',
          author: '工大研二学长',
          pubdate: 1765600000,
          play: 15200,
          tag: '哈工大,联培,研究院'
        },
        {
          bvid: 'BV1noise',
          title: '完全无关的美食探店视频',
          description: '今天吃火锅',
          author: '美食号',
          pubdate: 1765600000,
          play: 500,
          tag: '美食'
        }
      ]
    }
  });
  const parsed = PublicFeedFetcher.parseBilibiliSearchJson(biliJson, 'B站社区');
  assert.equal(parsed.length, 1);
  assert.equal(parsed[0].category, 'lianpei');
  assert.equal(parsed[0].channel, 'gossip');
  assert.equal(parsed[0].title, '哈工大郑州研究院联培真实体验与避雷');
  assert.equal(parsed[0].sourceUrl, 'https://www.bilibili.com/video/BV1hitlianpei');
  assert.equal(PublicFeedFetcher.classifyHitGossipCategory('哈工大某课题组导师选导避雷'), 'mentor');
  assert.equal(PublicFeedFetcher.classifyHitGossipCategory('哈工大暑期实习体验劝退'), 'avoid');
});

test('summarizeWithAi calls OpenAI-compatible chat/completions and parses structured intel', async () => {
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
                digestSummary: '本期共整理 2 条高价值校园动态',
                items: [
                  {
                    category: 'gossip',
                    title: '一校区食堂上新测评',
                    summary: '同学普遍反馈砂锅好吃但排队久',
                    highlights: ['一校区学苑楼', '建议错峰'],
                    tags: ['食堂'],
                    publishedAt: '今天 18:00',
                    heatScore: 90
                  },
                  {
                    category: 'lianpei',
                    title: '苏州研究院联培宿舍体验反馈',
                    summary: '社区讨论联培住宿条件与通勤安排',
                    highlights: ['苏州研究院', '仅供参考'],
                    tags: ['联培'],
                    publishedAt: '今天 19:00',
                    heatScore: 82
                  }
                ]
              })
            }
          }]
        })
      };
    },
    close() {}
  });

  const cfg = new MarketAiConfig();
  cfg.baseUrl = 'https://api.deepseek.com/v1/';
  cfg.apiKey = 'sk-test-token';
  cfg.model = 'deepseek-chat';
  cfg.watchKeywords = ['联培'];

  const res = await MarketIntelService.summarizeWithAi(
    '【八卦】学苑楼新窗口排队很久...\n【联培】苏州研究院宿舍讨论...',
    '公开社区',
    'https://today.hit.edu.cn/',
    cfg
  );

  assert.equal(captured.length, 1);
  assert.equal(captured[0].url, 'https://api.deepseek.com/v1/chat/completions');
  assert.equal(captured[0].headers.Authorization, 'Bearer sk-test-token');
  assert.equal(res.digestSummary, '本期共整理 2 条高价值校园动态');
  assert.equal(res.items.length, 2);
  assert.equal(res.items[0].category, 'gossip');
  assert.equal(res.items[1].category, 'lianpei');
});

test('fetchFeedFromUrl supports custom Authorization header and parses standard feed JSON', async () => {
  let seenAuth = '';
  rcp.Request = class {
    constructor(url, method, headers, content) {
      Object.assign(this, { url, method, headers, content });
    }
  };
  rcp.createSession = () => ({
    async fetch(req) {
      seenAuth = req.headers.Authorization || '';
      return {
        statusCode: 200,
        toString: () => JSON.stringify({
          version: 1,
          sourceLabel: '私有情报日报',
          digestSummary: '今日精选福利与动态',
          items: [
            {
              id: 'f1',
              category: 'perk',
              title: '周末学术报告签到福利',
              summary: '活动中心 201 签到计次数',
              highlights: ['活动中心 201', '周五截止']
            }
          ]
        })
      };
    },
    close() {}
  });

  const cfg = new MarketAiConfig();
  cfg.feedUrl = 'https://private.example.com/market-feed.json';
  cfg.feedAuthHeader = 'Bearer secret-feed-key';

  const res = await MarketIntelService.fetchFeedFromUrl(cfg);
  assert.equal(seenAuth, 'Bearer secret-feed-key');
  assert.equal(res.sourceLabel, '私有情报日报');
  assert.equal(res.items.length, 1);
  assert.equal(res.items[0].category, 'perk');
});

test('Demo market intel covers core categories', () => {
  const items = GradDemoData.createDemoMarketItems();
  const meta = GradDemoData.createDemoMarketMeta();
  const cats = new Set(items.map(i => i.category));
  assert.ok(cats.has('gossip'));
  assert.ok(cats.has('trade'));
  assert.ok(cats.has('perk'));
  assert.ok(cats.has('dating'));
  assert.ok(meta.digestSummary.length > 10);
});
