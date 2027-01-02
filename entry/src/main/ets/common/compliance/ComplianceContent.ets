/**
 * ComplianceContent.ets — 隐私政策、用户协议、非官方声明与工信部备案配置。
 *
 * 注意：文本与 docs/privacy-policy.html 保持完全一致；
 * 完成工信部 App 备案后，将 ICP_FILING_NUMBER 替换为实际备案号即可在“关于”页合规展示。
 */

export class ComplianceConfig {
  static readonly APP_NAME: string = '工大研助手';
  static readonly APP_VERSION: string = '2.0.0';
  static readonly BUNDLE_NAME: string = 'com.gongz.hitgrad';
  static readonly DEVELOPER_NAME: string = '个人开发者（GK012）';
  static readonly CONTACT_EMAIL: string = '272921321+GK012@users.noreply.github.com';
  static readonly PRIVACY_URL: string = 'https://gk012.github.io/hit-grad/privacy-policy.html';
  static readonly REPO_URL: string = 'https://github.com/GK012/hit-grad';
  /** 完成工信部移动互联网应用程序备案后填入，例如：黑ICP备XXXXXXXX号-1A */
  static readonly ICP_FILING_NUMBER: string = '待完成工信部 App 备案后填入';
  static readonly MIIT_BEIAN_URL: string = 'https://beian.miit.gov.cn/';
  static readonly UPDATED_DATE: string = '2027-01-02';
}

export class ComplianceSection {
  title: string;
  body: string;

  constructor(title: string, body: string) {
    this.title = title;
    this.body = body;
  }
}

export class ComplianceContent {
  static readonly CONSENT_SUMMARY: string =
    '欢迎使用「工大研助手」。本应用为非官方校园效率工具，与哈尔滨工业大学官方无隶属关系。\n\n' +
    '我们高度重视您的个人信息与隐私安全：\n' +
    '1. 本应用不设立任何第三方开发者服务器，不接入广告、统计或推送 SDK。\n' +
    '2. 您的课表、成绩缓存、科研待办、考试安排及教务会话仅存储在您的设备本地。\n' +
    '3. 网络权限仅在您主动登录教务、同步课表/成绩或浏览校内通知时直连学校官网。\n' +
    '4. 系统日历读写权限仅在您主动点击“同步至手机系统日历”时向您申请。';

  static readonly PRIVACY_SECTIONS: ComplianceSection[] = [
    new ComplianceSection(
      '一、引言与非官方声明',
      '「工大研助手」（以下简称“本应用”）是由个人开发者维护的 HarmonyOS NEXT 校园课表与学习效率工具，专门面向哈尔滨工业大学（本部）研究生。本应用并非哈尔滨工业大学官方发布的应用，与学校及教务部门不存在隶属或授权关系。'
    ),
    new ComplianceSection(
      '二、我们如何收集与使用信息',
      '本应用遵循“最小必要、本地优先”原则，不向任何开发者自建服务器上传您的个人数据：\n' +
      '• 教务与校园卡认证会话：当您主动在应用内网页完成哈尔滨工业大学统一身份认证时，本应用仅在设备本地保存学校系统签发的 Cookie 与基本学号/姓名展示信息，用于后续直接向学校系统查询您本人的课表、已公布成绩与校园卡余额/消费流水。本应用不会读取、记录或上传您的统一认证密码或任何支付密码。\n' +
      '• 本地学习与科研台账数据：您的课表、科研待办、考试安排、校园卡本地账本、硕博培养进度、学术报告打卡、成果 DDL、实践记录及培养画像均保存在设备本地 Preferences 存储中，仅归您本人掌控。\n' +
      '• 可选自带 AI 接口（BYOK）：如您主动填写第三方兼容大模型 API Key 并触发总结功能，仅在您点击时由设备直连您自行指定的模型服务商，开发者不经过、不存储您的密钥与请求内容。\n' +
      '• 演示体验模式：若您选择“本地演示数据体验”，全部数据均由本地合成，不产生任何网络请求，也不收集任何个人信息。'
    ),
    new ComplianceSection(
      '三、系统权限调用说明',
      '• 网络访问（ohos.permission.INTERNET / GET_NETWORK_INFO）：仅在您同意本隐私政策后，于您主动触发教务登录、课表导入、成绩/校园卡刷新、校内通知与公开教师主页浏览或天气查询时使用。\n' +
      '• 系统日历读写（ohos.permission.READ_CALENDAR / WRITE_CALENDAR）：非默认开启，仅在您主动点击“同步至手机系统日历”或“写日历提醒”并授权后调用，用于写入课程与培养日程并避免重复创建。拒绝该权限不影响核心功能。\n' +
      '• 无定位权限：校区/基地天气仅依据您手动选择的城市名称向公开气象接口查询，绝不申请或读取您的真实地理位置。'
    ),
    new ComplianceSection(
      '四、第三方 SDK 与数据共享',
      '本应用不集成任何第三方统计、广告、推送、支付或商业分析 SDK，不会向任何第三方出售、共享或披露您的个人信息。内置浏览器仅在您主动访问学校官方校园卡等网页并点击页面链接时，交由系统处理外部应用或系统浏览器跳转，本应用不经手任何资金与支付密码。'
    ),
    new ComplianceSection(
      '五、您的权利（查询、删除与撤回同意）',
      '您随时可以在应用内：\n' +
      '• 在「我的」页面退出当前教务登录并清除本地会话与浏览器 Cookie；\n' +
      '• 在「我的 → 隐私政策与用户协议」点击「清除全部本地数据并撤回同意」，一键删除本应用在设备本地保存的全部课表、待办、考试、成绩缓存与会话记录并退出应用；\n' +
      '• 卸载本应用将由 HarmonyOS 系统彻底清除全部本地沙箱数据。'
    ),
    new ComplianceSection(
      '六、联系开发者',
      '如您对本隐私政策或数据安全有任何疑问、建议或投诉，请通过开发者邮箱联系：' + ComplianceConfig.CONTACT_EMAIL +
      '，或访问项目主页：' + ComplianceConfig.REPO_URL + '。我们将在收到反馈后 15 个工作日内回复处理。'
    )
  ];

  static readonly USER_AGREEMENT_SECTIONS: ComplianceSection[] = [
    new ComplianceSection(
      '一、服务内容与使用范围',
      '本应用为用户提供研究生课表展示、教务课表/成绩辅助同步、科研待办与考试管理、系统日历导出及校园常用网站快捷浏览功能。'
    ),
    new ComplianceSection(
      '二、数据准确性声明',
      '课表、成绩及校内通知均来源于哈尔滨工业大学相关公开或授权网页。如因学校系统调整、网络波动或临时调停课导致展示差异，请务必以学校官方教务系统与学院正式通知为准。'
    ),
    new ComplianceSection(
      '三、合规使用义务',
      '请您妥善保管个人校园账号与设备安全，仅使用本应用查询和管理您本人合法授权的个人学业数据，不得利用本应用进行高频抓取或其他干扰学校信息系统正常运行的行为。'
    )
  ];
}
