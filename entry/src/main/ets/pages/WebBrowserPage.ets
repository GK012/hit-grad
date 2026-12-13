/**
 * WebBrowserPage.ets — 应用内浏览器（共享教务 Cookie，用于直接打开场地课表、研究生院官网、图书馆等）。
 */
import { webview } from '@kit.ArkWeb';
import { GradTheme, STATUS_BAR_KEY } from '../common/theme/GradTheme';

@Entry
@Component
struct WebBrowserPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @State pageTitle: string = '校园网页';
  @State targetUrl: string = '';
  @State progress: number = 0;
  @State canGoBack: boolean = false;
  private webCtrl: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      this.pageTitle = rec['title'] || '校园网页';
      this.targetUrl = rec['url'] || '';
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
          SymbolGlyph($r('sys.symbol.repeat_1'))
            .fontSize(18)
            .fontColor([GradTheme.PRIMARY]);
        }
        .width(36)
        .height(36)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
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
          .onWindowNew((event) => {
            if (event && event.targetUrl && event.targetUrl.length > 0) {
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
          .onPageEnd(() => {
            try {
              this.canGoBack = this.webCtrl.accessBackward();
            } catch (_) {
              this.canGoBack = false;
            }
          })
          .width('100%')
          .layoutWeight(1);
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }
}
