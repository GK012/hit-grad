<p align="center">
  <img src="AppScope/resources/base/media/app_icon.png" width="112" alt="工大研助手 / HIT Grad Icon">
</p>

<h1 align="center">工大研助手 · HIT Grad</h1>

<p align="center">
  <b>哈尔滨工业大学（本部）研究生专属 HarmonyOS NEXT 原生客户端（内置校园集市 AI 情报看板）</b><br>
  <b>A lightweight, native HarmonyOS NEXT (ArkTS / ArkUI) companion app tailored exclusively for Harbin Institute of Technology (Main Campus) graduate students — now featuring a Campus Market AI Intel Hub.</b>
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
| **情报（Campus AI Intel）** | **v1.1.0 新增底部独立板块**！面向校园集市/论坛/社群的 AI 情报看板：自动去广告水帖并分类提炼为 **校园八卦 / 二手买卖 / 校园福利 / 婚恋交友 / 校园综合**；支持 **内置 ArkWeb 网页提取总结、剪贴板/群聊文本 AI 归纳、自定义标准 JSON 订阅源** 三大接入通道，以及关键词雷达高亮置顶与离线收藏。 |
| **本部研究生教务同步** | 专为本部研究生设计的**三步自动登录与双系统会话机制**：统一认证 → 研究生管理系统 (`yjsgl`) 校验 → 同 ArkWeb 自动预桥接研究生课程系统 (`gcourse`)；原生直连失败时自动切入页内网页通道直采课表与成绩。 |
| **成绩与绩点（Grades）** | 查询本部研究生已公布成绩，自动按学期筛选，统计已修学分、加权均分与 4.0 制参考 GPA，并支持离线本地缓存。 |
| **科研待办与考试（Tasks & Exams）** | 分类管理科研/组会/论文/作业/考试待办；手动登记学院/研究生院通知的考试时间、地点与座位号。 |
| **通知与常用入口（Notices & Portals）** | 聚合哈工大研究生院官网通知与今日哈工大公告；内置应用内浏览器（共享教务 Cookie），直达本部场地课表（空教室）、图书馆、教师主页、哈工大邮箱、校园 VPN 等研究生高频站点。 |
| **日历与工具（Tools）** | 一键同步当前课表到鸿蒙手机系统日历（自动设置课前 15 分钟提醒，重复同步自动去重）；支持导出标准 ICS 日历文本、多课表切换与开学日期校准。 |

---

### ✨ 校园集市 AI 情报板块（Campus Market AI Intel）

为兼顾**开箱实用性**与**开源合规安全**（不在公开仓库硬编码第三方平台的破解脚本或任何个人凭证），「情报」板块采用 **纯端侧 BYOK + 标准 JSON 协议可插拔架构**：

1. **五大智能分类 + AI 每日简报**
   - **校园八卦 (`gossip`)**：热议事件、吃瓜讨论、避雷吐槽
   - **二手买卖 (`trade`)**：闲置出物、求购、转租拼单（自动提取价格、校区、成色到要点标签）
   - **校园福利 (`perk`)**：免费福利、补助、讲座打卡、兼职实习（自动提取截止时间与条件）
   - **婚恋交友 (`dating`)**：脱单征友、搭子招募（自动提取年级、性别、关键要求）
   - **校园综合 (`other`)**：失物招领、选课攻略、求助信息
2. **三大灵活数据接入方式**
   - **内置 ArkWeb 网页提取**（`MarketWebCapturePage`）：应用内打开校园集市网页版（默认 `https://c.zanao.com/`，可自由输入任意校园论坛/公告网址），用户自行登录后点击底部 **「AI 总结当前页」**，仅提取当前屏幕可见正文交给本机配置的 AI 模型分类整理。
   - **粘贴文本 AI 归纳**：内置鸿蒙零权限安全控件 `PasteButton`，从微信校园集市小程序、QQ 群或微信群复制一段帖子文本，一键 AI 去噪拆分并归档。
   - **自定义标准 JSON 订阅源**：配合仓库附带的零依赖汇总脚本 [scripts/market-summarizer.mjs](scripts/market-summarizer.mjs) 在个人电脑/云服务器/CF Worker 定时产出标准 JSON，填入订阅源 URL 与可选 `Authorization` 头即可一键刷新日报（协议详见 [docs/MARKET_FEED_SPEC.md](docs/MARKET_FEED_SPEC.md)）。
