/**
 * GradWebLoginMachine.ets — 本部研究生三步登录与 gcourse 预桥接状态机（纯逻辑，支持单元测试）。
 *
 * 完整三步流：
 *  Step 1 (PORTAL): 用户在 i-hit-edu-cn.vpn.hit.edu.cn 完成统一身份认证与二次验证
 *  Step 2 (YJSGL):  自动打开 yjsgl-hit-edu-cn.vpn.hit.edu.cn/common/casLogin -> /xs/index，
 *                   采用 RFC 6265 最长路径优先采集 Cookie，并验证学号/姓名
 *  Step 3 (GCOURSE_BRIDGE): 利用已登录的同一个 ArkWeb 自动访问 /yjsgl/outInterface/grkb，
 *                   让 ArkWeb 自身完成深信服 VPN 对 gcourse 主机的 ivpn verify / shortcut 握手，
 *                   同步采集 gcourseCookies 与 yjsglCookies 一并保存！
 */
import { GradSession } from '../../common/model/GradModels';
import { GradEasUrls } from './GradEasConfig';
import { GradEasService, GradProfileInfo } from './GradEasService';
import { GradHttpClient } from './GradHttpClient';

export enum GradLoginStage {
  PORTAL_AUTH = 'PORTAL_AUTH',
  YJSGL_VERIFY = 'YJSGL_VERIFY',
  GCOURSE_BRIDGE = 'GCOURSE_BRIDGE',
  DONE = 'DONE',
  ERROR = 'ERROR'
}

export interface GradWebAdapter {
  loadUrl: (url: string) => void;
  fetchCookies: (url: string) => Promise<string>;
  verifyProfile?: (cookies: Map<string, string>) => Promise<GradProfileInfo>;
}

export class GradWebLoginMachine {
  onStageChanged: (stage: GradLoginStage, hint: string) => void = () => {};
  onFinished: (session: GradSession) => void = () => {};
  onError: (message: string) => void = () => {};

  private readonly adapter: GradWebAdapter;
  private stage: GradLoginStage = GradLoginStage.PORTAL_AUTH;
  private finished: boolean = false;
  private portalOpenedCount: number = 0;
  private verifyingYjsgl: boolean = false;
  private yjsglVerifyAttempts: number = 0;
  private session: GradSession = new GradSession();
  private gcourseTimeoutTimer: number = -1;
  private pollTimer: number = -1;
  private lastUrl: string = '';

  constructor(adapter: GradWebAdapter) {
    this.adapter = adapter;
  }

  start(): void {
    this.stop();
    this.finished = false;
    this.stage = GradLoginStage.PORTAL_AUTH;
    this.portalOpenedCount = 0;
    this.verifyingYjsgl = false;
    this.yjsglVerifyAttempts = 0;
    this.session = new GradSession();
    this.lastUrl = '';
    this.emitStage(GradLoginStage.PORTAL_AUTH, '第 1/3 步：请完成哈工大统一身份认证');
  }

  stop(): void {
    this.finished = true;
    this.clearTimers();
  }

