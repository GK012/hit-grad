/**
 * AboutPage.ets — 关于工大研助手（含非官方声明、开发者联系、隐私入口与工信部 ICP 备案展示）。
 */
import { pasteboard } from '@kit.BasicServicesKit';
import { ComplianceConfig } from '../common/compliance/ComplianceContent';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';

@Entry
@Component
struct AboutPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  private copyEmail(): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, ComplianceConfig.CONTACT_EMAIL);
      pasteboard.getSystemPasteboard().setDataSync(data);
      GradHaptics.select();
      this.getUIContext().getPromptAction().showToast({ message: '已复制联系邮箱：' + ComplianceConfig.CONTACT_EMAIL });
    } catch (_) {
    }
  }

  private openWeb(title: string, url: string): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/WebBrowserPage',
      params: { title: title, url: url }
    });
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

        Text('关于工大研助手')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 12 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      Scroll() {
        Column({ space: 14 }) {
          // 品牌标识卡
          Column({ space: 8 }) {
            Image($r('app.media.app_icon'))
              .width(76)
              .height(76)
              .borderRadius(18);
            Text(ComplianceConfig.APP_NAME)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);
            Text('版本 ' + ComplianceConfig.APP_VERSION + '  ·  ' + ComplianceConfig.BUNDLE_NAME)
              .fontSize(12)
              .fontColor(GradTheme.TEXT_MUTED);
            Text('专为哈尔滨工业大学（本部）研究生定制的鸿蒙原生课表与校园助手')
              .fontSize(13)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .textAlign(TextAlign.Center);
          }
          .width('100%')
          .padding(24)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(16)
          .alignItems(HorizontalAlign.Center);

          // 非官方声明卡（华为商店审核重点项）
          Column({ space: 6 }) {
            Text('非官方应用声明')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.WARNING);
            Text('本应用为个人开发维护的第三方校园效率工具，并非哈尔滨工业大学官方发布，与哈尔滨工业大学及其研究生院、教务处无任何官方隶属关系。所有数据仅保存在您的设备本地，不经过任何第三方服务器。')
              .fontSize(13)
              .lineHeight(20)
              .fontColor(GradTheme.TEXT_SECONDARY);
          }
          .width('100%')
          .padding(14)
          .backgroundColor(GradTheme.WARNING_BG)
          .borderRadius(14)
          .alignItems(HorizontalAlign.Start);

          // 合规信息列表
          Column() {
            this.infoRow('隐私政策', '查看个人信息保护说明与撤回同意', () => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/PrivacyPolicyPage', params: { 'tab': 'privacy' } });
            }, false);
            this.infoRow('用户协议', '查看应用使用条款与免责说明', () => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/PrivacyPolicyPage', params: { 'tab': 'agreement' } });
            }, true);
            this.infoRow('开发者', ComplianceConfig.DEVELOPER_NAME, () => {}, true, false);
            this.infoRow('联系邮箱', ComplianceConfig.CONTACT_EMAIL + '（点击复制）', () => {
              this.copyEmail();
            }, true, true);
            this.infoRow('项目主页', ComplianceConfig.REPO_URL, () => {
              this.openWeb('GitHub 项目主页', ComplianceConfig.REPO_URL);
            }, true, true);
            this.infoRow('ICP 备案号', ComplianceConfig.ICP_FILING_NUMBER, () => {
              this.openWeb('工信部政务服务平台', ComplianceConfig.MIIT_BEIAN_URL);
            }, true, true);
          }
          .width('100%')
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(14);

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
  private infoRow(label: string, value: string, onTap: () => void, divider: boolean, clickable: boolean = true) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(label)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(GradTheme.TEXT);
        Text(value)
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);

      if (clickable) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([GradTheme.TEXT_MUTED]);
      }
    }
    .width('100%')
    .padding(14)
    .border(divider ? { width: { top: 1 }, color: GradTheme.DIVIDER } : { width: 0 })
    .onClick(onTap);
  }
}
