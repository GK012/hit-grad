/**
 * WebBrowserPage.ets — 应用内浏览器（共享教务与统一认证 Cookie，支持拦截支付宝/微信/云闪付等支付 Scheme 与外部浏览器兜底）。
 */
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { GradTheme, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';

@Entry
@Component
struct WebBrowserPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @State pageTitle: string = '校园网页';
  @State targetUrl: string = '';
  @State currentUrl: string = '';
  @State progress: number = 0;
  @State canGoBack: boolean = false;
  private webCtrl: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      this.pageTitle = rec['title'] || '校园网页';
      this.targetUrl = rec['url'] || '';
      this.currentUrl = this.targetUrl;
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

  private isExternalStandardScheme(url: string): boolean {
    const lower: string = url.trim().toLowerCase();
    return lower.startsWith('tel:') || lower.startsWith('mailto:');
  }

  private async launchExternalUrl(url: string, failTip: string): Promise<void> {
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await ctx.openLink(url, { appLinkingOnly: false });
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: failTip });
    }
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
          const u: string = this.currentUrl || this.targetUrl;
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

      if (this.targetUrl.length > 0) {
        Web({ src: this.targetUrl, controller: this.webCtrl })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .mixedMode(MixedMode.All)
          .multiWindowAccess(true)
          .allowWindowOpenMethod(true)
          .onOverrideUrlLoading((webResourceRequest) => {
            if (webResourceRequest !== undefined && webResourceRequest !== null) {
              const reqUrl: string = webResourceRequest.getRequestUrl();
              if (this.isExternalStandardScheme(reqUrl)) {
                void this.launchExternalUrl(reqUrl, '无法打开该系统链接');
                return true;
              }
            }
            return false;
          })
          .onWindowNew((event) => {
            if (event && event.targetUrl && event.targetUrl.length > 0) {
              if (this.isExternalStandardScheme(event.targetUrl)) {
                void this.launchExternalUrl(event.targetUrl, '无法打开该系统链接');
                return;
              }
              try {
                this.webCtrl.loadUrl(event.targetUrl);
              } catch (_) {
              }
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
