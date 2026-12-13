# 工大研助手（HIT Grad）华为应用市场上架全流程指南

本指南整理了从 **证书申请、工信部 App 备案、正式包构建（`.app`）到 AppGallery Connect（AGC）提审** 的完整步骤与可直接复制的元数据文案。应用内的隐私弹窗、撤回同意清除数据、非官方声明与审核演示模式均已在代码中实现就绪。

---

## 一、上架前准备清单

- [ ] 已注册并实名认证 **华为开发者联盟账号**（个人开发者即可）
- [ ] 已在 AppGallery Connect 创建 HarmonyOS 应用（包名：`cn.hit.gradassistant`）
- [ ] 已托管公开可访问的《隐私政策》链接（可直接开启 GitHub Pages 托管本仓库 `docs/privacy-policy.html`，或粘贴内容至 **华为协议托管服务**）
- [ ] 已完成 **工信部移动互联网应用程序（App）备案**，并将备案号填入 `entry/src/main/ets/common/compliance/ComplianceContent.ets` 的 `ICP_FILING_NUMBER`
- [ ] 已配置正式发布签名（`.p12` / `.cer` / `.p7b`）并打包出已签名 `.app` 文件

---

## 二、申请正式发布证书与 Profile（在 DevEco Studio + AGC 中操作）

1. **生成密钥库（`.p12`）与证书请求文件（`.csr`）**  
   打开 DevEco Studio → `Build -> Generate Key and CSR`：
   - 点击 `New` 创建新的 `.p12` 密钥库文件（**切勿提交到 Git 仓库**，请安全备份至个人网盘/U盘）。
   - 填写 Alias、密码后，点击 `Next` 生成 `.csr` 文件。
2. **在 AGC 申请发布证书（`.cer`）与发布 Profile（`.p7b`）**  
   登录 [AppGallery Connect](https://developer.huawei.com/consumer/cn/service/josp/agc/index.html) → `用户与访问 -> 证书管理`：
   - 新增证书，类型选 **发布证书**，上传刚才生成的 `.csr`，下载发布证书 `release.cer`。
   - 进入 `我的项目 -> 你的应用 -> HarmonyOS应用 -> HAP Provision Profile 管理`，新增 **发布类型** Profile，勾选刚才的发布证书并下载 `release.p7b`。
3. **提取工信部 App 备案所需的公钥与签名指纹（SHA-256 / MD5）**  
   在 PowerShell 中运行（替换路径与别名）：
   ```powershell
   & "d:\Programs\Huawei\DevEco Studio\jbr\bin\keytool.exe" -list -v -keystore "你的release.p12" -storetype PKCS12
   ```
   输出中的 `SHA256`（去掉冒号）及 `MD5` 即为工信部 App 备案所需的证书指纹；如备案平台需要 PEM 公钥，可导出 `release.cer` 公钥：
   ```powershell
   & "d:\Programs\Huawei\DevEco Studio\jbr\bin\keytool.exe" -exportcert -rfc -keystore "你的release.p12" -storetype PKCS12 -alias "你的alias" -file "public_cert.pem"
   ```
4. **绑定 `store` 发布签名并生成正式 `.app` 包**  
   - 在 DevEco Studio 打开 `File -> Project Structure -> Signing Configs`，新增一条名为 `store` 的正式签名配置，分别填入 `.p12`、密码、`release.cer` 和 `release.p7b`。
   - 在 `build-profile.json5` 的 `products` 中将 `store` 产品的 `"signingConfig"` 指向 `"store"`（不要提交含密码的 `build-profile.json5` 到公开仓库）。
   - 双击运行根目录 [build_release.bat](../build_release.bat)，成功后在 `build/outputs/store/` 获取已签名的 `*.app` 上架包。

---

## 三、AppGallery Connect 商店元数据（可直接复制填写）

| 字段 | 推荐填写内容 |
| :--- | :--- |
| **应用名称** | `工大研助手` |
| **应用包名** | `cn.hit.gradassistant` |
| **一句话简介** | `哈工大本部研究生专属课表、成绩与科研待办工具` |
| **应用分类** | `教育 -> 大学 / 校园工具`（或 `实用工具 -> 效率`） |
| **商店图标** | 使用本仓库已生成的 `docs/store-assets/store_icon_512.png`（或 `store_icon_216.png`） |
| **隐私政策网址** | 在 GitHub 仓库 `Settings -> Pages` 开启 `main` 分支 `/docs` 目录后即为：`https://gk012.github.io/hit-grad/privacy-policy.html`（或使用华为协议托管服务生成链接） |
| **是否含第三方 SDK** | 否（纯原生 HarmonyOS ArkTS 实现，0 第三方 SDK） |
| **是否含广告** | 否 |

### 应用完整介绍（可直接复制）

> 「工大研助手」是一款专为哈尔滨工业大学（本部）研究生打造的轻量级原生鸿蒙（HarmonyOS NEXT）校园学习效率工具。
>
> **核心功能：**
> - **今日日程**：自动计算当前教学周，首页展示正在上课与下一节课倒计时，按时间轴呈现今日排课与科研待办。
> - **研究生周课表**：适配本部研究生 12 节官方作息时间（08:00–22:30），支持周次切换、课程详情查看、手动添加课程/课题组组会。
> - **课表与成绩辅助同步**：登录本部研究生教务后自动打通研究生管理系统与课程系统，支持一键导入课表、查询已公布成绩及计算加权均分与参考 GPA。
> - **科研待办与考试管理**：按科研、组会、论文、作业分类记录任务，支持手动登记学院通知的考试日程。
> - **系统日历与校园入口**：一键同步课表至鸿蒙系统日历（含课前 15 分钟提醒）及导出 ICS；聚合研究生院通知、今日哈工大公告及场地课表、图书馆等常用网站。
>
> **声明**：本应用为个人开发的非官方校园工具，与哈尔滨工业大学官方无隶属关系。所有数据均仅存储在用户设备本地，无第三方服务器，无任何广告。

### 权限使用说明（AGC 权限声明栏直接复制）

- `ohos.permission.INTERNET` / `ohos.permission.GET_NETWORK_INFO`：用于用户主动登录学校教务、同步个人课表/成绩及浏览校内通知网页。
- `ohos.permission.READ_CALENDAR` / `ohos.permission.WRITE_CALENDAR`：仅在用户主动点击「同步当前课表到手机系统日历」并授权后使用，用于将课程写入系统日历并避免重复创建。

### 给华为审核员的测试备注（**极其重要，避免因无学号被拒审！**）

> 尊敬的审核老师：
> 1. 本应用为非官方校园辅助工具，真实教务同步需使用哈尔滨工业大学（本部）在读研究生学号及校园统一认证。
> 2. 为方便您完整审核应用全部界面与功能，应用内提供了**纯本地离线示例数据体验模式**：
>    - 首次打开应用，请点击同意《隐私政策》进入首页；
>    - 点击底部导航栏 **「教务」** 标签页；
>    - 点击账号卡片下方的 **「无学号？使用本地示例数据体验」** → 弹窗点击 **「立即体验」**；
>    - 即可在设备本地载入合成示例课表、示例成绩、示例科研待办与示例考试，完整体验「今日」「课表」「成绩与绩点」「科研与考试」「同步至手机系统日历」「导出 ICS」「隐私撤回清除数据」等全部核心功能（示例模式全程离线，不访问学校服务器）。
> 3. 审核完成后可在「我的」页面点击「退出本地示例模式」或通过「隐私政策与用户协议 -> 清除全部本地数据并撤回同意」重置应用。
