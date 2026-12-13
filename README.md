<p align="center">
  <img src="AppScope/resources/base/media/app_icon.png" width="112" alt="工大研助手 / HIT Grad Icon">
</p>

<h1 align="center">工大研助手 · HIT Grad</h1>

<p align="center">
  <b>哈尔滨工业大学（本部）研究生专属 HarmonyOS NEXT 原生客户端（内置三专栏 AI 情报与就业看板）</b><br>
  <b>A lightweight, native HarmonyOS NEXT (ArkTS / ArkUI) companion app tailored exclusively for Harbin Institute of Technology (Main Campus) graduate students — featuring a 3-column AI Realtime Intel, HIT Graduate Jobs, and Campus Sentiment Hub.</b>
</p>

<p align="center">
  <a href="#-中文介绍">中文介绍</a> ·
  <a href="#-english-introduction">English</a> ·
  <a href="#-校园集市-ai-情报板块campus-market-ai-intel">AI 情报 / AI Intel</a> ·
  <a href="#-下载-hap-与编译安装">下载与安装 / Download &amp; Build</a>
</p>

---

## 🇨🇳 中文介绍

### 项目简介

**工大研助手（HIT Grad）** 是一款专为 **哈尔滨工业大学（本部）研究生** 打造的纯原生 HarmonyOS NEXT（ArkTS / ArkUI）应用，零第三方商业 SDK、纯本机存储。

应用底部采用 **5 大核心标签页**（`今日` / `课表` / `情报` / `教务` / `我的`），聚焦研究生日常最高频刚需：课表与作息、成绩与绩点、**校园集市 AI 情报聚合**、科研/组会/考试待办、研究生院与今日哈工大通知、场地课表与系统日历同步，同时彻底根治了本部研究生教务「已登录却误报教务登录已过期」的顽疾。

### 核心功能

| 模块 | 说明 |
| :--- | :--- |
| **今日（Today）** | 自动计算当前教学周，首页 Hero 卡片展示正在进行/下一节课程倒计时，按时间轴列出今日全部课程，并集成近期考试与科研/课程待办快捷勾选。 |
| **课表（Timetable）** | 内置哈工大本部研究生官方 12 节作息（`08:00–22:30`），7×12 周课表网格、周次切换、课程详情与删除、手动添加课程/课题组组会、一键教务导入。 |
| **情报（3-Column AI Intel）** | **底部独立三专栏看板**：① **AI 实时**（校内官网 + B站/百度/头条/澎湃/知乎热榜 + IT之家/量子位/少数派/掘金等 18 个公开源与自定义 RSS 并发抓取，支持无 Key 看实时流与一键 AI 精编）；② **哈工大就业**（直连 `job.hit.edu.cn` 招聘信息/专场宣讲/公告 + 今日哈工大招聘栏，默认适配 **力学 / 机械** 研究生并支持自由增删专业关键词）；③ **校园吃瓜**（公开社区哈工大吐槽、导师科研、实习避雷与异地研究院/联培舆论实时检索，仅供参考）。 |
| **本部研究生教务同步** | 专为本部研究生设计的**三步自动登录与双系统会话机制**：统一认证 → 研究生管理系统 (`yjsgl`) 校验 → 同 ArkWeb 自动预桥接研究生课程系统 (`gcourse`)；原生直连失败时自动切入页内网页通道直采课表与成绩。 |
| **成绩与绩点（Grades）** | 查询本部研究生已公布成绩，自动按学期筛选，统计已修学分、加权均分与 4.0 制参考 GPA，并支持离线本地缓存。 |
| **科研待办与考试（Tasks & Exams）** | 分类管理科研/组会/论文/作业/考试待办；手动登记学院/研究生院通知的考试时间、地点与座位号。 |
| **通知与常用入口（Notices & Portals）** | 聚合哈工大研究生院官网通知与今日哈工大公告；内置应用内浏览器（共享教务 Cookie），直达本部场地课表（空教室）、图书馆、教师主页、哈工大邮箱、校园 VPN 等研究生高频站点。 |
| **日历与工具（Tools）** | 一键同步当前课表到鸿蒙手机系统日历（自动设置课前 15 分钟提醒，重复同步自动去重）；支持导出标准 ICS 日历文本、多课表切换与开学日期校准。 |

