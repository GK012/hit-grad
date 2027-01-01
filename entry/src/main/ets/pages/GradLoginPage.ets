/**
 * GradLoginPage.ets — 哈工大本部研究生统一认证与课程系统预桥接页面。
 */
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { GradSession } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import { GradLoginStage, GradWebLoginMachine } from '../feature/eas/GradWebLoginMachine';

@Entry
@Component
struct GradLoginPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @State stage: GradLoginStage = GradLoginStage.PORTAL_AUTH;
  @State stageHint: string = '第 1/3 步：请完成哈工大统一身份认证';
  @State progress: number = 0;
  @State errorText: string = '';
  @State canGoBack: boolean = false;
  @State resetting: boolean = false;

  private webCtrl: webview.WebviewController = new webview.WebviewController();
  private machine: GradWebLoginMachine | undefined = undefined;
  private attached: boolean = false;
  private completed: boolean = false;

  aboutToAppear(): void {
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
      webview.WebviewController.addIntelligentTrackingPreventionBypassingList(GradEasUrls.ITP_BYPASS_HOSTS);
    } catch (_) {
    }
    this.machine = new GradWebLoginMachine({
      loadUrl: (url: string): void => {
        try {
          this.webCtrl.loadUrl(url);
        } catch (_) {
        }
      },
      fetchCookies: (url: string): Promise<string> => GradLoginPage.fetchCookieSafe(url)
    });
    this.machine.onStageChanged = (stage: GradLoginStage, hint: string): void => {
      this.stage = stage;
      this.stageHint = hint;
    };
    this.machine.onError = (msg: string): void => {
      this.errorText = msg;
    };
    this.machine.onFinished = (session: GradSession): void => {
      void this.saveAndReturn(session);
    };
  }

  aboutToDisappear(): void {
    this.machine?.stop();
  }

  private async saveAndReturn(session: GradSession): Promise<void> {
    if (this.completed) {
      return;
    }
    this.completed = true;
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    await GradStorage.getInstance().saveSession(session);
    const gcourseTag: string = session.hasGcourseSession() ? '（课程系统已同步打通）' : '（已连接研究生系统）';
    this.getUIContext().getPromptAction().showToast({
      message: '登录成功 ' + (session.studentName || session.studentId) + gcourseTag
    });
    this.getUIContext().getRouter().back();
  }

  private async resetWebLogin(): Promise<void> {
    if (this.resetting) {
      return;
    }
    this.resetting = true;
    this.errorText = '';
    this.machine?.stop();
    try {
      this.webCtrl.stop();
      await webview.WebCookieManager.clearAllCookies();
      webview.WebStorage.deleteAllData();
      this.webCtrl.removeCache(true);
    } catch (_) {
    }
    this.resetting = false;
    this.machine?.start();
    try {
      this.webCtrl.loadUrl(GradEasUrls.PORTAL_HOME);
    } catch (_) {
    }
  }

  private static fetchCookieSafe(url: string): Promise<string> {
    return new Promise<string>((resolve) => {
      const timer: number = setTimeout(() => resolve(''), 3000);
      try {
        webview.WebCookieManager.fetchCookie(url).then((val: string) => {
          clearTimeout(timer);
          resolve(val ?? '');
        }).catch(() => {
          clearTimeout(timer);
          resolve('');
        });
      } catch (_) {
        clearTimeout(timer);
        resolve('');
      }
    });
  }

  private stepDone(stepIndex: number): boolean {
    if (this.stage === GradLoginStage.DONE) {
      return true;
    }
    if (stepIndex === 1) {
      return this.stage === GradLoginStage.YJSGL_VERIFY || this.stage === GradLoginStage.GCOURSE_BRIDGE;
    }
    if (stepIndex === 2) {
      return this.stage === GradLoginStage.GCOURSE_BRIDGE;
    }
    return false;
  }

  private stepActive(stepIndex: number): boolean {
    if (stepIndex === 1) return this.stage === GradLoginStage.PORTAL_AUTH;
    if (stepIndex === 2) return this.stage === GradLoginStage.YJSGL_VERIFY;
    if (stepIndex === 3) return this.stage === GradLoginStage.GCOURSE_BRIDGE;
    return false;
  }

  build() {
    Column() {
      // 顶部导航栏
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
          this.getUIContext().getRouter().back();
        });

        Column() {
          Text('本部研究生教务登录')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.TEXT);
          Text('登录后将自动打通研究生系统与课程系统')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .margin({ top: 2 });
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        Button('重置')
          .fontSize(13)
          .height(32)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .onClick(() => {
            void this.resetWebLogin();
          });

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
            this.errorText = '';
            this.webCtrl.refresh();
          } catch (_) {
          }
        });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      // 三步状态指示条
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          this.stepBadge(1, '统一认证');
          this.stepBadge(2, '研究生系统');
          this.stepBadge(3, '课程系统桥接');
        }
        .width('100%');

        Text(this.stageHint)
          .fontSize(12)
          .fontColor(GradTheme.PRIMARY)
          .width('100%');
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .backgroundColor(GradTheme.SURFACE_ALT);

      if (this.progress > 0 && this.progress < 100) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(3)
          .color(GradTheme.PRIMARY);
      }

      if (this.errorText.length > 0) {
        Row({ space: 8 }) {
          Text(this.errorText)
            .fontSize(12)
            .fontColor(GradTheme.DANGER)
            .layoutWeight(1);
          Button('重置登录')
            .fontSize(12)
            .height(28)
            .fontColor(GradTheme.DANGER)
            .backgroundColor(Color.Transparent)
            .onClick(() => {
              void this.resetWebLogin();
            });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .backgroundColor(GradTheme.DANGER_BG);
      }

      Web({ src: GradEasUrls.PORTAL_HOME, controller: this.webCtrl })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .mixedMode(MixedMode.All)
        .multiWindowAccess(true)
        .allowWindowOpenMethod(true)
        .onControllerAttached(() => {
          if (!this.attached) {
            this.attached = true;
            this.machine?.start();
          }
        })
        .onOverrideUrlLoading((request: WebResourceRequest): boolean => {
          if (!request.isMainFrame()) {
            return false;
          }
          const rawUrl: string = request.getRequestUrl();
          const upgraded: string = GradEasUrls.secureBenbuVpnUrl(rawUrl);
          if (upgraded !== rawUrl) {
            try {
              this.webCtrl.loadUrl(upgraded);
              return true;
            } catch (_) {
            }
          }
          return false;
        })
        .onWindowNew((event) => {
          if (event && event.targetUrl && event.targetUrl.length > 0) {
            try {
              this.webCtrl.loadUrl(GradEasUrls.secureBenbuVpnUrl(event.targetUrl));
            } catch (_) {
            }
          }
        })
        .onPageBegin((event) => {
          const url: string = event?.url ?? '';
          this.machine?.notifyPageBegin(url);
        })
        .onPageEnd((event) => {
          const url: string = event?.url ?? '';
          try {
            this.canGoBack = this.webCtrl.accessBackward();
          } catch (_) {
            this.canGoBack = false;
          }
          void this.machine?.notifyPageEnd(url);
        })
        .onProgressChange((event) => {
          this.progress = event?.newProgress ?? 0;
        })
        .width('100%')
        .layoutWeight(1);
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private stepBadge(idx: number, label: string) {
    Row({ space: 4 }) {
      Text(this.stepDone(idx) ? '✓' : idx.toString())
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.stepDone(idx) || this.stepActive(idx) ? Color.White : GradTheme.TEXT_MUTED)
        .width(18)
        .height(18)
        .textAlign(TextAlign.Center)
        .borderRadius(9)
        .backgroundColor(this.stepDone(idx) ? GradTheme.SUCCESS :
          (this.stepActive(idx) ? GradTheme.PRIMARY_FILL : GradTheme.DIVIDER));
      Text(label)
        .fontSize(12)
        .fontWeight(this.stepActive(idx) ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.stepActive(idx) ? GradTheme.TEXT : GradTheme.TEXT_SECONDARY);
    }
    .layoutWeight(1);
  }
}
