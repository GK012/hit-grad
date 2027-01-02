<p align="center">
  <img src="AppScope/resources/base/media/app_icon.png" width="112" alt="工大研助手 / HIT Grad Icon">
</p>

<h1 align="center">工大研助手 · HIT Grad</h1>

<p align="center">
  <b>哈尔滨工业大学（本部）研究生专属 HarmonyOS NEXT 原生客户端（内置全校 71 个官方站点检索、全学院通知订阅与就业查询）</b><br>
  <b>A lightweight, native HarmonyOS NEXT (ArkTS / ArkUI) companion app tailored for Harbin Institute of Technology (Main Campus) graduate students — featuring full-campus official notice search across all 71 HIT portals &amp; 32 colleges, job search, timetable, grades, and optional grounded AI reading.</b>
</p>

<p align="center">
  <a href="#-中文介绍">中文介绍</a> ·
  <a href="#-english-introduction">English</a> ·
  <a href="#-校内官方检索与就业查询v120">校内检索与就业 / Campus Hub</a> ·
  <a href="#-下载与安装">华为应用市场安装 &amp; 源码构建 / Install &amp; Build</a>
</p>

---

## 🇨🇳 中文介绍

### 项目简介

**工大研助手（HIT Grad）** 是一款专为 **哈尔滨工业大学（本部）研究生** 打造的纯原生 HarmonyOS NEXT（ArkTS / ArkUI）应用，零第三方商业 SDK、纯本机存储。

应用底部采用 **5 大核心标签页**（`今日` / `课表` / `校内` / `工作台` / `我的`），聚焦研究生日常最高频刚需：课表与作息、成绩与绩点、**全校官方网站与全部学院通知聚合检索**、**哈工大就业查询**、科研/组会/考试待办与系统日历同步，同时彻底根治了本部研究生教务「已登录却误报教务登录已过期」的顽疾。

### 核心功能

| 模块 | 说明 |
| :--- | :--- |
| **今日（Today）** | 自动计算当前教学周，首页 Hero 卡片展示正在进行/下一节课程倒计时，按时间轴列出今日全部课程，并集成近期考试与科研/课程待办快捷勾选。 |
| **课表（Timetable）** | 内置哈工大本部研究生官方 12 节作息（`08:00–22:30`），7×12 周课表网格、周次切换、课程详情与删除、手动添加课程/课题组组会、一键教务导入。 |
| **校内（Official Campus Hub & Jobs）** | **100% 哈工大官方直连**（零校外新闻热榜）：① **全校官方精准检索**（直连 `today.hit.edu.cn/search` + 全校通知库 + 就业网，自动抓取原文正文重排，零 Key 即用，填入 BYOK API Key 后可基于官方原文生成带 `[1]` 引用的精准结论）；② **校内官方通知**（完整内置 **71 个哈工大官方站点**：校级核心、研究生院 8 大硕博专项分栏、全部 32 个学部学院官网、24 个职能部处及郑/渝/苏/京异地研究院，自由勾选并自动折叠例行值班表/帮扶等低优先通知）；③ **就业查询**（直连 `job.hit.edu.cn` 招聘信息、专场宣讲与就业公告，支持关键词直查与硕博优先筛选）。 |
| **本部研究生教务同步** | 专为本部研究生设计的**三步自动登录与双系统会话机制**：统一认证 → 研究生管理系统 (`yjsgl`) 校验 → 同 ArkWeb 自动预桥接研究生课程系统 (`gcourse`)；原生直连失败时自动切入页内网页通道直采课表与成绩。 |
| **成绩与绩点（Grades）** | 查询本部研究生已公布成绩，自动按学期筛选，统计已修学分、加权均分与 4.0 制参考 GPA，并支持离线本地缓存。 |
| **科研待办与考试（Tasks & Exams）** | 分类管理科研/组会/论文/作业/考试待办；手动登记学院/研究生院通知的考试时间、地点与座位号。 |
| **通知与常用入口（Notices & Portals）** | 聚合哈工大研究生院官网通知与今日哈工大公告；内置应用内浏览器（共享教务 Cookie），直达本部场地课表（空教室）、图书馆、教师主页、哈工大邮箱、校园 VPN 等研究生高频站点。 |
| **日历与工具（Tools）** | 一键同步当前课表到鸿蒙手机系统日历（自动设置课前 15 分钟提醒，重复同步自动去重）；支持导出标准 ICS 日历文本、导入 ICS、JSON 安全备份恢复、多课表切换与开学日期校准。 |

