/**
 * MarketSettingsPage.ets — 校园情报 AI 接口（BYOK）、自定义 JSON 订阅源与关键词雷达设置页。
 *
 * 所有 API Key、订阅源链接与认证 Header 仅保存在本机 Preferences，绝不上传至任何第三方中转服务。
 */
import { common } from '@kit.AbilityKit';
import {
  MARKET_AI_PRESETS,
  MarketAiConfig,
  MarketAiPreset,
  MarketFeedMeta,
  MarketIntelItem
} from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { GradDemoData } from '../feature/demo/GradDemoData';
import { MarketIntelService, MarketParseResult } from '../feature/market/MarketIntelService';

@Entry
@Component
struct MarketSettingsPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  @State baseUrl: string = 'https://api.deepseek.com/v1';
  @State apiKey: string = '';
  @State model: string = 'deepseek-chat';
  @State customPromptHint: string = '';
  @State feedUrl: string = '';
  @State feedAuthHeader: string = '';
  @State marketWebUrl: string = 'https://c.zanao.com/';
  @State keywordsText: string = '';

  @State testingAi: boolean = false;
  @State fetchingFeed: boolean = false;
  @State showAdvanced: boolean = false;
  @State statusTip: string = '';

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    const cfg: MarketAiConfig = await GradStorage.getInstance().loadMarketConfig();
    this.baseUrl = cfg.baseUrl;
    this.apiKey = cfg.apiKey;
    this.model = cfg.model;
    this.customPromptHint = cfg.customPromptHint;
    this.feedUrl = cfg.feedUrl;
    this.feedAuthHeader = cfg.feedAuthHeader;
    this.marketWebUrl = cfg.marketWebUrl;
    this.keywordsText = cfg.watchKeywords.join(', ');
  }

  private showToast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  private buildConfig(): MarketAiConfig {
    const cfg: MarketAiConfig = new MarketAiConfig();
    cfg.baseUrl = this.baseUrl.trim().length > 0 ? this.baseUrl.trim() : 'https://api.deepseek.com/v1';
    cfg.apiKey = this.apiKey.trim();
    cfg.model = this.model.trim().length > 0 ? this.model.trim() : 'deepseek-chat';
    cfg.customPromptHint = this.customPromptHint.trim();
    cfg.feedUrl = this.feedUrl.trim();
    cfg.feedAuthHeader = this.feedAuthHeader.trim();
    cfg.marketWebUrl = this.marketWebUrl.trim().length > 0 ? this.marketWebUrl.trim() : 'https://c.zanao.com/';
    cfg.watchKeywords = MarketIntelService.parseKeywordsInput(this.keywordsText);
    return cfg;
  }

  private async saveConfig(toast: boolean = true): Promise<MarketAiConfig> {
    const cfg: MarketAiConfig = this.buildConfig();
    await GradStorage.getInstance().saveMarketConfig(cfg);
    if (toast) {
      this.showToast('配置已保存到本机');
    }
    return cfg;
  }

  private async testAi(): Promise<void> {
    if (this.testingAi) {
      return;
    }
    const cfg: MarketAiConfig = await this.saveConfig(false);
    this.testingAi = true;
    this.statusTip = '正在测试 AI 接口连通性…';
    try {
      const reply: string = await MarketIntelService.testAiConnection(cfg);
      this.statusTip = 'AI 接口连接成功，模型回复：' + reply;
      this.showToast('AI 连接测试成功');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? '测试失败';
      this.statusTip = msg;
      this.showToast(msg);
    } finally {
      this.testingAi = false;
    }
  }

  private async testAndFetchFeed(): Promise<void> {
    if (this.fetchingFeed) {
      return;
    }
    const cfg: MarketAiConfig = await this.saveConfig(false);
    this.fetchingFeed = true;
    this.statusTip = '正在拉取并校验订阅源 JSON…';
    try {
      const res: MarketParseResult = await MarketIntelService.fetchFeedFromUrl(cfg);
      const store: GradStorage = GradStorage.getInstance();
      const existing: MarketIntelItem[] = await store.loadMarketItems();
      const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(existing, res.items);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.digestSummary = res.digestSummary;
      meta.updatedAt = Date.now();
      meta.sourceLabel = res.sourceLabel.length > 0 ? res.sourceLabel : '自定义订阅源';
      await store.saveMarketItems(merged);
      await store.saveMarketMeta(meta);
      this.statusTip = '订阅源拉取成功，共更新 ' + res.items.length.toString() + ' 条情报';
      this.showToast('已更新 ' + res.items.length.toString() + ' 条情报');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? '订阅源拉取失败';
      this.statusTip = msg;
      this.showToast(msg);
    } finally {
      this.fetchingFeed = false;
    }
  }

  private async loadDemoData(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    const existing: MarketIntelItem[] = await store.loadMarketItems();
    const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(existing, GradDemoData.createDemoMarketItems());
    await store.saveMarketItems(merged);
    await store.saveMarketMeta(GradDemoData.createDemoMarketMeta());
    this.showToast('已载入示例校园情报');
  }

  private async clearIntelCache(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    await store.saveMarketItems([]);
    await store.saveMarketMeta(new MarketFeedMeta());
    this.showToast('已清空本地情报缓存');
  }

  build() {
    Column() {
      // 顶部栏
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

        Text('情报与 AI 配置')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);

        Button('保存')
          .fontSize(13)
          .height(34)
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => {
            void this.saveConfig(true);
          });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      Scroll() {
        Column({ space: 14 }) {
          if (this.statusTip.length > 0) {
            Text(this.statusTip)
              .fontSize(12)
              .lineHeight(18)
              .fontColor(GradTheme.PRIMARY)
              .width('100%')
              .padding(12)
              .borderRadius(12)
              .backgroundColor(GradTheme.PRIMARY_SOFT);
          }

          // 1. 极简必填卡片：只填 API Key 即可开用
          Column({ space: 10 }) {
            Row({ space: 6 }) {
              Text('只需填写 API Key（其余已全预填）')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text('仅存本机')
                .fontSize(11)
                .fontColor(GradTheme.SUCCESS)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(8)
                .backgroundColor(GradTheme.SUCCESS_BG);
            }
            .width('100%');

            Text('选择你使用的模型厂商，下面只填你的 API Key 即可立刻使用 AI 校园情报总结：')
              .fontSize(12)
              .lineHeight(18)
              .fontColor(GradTheme.TEXT_SECONDARY);

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(MARKET_AI_PRESETS, (preset: MarketAiPreset) => {
                Text(preset.name)
                  .fontSize(11)
                  .fontColor(this.baseUrl === preset.baseUrl ? '#FFFFFF' : GradTheme.PRIMARY)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(12)
                  .backgroundColor(this.baseUrl === preset.baseUrl ? GradTheme.PRIMARY : GradTheme.PRIMARY_SOFT)
                  .onClick(() => {
                    this.baseUrl = preset.baseUrl;
                    this.model = preset.model;
                    this.statusTip = '已切换为：' + preset.name + '（' + preset.model + '）';
                  });
              }, (preset: MarketAiPreset): string => preset.name);
            }
            .width('100%');

            this.fieldLabel('API Key（唯一必填项，绝不上传第三方服务器）');
            TextInput({ text: this.apiKey, placeholder: '粘贴你的 API Key（如 sk-...）' })
              .type(InputType.Password)
              .fontSize(14)
              .height(44)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.apiKey = v;
              });

            Text('当前预设：' + this.model + ' · 默认集市入口 ' + this.marketWebUrl)
              .fontSize(11)
              .fontColor(GradTheme.TEXT_MUTED)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%');

            Row({ space: 8 }) {
              Button('保存并返回')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .height(40)
                .layoutWeight(1)
                .backgroundColor(GradTheme.PRIMARY)
                .onClick(async () => {
                  await this.saveConfig(true);
                  this.getUIContext().getRouter().back();
                });
              Button(this.testingAi ? '测试中…' : '测试连通')
                .fontSize(13)
                .height(40)
                .enabled(!this.testingAi)
                .fontColor(GradTheme.PRIMARY)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .onClick(() => {
                  void this.testAi();
                });
            }
            .width('100%');
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .borderRadius(16)
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: 1.5, color: GradTheme.PRIMARY });

          // 折叠展开开关：高级配置（已预填好，通常不用改）
          Row() {
            Column({ space: 2 }) {
              Text('高级配置（均已预填好，按需自定义）')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT);
              Text('Base URL · 模型名 · 关键词雷达 · 集市网址 · 私有 JSON 订阅源')
                .fontSize(11)
                .fontColor(GradTheme.TEXT_MUTED);
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1);

            Text(this.showAdvanced ? '收起 ▲' : '展开 ▼')
              .fontSize(12)
              .fontColor(GradTheme.PRIMARY);
          }
          .width('100%')
          .padding(14)
          .borderRadius(14)
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: 1, color: GradTheme.DIVIDER })
          .onClick(() => {
            this.showAdvanced = !this.showAdvanced;
          });

          if (this.showAdvanced) {
            // 高级 AI 参数
            Column({ space: 10 }) {
              Text('AI 接口与总结偏好')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT);

              this.fieldLabel('Base URL');
              TextInput({ text: this.baseUrl, placeholder: 'https://api.deepseek.com/v1' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.baseUrl = v;
                });

              this.fieldLabel('模型名称 (Model)');
              TextInput({ text: this.model, placeholder: 'deepseek-chat' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.model = v;
                });

              this.fieldLabel('AI 总结关注偏好（已预填本部研究生偏好）');
              TextInput({ text: this.customPromptHint, placeholder: '重点关注哈工大本部研究生动态…' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.customPromptHint = v;
                });
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor(GradTheme.SURFACE)
            .border({ width: 1, color: GradTheme.DIVIDER });

            // 网页默认入口与关键词雷达
            Column({ space: 10 }) {
              Text('默认集市网址与关键词雷达')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT);

              this.fieldLabel('默认打开的校园集市 / 论坛网址');
              TextInput({ text: this.marketWebUrl, placeholder: 'https://c.zanao.com/' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.marketWebUrl = v;
                });

              this.fieldLabel('关键词雷达（逗号分隔，命中情报将自动高亮置顶）');
              TextInput({ text: this.keywordsText, placeholder: '显示器, 自行车, 补贴, 讲座, 实习' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.keywordsText = v;
                });
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor(GradTheme.SURFACE)
            .border({ width: 1, color: GradTheme.DIVIDER });

            // 可选私有 JSON 订阅源
            Column({ space: 10 }) {
              Text('可选：自定义私有 JSON 订阅源')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT);

              Text('留空即可直接用「一键 AI 刷新」与「刷校园集市」；如果你自己搭了定时脚本生成标准 JSON，可在此填入。')
                .fontSize(12)
                .lineHeight(18)
                .fontColor(GradTheme.TEXT_SECONDARY);

              this.fieldLabel('订阅源 URL（可选）');
              TextInput({ text: this.feedUrl, placeholder: 'https://your-private-host/market-feed.json' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.feedUrl = v;
                });

              this.fieldLabel('可选 Authorization 鉴权头');
              TextInput({ text: this.feedAuthHeader, placeholder: 'Bearer your-secret-token（可选）' })
                .type(InputType.Password)
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.feedAuthHeader = v;
                });

              Button(this.fetchingFeed ? '正在拉取订阅源…' : '保存并立即拉取订阅源')
                .fontSize(13)
                .height(40)
                .width('100%')
                .enabled(!this.fetchingFeed)
                .fontColor('#059669')
                .backgroundColor('#ECFDF5')
                .onClick(() => {
                  void this.testAndFetchFeed();
                });
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor(GradTheme.SURFACE)
            .border({ width: 1, color: GradTheme.DIVIDER });
          }

          // 4. 本地数据工具
          Row({ space: 10 }) {
            Button('载入示例情报')
              .fontSize(13)
              .height(40)
              .layoutWeight(1)
              .fontColor(GradTheme.PRIMARY)
              .backgroundColor(GradTheme.PRIMARY_SOFT)
              .onClick(() => {
                void this.loadDemoData();
              });
            Button('清空情报缓存')
              .fontSize(13)
              .height(40)
              .layoutWeight(1)
              .fontColor(GradTheme.DANGER)
              .backgroundColor(GradTheme.DANGER_BG)
              .onClick(() => {
                void this.clearIntelCache();
              });
          }
          .width('100%')
          .padding({ bottom: this.navBarInset + 12 });
        }
        .width('100%')
        .padding(16);
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private fieldLabel(text: string) {
    Text(text)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(GradTheme.TEXT_SECONDARY)
      .width('100%');
  }
}
