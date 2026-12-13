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

const { MarketAiConfig, MarketIntelItem, MARKET_CATEGORIES, getMarketCategoryMeta } = load('common/model/MarketModels.ets');
const { MarketIntelService } = load('feature/market/MarketIntelService.ets');
const { GradDemoData } = load('feature/demo/GradDemoData.ets');

test('normalizeCategory maps Chinese and English campus intel labels accurately', () => {
  assert.equal(MarketIntelService.normalizeCategory('校园八卦'), 'gossip');
  assert.equal(MarketIntelService.normalizeCategory('吃瓜树洞'), 'gossip');
  assert.equal(MarketIntelService.normalizeCategory('二手买卖'), 'trade');
  assert.equal(MarketIntelService.normalizeCategory('闲置出物'), 'trade');
  assert.equal(MarketIntelService.normalizeCategory('校园福利/补贴'), 'perk');
  assert.equal(MarketIntelService.normalizeCategory('婚恋脱单'), 'dating');
  assert.equal(MarketIntelService.normalizeCategory('交友捞人'), 'dating');
  assert.equal(MarketIntelService.normalizeCategory('unknown'), 'other');
  assert.equal(MARKET_CATEGORIES.length, 5);
  assert.equal(getMarketCategoryMeta('trade').label, '二手买卖');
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
                    category: 'dating',
                    title: '研二寻羽毛球搭子与交友',
                    summary: '正心体育馆周末约球交友',
                    highlights: ['研二', '羽毛球'],
                    tags: ['脱单'],
                    publishedAt: '今天 19:00',
                    heatScore: 76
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
  cfg.watchKeywords = ['羽毛球'];

  const res = await MarketIntelService.summarizeWithAi(
    '【八卦】学苑楼新窗口排队很久...\n【交友】周末正心打羽毛球寻搭子...',
    '校园集市网页',
    'https://c.zanao.com/',
    cfg
  );

  assert.equal(captured.length, 1);
  assert.equal(captured[0].url, 'https://api.deepseek.com/v1/chat/completions');
  assert.equal(captured[0].headers.Authorization, 'Bearer sk-test-token');
  assert.equal(res.digestSummary, '本期共整理 2 条高价值校园动态');
  assert.equal(res.items.length, 2);
  assert.equal(res.items[0].category, 'gossip');
  assert.equal(res.items[1].category, 'dating');
  assert.equal(res.items[1].sourceUrl, 'https://c.zanao.com/');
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
          sourceLabel: '私有集市日报',
          digestSummary: '今日精选福利与二手信息',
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
  assert.equal(res.sourceLabel, '私有集市日报');
  assert.equal(res.items.length, 1);
  assert.equal(res.items[0].category, 'perk');
});

test('Demo market intel covers all 4 core campus categories', () => {
  const items = GradDemoData.createDemoMarketItems();
  const meta = GradDemoData.createDemoMarketMeta();
  const cats = new Set(items.map(i => i.category));
  assert.ok(cats.has('gossip'));
  assert.ok(cats.has('trade'));
  assert.ok(cats.has('perk'));
  assert.ok(cats.has('dating'));
  assert.ok(meta.digestSummary.length > 10);
});
