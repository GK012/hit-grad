/**
 * PrivacyPolicyPage.ets — 隐私政策、用户协议与撤回同意/清除本地数据页面（华为应用市场合规必检项）。
 */
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import {
  ComplianceConfig,
  ComplianceContent,
  ComplianceSection
} from '../common/compliance/ComplianceContent';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { LiquidSegmentedControl } from '../components/LiquidSegmentedControl';

@Entry
@Component
struct PrivacyPolicyPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;
  @State activeTab: number = 0; // 0=隐私政策, 1=用户协议
  @State canRevoke: boolean = false;
  @State themeMode: string = 'system';

  async aboutToAppear(): Promise<void> {
    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      if (rec['tab'] === 'agreement') {
        this.activeTab = 1;
      }
    }
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.canRevoke = await GradStorage.getInstance().hasAcceptedPrivacy();
    const appCfg = await GradStorage.getInstance().loadAppearance();
    this.themeMode = appCfg.themeMode;
  }

  private confirmRevokeAndWipe(): void {
    this.getUIContext().showAlertDialog({
      title: '撤回隐私同意并清除数据',
      message: '将删除本应用保存在本机的全部课表、成绩缓存、待办、考试及教务登录状态，并退出应用。此操作不可恢复，确定继续吗？',
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '清除并退出',
        fontColor: GradTheme.DANGER,
        action: () => {
          void this.performRevokeAndExit();
        }
      }
    });
  }

  private async performRevokeAndExit(): Promise<void> {
    try {
      await webview.WebCookieManager.clearAllCookies();
      webview.WebStorage.deleteAllData();
    } catch (_) {
    }
    await GradStorage.getInstance().clearAllLocalData();
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await ctx.terminateSelf();
    } catch (_) {
    }
  }

  build() {
    Column() {
      Row({ space: 10 }) {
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

        Text('隐私政策与用户协议')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE);

      Column() {
        LiquidSegmentedControl({
          labels: ['隐私政策', '用户协议'],
          selectedIndex: this.activeTab,
          isDark: GradTheme.resolveIsDark(this.themeMode, this.systemIsDark),
          onSelect: (idx: number) => {
            this.activeTab = idx;
          }
        });
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      Scroll() {
        Column({ space: 14 }) {
          Text('更新日期：' + ComplianceConfig.UPDATED_DATE + '  ·  生效日期：' + ComplianceConfig.UPDATED_DATE)
            .fontSize(12)
            .fontColor(GradTheme.TEXT_MUTED)
            .width('100%');

          ForEach(
            this.activeTab === 0 ? ComplianceContent.PRIVACY_SECTIONS : ComplianceContent.USER_AGREEMENT_SECTIONS,
            (sec: ComplianceSection) => {
              Column({ space: 6 }) {
                Text(sec.title)
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT)
                  .width('100%');
                Text(sec.body)
                  .fontSize(13)
                  .lineHeight(21)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .width('100%');
              }
              .width('100%')
              .padding(14)
              .backgroundColor(GradTheme.SURFACE)
              .borderRadius(14);
            },
            (sec: ComplianceSection) => sec.title
          );

          if (this.canRevoke) {
            Column({ space: 8 }) {
              Text('隐私权利管理')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT)
                .width('100%');
              Text('如您不再同意本隐私政策，可随时撤回同意并一键清空设备本地全部数据。')
                .fontSize(12)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .width('100%');
              Button('清除全部本地数据并撤回同意')
                .width('100%')
                .height(42)
                .fontSize(14)
                .fontColor(GradTheme.DANGER)
                .backgroundColor(GradTheme.DANGER_BG)
                .borderRadius(12)
                .onClick(() => this.confirmRevokeAndWipe());
            }
            .width('100%')
            .padding(14)
            .backgroundColor(GradTheme.SURFACE)
            .borderRadius(14);
          }

          Blank().height(this.navBarInset + 20);
        }
        .padding(16);
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private tabButton(index: number, label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.activeTab === index ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.activeTab === index ? Color.White : GradTheme.TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(36)
      .layoutWeight(1)
      .borderRadius(10)
      .backgroundColor(this.activeTab === index ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
      .onClick(() => {
        this.activeTab = index;
      });
  }
}