---

### 🚀 v2.0.0 桌面万能卡片、跨模块联动、导师学术画像与全流程新手体验重构

1. **校园卡充值流畅度与支付跳转彻底修复**
   - 升级内置浏览器 [WebBrowserPage.ets](entry/src/main/ets/pages/WebBrowserPage.ets)（新增 `onLoadIntercept` 全协议外部应用交接、`intent://` 规范化、关闭多窗口丢 POST 表单问题、注入 `window.open` / `target="_blank"` 兼容脚本，并放行校内/支付页跨站 Cookie），解决在哈工大校园卡官方服务大厅选择支付宝付款时未能拉起支付宝客户端的问题，并在支付页提供一键系统浏览器兜底条。
   - 校园卡页（[CampusCardPage.ets](entry/src/main/ets/pages/CampusCardPage.ets)）升级为「有缓存秒开仪表盘 + 后台静默刷新」，告别每次打开先闪原始门户登录页的卡顿。
2. **原生鸿蒙桌面万能卡片（`FormExtensionAbility`）**
   - 支持 `2×2` 与 `2×4` 桌面服务卡片（[WidgetCard.ets](entry/src/main/ets/widget/pages/WidgetCard.ets)），桌面直览正在上课/下一节课、教学楼变动预警、临近 DDL 与校园卡余额；点击卡片直接跳入对应标签页。
3. **跨模块智能联动（[CampusLinkEngine.ets](entry/src/main/ets/feature/campus/CampusLinkEngine.ets)）**
   - **封楼/停电自动联动课表**：71 校站近期紧急/封楼通知自动交叉匹配当日课表教室，在「今日」首页与桌面卡片亮灯预警并一键查看原文；
   - **统一动态 DDL 雷达**：自动合并考试、长江雨课堂未交作业（5 路并发加速 + 本地持久化缓存）、科研成果三段式截稿与培养里程碑；
   - **全局 Spotlight 万能速搜** & **一二校区/科学园校车实时倒计时与空教室面板**。
4. **导师「真实学术画像」与科研「一键组会周报」**
   - 「查人员」新增免 API Key 的 **Crossref 学术画像**页签（严格核验哈工大署名论文、近 6 年发文趋势、高频顶刊、核心合作团队与代表作 DOI 直达）；
   - 「科研中枢」修复勾选培养清单丢失模板链接与成果卡片不可编辑两处隐患，并新增**一键生成周五组会周报**（自动汇总实践进展、成果状态与下周节点）。
5. **新手友好度大改造与平板/PC 自适应布局**
   - 新增首次启动 2 步新手引导向导（[OnboardingSheet.ets](entry/src/main/ets/components/OnboardingSheet.ets)），全应用清除 `yjsgl` / `gcourse` / `BYOK` 等工程术语，空课表与示例模式退出清理全部优化；
   - 鸿蒙平板 / 折叠屏 / 2in1（`≥600vp`）自动切换左侧边导航栏，提升大屏操控体验。

---

### ✨ v1.4.1 学术科研中枢、公开查人员、校园卡与全端兼容性升级

> ✅ `v1.4.1`（`1040100`）已于 `2026-12-30` 通过华为应用市场邀请测试实机审核（Mate 60 / MateBook Pro 全端通过）并发布上线，可在 HarmonyOS NEXT 手机 / 平板 / PC 上一键安装体验！