  private clearTimers(): void {
    if (this.gcourseTimeoutTimer >= 0) {
      clearTimeout(this.gcourseTimeoutTimer);
      this.gcourseTimeoutTimer = -1;
    }
    if (this.pollTimer >= 0) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private emitStage(stage: GradLoginStage, hint: string): void {
    this.stage = stage;
    this.onStageChanged(stage, hint);
  }

  notifyPageBegin(url: string): void {
    if (this.finished) {
      return;
    }
    this.lastUrl = url;
    if (this.pollTimer >= 0) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
    // 处于可选的 gcourse 预桥接时，如果突然被打回统一认证页，直接用已验证好的 yjsgl 会话完成登录
    if (this.stage === GradLoginStage.GCOURSE_BRIDGE && GradWebLoginMachine.isAuthPage(url)) {
      this.completeLogin();
    }
  }

  async notifyPageEnd(url: string): Promise<void> {
    if (this.finished || url.length === 0) {
      return;
    }
    this.lastUrl = url;

    // 认证页 / 二次认证页：保持等待用户输入
    if (GradWebLoginMachine.isAuthPage(url)) {
      if (this.stage === GradLoginStage.GCOURSE_BRIDGE) {
        this.completeLogin();
      }
      return;
    }

    // 阶段 3：正在预桥接 gcourse 课程系统
    if (this.stage === GradLoginStage.GCOURSE_BRIDGE) {
      if (GradEasUrls.hostOf(url) === GradEasUrls.hostOf(GradEasUrls.GCOURSE_BASE)) {
        if (GradEasUrls.pathOf(url).includes('/to-welcome')) {
          // /to-welcome 表示课程系统未拿到有效教学身份票据，不把无效 cookie 标为“双通道就绪”
          this.completeLogin();
          return;
        }
        await this.captureGcourseAndFinish(url);
      }
      return;
    }

    // 阶段 1：检测到本部 VPN 门户首页，自动跳转至研究生管理系统 CAS 入口
    if (GradWebLoginMachine.isPortalHome(url)) {
      if (this.portalOpenedCount >= 3) {
        this.emitStage(GradLoginStage.ERROR, '门户反复跳转，请点击右上角重置登录');
        this.onError('认证反复返回门户入口，请重置网页登录后重试');
        return;
      }
      this.portalOpenedCount++;
      this.emitStage(GradLoginStage.YJSGL_VERIFY, '第 2/3 步：正在进入研究生管理系统…');
      this.adapter.loadUrl(GradEasUrls.YJSGL_CAS_LOGIN);
      return;
    }

    // 阶段 2：到达研究生管理系统首页 (/xs/index) 或业务页，采集并验证 yjsgl 会话
    if (GradWebLoginMachine.isYjsglReadyPage(url)) {
      await this.tryVerifyYjsgl(url);
    }
  }

  private async tryVerifyYjsgl(url: string): Promise<void> {
    if (this.finished || this.verifyingYjsgl) {
      return;
    }
    this.verifyingYjsgl = true;
    this.emitStage(GradLoginStage.YJSGL_VERIFY, '第 2/3 步：正在校验研究生系统会话…');
    try {
      const cookies: Map<string, string> = await this.collectYjsglCookies(url);
      if (this.finished) {
        return;
      }
      const hasSdp: boolean = (cookies.get('sdp_user_token') ?? '').trim().length > 0;
      const hasJs: boolean = (cookies.get('JSESSIONID') ?? '').trim().length > 0;
      if (!hasSdp || !hasJs) {
        this.verifyingYjsgl = false;
        this.scheduleYjsglRetry(url);
        return;
      }
      const verifier = this.adapter.verifyProfile ??
        ((c: Map<string, string>): Promise<GradProfileInfo> => GradEasService.verifyYjsglProfile(c, 10000));
      const profile: GradProfileInfo = await verifier(cookies);
      if (this.finished) {
        return;
      }
      if (profile.valid) {
        this.session.studentId = profile.studentId;
        this.session.studentName = profile.studentName;
        this.session.yjsglCookies = cookies;
        this.session.loginTimeMs = Date.now();
        this.session.expired = false;
        this.session.expiredReason = '';
        this.verifyingYjsgl = false;
        // 立刻进入第 3 步：在同一个 ArkWeb 中预桥接 gcourse，彻底解决 VPN 跨主机报过期的问题！
        this.beginGcourseBridge();
        return;
      }
      this.verifyingYjsgl = false;
      this.scheduleYjsglRetry(url);
    } catch (_) {
      this.verifyingYjsgl = false;
      this.scheduleYjsglRetry(url);
    }
  }

  private scheduleYjsglRetry(url: string): void {
    this.yjsglVerifyAttempts++;
    if (this.yjsglVerifyAttempts >= 8) {
      this.emitStage(GradLoginStage.ERROR, '研究生会话验证超时，请刷新页面重试');
      this.onError('研究生系统会话尚未就绪，请确认网页已进入首页后刷新重试');
      return;
    }
    this.pollTimer = setTimeout(() => {
      this.pollTimer = -1;
      if (!this.finished && this.lastUrl === url) {
        void this.tryVerifyYjsgl(url);
      }
    }, 700);
  }

  private beginGcourseBridge(): void {
    if (this.finished) {
      return;
    }
    this.emitStage(GradLoginStage.GCOURSE_BRIDGE, '第 3/3 步：正在自动打通研究生课程系统…');
    // 最多等待 10 秒，超时也不丢弃已验证好的 yjsgl 会话
    this.gcourseTimeoutTimer = setTimeout(() => {
      this.gcourseTimeoutTimer = -1;
      if (!this.finished && this.stage === GradLoginStage.GCOURSE_BRIDGE) {
        this.completeLogin();
      }
    }, 10000);
    this.adapter.loadUrl(GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_TIMETABLE_ENTRY);
  }

  private async captureGcourseAndFinish(currentUrl: string): Promise<void> {
    if (this.finished) {
      return;
    }
    // 采集 gcourse 多个路径的 Cookie，确保拿到最精确的 JSESSIONID + VPN 网关 Cookie
    const probeUrls: string[] = [
      GradEasUrls.GCOURSE_BASE + GradEasUrls.GCOURSE_TIMETABLE_CURRENT,
      currentUrl,
      GradEasUrls.GCOURSE_BASE + '/'
    ];
    const merged: Map<string, string> = new Map<string, string>();
    for (let i: number = 0; i < probeUrls.length; i++) {
      const raw: string = await this.adapter.fetchCookies(probeUrls[i]);
      const parsed: Map<string, string> = GradHttpClient.parseCookieHeader(raw);
      parsed.forEach((v: string, k: string) => {
        if (!merged.has(k)) {
          merged.set(k, v);
        }
      });
    }
    // 补充 yjsgl 中的 VPN 网关 Cookie（不覆盖 gcourse 自己的 JSESSIONID）
    const gw: Map<string, string> = GradHttpClient.extractGatewayCookies(this.session.yjsglCookies);
    gw.forEach((v: string, k: string) => {
      if (!merged.has(k)) {
        merged.set(k, v);
      }
    });
    if ((merged.get('JSESSIONID') ?? '').trim().length > 0) {
      this.session.gcourseCookies = merged;
      this.session.gcourseSyncedAtMs = Date.now();
      this.completeLogin();
    } else {
      // Cookie 可能刚写入，稍等 500ms 再读一次
      this.pollTimer = setTimeout(async () => {
        this.pollTimer = -1;
        if (this.finished) {
          return;
        }
        const retryRaw: string = await this.adapter.fetchCookies(GradEasUrls.GCOURSE_BASE + GradEasUrls.GCOURSE_TIMETABLE_CURRENT);
        const retryMap: Map<string, string> = GradHttpClient.parseCookieHeader(retryRaw);
        retryMap.forEach((v: string, k: string) => {
          if (!merged.has(k)) {
            merged.set(k, v);
          }
        });
        if (merged.size > 0) {
          this.session.gcourseCookies = merged;
          this.session.gcourseSyncedAtMs = Date.now();
        }
        this.completeLogin();
      }, 500);
    }
  }

  private completeLogin(): void {
    if (this.finished) {
      return;
    }
    this.finished = true;
    this.clearTimers();
    this.emitStage(GradLoginStage.DONE, '登录与课程系统同步完成');
    this.onFinished(this.session);
  }

  private async collectYjsglCookies(currentUrl: string): Promise<Map<string, string>> {
    // 按精确路径从高到低依次采集：/yjsgl/common/getXsJbxx 排第一，防止 / 路径的 JSESSIONID 遮蔽 /yjsgl！
    const probes: string[] = [
      GradEasUrls.YJSGL_BASE + GradEasUrls.YJSGL_PROFILE_PATH,
      currentUrl,
      GradEasUrls.YJSGL_INDEX,
      GradEasUrls.YJSGL_BASE + '/',
      GradEasUrls.PORTAL_BASE + '/'
    ];
    const out: Map<string, string> = new Map<string, string>();
    for (let i: number = 0; i < probes.length; i++) {
      const raw: string = await this.adapter.fetchCookies(probes[i]);
      const parsed: Map<string, string> = GradHttpClient.parseCookieHeader(raw);
      parsed.forEach((v: string, k: string) => {
        if (!out.has(k)) {
          out.set(k, v);
        }
      });
    }
    return out;
  }

  static isAuthPage(url: string): boolean {
    const path: string = GradEasUrls.pathOf(url);
    return path.includes('/authserver/login') || path.includes('/authserver/reauthcheck/');
  }

  static isPortalHome(url: string): boolean {
    const host: string = GradEasUrls.hostOf(url);
    const path: string = GradEasUrls.pathOf(url).replace(/\/+$/, '');
    return host === GradEasUrls.hostOf(GradEasUrls.PORTAL_BASE) && (path === '/portal/home' || path === '/portal');
  }

  static isYjsglReadyPage(url: string): boolean {
    const host: string = GradEasUrls.hostOf(url);
    const path: string = GradEasUrls.pathOf(url);
    if (host !== GradEasUrls.hostOf(GradEasUrls.YJSGL_BASE)) {
      return false;
    }
    return path.includes('/xs/index') || (path.length > 1 && !path.includes('login') && !path.includes('logout'));
  }
}
