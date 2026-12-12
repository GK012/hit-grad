<p align="center">
  <img src="AppScope/resources/base/media/app_icon.png" width="112" alt="工大研助手 / HIT Grad Icon">
</p>

<h1 align="center">工大研助手 · HIT Grad</h1>

<p align="center">
  <b>哈尔滨工业大学（本部）研究生专属 HarmonyOS NEXT 原生客户端</b><br>
  <b>A lightweight, native HarmonyOS NEXT (ArkTS / ArkUI) companion app tailored exclusively for Harbin Institute of Technology (Main Campus) graduate students.</b>
</p>

<p align="center">
  <a href="#-中文介绍">中文介绍</a> ·
  <a href="#-english-introduction">English</a> ·
  <a href="#-为什么重写本部研究生登录与课表同步">Bug 修复原理</a> ·
  <a href="#-quick-start-deveco-studio">Build &amp; Run</a>
</p>

---

## 🇨🇳 中文介绍

### 项目简介

**工大研助手（HIT Grad）** 是一款专为 **哈尔滨工业大学（本部）研究生** 打造的纯原生 HarmonyOS NEXT（ArkTS / ArkUI）应用。

项目精简聚焦于研究生日常最高频的刚需模块（课表、成绩与绩点、科研/组会/考试待办、研究生院与今日哈工大通知、场地课表与常用学术入口），**彻底移除**了深圳/威海校区、本科教务 (`jwts`)、本科实验系统 (`sjjx` / `eelabinfo`) 等无关模块，并重点解决了原版非官方客户端中**「本部研究生教务已登录，但点击导入课表仍提示教务登录已过期」**的顽疾。

### 核心功能

| 模块 | 说明 |
| :--- | :--- |
| **今日（Today）** | 自动计算当前教学周，首页 Hero 卡片展示正在进行/下一节课程倒计时，按时间轴列出今日全部课程，并集成近期考试与科研/课程待办快捷勾选。 |
| **课表（Timetable）** | 内置哈工大本部研究生官方 12 节作息（`08:00–22:30`），7×12 周课表网格、周次切换、课程详情与删除、手动添加课程/课题组组会、一键教务导入。 |
| **本部研究生教务登录与课表导入** | 专为本部研究生设计的**三步自动登录与双系统会话机制**：统一认证 → 研究生管理系统 (`yjsgl`) 校验 → 同 ArkWeb 自动预桥接研究生课程系统 (`gcourse`)；原生直连失败时自动切入页内网页通道直采课表 JSON。 |
| **成绩与绩点（Grades）** | 查询本部研究生已公布成绩，自动按学期筛选，统计已修学分、加权均分与 4.0 制参考 GPA，并支持离线本地缓存。 |
| **科研待办与考试（Tasks & Exams）** | 分类管理科研/组会/论文/作业/考试待办；手动登记学院/研究生院通知的考试时间、地点与座位号。 |
| **通知与常用入口（Notices & Portals）** | 聚合哈工大研究生院官网通知与今日哈工大公告；内置应用内浏览器（共享教务 Cookie），直达本部场地课表（空教室）、图书馆、教师主页、哈工大邮箱、校园 VPN 等研究生高频站点。 |
| **日历与工具（Tools）** | 一键同步当前课表到鸿蒙手机系统日历（自动设置课前 15 分钟提醒，重复同步自动去重）；支持导出标准 ICS 日历文本、多课表切换与开学日期校准。 |

### 为什么重写本部研究生登录与课表同步？

在对原版客户端源码分析后，发现本部研究生课表导入频繁误报「教务登录已过期」由以下 **4 个叠加问题** 导致，本项目已全部根治：

1. **跨主机 VPN 网关验证未打通（最核心原因）**  
   本部研究生教务拆分为两个独立 VPN 代理域名：`yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080`（学籍/门户）与 `gcourse-hit-edu-cn.vpn.hit.edu.cn:1080`（课表/成绩）。仅在 `yjsgl` 完成登录时，浏览器从未访问过 `gcourse`；导入课表阶段原生 HTTP 首次请求 `gcourse`，深信服 VPN 网关会返回 `302 -> ivpn.hit.edu.cn/controller/v1/public/verify` 或 `shortcut_main.js` 引导页，原逻辑将其误判为整套登录过期。  
   - **本仓库方案**：在 [GradWebLoginMachine.ets](entry/src/main/ets/feature/eas/GradWebLoginMachine.ets) 中，验证完 `yjsgl` 后立刻使用同一个已认证 ArkWeb 自动访问 `/yjsgl/outInterface/grkb` 预桥接 `gcourse`，双份 Cookie 独立持久化；若后续 VPN 再次要求主机校验（`GCOURSE_BRIDGE_NEEDED`），[ImportTimetablePage.ets](entry/src/main/ets/pages/ImportTimetablePage.ets) 会自动在页内通过 ArkWeb 完成无感校验并直接拉取课表 JSON，绝不误报过期。