1. **「学术与科研」中枢（专为学博 / 卓工专项 / 异地基地硕博定制）**
   - 自动按培养身份（学术型博士 / 卓越工程师专项 / 硕士）与所在校区/基地生成培养里程碑、盲审六项自查清单（直达 `hithesis` / Typst 论文模板）、学术报告打卡、论文/专利/返修三阶段 DDL 看板，以及企业实践日志 Markdown 导出与报销台账。
   - 无课日首屏智能降级为近期返修/投稿/培养里程碑焦点卡。
2. **哈工大公开「查人员」+ AI 背景与动态分析**
   - 直连哈工大官方公开教师主页检索姓名与学院院系，支持邮箱还原、一键 AI 结构化摘要，以及基于多源公开网页与今日哈工大的 AI 背景/动态/评价综合检索与引用溯源。
3. **校园卡、图书馆、好友空课对比与 8 地校区天气**
   - 移植并原生重构校园卡余额/账单查询（内置哈工大校园卡官方服务大厅入口，合规无第三方支付跳转）、本部图书馆开放时间与馆藏检索、兼容 HITA1 口令的多人空课对比，以及覆盖哈尔滨/郑州/重庆/深圳/苏州/威海/北京/芜湖的免定位天气切换。
4. **跨 API 版本全端稳定兼容（API 23~26）**
   - 通过 `AttributeModifier` + `deviceInfo.sdkApiVersion >= 26` 动态门控 `barFloatingStyle` 与 `systemMaterial`，HarmonyOS 7.0 (API 26+) 保留原生液态玻璃悬浮底栏，HarmonyOS 6.1 (API 23~25) 手机与 PC/2in1 优雅降级为原生磨砂底栏，彻底消除低 API 版本与无马达 PC 启动/交互异常。

---

### ✨ v1.3.2 纯色白天 / 夜间模式与效率升级

> v1.3.2 修复：补充 `zh_CN` 权限使用理由资源，满足华为 AGC 中文权限声明校验（此前包体仅默认资源被识别为 `en_US`，导致中文权限理由为空、测试版本无法提交）。
>
> ✅ `v1.3.2`（`1030200`）已通过华为应用市场邀请测试审核，测试邀请已下发，可在 HarmonyOS NEXT 手机 / 平板 / 电脑上安装体验。

1. **简洁纯色白天 / 夜间模式**
   - 去除渐变墙纸与彩色光斑，采用清晰易读的纯色背景与纯色卡片；「我的 → 外观主题」仅保留 `☀️ 白天模式` / `🌙 夜间模式` 一键切换，全应用文本、卡片、状态栏、原生悬浮底栏与半模态弹层自动适配并记住偏好。
   - 保留鸿蒙原生「沉浸光感」底栏与原生 `bindSheet` 系统材质半模态（`ohos.arkui.UIMaterial.state` + `uiMaterial.ImmersiveMaterial`）。
2. **「胶囊玻璃 / 经典网格」双课表视图**
   - 课表支持胶囊玻璃与经典网格一键切换、一键换色、显示教室/教师、已结束课程浅色显示，以及当周课表分享图与纯文本复制。
3. **课程详情 Pro**
   - 环形课程进度、上下课双时段天气（Open-Meteo 免 Key，含紫外线/降水/穿衣建议）、哈工大本部教学楼静态坐标一键唤起地图步行导航、课程编辑与改色。
4. **Bento 工作台与数据迁移**
   - 学分与 GPA 进度环、考试倒计时、待办概览、空教室与本部楼宇快捷定位；补齐标准 `.ics` 导入与安全 JSON 备份/恢复（不含 Cookie、学号与 API Key）。
