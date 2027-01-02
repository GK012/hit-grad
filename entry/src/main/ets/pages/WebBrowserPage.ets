/**
 * WebBrowserPage.ets — 应用内浏览器（共享教务与统一认证 Cookie，支持完整拦截支付宝/微信/云闪付支付 Scheme、
 * intent:// 转换、window.open/target=_blank 表单支付兼容与系统浏览器一键兜底）。
 */
import { common, Want } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { GradTheme, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { GradEasUrls } from '../feature/eas/GradEasConfig';

/** 注入支付/校内表单兼容脚本：避免新中新校园卡等页面的 target="_blank" 或 window.open() 在 WebView 内静默失效 */
const PAYMENT_POPUP_SHIM_JS: string = `(function(){
  if (window.__hitGradPopupShim) return;
  window.__hitGradPopupShim = true;
  try {
    var origOpen = window.open;
    window.open = function(u) {
      if (typeof u === 'string' && u.length > 0 && u !== 'about:blank') {
        window.location.href = u;
        return window;
      }
      return origOpen ? origOpen.apply(window, arguments) : window;
    };
    document.addEventListener('click', function(e) {
      var el = e.target;
      while (el && el.tagName !== 'A') el = el.parentElement;
      if (el && el.tagName === 'A' && el.getAttribute('target') === '_blank') {
        el.removeAttribute('target');
      }
    }, true);
    document.addEventListener('submit', function(e) {
      var f = e.target;
      if (f && f.target === '_blank') {
        f.target = '_self';
      }
    }, true);
  } catch (err) {}
})();`;

@Entry
@Component
struct WebBrowserPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @State pageTitle: string = '校园网页';
  @State targetUrl: string = '';
  @State currentUrl: string = '';
  @State progress: number = 0;
  @State canGoBack: boolean = false;
  @State isPaymentPage: boolean = false;
  private webCtrl: webview.WebviewController = new webview.WebviewController();
  private lastExternalUrl: string = '';
  private lastExternalMs: number = 0;

  aboutToAppear(): void {
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
      webview.WebviewController.addIntelligentTrackingPreventionBypassingList(GradEasUrls.ITP_BYPASS_HOSTS);
    } catch (_) {
    }
    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      this.pageTitle = rec['title'] || '校园网页';
      this.targetUrl = rec['url'] || '';
      this.currentUrl = this.targetUrl;
      this.updatePaymentHint(this.targetUrl);
    }
  }

  onBackPress(): boolean {
    try {
      if (this.webCtrl.accessBackward()) {
        this.webCtrl.backward();
        return true;
      }
    } catch (_) {
    }
    return false;
  }

  private updatePaymentHint(url: string): void {
    const lower: string = url.trim().toLowerCase();
    this.isPaymentPage = lower.includes('xyk.hit.edu.cn') ||
      lower.includes('ecard') ||
      lower.includes('alipay.com') ||
      lower.includes('tenpay.com') ||
      lower.includes('unionpay.com') ||
      lower.includes('icbc.com.cn') ||
      lower.includes('ccb.com');
  }

  private isNonHttpScheme(url: string): boolean {
    const trimmed: string = url.trim();
    if (trimmed.length === 0) return false;
    const lower: string = trimmed.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://') ||
      lower.startsWith('about:') || lower.startsWith('data:') ||
      lower.startsWith('blob:') || lower.startsWith('javascript:')) {
      return false;
    }
    return /^[a-z][a-z0-9+.-]*:/i.test(trimmed);
  }

  /** 将标准 intent://...#Intent;scheme=xxx;...;end 链接规范化为通用外部应用 URI */
  private normalizeExternalSchemeUrl(rawUrl: string): string {
    const trimmed: string = rawUrl.trim();
    if (!trimmed.toLowerCase().startsWith('intent://')) {
      return trimmed;
    }
    const hashIdx: number = trimmed.indexOf('#Intent;');
    if (hashIdx < 0) {
      return trimmed;
    }
    const pathPart: string = trimmed.substring('intent://'.length, hashIdx);
    const metaPart: string = trimmed.substring(hashIdx + '#Intent;'.length);
    const schemeMatch: RegExpExecArray | null = /(?:^|;)scheme=([^;]+)/i.exec(metaPart);
    if (schemeMatch !== null && schemeMatch[1].trim().length > 0) {
      return schemeMatch[1].trim() + '://' + pathPart;
    }
    const fallbackMatch: RegExpExecArray | null = /(?:^|;)S\.browser_fallback_url=([^;]+)/i.exec(metaPart);
    if (fallbackMatch !== null && fallbackMatch[1].trim().length > 0) {
      try {
        return decodeURIComponent(fallbackMatch[1].trim());
      } catch (_) {
        return fallbackMatch[1].trim();
      }
    }
    return trimmed;
  }

  private friendlyAppNameForUrl(url: string): string {
    const lower: string = url.toLowerCase();
    if (lower.startsWith('tel:')) {
      return '电话';
    }
    if (lower.startsWith('mailto:')) {
      return '邮件';
    }
    return '外部应用';
  }

  private async launchExternalUrl(rawUrl: string, failTip: string = ''): Promise<void> {
    const normalized: string = this.normalizeExternalSchemeUrl(rawUrl);
    const now: number = Date.now();
    // 防止支付页短时间内通过 iframe + location 双重触发导致重复拉起
    if (normalized === this.lastExternalUrl && now - this.lastExternalMs < 1500) {
      return;
    }
    this.lastExternalUrl = normalized;
    this.lastExternalMs = now;

    const appName: string = this.friendlyAppNameForUrl(normalized);
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;

    // 1. 优先使用 HarmonyOS 标准 openLink(appLinkingOnly: false) 拉起支付宝/微信/浏览器
    try {
      await ctx.openLink(normalized, { appLinkingOnly: false });
      return;
    } catch (_) {
    }

    // 2. 兜底使用 startAbility(viewData)
    try {
      const want: Want = {
        action: 'ohos.want.action.viewData',
        uri: normalized
      };
      await ctx.startAbility(want);
      return;
    } catch (_) {
    }

    // 3. 若是 intent:// 且含浏览器兜底链接，则在当前页加载兜底链接
    if (rawUrl.toLowerCase().startsWith('intent://')) {
      const fb: RegExpExecArray | null = /(?:^|;)S\.browser_fallback_url=([^;]+)/i.exec(rawUrl);
      if (fb !== null && fb[1].trim().length > 0) {
        try {
          const decoded: string = decodeURIComponent(fb[1].trim());
          if (decoded.startsWith('http://') || decoded.startsWith('https://')) {
            this.webCtrl.loadUrl(decoded);
            return;
          }
        } catch (_) {
        }
      }
    }

    const msg: string = failTip.length > 0
      ? failTip
      : ('未检测到「' + appName + '」或无法直接唤起，可点击右上角「系统浏览器」继续支付');
    this.getUIContext().getPromptAction().showToast({ message: msg, duration: 3000 });
  }

  private handleInterceptUrl(reqUrl: string): boolean {
    if (reqUrl.length === 0) {
      return false;
    }
    if (this.isNonHttpScheme(reqUrl)) {
      void this.launchExternalUrl(reqUrl);
      return true;
    }
    this.updatePaymentHint(reqUrl);
    return false;
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([GradTheme.TEXT]);
        }
        .width(38)
        .height(38)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('返回')
        .onClick(() => {
          try {
            if (this.webCtrl.accessBackward()) {
              this.webCtrl.backward();
              return;
            }
          } catch (_) {
          }
          this.getUIContext().getRouter().back();
        });

        Text(this.pageTitle)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.paperplane'))
            .fontSize(16)
            .fontColor([GradTheme.PRIMARY]);
        }
        .width(36)
        .height(36)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .accessibilityText('在系统浏览器打开')
        .onClick(() => {
          GradHaptics.tick();
          let u: string = this.currentUrl || this.targetUrl;
          try {
            const live: string = this.webCtrl.getUrl();
            if (live && (live.startsWith('http://') || live.startsWith('https://'))) {
              u = live;
            }
          } catch (_) {
          }
          if (u.startsWith('http://') || u.startsWith('https://')) {
            void this.launchExternalUrl(u, '无法拉起系统浏览器');
          }
        });

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.repeat_1'))
            .fontSize(18)
            .fontColor([GradTheme.PRIMARY]);
        }
        .width(36)
        .height(36)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .accessibilityText('刷新网页')
        .onClick(() => {
          try {
            this.webCtrl.refresh();
          } catch (_) {
          }
        });

        Button('关闭')
          .fontSize(13)
          .height(32)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .onClick(() => {
            this.getUIContext().getRouter().back();
          });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      if (this.progress > 0 && this.progress < 100) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(3)
          .color(GradTheme.PRIMARY);
      }

      if (this.isPaymentPage) {
        Row({ space: 10 }) {
          Text('选择支付宝/微信时将自动唤起客户端；若未弹出可点右侧用系统浏览器付款')
            .fontSize(11.5)
            .fontColor(GradTheme.PRIMARY)
            .layoutWeight(1)
            .maxLines(2);
          Button('系统浏览器')
            .height(28)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(9)
            .padding({ left: 10, right: 10 })
            .onClick(() => {
              GradHaptics.tick();
              let u: string = this.currentUrl || this.targetUrl;
              try {
                const live: string = this.webCtrl.getUrl();
                if (live && (live.startsWith('http://') || live.startsWith('https://'))) {
                  u = live;
                }
              } catch (_) {
              }
              if (u.startsWith('http://') || u.startsWith('https://')) {
                void this.launchExternalUrl(u, '无法拉起系统浏览器');
              }
            });
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
        .backgroundColor(GradTheme.PRIMARY_SOFT);
      }

      if (this.targetUrl.length > 0) {
        Web({ src: this.targetUrl, controller: this.webCtrl })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .mixedMode(MixedMode.All)
          .multiWindowAccess(false)
          .allowWindowOpenMethod(true)
          .onLoadIntercept((event) => {
            if (event && event.data) {
              const reqUrl: string = event.data.getRequestUrl();
              return this.handleInterceptUrl(reqUrl);
            }
            return false;
          })
          .onOverrideUrlLoading((webResourceRequest) => {
            if (webResourceRequest !== undefined && webResourceRequest !== null) {
              const reqUrl: string = webResourceRequest.getRequestUrl();
              return this.handleInterceptUrl(reqUrl);
            }
            return false;
          })
          .onPageBegin((event) => {
            if (event && event.url && event.url.length > 0) {
              this.currentUrl = event.url;
              this.updatePaymentHint(event.url);
            }
          })
          .onTitleReceive((event) => {
            if (event && event.title && event.title.trim().length > 0) {
              this.pageTitle = event.title.trim();
            }
          })
          .onProgressChange((event) => {
            this.progress = event?.newProgress ?? 0;
          })
          .onPageEnd((event) => {
            if (event && event.url && event.url.length > 0) {
              this.currentUrl = event.url;
              this.updatePaymentHint(event.url);
            }
            try {
              this.webCtrl.runJavaScript(PAYMENT_POPUP_SHIM_JS);
            } catch (_) {
            }
            try {
              this.canGoBack = this.webCtrl.accessBackward();
            } catch (_) {
              this.canGoBack = false;
            }
          })
          .width('100%')
          .layoutWeight(1);
      } else {
        Column({ space: 10 }) {
          Text('未提供有效的网页链接')
            .fontSize(14)
            .fontColor(GradTheme.TEXT_SECONDARY);
          Button('返回')
            .height(36)
            .fontSize(13)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
            .onClick(() => {
              this.getUIContext().getRouter().back();
            });
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center);
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }
}