2. **RFC 6265 同名 Cookie 路径遮蔽**  
   `WebCookieManager.fetchCookie()` 返回的 Cookie 串中，`Path=/yjsgl` 的有效 `JSESSIONID` 排在前面，`Path=/` 的旧 `JSESSIONID` 排在后面。简单 `Map.set` 从左到右解析会导致后者覆盖前者。  
   - **本仓库方案**：[GradHttpClient.ets](entry/src/main/ets/feature/eas/GradHttpClient.ets) 的 `parseCookieHeader()` 严格遵循 RFC 6265 最长路径优先原则（保留首次出现的值）。
3. **跨子系统桥接丢失 VPN 网关凭据与请求头**  
   - **本仓库方案**：`extractGatewayCookies()` 保留除应用级 `JSESSIONID`/`SESSION`/`route` 外的全部网关 Cookie，并为 `yjsgl` POST 请求补齐 `Origin` 与 `Referer`。
4. **HarmonyOS NetworkKit 零跳转报错（`2300047`）与明文 HTTP 策略**  
   - **本仓库方案**：使用 `@kit.RemoteCommunicationKit` (`rcp`) 配合 `autoRedirect: false`，并在 [network_config.json](entry/src/main/resources/base/profile/network_config.json) 同时启用 `Remote Communication Kit` 与 `cleartextPermitted: true`。

### 快速编译与安装

- **环境要求**：DevEco Studio 5.0+（本仓库基线：`compileSdkVersion 26.0.0`，`compatibleSdkVersion 6.1.0(23)`），无第三方 ohpm 依赖。
- **使用 DevEco Studio**：
  1. 克隆仓库并在 DevEco Studio 中打开根目录。
  2. 打开 `File -> Project Structure -> Signing Configs`，勾选 **Automatically generate signature** 登录华为账号完成本机自动签名。
  3. 连接鸿蒙真机（开启开发者模式与 USB 调试），点击 **Run** 安装，或运行根目录 [install_and_run.bat](install_and_run.bat)。
- **运行纯逻辑单元测试**：
  ```powershell
  $env:NODE_PATH = "<DevEco Studio>\plugins\codelinter\node_modules"
  node --test scripts/grad-eas.test.cjs
  ```

---

## 🇬🇧 English Introduction

### Overview

**HIT Grad (工大研助手)** is a lightweight, native **HarmonyOS NEXT** application written in **ArkTS / ArkUI**, purpose-built for **graduate students at Harbin Institute of Technology (Main Campus / 本部)**.

Unlike multi-campus undergraduate-oriented assistants, HIT Grad strips away all unrelated campus code (Shenzhen/Weihai, undergraduate `jwts`, undergraduate lab systems `sjjx`/`eelabinfo`, demo modes) and focuses strictly on graduate workflows—while completely fixing the notorious **"logged in, yet timetable import immediately says session expired"** issue on HIT Main Campus graduate portals.

### Key Features

- **Today Dashboard**: Displays the active teaching week, a live hero countdown for the ongoing or upcoming class, a chronological daily class timeline, upcoming exam highlights, and quick checkboxes for research/coursework tasks.
- **Weekly Timetable (12-Period Graduate Schedule)**: Native 7×12 weekly timetable grid aligned with HIT Main Campus graduate bell times (`08:00–22:30`), week navigation, course detail/deletion, manual course/group-meeting entry, and one-tap EAS import.
- **Fixed Dual-System Graduate Auth & Timetable Sync**:
  - Automatic 3-step ArkWeb login pipeline: HIT Unified Auth (`i-hit-edu-cn.vpn.hit.edu.cn`) → Graduate Portal (`yjsgl`) profile verification → Automatic pre-bridging to the Graduate Course System (`gcourse`) inside the same authenticated WebView.
  - Built-in **ArkWeb Direct-Fetch Fallback**: if the campus VPN gateway requests a browser host verification hop (`ivpn verify` / `shortcut_main.js`), the import page transparently completes it in-page and fetches the timetable JSON without falsely flagging the session as expired.