5. **AI / 本地双引擎「一句话智能录入」**
   - 粘贴导师/教务群通知即可自动解析时间、节次、教学楼、座位与备注，一键预填考试或科研待办；有 BYOK Key 时由大模型提取，无 Key 使用本地规则引擎兜底。

---

### ✨ 校内官方检索与就业查询（v1.2.0）

为彻底解决校外新闻干扰、重要封楼/硕博通知漏抓的问题，`v1.2.0` 全面重构「校内」板块：

1. **100% 哈工大官方源（71 个内置站点自由筛选）**
   - **校级核心（7 个）**：今日哈工大公告（并发抓取前 3 页）、今日哈工大快讯、研究生院总通知、研招网、总务处/后勤集团、图书馆、哈工大新闻网。
   - **研究生院硕博专项（8 个）**：课程考试成绩、培养开题中期、毕业答辩学位、奖助学金三助、入学注册学籍、学术交流、国际交流、工程博士专项。
   - **全部学部与学院官网（32 个）**：航天、机电、材料、能源、电气、电信、仪器、计算学部、人工智能、网安、数学、物理、化工、生命科学和医学、医学与健康、土木、环境、建筑与设计、交通、经管、商学院、人文社科、马院、未来技术、国家卓越工程师、空天、未来工学院、国际教育、继续教育、深圳国际设计、创新创业、体育部。
   - **全校职能部处与异地研究院（24 个）**：学工部、科研院、国际合作部、本科生院、保卫处、财务处、网信办、校医院、团委、分析测试中心、实验室管理处、基建处、档案馆、信息公开及郑州/重庆/苏州/北京研究院等。
   - **智能去水**：自动折叠各学院心理辅导站预约表、消费帮扶、例行工会等低优先通知（一键可展开），置顶封楼/停水停电/教室变动及硕博培养/答辩/奖助通知。
2. **双模式兼容：零 API Key 纯官方可用 · 填入 Key 解锁 AI 读原文**
   - **纯官方模式（无需 API Key）**：跨站检索自动拆词并拉取候选官方通知的**完整正文**（即便标题未写“正心楼”，只要正文提及即可精准命中并摘出具体封楼时段），点击任意通知直接查看正文。
   - **可选 AI 原文精读（BYOK）**：支持 DeepSeek / 通义千问 / 硅基流动 / 火山方舟 / Gemini / OpenAI 等 OpenAI 兼容接口（密钥与 Model ID 仅存本机 `Preferences`），严格基于官方原文生成带 `[1]` 引用的精准答案、单篇 AI 划重点及近期硕博要事简报。
3. **简洁通用的「就业查询」**
   - 直连 `job.hit.edu.cn` 招聘信息、专场宣讲会与就业公告 + 今日哈工大公开招聘，不预设专业限制，支持按需输入单位/岗位/地点关键词查询、按类型筛选与硕博优先开关。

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

### 📦 下载与安装

#### 方式一：华为应用市场「邀请测试」一键安装（最推荐，免自签名 · 支持手机/平板/PC）
`工大研助手` 已通过华为应用市场实机审核，支持 HarmonyOS NEXT 手机、平板与 PC（2in1），可直接通过官方邀请测试链接在华为应用市场安装并接收版本更新：

