/**
 * OnboardingSheet.ets — 工大研助手 v2.0 首次启动 2 步新手引导向导。
 *
 * 15 秒完成培养身份、常驻校区/基地选择并自动匹配推荐学分目标、官网源与天气城市，
 * 随后提供「登录教务导课表」「先体验本地示例」「稍后再说」三大清晰入口。
 */
import { GradTheme } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import {
  BaseOption,
  GRAD_BASE_OPTIONS,
  GRAD_TRACK_OPTIONS,
  GradBaseId,
  GradProfileConfig,
  GradTrackId,
  ResearchHubHelper,
  TrackOption
} from '../feature/research/ResearchHubModels';

@Component
export struct OnboardingSheet {
  @Prop initialTrack: GradTrackId = 'master_academic';
  @Prop initialBase: GradBaseId = 'harbin';
  onFinishLogin: (track: GradTrackId, baseId: GradBaseId) => void = () => {};
  onFinishDemo: (track: GradTrackId, baseId: GradBaseId) => void = () => {};
  onFinishSkip: (track: GradTrackId, baseId: GradBaseId) => void = () => {};

  @State step: number = 0;
  @State selectedTrack: GradTrackId = 'master_academic';
  @State selectedBase: GradBaseId = 'harbin';

  aboutToAppear(): void {
    this.selectedTrack = this.initialTrack;
    this.selectedBase = this.initialBase;
  }

  private previewSummary(): string {
    const tmp: GradProfileConfig = new GradProfileConfig();
    tmp.track = this.selectedTrack;
    tmp.baseId = this.selectedBase;
    const credits: number = ResearchHubHelper.recommendedCreditGoal(this.selectedTrack);
    const talks: number = ResearchHubHelper.recommendedTalkTarget(this.selectedTrack);
    const baseName: string = ResearchHubHelper.baseLabel(tmp);
    return '已为你自动匹配：' + baseName + '天气 · ' + credits.toString() + ' 学分目标 · ' + talks.toString() + ' 次学术报告目标';
  }

  build() {
    Column({ space: 14 }) {
      // 进度条指示器
      Row({ space: 8 }) {
        Column()
          .height(4)
          .layoutWeight(1)
          .borderRadius(2)
          .backgroundColor(GradTheme.PRIMARY_FILL);
        Column()
          .height(4)
          .layoutWeight(1)
          .borderRadius(2)
          .backgroundColor(this.step >= 1 ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT);
      }
      .width('100%');

      if (this.step === 0) {
        Column({ space: 4 }) {
          Text('欢迎使用工大研助手 2.0')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('10 秒设置你的培养身份与常驻校区，自动配好课表、官网通知源和科研培养轴')
            .fontSize(12.5)
            .lineHeight(18)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start);

        Column({ space: 8 }) {
          Text('1. 选择培养类型')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(GRAD_TRACK_OPTIONS, (opt: TrackOption) => {
              Text(opt.label)
                .fontSize(13)
                .fontWeight(this.selectedTrack === opt.id ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.selectedTrack === opt.id ? Color.White : GradTheme.TEXT)
                .padding({ left: 13, right: 13, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(12)
                .backgroundColor(this.selectedTrack === opt.id ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
                .onClick(() => {
                  GradHaptics.tick();
                  this.selectedTrack = opt.id;
                });
            }, (opt: TrackOption) => opt.id);
          }
          .width('100%');
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start);

        Column({ space: 8 }) {
          Text('2. 选择常驻校区 / 异地研究院')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(GRAD_BASE_OPTIONS, (opt: BaseOption) => {
              Text(opt.shortLabel)
                .fontSize(13)
                .fontWeight(this.selectedBase === opt.id ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.selectedBase === opt.id ? Color.White : GradTheme.TEXT)
                .padding({ left: 13, right: 13, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(12)
                .backgroundColor(this.selectedBase === opt.id ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
                .onClick(() => {
                  GradHaptics.tick();
                  this.selectedBase = opt.id;
                });
            }, (opt: BaseOption) => opt.id);
          }
          .width('100%');
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start);

        Text(this.previewSummary())
          .fontSize(12)
          .fontColor(GradTheme.PRIMARY)
          .padding(12)
          .borderRadius(12)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .width('100%');

        Button('下一步')
          .width('100%')
          .height(44)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(14)
          .onClick(() => {
            GradHaptics.tick();
            this.step = 1;
          });
      } else {
        Column({ space: 4 }) {
          Text('选择你的开始方式')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('全部数据仅保存在你的本机设备，无第三方服务器。也可以先用离线示例课表逛一圈！')
            .fontSize(12.5)
            .lineHeight(18)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start);

        Column({ space: 10 }) {
          Button('登录哈工大统一认证并导入课表（推荐）')
            .width('100%')
            .height(46)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(14)
            .onClick(() => {
              GradHaptics.tick();
              this.onFinishLogin(this.selectedTrack, this.selectedBase);
            });

          Button('先载入本地示例课表逛逛（免登录）')
            .width('100%')
            .height(44)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(14)
            .onClick(() => {
              GradHaptics.tick();
              this.onFinishDemo(this.selectedTrack, this.selectedBase);
            });

          Row({ space: 10 }) {
            Button('上一步')
              .layoutWeight(1)
              .height(40)
              .fontSize(13.5)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .borderRadius(12)
              .onClick(() => {
                GradHaptics.tick();
                this.step = 0;
              });
            Button('稍后再说，先看校内通知')
              .layoutWeight(2)
              .height(40)
              .fontSize(13.5)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .borderRadius(12)
              .onClick(() => {
                GradHaptics.tick();
                this.onFinishSkip(this.selectedTrack, this.selectedBase);
              });
          }
          .width('100%');
        }
        .width('100%');
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 12, bottom: 26 });
  }
}