---

### ✨ 三专栏「工大情报」板块（AI 实时 · 哈工大就业 · 校园吃瓜）

为兼顾**高实时性**与**开源合规安全**（全部内置数据源均为免登录公开网页、官方公开 JSON 接口或标准 RSS/Atom，不绕过任何平台登录/访问控制，不硬编码个人密钥），「情报」板块升级为三大独立专栏：

1. **专栏一：AI 实时信息（校内 + 校外多公开源）**
   - **校内公开源**：今日哈工大（公告公示 / 新闻快讯）、哈工大研究生院官网、哈工大新闻网。
   - **校外实时热点与社区**：B站热门榜、百度实时热搜、今日头条热榜、澎湃热榜、知乎日报，以及 IT之家、量子位 AI、少数派、稀土掘金、OSCHINA、小众软件、爱范儿、博客园、阮一峰周刊等标准 RSS，并支持添加**任意自定义公开 RSS/Atom 链接**。
   - **两段式体验**：不填 API Key 也能 1～2 秒并发拉取最新实时流；填入本机 API Key 与 Model ID 后可一键 **「AI 深度提炼」** 跨源去噪并生成今日简报。
2. **专栏二：哈工大就业（研究生专属 · 默认力学 / 机械）**
   - 直连 **哈工大就业信息网（`job.hit.edu.cn`）** 公开招聘信息、专场宣讲会日程、就业中心公告，以及 **今日哈工大** 就业实习/公开招聘栏目。
   - **默认激活 `力学` / `机械` 专业筛选**（内置力学/机械/航天/CAE/仿真/科研院所关联词识别），支持一键勾选备选专业胶囊或输入任意自定义专业/意向词实时检索，自动标出 **国防重点 / 央企 / 专场宣讲时间场地**，并支持一键生成 **AI 就业简报**。
3. **专栏三：校园吃瓜（公开舆论汇总 · 仅供参考）**
   - 实时检索 B站、CSDN、稀土掘金等公开社区中涉及 **哈工大** 的学生吐槽、导师/课题组讨论、生活动态、实习/秋招避雷以及 **异地研究院（郑州/重庆/苏州/深圳等）与联培动态**，支持定向话题全网再搜、AI 风向汇总与剪贴板粘贴补充（明确标注公开舆论汇总、不保证准确性）。
4. **外置 Model ID + 自带密钥（BYOK）与辅助导入**
   - 内置 **DeepSeek / 通义千问（百炼） / 硅基流动 / 火山方舟 / Gemini（兼容） / OpenAI** 预设，**Model ID 与 API Key 同时外置**，选厂商自动填充也支持随时清空改成任意自定义模型/中转接入点；所有配置仅保存在本机 `Preferences`。
   - 保留 **公开网页提取（`MarketWebCapturePage`）**、**鸿蒙零权限 `PasteButton` 粘贴总结** 与 **自定义标准 JSON 订阅源**（[scripts/market-summarizer.mjs](scripts/market-summarizer.mjs) / [docs/MARKET_FEED_SPEC.md](docs/MARKET_FEED_SPEC.md)）。

---

### 为什么重写本部研究生登录与课表同步？

在对原版客户端源码分析后，发现本部研究生课表导入频繁误报「教务登录已过期」由以下 **4 个叠加问题** 导致，本项目已全部根治：

1. **跨主机 VPN 网关验证未打通（最核心原因）**  
   本部研究生教务拆分为两个独立 VPN 代理域名：`yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080`（学籍/门户）与 `gcourse-hit-edu-cn.vpn.hit.edu.cn:1080`（课表/成绩）。在 [GradWebLoginMachine.ets](entry/src/main/ets/feature/eas/GradWebLoginMachine.ets) 中，验证完 `yjsgl` 后立刻使用同一个已认证 ArkWeb 自动访问 `/yjsgl/outInterface/grkb` 预桥接 `gcourse`，双份 Cookie 独立持久化；若后续 VPN 再次要求主机校验（`GCOURSE_BRIDGE_NEEDED`），[ImportTimetablePage.ets](entry/src/main/ets/pages/ImportTimetablePage.ets) 会自动在页内通过 ArkWeb 完成无感校验并直接拉取课表 JSON，绝不误报过期。
