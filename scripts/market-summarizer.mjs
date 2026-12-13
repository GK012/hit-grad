#!/usr/bin/env node
/**
 * market-summarizer.mjs — 零第三方依赖的校园情报 AI 汇总脚本（Node.js 18+）。
 *
 * 读取任意本地原始帖子文本（.txt / .md / .json），调用 OpenAI 兼容大模型去噪、分类并提炼要点，
 * 生成符合 docs/MARKET_FEED_SPEC.md 协议的 JSON 订阅源文件，供工大研助手「情报」板块直接订阅。
 *
 * 用法示例（PowerShell）：
 *   $env:AI_BASE_URL = "https://api.deepseek.com/v1"
 *   $env:AI_API_KEY  = "sk-xxxx"
 *   $env:AI_MODEL    = "deepseek-chat"
 *   node scripts/market-summarizer.mjs --input raw.txt --output market-feed.json --source "校园集市日报" --keywords "显示器,补贴"
 */
import fs from 'node:fs';
import path from 'node:path';

function parseArgs(argv) {
  const args = {
    input: '',
    output: 'market-feed.json',
    source: '校园集市 AI 日报',
    keywords: '',
    hint: ''
  };
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    const v = argv[i + 1] ?? '';
    if (k === '--input' || k === '-i') { args.input = v; i++; }
    else if (k === '--output' || k === '-o') { args.output = v; i++; }
    else if (k === '--source' || k === '-s') { args.source = v; i++; }
    else if (k === '--keywords' || k === '-k') { args.keywords = v; i++; }
    else if (k === '--hint') { args.hint = v; i++; }
  }
  return args;
}

function extractJson(text) {
  let cleaned = String(text ?? '').replace(/<think>[\s\S]*?<\/think>/gi, '').trim();
  const fence = /```(?:json)?\s*([\s\S]*?)```/i.exec(cleaned);
  if (fence && fence[1].trim()) cleaned = fence[1].trim();
  const objStart = cleaned.indexOf('{');
  const objEnd = cleaned.lastIndexOf('}');
  if (objStart >= 0 && objEnd > objStart) {
    return cleaned.slice(objStart, objEnd + 1);
  }
  return cleaned;
}

function normalizeCategory(raw) {
  const s = String(raw ?? '').trim().toLowerCase();
  if (s === 'gossip' || s.includes('八卦') || s.includes('吃瓜') || s.includes('树洞')) return 'gossip';
  if (s === 'trade' || s.includes('二手') || s.includes('买卖') || s.includes('闲置') || s.includes('求购')) return 'trade';
  if (s === 'perk' || s.includes('福利') || s.includes('羊毛') || s.includes('补贴') || s.includes('讲座')) return 'perk';
  if (s === 'dating' || s.includes('婚恋') || s.includes('脱单') || s.includes('交友') || s.includes('征友')) return 'dating';
  return 'other';
}

async function main() {
  const args = parseArgs(process.argv);
  if (!args.input) {
    console.error('用法: node scripts/market-summarizer.mjs --input <原始文本或JSON> [--output market-feed.json] [--source 来源名] [--keywords 词1,词2]');
    process.exit(1);
  }

  const baseUrl = (process.env.AI_BASE_URL || 'https://api.deepseek.com/v1').replace(/\/+$/, '');
  const apiKey = (process.env.AI_API_KEY || '').trim();
  const model = (process.env.AI_MODEL || 'deepseek-chat').trim();
  if (!apiKey) {
    console.error('错误: 请通过环境变量 AI_API_KEY 提供 OpenAI 兼容接口密钥（切勿写入代码仓库）。');
    process.exit(1);
  }

  const rawText = fs.readFileSync(path.resolve(args.input), 'utf8').trim();
  if (rawText.length < 8) {
    console.error('错误: 输入文件内容过短。');
    process.exit(1);
  }

  const systemPrompt = [
    '你是「工大研助手」的校园情报分析助手，服务于哈尔滨工业大学（本部）研究生。',
    '请从原始帖子文本中过滤广告、重复刷屏与水帖，按以下 5 类提炼有价值的校园信息：',
    '- gossip：校园八卦（热议事件、吃瓜、避雷吐槽）',
    '- trade：二手买卖（闲置出物、求购、转租、拼单；highlights 提取价格、校区、成色）',
    '- perk：校园福利（免费福利、补贴、讲座打卡、兼职实习；highlights 提取截止时间/条件）',
    '- dating：婚恋交友（脱单征友、寻搭子；highlights 提取性别/年级/关键要求）',
    '- other：校园综合（失物招领、攻略求助等）',
    '严格只输出一个合法 JSON 对象：',
    '{"digestSummary":"1-2句总览","items":[{"category":"gossip|trade|perk|dating|other","title":"标题","summary":"2-3句摘要","highlights":["要点"],"tags":["标签"],"sourceUrl":"","publishedAt":"时间","heatScore":75}]}'
  ].join('\n');

  let userPrompt = `来源：${args.source}\n`;
  if (args.keywords) userPrompt += `重点关注关键词：${args.keywords}\n`;
  if (args.hint) userPrompt += `额外偏好：${args.hint}\n`;
  userPrompt += `\n原始文本如下（最多提炼 20 条最有价值的情报）：\n---\n${rawText.slice(0, 20000)}`;

  const endpoint = baseUrl.endsWith('/chat/completions') ? baseUrl : `${baseUrl}/chat/completions`;
  const resp = await fetch(endpoint, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'Authorization': `Bearer ${apiKey}`
    },
    body: JSON.stringify({
      model,
      temperature: 0.2,
      messages: [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userPrompt }
      ]
    })
  });

  if (!resp.ok) {
    const errText = await resp.text();
    console.error(`AI 请求失败 (HTTP ${resp.status}): ${errText.slice(0, 300)}`);
    process.exit(1);
  }

  const data = await resp.json();
  const content = data?.choices?.[0]?.message?.content ?? '';
  const parsed = JSON.parse(extractJson(content));
  const nowIso = new Date().toISOString();
  const rawItems = Array.isArray(parsed) ? parsed : (Array.isArray(parsed.items) ? parsed.items : []);

  const feed = {
    version: 1,
    sourceLabel: args.source,
    generatedAt: nowIso,
    digestSummary: typeof parsed.digestSummary === 'string' ? parsed.digestSummary : '',
    items: rawItems.map((it, idx) => ({
      id: it.id || `feed_${Date.now()}_${idx}`,
      category: normalizeCategory(it.category),
      title: String(it.title || '').trim(),
      summary: String(it.summary || '').trim(),
      highlights: Array.isArray(it.highlights) ? it.highlights.map(String) : [],
      tags: Array.isArray(it.tags) ? it.tags.map(String) : [],
      sourceName: String(it.sourceName || args.source).trim(),
      sourceUrl: String(it.sourceUrl || '').trim(),
      publishedAt: String(it.publishedAt || '').trim(),
      heatScore: Number.isFinite(Number(it.heatScore)) ? Math.max(0, Math.min(100, Math.round(Number(it.heatScore)))) : 65
    })).filter(it => it.title.length > 0 || it.summary.length > 0)
  };

  const outPath = path.resolve(args.output);
  fs.writeFileSync(outPath, JSON.stringify(feed, null, 2), 'utf8');
  console.log(`已生成标准校园情报订阅源：${outPath}（共 ${feed.items.length} 条）`);
}

main().catch(err => {
  console.error(err);
  process.exit(1);
});
