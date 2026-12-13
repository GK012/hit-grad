/**
 * MarketSettingsPage.ets — 三专栏情报配置页（AI API Key 与外置 Model ID、多公开源开关、就业专业关键词）。
 *
 * 所有 API Key、Model ID、订阅源链接与认证 Header 仅保存在本机 Preferences，绝不上传至任何第三方中转服务。
 */
import { common } from '@kit.AbilityKit';
import {
  BUILTIN_PUBLIC_SOURCES,
  DEFAULT_JOB_MAJORS,
  getDefaultEnabledSourceIds,
  JOB_MAJOR_PRESETS,
  MARKET_AI_PRESETS,
  MarketAiConfig,
  MarketAiPreset,
  MarketFeedMeta,
  MarketIntelItem,
  PublicSourceDef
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
  @State marketWebUrl: string = 'https://today.hit.edu.cn/';
  @State keywordsText: string = '';
  @State enabledSourceIds: string[] = getDefaultEnabledSourceIds();
  @State customRssText: string = '';
  @State jobMajorsText: string = '力学, 机械';
  @State jobMasterOnly: boolean = true;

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
    this.enabledSourceIds = cfg.enabledSourceIds.slice();
    this.customRssText = cfg.customRssUrls.join('\n');
    this.jobMajorsText = cfg.jobMajorKeywords.length > 0
      ? cfg.jobMajorKeywords.join(', ')
      : DEFAULT_JOB_MAJORS.join(', ');
    this.jobMasterOnly = cfg.jobMasterOnly;
  }

  private showToast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  private toggleSource(sourceId: string): void {
    const idx: number = this.enabledSourceIds.indexOf(sourceId);
    if (idx >= 0) {
      const next: string[] = this.enabledSourceIds.filter((s: string): boolean => s !== sourceId);
      this.enabledSourceIds = next;
    } else {
      const next: string[] = this.enabledSourceIds.slice();
      next.push(sourceId);
      this.enabledSourceIds = next;
    }
  }

  private isSourceOn(sourceId: string): boolean {
    return this.enabledSourceIds.indexOf(sourceId) >= 0;
  }

  private sourcesByGroup(group: string): PublicSourceDef[] {
    const out: PublicSourceDef[] = [];
    for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
      if (BUILTIN_PUBLIC_SOURCES[i].group === group) {
        out.push(BUILTIN_PUBLIC_SOURCES[i]);
      }
    }
    return out;
  }

  private togglePresetMajor(major: string): void {
    const current: string[] = MarketIntelService.parseKeywordsInput(this.jobMajorsText);
    const idx: number = current.indexOf(major);
    if (idx >= 0) {
      current.splice(idx, 1);
    } else {
      current.push(major);
    }
    this.jobMajorsText = current.join(', ');
  }

  private hasMajorInInput(major: string): boolean {
    return MarketIntelService.parseKeywordsInput(this.jobMajorsText).indexOf(major) >= 0;
  }

  private parseCustomRssUrls(raw: string): string[] {
    const segs: string[] = raw.split(/[\n,;，；]+/);
    const out: string[] = [];
    for (let i: number = 0; i < segs.length; i++) {
      const u: string = segs[i].trim();
      if (u.startsWith('http://') || u.startsWith('https://')) {
        out.push(u);
      }
    }
    return out;
  }

  private buildConfig(): MarketAiConfig {
    const cfg: MarketAiConfig = new MarketAiConfig();
    cfg.baseUrl = this.baseUrl.trim().length > 0 ? this.baseUrl.trim() : 'https://api.deepseek.com/v1';
    cfg.apiKey = this.apiKey.trim();
    cfg.model = this.model.trim();
    cfg.customPromptHint = this.customPromptHint.trim();
    cfg.feedUrl = this.feedUrl.trim();
    cfg.feedAuthHeader = this.feedAuthHeader.trim();
    cfg.marketWebUrl = this.marketWebUrl.trim().length > 0 ? this.marketWebUrl.trim() : 'https://today.hit.edu.cn/';
    cfg.watchKeywords = MarketIntelService.parseKeywordsInput(this.keywordsText);
    cfg.enabledSourceIds = this.enabledSourceIds.slice();
    cfg.customRssUrls = this.parseCustomRssUrls(this.customRssText);
    cfg.jobMajorKeywords = MarketIntelService.parseKeywordsInput(this.jobMajorsText);
    cfg.jobMasterOnly = this.jobMasterOnly;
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
      this.statusTip = 'AI 接口连接成功（Model: ' + cfg.model + '），模型回复：' + reply;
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
    this.statusTip = '正在拉取并校验自定义 JSON 订阅源…';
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
    this.showToast('已载入示例情报');
  }

  private async clearAllCaches(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    await store.saveMarketItems([]);
    await store.saveMarketMeta(new MarketFeedMeta());
    await store.saveJobItems([]);
    await store.saveJobMeta(new MarketFeedMeta());
    await store.saveGossipItems([]);
    await store.saveGossipMeta(new MarketFeedMeta());
    this.showToast('已清空三栏本地缓存');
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

        Text('情报源与 AI 配置')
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

          // 1. AI 模型配置卡片（Model ID 与 API Key 同时外置，选厂商自动预填也可随时手写）
          Column({ space: 10 }) {
            Row({ space: 6 }) {
              Text('AI 接口配置（不填也能先看实时流）')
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

            Text('选择模型厂商自动填入默认 Base URL 与 Model ID；如果你用自定义中转站或火山接入点，直接修改下方 Model ID 即可：')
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
                    this.statusTip = '已切换为 ' + preset.name + '（可按需修改 Model ID）';
                  });
              }, (preset: MarketAiPreset): string => preset.name);
            }
            .width('100%');

            this.fieldLabel('模型 ID (Model ID，支持清空手填任意模型/接入点)');
            TextInput({ text: this.model, placeholder: '如 deepseek-chat / qwen-plus / ep-xxxx' })
              .fontSize(13)
              .height(42)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.model = v;
              });

            this.fieldLabel('API Key（仅保存在本机，用于 AI 提炼简报）');
            TextInput({ text: this.apiKey, placeholder: '粘贴你的 API Key（如 sk-...）' })
              .type(InputType.Password)
              .fontSize(14)
              .height(44)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.apiKey = v;
              });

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

          // 2. 专栏 1「AI 实时信息」公开源勾选 + 自定义 RSS
          Column({ space: 10 }) {
            Row({ space: 6 }) {
              Text('多公开源开关（校内 + 校外实时）')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              Text('已开 ' + this.enabledSourceIds.length.toString() + ' 源')
                .fontSize(11)
                .fontColor(GradTheme.PRIMARY)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(8)
                .backgroundColor(GradTheme.PRIMARY_SOFT);
            }
            .width('100%');

            this.sourceGroupBlock('校内公开源（哈工大本部）', 'campus');
            this.sourceGroupBlock('校外全网实时热榜', 'hot');
            this.sourceGroupBlock('校外科技 / AI / 社区与福利 RSS', 'tech');

            this.fieldLabel('自定义公开 RSS / Atom 链接（每行一条，可选）');
            TextArea({
              text: this.customRssText,
              placeholder: 'https://example.com/feed.xml\n支持添加任意免登录公开 RSS 或 Atom 源'
            })
              .fontSize(12)
              .height(74)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.customRssText = v;
              });
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .borderRadius(16)
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: 1, color: GradTheme.DIVIDER });

          // 3. 专栏 2「哈工大就业」专业筛选默认值
          Column({ space: 10 }) {
            Text('哈工大就业专栏 · 默认专业关键词')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(GradTheme.TEXT);

            this.fieldLabel('默认专业/方向关键词（逗号分隔，默认力学、机械）');
            TextInput({ text: this.jobMajorsText, placeholder: '力学, 机械, 航天, 仿真' })
              .fontSize(13)
              .height(40)
              .borderRadius(10)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .onChange((v: string) => {
                this.jobMajorsText = v;
              });

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(JOB_MAJOR_PRESETS, (major: string) => {
                Text((this.hasMajorInInput(major) ? '✓ ' : '+ ') + major)
                  .fontSize(11)
                  .fontColor(this.hasMajorInInput(major) ? '#FFFFFF' : '#0F766E')
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.hasMajorInInput(major) ? '#0F766E' : '#F0FDFA')
                  .onClick(() => {
                    this.togglePresetMajor(major);
                  });
              }, (major: string): string => major);
            }
            .width('100%');

            Row() {
              Column({ space: 2 }) {
                Text('优先筛选硕博研究生岗位')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT);
                Text('向哈工大就业网查询时默认带入硕士及以上学历条件')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1);

              Toggle({ type: ToggleType.Switch, isOn: this.jobMasterOnly })
                .selectedColor(GradTheme.PRIMARY)
                .onChange((isOn: boolean) => {
                  this.jobMasterOnly = isOn;
                });
            }
            .width('100%');
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .borderRadius(16)
          .backgroundColor(GradTheme.SURFACE)
          .border({ width: 1, color: GradTheme.DIVIDER });

          // 4. 折叠高级配置
          Row() {
            Column({ space: 2 }) {
              Text('高级配置（Base URL · 雷达词 · 私有订阅源）')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(GradTheme.TEXT);
              Text('使用中转站 Base URL、自定义 Prompt 或私有 JSON 源时展开')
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
            Column({ space: 10 }) {
              this.fieldLabel('AI Base URL（兼容 OpenAI /v1 接口）');
              TextInput({ text: this.baseUrl, placeholder: 'https://api.deepseek.com/v1' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.baseUrl = v;
                });

              this.fieldLabel('关键词雷达（逗号分隔，命中情报自动高亮置顶）');
              TextInput({ text: this.keywordsText, placeholder: '哈工大, 力学, 机械, 联培, 补贴, 实习' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.keywordsText = v;
                });

              this.fieldLabel('AI 总结关注偏好 Prompt');
              TextInput({ text: this.customPromptHint, placeholder: '重点关注哈工大本部研究生动态…' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.customPromptHint = v;
                });

              this.fieldLabel('默认网页提取入口');
              TextInput({ text: this.marketWebUrl, placeholder: 'https://today.hit.edu.cn/' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.marketWebUrl = v;
                });

              this.fieldLabel('可选：私有标准 JSON 订阅源 URL');
              TextInput({ text: this.feedUrl, placeholder: 'https://your-host/market-feed.json（可选）' })
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.feedUrl = v;
                });

              this.fieldLabel('可选：订阅源 Authorization 头');
              TextInput({ text: this.feedAuthHeader, placeholder: 'Bearer your-token（可选）' })
                .type(InputType.Password)
                .fontSize(13)
                .height(40)
                .borderRadius(10)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .onChange((v: string) => {
                  this.feedAuthHeader = v;
                });

              if (this.feedUrl.trim().length > 0) {
                Button(this.fetchingFeed ? '正在拉取订阅源…' : '保存并拉取私有 JSON 源')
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
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor(GradTheme.SURFACE)
            .border({ width: 1, color: GradTheme.DIVIDER });
          }

          // 5. 本地数据工具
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
            Button('清空三栏缓存')
              .fontSize(13)
              .height(40)
              .layoutWeight(1)
              .fontColor(GradTheme.DANGER)
              .backgroundColor(GradTheme.DANGER_BG)
              .onClick(() => {
                void this.clearAllCaches();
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
  private sourceGroupBlock(title: string, group: string) {
    Column({ space: 6 }) {
      Text(title)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(GradTheme.TEXT_SECONDARY)
        .width('100%');
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.sourcesByGroup(group), (src: PublicSourceDef) => {
          Text((this.isSourceOn(src.id) ? '✓ ' : '') + src.name)
            .fontSize(11)
            .fontColor(this.isSourceOn(src.id) ? '#FFFFFF' : GradTheme.TEXT_SECONDARY)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .margin({ right: 6, bottom: 6 })
            .borderRadius(12)
            .backgroundColor(this.isSourceOn(src.id) ? GradTheme.PRIMARY : GradTheme.SURFACE_ALT)
            .onClick(() => {
              this.toggleSource(src.id);
            });
        }, (src: PublicSourceDef): string => src.id + '_' + (this.isSourceOn(src.id) ? '1' : '0'));
      }
      .width('100%');
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%');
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