- **官方邀请测试链接（v1.4.1 最新版）**：[点击加入华为应用市场邀请测试](https://appgallery.huawei.com/link/invite-test-wap?taskId=a4da7926948ab0e4205722b500edbd36)
  ```text
  https://appgallery.huawei.com/link/invite-test-wap?taskId=a4da7926948ab0e4205722b500edbd36
  ```
- **安装步骤**：
  1. 在 HarmonyOS NEXT 设备的**系统浏览器**中打开上方链接；
  2. 点击 **「开始测试 / 接受邀请」** 并登录华为账号；
  3. 页面会自动跳转至 **华为应用市场** 对应测试详情页，点击安装即可。
- **说明**：当前邀请测试名额 `10,000` 人，有效期至 `2027-03-29`；如到期失效请在 [Issues](https://github.com/GK012/hit-grad/issues) 留言刷新。

#### 方式二：直接下载预编译 `.hap`（自签名安装）
- 仓库内直链：[releases/HIT_Grad-1.3.2-unsigned.hap](releases/HIT_Grad-1.3.2-unsigned.hap)（Release 模式构建，未签名）
- 或前往本仓库右侧 **[Releases](https://github.com/GK012/hit-grad/releases)** 下载对应版本的 `.hap` 安装包。
- 使用 `hap_installer` 等鸿蒙自签名安装工具，登录自己的华为开发者账号自动签名后即可一键安装到 HarmonyOS NEXT 设备。

#### 方式三：从源码编译调试（DevEco Studio 5.0+）
- **环境要求**：DevEco Studio 5.0+（本仓库基线：`compileSdkVersion 26.0.0`，`compatibleSdkVersion 6.1.0(23)`），无第三方 ohpm 依赖。
- **操作步骤**：
  1. 克隆仓库并在 DevEco Studio 中打开根目录。
  2. 打开 `File -> Project Structure -> Signing Configs`，勾选 **Automatically generate signature** 登录华为账号完成本机自动签名。
  3. 连接鸿蒙真机（开启开发者模式与 USB 调试），点击 **Run** 安装，或运行根目录 [install_and_run.bat](install_and_run.bat)。
- **运行全部纯逻辑单元测试（26/26 通过）**：
  ```powershell
  $env:NODE_PATH = "<DevEco Studio>\plugins\codelinter\node_modules"
  node --test scripts/grad-eas.test.cjs scripts/market-intel.test.cjs scripts/v130-features.test.cjs
  ```

---

## 🇬🇧 English Introduction

### Overview

**HIT Grad (工大研助手)** is a lightweight, pure-native **HarmonyOS NEXT** application written in **ArkTS / ArkUI**, purpose-built for **graduate students at Harbin Institute of Technology (Main Campus / 本部)** — with zero third-party commercial SDKs and local-first storage.

Organized around **5 core bottom tabs** (`Today` / `Timetable` / `Campus` / `Academic` / `Mine`), HIT Grad focuses exclusively on HIT Main Campus graduate workflows: class schedules, published grades & GPA, **official full-campus notice search across 71 HIT portals & all 32 colleges**, **HIT employment search**, research tasks & exams, and HarmonyOS system calendar sync.

### Key Features

- **Today Dashboard**: Active teaching week, live hero countdown for ongoing/upcoming classes, daily class timeline, upcoming exams, and quick task checkboxes.
- **Weekly Timetable (12-Period Graduate Schedule)**: Native 7×12 grid aligned with HIT Main Campus graduate bell times (`08:00–22:30`), week switching, manual course/group-meeting entry, and one-tap EAS import.
- **Campus Official Hub & Job Search (v1.2.0)**:
  - **71 Verified HIT Official Sources (`*.hit.edu.cn`)**: Covers core campus portals (`today.hit.edu.cn` multi-page, `hitgs.hit.edu.cn`, `yzb.hit.edu.cn`, `hqjt.hit.edu.cn`, `lib.hit.edu.cn`), 8 Graduate School sub-channels, **all 32 HIT schools/faculties**, and 24 administrative offices & satellite institutes (Zhengzhou, Chongqing, Suzhou, Beijing) — all individually toggleable.
  - **Automatic Noise Folding & Priority Pinning**: Collapses routine counseling schedules / union notices (toggleable anytime) while highlighting urgent building closures, utility notices, and graduate academic deadlines.
  - **Dual-Mode Search & Full-Text Reading**: Works 100% out-of-the-box with **zero API key** (searches `today.hit.edu.cn/search`, cached official notices, and `job.hit.edu.cn`, fetching full article bodies to re-rank and extract relevant snippets). Optionally configure a local BYOK OpenAI-compatible API key to unlock **strictly grounded Q&A with `[1]` official citations**, single-article key-point extraction, and graduate digests.
  - **Clean Job Search (`就业查询`)**: Connects directly to `job.hit.edu.cn` (postings, campus talks, notices) and Today HIT recruitment feeds with optional keyword queries, master's/PhD priority toggle, and defense/SOE badges.
- **Fixed Dual-System Graduate Auth & Timetable Sync**: Automatic 3-step ArkWeb login pipeline (`i.hit.edu.cn` → `yjsgl` → pre-bridged `gcourse`) with in-page ArkWeb fallback when VPN verification hops occur.
- **Grades & GPA Calculator**: Term-filtered graduate grades, credit totals, weighted average, and 4.0-scale reference GPA with offline cache.
- **System Calendar Sync & ICS Export**: Idempotent one-tap HarmonyOS Calendar sync (15-minute reminders), `.ics` export/import, JSON backup/restore, and smart schedule entry.
- **v1.3.2 Solid Light / Dark Theme & Workspace Upgrade**:
  - Fix: add `zh_CN` permission-reason resources so Huawei AGC can read the Chinese calendar permission reasons from the package (previously only the default resource was mapped to `en_US`, leaving the Chinese reason empty and blocking test submission).
  - ✅ `v1.3.2` (`1030200`) has passed Huawei AppGallery invite-test review; test invitations have been sent out for HarmonyOS NEXT phones / tablets / PCs.
  - Simple, high-contrast solid light / dark mode switch (with automatic app-wide resource theming and memory), clean solid cards, while keeping the native HarmonyOS immersive-material floating tab bar and native `bindSheet` system-material modals.
  - Capsule-glass / classic-grid timetable switching, course detail progress ring, class start/end weather (Open-Meteo), static HIT Main Campus building map navigation, Bento workbench (GPA ring, exams, tasks, empty classrooms), and BYOK/local smart schedule parsing.

### Download & Quick Start

- **Huawei AppGallery Early Access (Recommended — Phone / Tablet / PC, No Self-Signing)**:
  Open the official invite link in your HarmonyOS NEXT system browser, accept the invitation, and install directly from Huawei AppGallery:
  [https://appgallery.huawei.com/link/invite-test-wap?taskId=2ae0309059b6f3584047e8ce8b4bff89](https://appgallery.huawei.com/link/invite-test-wap?taskId=2ae0309059b6f3584047e8ce8b4bff89)
  *(Invite code: `7l3K6uIk9FY`, valid until `2027-01-14`, up to 10,000 testers; open an Issue if it needs renewal.)*
- **Prebuilt Unsigned HAP**: Download [releases/HIT_Grad-1.3.2-unsigned.hap](releases/HIT_Grad-1.3.2-unsigned.hap) (or from [GitHub Releases](https://github.com/GK012/hit-grad/releases)) and sign/install it onto your HarmonyOS NEXT device using `hap_installer` or DevEco Studio.
- **Run unit tests (`26/26 passing`)**:
  ```powershell
  $env:NODE_PATH = "<DevEco Studio>\plugins\codelinter\node_modules"
  node --test scripts/grad-eas.test.cjs scripts/market-intel.test.cjs scripts/v130-features.test.cjs
  ```

---

### 免责声明 / Disclaimer

本项目为个人开发的非官方校园辅助工具，与哈尔滨工业大学官方无隶属关系。教务认证、官方通知抓取及就业查询均在设备本地直接与学校官方网站通信；可选 AI 原文精读功能采用用户自带密钥（BYOK）模式，配置仅保存在设备本地，不经过任何开发者服务器。

This is an unofficial, personal-use companion tool and is not affiliated with Harbin Institute of Technology. All academic and campus requests communicate directly from your device to official university endpoints, and optional AI features operate strictly in local BYOK (Bring Your Own Key) mode with zero developer backend servers.