2. **RFC 6265 同名 Cookie 路径遮蔽**  
   [GradHttpClient.ets](entry/src/main/ets/feature/eas/GradHttpClient.ets) 的 `parseCookieHeader()` 严格遵循 RFC 6265 最长路径优先原则（保留首次出现的值），避免 `Path=/` 的旧 `JSESSIONID` 覆盖 `Path=/yjsgl` 的有效会话。
3. **跨子系统桥接丢失 VPN 网关凭据与请求头**  
   `extractGatewayCookies()` 保留除应用级 `JSESSIONID`/`SESSION`/`route` 外的全部网关 Cookie，并为 `yjsgl` POST 请求补齐 `Origin` 与 `Referer`。
4. **HarmonyOS NetworkKit 零跳转报错（`2300047`）与明文 HTTP 策略**  
   使用 `@kit.RemoteCommunicationKit` (`rcp`) 配合 `autoRedirect: false`，并在 [network_config.json](entry/src/main/resources/base/profile/network_config.json) 同时启用 `Remote Communication Kit` 与 `cleartextPermitted: true`。

---

### 📦 下载 HAP 与编译安装

#### 方式一：直接下载预编译 `.hap`（推荐自用安装）
- 仓库内直链：[releases/HIT_Grad-1.1.0-unsigned.hap](releases/HIT_Grad-1.1.0-unsigned.hap)（Release 模式构建，未签名）
- 或前往本仓库右侧 **[Releases](https://github.com/GK012/hit-grad/releases)** 下载对应版本的 `.hap` 安装包。
- 使用 `hap_installer` 等鸿蒙自签名安装工具，登录自己的华为开发者账号自动签名后即可一键安装到 HarmonyOS NEXT 设备。

#### 方式二：从源码编译调试（DevEco Studio 5.0+）
- **环境要求**：DevEco Studio 5.0+（本仓库基线：`compileSdkVersion 26.0.0`，`compatibleSdkVersion 6.1.0(23)`），无第三方 ohpm 依赖。
- **操作步骤**：
  1. 克隆仓库并在 DevEco Studio 中打开根目录。
  2. 打开 `File -> Project Structure -> Signing Configs`，勾选 **Automatically generate signature** 登录华为账号完成本机自动签名。
  3. 连接鸿蒙真机（开启开发者模式与 USB 调试），点击 **Run** 安装，或运行根目录 [install_and_run.bat](install_and_run.bat)。
- **运行全部纯逻辑单元测试（22/22 通过）**：
  ```powershell
  $env:NODE_PATH = "<DevEco Studio>\plugins\codelinter\node_modules"
  node --test scripts/grad-eas.test.cjs scripts/market-intel.test.cjs
  ```

---

## 🇬🇧 English Introduction

### Overview

**HIT Grad (工大研助手)** is a lightweight, pure-native **HarmonyOS NEXT** application written in **ArkTS / ArkUI**, purpose-built for **graduate students at Harbin Institute of Technology (Main Campus / 本部)** — with zero third-party commercial SDKs and local-first storage.

Organized around **5 core bottom tabs** (`Today` / `Timetable` / `Intel` / `Academic` / `Mine`), HIT Grad strips away all unrelated campus/undergraduate modules while solving the notorious **"logged in, yet timetable import immediately says session expired"** issue on HIT Main Campus graduate portals — and now ships a pluggable **Campus Market AI Intel Hub** for summarizing campus gossip, second-hand deals, campus perks, and dating/social posts.

### Key Features

- **Today Dashboard**: Displays the active teaching week, a live hero countdown for ongoing/upcoming classes, a chronological daily class timeline, upcoming exam highlights, and quick checkboxes for research/coursework tasks.
- **Weekly Timetable (12-Period Graduate Schedule)**: Native 7×12 weekly timetable grid aligned with HIT Main Campus graduate bell times (`08:00–22:30`), week navigation, course detail/deletion, manual course/group-meeting entry, and one-tap EAS import.
- **3-Column AI Intel Hub (`AI Realtime` · `HIT Jobs` · `Campus Gossip`)**:
  - **Column 1 — AI Realtime Multi-Source Feed**: Concurrently fetches 18+ login-free public sources across HIT campus sites (`today.hit.edu.cn`, `hitgs.hit.edu.cn`, `news.hit.edu.cn`), Chinese real-time hot boards (Bilibili, Baidu, Toutiao, ThePaper, Zhihu Daily), and tech/community RSS feeds (ITHome, QbitAI, Sspai, Juejin, OSChina, Appinn, etc.), plus user-added custom RSS/Atom URLs. Works immediately without an API key, and unlocks one-tap cross-source AI deduplication & digest generation once a BYOK key + Model ID are configured.
  - **Column 2 — HIT Graduate Employment (`job.hit.edu.cn` + Today HIT)**: Fetches live official HIT campus recruitment postings, upcoming campus talks (with campus/room/time), and career notices. Defaults to **Mechanics (`力学`) & Mechanical Engineering (`机械`)** with synonym expansion (`CAE/仿真/航天/机器人/科研院所`), supports custom major keywords, master's-priority filtering, defense/SOE badges, and AI job briefings.
  - **Column 3 — Campus Sentiment & Gossip (Public Community Aggregator, For Reference Only)**: Aggregates live public community discussions (Bilibili / CSDN / Juejin) about HIT student complaints, advisor/lab reviews, internship/offer warnings, campus life, and satellite research institutes & joint-training bases (`郑州/重庆/苏州研究院`, `联培`), with targeted search and optional AI synthesis.
  - **BYOK AI with Surfaced Model ID**: Presets for **DeepSeek, Qwen (DashScope), SiliconFlow, Volcengine Ark, Gemini (compatible), and OpenAI** with directly editable **Model ID** and **API Key** stored strictly on-device. Also supports **In-App Public Web Capture**, **Zero-Permission `PasteButton` Summarize**, and **Custom JSON Feeds** ([docs/MARKET_FEED_SPEC.md](docs/MARKET_FEED_SPEC.md)).
- **Fixed Dual-System Graduate Auth & Timetable Sync**:
  - Automatic 3-step ArkWeb login pipeline (`i.hit.edu.cn` → `yjsgl` verification → pre-bridging `gcourse` in the same WebView) with built-in ArkWeb direct-fetch fallback when the VPN gateway requires a browser verification hop.
- **Grades & GPA Calculator**: Fetches published graduate grades from `gcourse`, supports per-term filtering, calculates total credits, weighted average score, and 4.0-scale reference GPA, with offline caching.
- **Research Tasks & Exam Tracker**: Categorize tasks (`Research / Group Meeting / Paper / Homework / Exam`) and log department-announced exams.
- **Graduate Notices & Curated Portals**: Aggregates announcements from HIT Graduate School (`hitgs.hit.edu.cn`) and Today HIT (`today.hit.edu.cn`), plus an in-app browser sharing your authenticated cookies for Campus Room Schedules, Library, Faculty Homepages, Webmail, and VPN.
- **System Calendar Sync & ICS Export**: One-tap idempotent sync to HarmonyOS Calendar with 15-minute reminders and standard `.ics` clipboard export.

### Root Causes Fixed for HIT Main Campus Graduate Import

1. **Unbridged Cross-Host VPN Handshake (`yjsgl` → `gcourse`)**: Pre-bridges `gcourse` during login, persists `yjsglCookies` and `gcourseCookies` independently, and classifies VPN verification bounces as `GCOURSE_BRIDGE_NEEDED` rather than `YJSGL_EXPIRED`.
2. **RFC 6265 Cookie Path Shadowing**: `GradHttpClient.parseCookieHeader()` preserves first-occurrence precedence so `Path=/yjsgl` `JSESSIONID` is never overwritten by a stale `Path=/` cookie.
3. **Full Gateway Cookie & Header Preservation**: Preserves all non-app-scoped VPN gateway cookies across hosts and includes `Origin` / `Referer` on `yjsgl` AJAX POSTs.
4. **HarmonyOS Zero-Redirect Handling**: Uses `@kit.RemoteCommunicationKit` (`rcp`) with `autoRedirect: false` and configures `cleartextPermitted: true` in `network_config.json`.

### Project Structure

```text
HIT_Grad/
├── AppScope/                         # App bundle metadata & icon (com.gongz.hitgrad, v1.1.0)
├── entry/src/main/
│   ├── ets/
│   │   ├── common/
│   │   │   ├── compliance/ComplianceContent.ets  # Privacy policy, user agreement & disclaimer
│   │   │   ├── model/GradModels.ets              # Graduate data models & 12-period bell schedule
│   │   │   ├── model/MarketModels.ets            # Campus Market AI Intel models & AI presets
│   │   │   ├── store/GradStorage.ets             # Local Preferences JSON persistence
│   │   │   ├── theme/GradTheme.ets               # HIT-blue light/dark theme tokens
│   │   │   └── util/GradTimeUtils.ets            # Week math, countdowns, ICS export
│   │   ├── components/
│   │   │   └── MarketIntelTab.ets                # Bottom Tab "Intel" (AI digest, filters, radar)
│   │   ├── feature/
│   │   │   ├── eas/                              # Benbu Graduate EAS engine (yjsgl + gcourse)
│   │   │   ├── calendar/GradCalendarService.ets  # HarmonyOS CalendarKit sync
│   │   │   ├── campus/GradNoticeService.ets      # HITGS / Today HIT notices & graduate portals
│   │   │   ├── demo/GradDemoData.ets             # Offline demo timetable, grades & sample intel
│   │   │   └── market/
│   │   │   │       ├── MarketIntelService.ets    # OpenAI-compatible summarizer, JSON feed & Web capture
│   │   │   │       └── PublicFeedFetcher.ets     # Multi-source RSS/JSON/HIT Jobs/Community public fetcher
│   │   └── pages/                                # Home (5 tabs), Login, Import, Grades, Tasks, Notices,
│   │                                             # Browser, MarketWebCapturePage, MarketSettingsPage, Privacy, About
│   └── resources/base/profile/network_config.json
├── docs/
│   ├── MARKET_FEED_SPEC.md           # Bilingual JSON Feed protocol & BYOK guide
│   ├── APPGALLERY_SUBMISSION_GUIDE.md
│   └── privacy-policy.html
├── releases/
│   └── HIT_Grad-1.1.0-unsigned.hap   # Prebuilt Release unsigned HAP for HarmonyOS NEXT
├── scripts/
│   ├── grad-eas.test.cjs             # EAS / Grades / Demo / Compliance unit tests (12 passing)
│   ├── market-intel.test.cjs         # 3-column Public Feed / HIT Jobs / Gossip / AI unit tests (10 passing)
│   └── market-summarizer.mjs         # Zero-dependency Node.js 18+ companion JSON feed generator
├── install_and_run.bat               # Windows one-click build & hdc install script
└── build-profile.json5
```

### Download Prebuilt HAP & Quick Start

- **Prebuilt Unsigned HAP**: Download [releases/HIT_Grad-1.1.0-unsigned.hap](releases/HIT_Grad-1.1.0-unsigned.hap) (or from [GitHub Releases](https://github.com/GK012/hit-grad/releases)) and sign/install it onto your HarmonyOS NEXT device using `hap_installer` or DevEco Studio.
- **Build from Source (DevEco Studio 5.0+)**:
  1. Open the repository root in **DevEco Studio 5.0+** (HarmonyOS NEXT SDK `26.0.0`, compatible `6.1.0(23)`).
  2. Configure automatic signing under `File → Project Structure → Signing Configs` (`Automatically generate signature`).
  3. Connect a HarmonyOS device with USB debugging enabled and click **Run** (or run `install_and_run.bat`).
  4. Run unit tests (`22/22 passing`):
     ```powershell
     $env:NODE_PATH = "<DevEco Studio>\plugins\codelinter\node_modules"
     node --test scripts/grad-eas.test.cjs scripts/market-intel.test.cjs
     ```

---

### 免责声明 / Disclaimer

本项目为个人开发的非官方校园辅助工具，与哈尔滨工业大学官方及任何第三方校园信息平台无隶属关系。教务认证与数据请求均在设备本地直接与学校官方系统通信；校园情报 AI 总结功能采用用户自带密钥（BYOK）与用户自主接入数据源模式，仅保存在设备本地，不经过任何开发者服务器。

This is an unofficial, personal-use companion tool and is not affiliated with Harbin Institute of Technology or any third-party campus platform. All academic queries communicate directly from your device to official university endpoints, and the Campus Market AI Intel module operates strictly in BYOK (Bring Your Own Key) and user-configured data source mode with zero developer backend servers.
