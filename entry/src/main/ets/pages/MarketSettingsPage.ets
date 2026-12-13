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

          // 1. AI 模型配置卡片
          Column({ space: 10 }) {
            Text('一、AI 大模型接口（BYOK，仅存本机）')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);

            Text('支持任意 OpenAI 兼容接口（DeepSeek / 通义千问 / 硅基流动 / Gemini 等），点下方快捷模板自动填入地址与推荐模型：')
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
                    this.statusTip = '已应用模板：' + preset.name + '（' + preset.hint + '）';
                  });
              }, (preset: MarketAiPreset): string => preset.name);
            }
            .width('100%');

            this.fieldLabel('Base URL');
            TextInput({ text: this.baseUrl, placeholder: 'https://api.deepseek.com/v1' })
              .fontSize(13)
              .height(40)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.baseUrl = v;
              });

            this.fieldLabel('API Key（仅保存在手机本地，绝不上传）');
            TextInput({ text: this.apiKey, placeholder: 'sk-...' })
              .type(InputType.Password)
              .fontSize(13)
              .height(40)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.apiKey = v;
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

            this.fieldLabel('自定义总结关注偏好（可选）');
            TextInput({ text: this.customPromptHint, placeholder: '例如：重点关注一校区二手、博士补贴和学术讲座' })
              .fontSize(13)
              .height(40)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.customPromptHint = v;
              });

            Button(this.testingAi ? '正在测试连通性…' : '保存并测试 AI 连接')
              .fontSize(13)
              .height(40)
              .width('100%')
              .enabled(!this.testingAi)
              .fontColor(GradTheme.PRIMARY)
              .backgroundColor(GradTheme.PRIMARY_SOFT)
              .onClick(() => {
                void this.testAi();
              });
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .borderRadius(16)
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: 1, color: GradTheme.DIVIDER });

          // 2. 自定义标准 JSON 订阅源
          Column({ space: 10 }) {
            Text('二、自定义 JSON 订阅源（推荐全自动日报）')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);

            Text('可在你自己的电脑、云服务器或 Cloudflare Worker 上定时汇总校园集市文本，配合仓库 scripts/market-summarizer.mjs 生成标准 JSON 日报并填入此处。')
              .fontSize(12)
              .lineHeight(18)
              .fontColor(GradTheme.TEXT_SECONDARY);

            this.fieldLabel('订阅源 URL（留空则仅使用网页提取与粘贴总结）');
            TextInput({ text: this.feedUrl, placeholder: 'https://your-private-host/market-feed.json' })
              .fontSize(13)
              .height(40)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.feedUrl = v;
              });

            this.fieldLabel('可选 Authorization 鉴权头（保护私有订阅源）');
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

          // 3. 网页默认入口与关键词雷达
          Column({ space: 10 }) {
            Text('三、默认集市网址与关键词雷达')
              .fontSize(15)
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
            TextInput({ text: this.keywordsText, placeholder: '显示器, 自行车, 补贴, 实习, 羽毛球' })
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