3. **自带模型密钥（BYOK）与关键词雷达**
   - 内置 **DeepSeek / 通义千问（百炼） / 硅基流动 / Gemini（兼容） / OpenAI** 快捷模板，API Key 仅保存在本机 `Preferences`，绝不上传至任何中转服务器。
   - 支持配置关注关键词（如 `显示器, 自行车, 补贴, 羽毛球`），命中情报自动高亮置顶。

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
- **运行全部纯逻辑单元测试（18/18 通过）**：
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
- **Campus Market AI Intel Hub (`v1.1.0` New Tab)**:
  - **AI-Structured Categories**: Automatically filters ads/spam and classifies campus posts into **Campus Gossip (`gossip`)**, **Second-hand Trade (`trade`)**, **Campus Perks (`perk`)**, **Dating & Social (`dating`)**, and **General (`other`)**, extracting prices, campus locations, deadlines, and conditions into scannable highlight chips.
  - **Three Pluggable Ingestion Channels**:
    1. **In-App ArkWeb Capture (`MarketWebCapturePage`)**: Browse and sign into campus market/forum pages yourself (defaults to `https://c.zanao.com/`, customizable to any URL), then tap **"AI Summarize Current Page"** to summarize visible rendered text locally.
    2. **Paste & Summarize**: Uses HarmonyOS's zero-permission `PasteButton` security component to import copied text from WeChat mini-programs, QQ groups, or WeChat groups and turn them into structured cards.
    3. **Custom JSON Feed URL**: Subscribe to a private standardized JSON digest feed (with optional `Authorization` header), generated via the bundled zero-dependency script [scripts/market-summarizer.mjs](scripts/market-summarizer.mjs). Full schema in [docs/MARKET_FEED_SPEC.md](docs/MARKET_FEED_SPEC.md).
  - **BYOK AI Configuration & Keyword Radar**: Built-in presets for **DeepSeek, Qwen (DashScope), SiliconFlow, Gemini (OpenAI-compatible), and OpenAI**. All keys stay strictly on-device in HarmonyOS `Preferences`. Watch keywords automatically highlight and pin matching cards.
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
│   │   │   └── market/MarketIntelService.ets     # OpenAI-compatible summarizer, JSON feed & Web capture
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
│   ├── grad-eas.test.cjs             # EAS / Grades / Demo / Compliance unit tests (11 passing)
│   ├── market-intel.test.cjs         # Campus Intel AI / Feed / Radar unit tests (7 passing)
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
  4. Run unit tests (`18/18 passing`):
     ```powershell
     $env:NODE_PATH = "<DevEco Studio>\plugins\codelinter\node_modules"
     node --test scripts/grad-eas.test.cjs scripts/market-intel.test.cjs
     ```

---

### 免责声明 / Disclaimer

本项目为个人开发的非官方校园辅助工具，与哈尔滨工业大学官方及任何第三方校园信息平台无隶属关系。教务认证与数据请求均在设备本地直接与学校官方系统通信；校园情报 AI 总结功能采用用户自带密钥（BYOK）与用户自主接入数据源模式，仅保存在设备本地，不经过任何开发者服务器。

This is an unofficial, personal-use companion tool and is not affiliated with Harbin Institute of Technology or any third-party campus platform. All academic queries communicate directly from your device to official university endpoints, and the Campus Market AI Intel module operates strictly in BYOK (Bring Your Own Key) and user-configured data source mode with zero developer backend servers.