- **Grades & GPA Calculator**: Fetches published graduate course grades from `gcourse`, supports per-term filtering, calculates total credits, weighted average score, and 4.0-scale reference GPA, with local offline caching.
- **Research Tasks & Manual Exam Tracker**: Organize graduate tasks by category (`科研 / 组会 / 论文 / 作业 / 考试`) and track department-announced graduate exams.
- **Graduate Notices & Curated Portals**: Fetches announcements from the HIT Graduate School (`hitgs.hit.edu.cn`) and Today HIT (`today.hit.edu.cn`), plus an in-app browser sharing your authenticated cookies for Campus Room Schedules (场地课表), HIT Library, Faculty Homepages, Webmail, and VPN.
- **System Calendar Sync & ICS Export**: Syncs the active timetable to HarmonyOS Calendar with 15-minute pre-class reminders (idempotent re-sync without duplicates) and copies standard `.ics` calendar text to clipboard.

### Root Causes Fixed for HIT Main Campus Graduate Import

1. **Unbridged Cross-Host VPN Handshake (`yjsgl` → `gcourse`)**: HIT separates graduate student records (`yjsgl-hit-edu-cn.vpn.hit.edu.cn:1080`) and course/grade services (`gcourse-hit-edu-cn.vpn.hit.edu.cn:1080`). Previously, login terminated on `yjsgl`; raw HTTP requests to `gcourse` were bounced by the Sangfor VPN gateway to `ivpn.hit.edu.cn/controller/v1/public/verify` or `shortcut_main.js` and misclassified as session expiry. HIT Grad pre-bridges `gcourse` during login, stores `yjsglCookies` and `gcourseCookies` separately, and classifies VPN verification bounces as `GCOURSE_BRIDGE_NEEDED` rather than `YJSGL_EXPIRED`.
2. **RFC 6265 Cookie Path Shadowing**: Chromium's `WebCookieManager.fetchCookie()` orders more-specific paths (`Path=/yjsgl`) before root paths (`Path=/`). Overwriting keys left-to-right replaced the valid `/yjsgl` `JSESSIONID` with a stale `/` `JSESSIONID`. `GradHttpClient.parseCookieHeader()` preserves first-occurrence precedence.
3. **Full Gateway Cookie & Header Preservation**: Preserves all non-app-scoped VPN gateway cookies across hosts and includes `Origin` / `Referer` on `yjsgl` AJAX POSTs.
4. **HarmonyOS Zero-Redirect Handling**: Uses `@kit.RemoteCommunicationKit` (`rcp`) with `autoRedirect: false` (avoiding NetworkKit error `2300047`) and configures `cleartextPermitted: true` in `network_config.json` for `http://*.vpn.hit.edu.cn:1080`.

### Project Structure

```text
HIT_Grad/
├── AppScope/                         # App bundle metadata & icon (cn.hit.gradassistant)
├── entry/src/main/
│   ├── ets/
│   │   ├── common/
│   │   │   ├── model/GradModels.ets          # Graduate data models & 12-period bell schedule
│   │   │   ├── store/GradStorage.ets         # Local Preferences JSON persistence
│   │   │   ├── theme/GradTheme.ets           # HIT-blue light/dark theme tokens
│   │   │   └── util/GradTimeUtils.ets        # Week math, countdowns, ICS export
│   │   ├── feature/
│   │   │   ├── eas/                          # Benbu Graduate EAS engine (yjsgl + gcourse)
│   │   │   ├── calendar/GradCalendarService.ets # HarmonyOS CalendarKit sync
│   │   │   └── campus/GradNoticeService.ets  # HITGS/Today HIT notices & graduate portals
│   │   └── pages/                            # Home (4 tabs), Login, Import, Grades, Tasks, Notices, Browser
│   └── resources/base/profile/network_config.json
├── scripts/grad-eas.test.cjs         # Node unit tests (7/7 passing)
├── install_and_run.bat               # Windows one-click build & hdc install script
└── build-profile.json5
```

### Quick Start (DevEco Studio)

1. Open the repository root in **DevEco Studio 5.0+** (HarmonyOS NEXT SDK `26.0.0`, compatible `6.1.0(23)`).
2. Configure automatic signing under `File → Project Structure → Signing Configs` (`Automatically generate signature`).
3. Connect a HarmonyOS device with USB debugging enabled and click **Run** (or run `install_and_run.bat`).
4. Run unit tests:
   ```powershell
   $env:NODE_PATH = "<DevEco Studio>\plugins\codelinter\node_modules"
   node --test scripts/grad-eas.test.cjs
   ```

---

### 免责声明 / Disclaimer

本项目为个人开发的非官方校园辅助工具，与哈尔滨工业大学官方无隶属关系。所有教务认证与数据请求均在设备本地直接与学校官方系统通信，不经过任何第三方服务器。

This is an unofficial, personal-use companion tool and is not affiliated with Harbin Institute of Technology. All authentication and academic queries communicate directly from your device to official university endpoints with no third-party servers involved.
