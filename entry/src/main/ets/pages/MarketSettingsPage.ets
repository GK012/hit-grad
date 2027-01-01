/**
 * MarketSettingsPage.ets — 哈工大全部官网与学院自由筛选 + 可选 AI（BYOK）增强配置页。
 *
 * 兼容双模式体验：
 *  - 零 API Key：勾选任意哈工大校级官网、研究生院专项分栏、32 个学部学院官网、24 个职能部处/异地研究院即可完整使用官方通知聚合与全站检索；
 *  - 填入 API Key（可选）：额外解锁「基于官方原文的 AI 精准问答」「单篇通知 AI 划重点」「硕博要事/就业简报」。
 */
import { common } from '@kit.AbilityKit';
import {
  BUILTIN_PUBLIC_SOURCES,
  getDefaultEnabledSourceIds,
  getSourceIdsByGroup,
  MARKET_AI_PRESETS,
  MarketAiConfig,
  MarketAiPreset,
  PublicSourceDef,
  SOURCE_GROUPS,
  SourceGroupMeta
} from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { MarketIntelService } from '../feature/market/MarketIntelService';

@Entry
@Component
struct MarketSettingsPage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  @State enabledSourceIds: string[] = getDefaultEnabledSourceIds();
  @State sourceFilterText: string = '';
  @State hideRoutineNotices: boolean = true;
  @State enableAiSearch: boolean = true;
  @State expandedGroups: string[] = ['core', 'grad', 'college'];

  // 可选 AI（BYOK）配置
  @State baseUrl: string = 'https://api.deepseek.com/v1';
  @State apiKey: string = '';
  @State model: string = 'deepseek-chat';
  @State customPromptHint: string = '';

  // 就业查询与关键词雷达
  @State jobMasterOnly: boolean = true;
  @State keywordsText: string = '';
  @State customRssText: string = '';

  @State testingAi: boolean = false;
  @State showAdvanced: boolean = false;
  @State statusTip: string = '';

  private existingConfig: MarketAiConfig = new MarketAiConfig();

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    const cfg: MarketAiConfig = await GradStorage.getInstance().loadMarketConfig();
    this.existingConfig = cfg;
    this.enabledSourceIds = cfg.enabledSourceIds.slice();
    this.hideRoutineNotices = cfg.hideRoutineNotices;
    this.enableAiSearch = cfg.enableAiSearch;
    this.baseUrl = cfg.baseUrl;
    this.apiKey = cfg.apiKey;
    this.model = cfg.model;
    this.customPromptHint = cfg.customPromptHint;
    this.keywordsText = cfg.watchKeywords.join(', ');
    this.customRssText = cfg.customRssUrls.join('\n');
    this.jobMasterOnly = cfg.jobMasterOnly;
  }

  private showToast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  private isSourceOn(sourceId: string): boolean {
    return this.enabledSourceIds.indexOf(sourceId) >= 0;
  }

  private toggleSource(sourceId: string): void {
    const idx: number = this.enabledSourceIds.indexOf(sourceId);
    if (idx >= 0) {
      this.enabledSourceIds = this.enabledSourceIds.filter((s: string): boolean => s !== sourceId);
    } else {
      const next: string[] = this.enabledSourceIds.slice();
      next.push(sourceId);
      this.enabledSourceIds = next;
    }
  }

  private isGroupExpanded(group: string): boolean {
    if (this.sourceFilterText.trim().length > 0) {
      return true;
    }
    return this.expandedGroups.indexOf(group) >= 0;
  }

  private toggleGroupExpanded(group: string): void {
    const idx: number = this.expandedGroups.indexOf(group);
    if (idx >= 0) {
      this.expandedGroups = this.expandedGroups.filter((g: string): boolean => g !== group);
    } else {
      const next: string[] = this.expandedGroups.slice();
      next.push(group);
      this.expandedGroups = next;
    }
  }

  private sourcesByGroup(group: string): PublicSourceDef[] {
    const kw: string = this.sourceFilterText.trim().toLowerCase();
    const out: PublicSourceDef[] = [];
    for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
      const s: PublicSourceDef = BUILTIN_PUBLIC_SOURCES[i];
      if (s.group !== group) {
        continue;
      }
      if (kw.length > 0 && !s.name.toLowerCase().includes(kw) && !s.url.toLowerCase().includes(kw)) {
        continue;
      }
      out.push(s);
    }
    return out;
  }

  private enabledCountInGroup(group: string): number {
    let count: number = 0;
    for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
      const s: PublicSourceDef = BUILTIN_PUBLIC_SOURCES[i];
      if (s.group === group && this.isSourceOn(s.id)) {
        count++;
      }
    }
    return count;
  }

  private totalCountInGroup(group: string): number {
    let count: number = 0;
    for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
      if (BUILTIN_PUBLIC_SOURCES[i].group === group) {
        count++;
      }
    }
    return count;
  }

  private setGroupEnabled(group: string, enabled: boolean): void {
    const groupIds: string[] = getSourceIdsByGroup(group);
    const set: Set<string> = new Set<string>(this.enabledSourceIds);
    for (let i: number = 0; i < groupIds.length; i++) {
      if (enabled) {
        set.add(groupIds[i]);
      } else {
        set.delete(groupIds[i]);
      }
    }
    const next: string[] = [];
    set.forEach((v: string) => next.push(v));
    this.enabledSourceIds = next;
  }

  private applyPresetSources(mode: string): void {
    if (mode === 'default') {
      this.enabledSourceIds = getDefaultEnabledSourceIds();
      this.showToast('已恢复推荐硕博默认（10 个校级与研院核心源）');
      return;
    }
    if (mode === 'core_grad') {
      const merged: string[] = getSourceIdsByGroup('core').concat(getSourceIdsByGroup('grad'));
      this.enabledSourceIds = merged;
      this.showToast('已选中全部校级核心 + 研究生院硕博分栏');
      return;
    }
    if (mode === 'all_colleges') {
      const set: Set<string> = new Set<string>(this.enabledSourceIds);
      const cols: string[] = getSourceIdsByGroup('college');
      for (let i: number = 0; i < cols.length; i++) {
        set.add(cols[i]);
      }
      const next: string[] = [];
      set.forEach((v: string) => next.push(v));
      this.enabledSourceIds = next;
      this.showToast('已开启全部 32 个学部与学院官网');
      return;
    }
    if (mode === 'all_hit') {
      const all: string[] = [];
      for (let i: number = 0; i < BUILTIN_PUBLIC_SOURCES.length; i++) {
        all.push(BUILTIN_PUBLIC_SOURCES[i].id);
      }
      this.enabledSourceIds = all;
      this.showToast('已全选全部 ' + all.length.toString() + ' 个哈工大官方网站');
    }
  }

  private parseCustomUrls(raw: string): string[] {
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
    cfg.feedUrl = this.existingConfig.feedUrl;
    cfg.feedAuthHeader = this.existingConfig.feedAuthHeader;
    cfg.marketWebUrl = this.existingConfig.marketWebUrl;
    cfg.jobMajorKeywords = this.existingConfig.jobMajorKeywords.slice();
    cfg.enabledSourceIds = this.enabledSourceIds.length > 0 ? this.enabledSourceIds.slice() : getDefaultEnabledSourceIds();
    cfg.hideRoutineNotices = this.hideRoutineNotices;
    cfg.enableAiSearch = this.enableAiSearch;
    cfg.baseUrl = this.baseUrl.trim().length > 0 ? this.baseUrl.trim() : 'https://api.deepseek.com/v1';
    cfg.apiKey = this.apiKey.trim();
    cfg.model = this.model.trim().length > 0 ? this.model.trim() : 'deepseek-chat';
    cfg.customPromptHint = this.customPromptHint.trim();
    cfg.customRssUrls = this.parseCustomUrls(this.customRssText);
    cfg.jobMasterOnly = this.jobMasterOnly;
    cfg.watchKeywords = MarketIntelService.parseKeywordsInput(this.keywordsText);
    return cfg;
  }

  private async saveConfig(silent: boolean = false): Promise<void> {
    const cfg: MarketAiConfig = this.buildConfig();
    await GradStorage.getInstance().saveMarketConfig(cfg);
    if (!silent) {
      this.statusTip = '配置已保存（已启用 ' + cfg.enabledSourceIds.length.toString() + ' 个官方源' +
        (cfg.hasAiReady() ? ' · AI 已就绪' : ' · 纯官方模式') + '）';
      this.showToast('已保存设置');
    }
  }

  private async testAi(): Promise<void> {
    if (this.testingAi) {
      return;
    }
    this.testingAi = true;
    this.statusTip = '正在测试 AI 接口连通性...';
    try {
      const cfg: MarketAiConfig = this.buildConfig();
      const reply: string = await MarketIntelService.testAiConnection(cfg);
      await this.saveConfig(true);
      this.statusTip = 'AI 接口连通成功（模型 ' + cfg.model + ' 返回：' + reply.substring(0, 24) + '）';
      this.showToast('AI 连通成功');
    } catch (e) {
      const msg: string = e instanceof Error ? e.message : '测试失败';
      this.statusTip = msg;
      this.showToast(msg);
    } finally {
      this.testingAi = false;
    }
  }

  build() {
    Column() {
      // 顶部栏
      Row({ space: 10 }) {
        Button() {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([GradTheme.TEXT]);
        }
        .width(36)
        .height(36)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(10)
        .onClick(() => this.getUIContext().getRouter().back());

        Column({ space: 2 }) {
          Text('官网筛选与 AI 设置')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('全部哈工大官网/学院自由勾选 · 无 Key 亦可纯官方运行')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Button('保存')
          .height(34)
          .padding({ left: 16, right: 16 })
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(10)
          .onClick(() => {
            void this.saveConfig(false);
          });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE);

      Scroll() {
        Column({ space: 14 }) {
          if (this.statusTip.length > 0) {
            Text(this.statusTip)
              .fontSize(12)
              .lineHeight(18)
              .fontColor(GradTheme.PRIMARY)
              .width('100%')
              .padding(12)
              .backgroundColor(GradTheme.PRIMARY_SOFT)
              .borderRadius(12);
          }

          // ==================== 区块 1：哈工大全部官方网站与学院自由筛选 ====================
          Column({ space: 10 }) {
            Row() {
              Column({ space: 2 }) {
                Text('哈工大官方站点与全部学院筛选')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text('已启用 ' + this.enabledSourceIds.length.toString() + ' / ' +
                  BUILTIN_PUBLIC_SOURCES.length.toString() + ' 个官方网站（100% 校内免登录直连）')
                  .fontSize(11)
                  .fontColor(GradTheme.PRIMARY);
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1);
            }
            .width('100%');

            Text('建议保持校级核心 + 研院硕博分栏，再勾选你所在学院或关注的研究院（开启 10~20 个速度最快，全选亦可分批并发抓取）。')
              .fontSize(11)
              .lineHeight(17)
              .fontColor(GradTheme.TEXT_MUTED)
              .width('100%');

            // 站内源快速搜索框
            TextInput({
              text: this.sourceFilterText,
              placeholder: '快速查找学院或部处：如 航天、机电、材料、郑州、财务...'
            })
              .height(38)
              .fontSize(13)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .borderRadius(10)
              .onChange((v: string) => {
                this.sourceFilterText = v;
              });

            // 一键快捷组合
            Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
              this.presetActionChip('推荐硕博默认(10)', () => this.applyPresetSources('default'));
              this.presetActionChip('校级+研院全选(15)', () => this.applyPresetSources('core_grad'));
              this.presetActionChip('+ 全选32个学院', () => this.applyPresetSources('all_colleges'));
              this.presetActionChip('全选全部官方源', () => this.applyPresetSources('all_hit'));
            }
            .width('100%');

            // 四大官方分组（支持展开/收起 + 分组全选/清空）
            ForEach(SOURCE_GROUPS, (grp: SourceGroupMeta) => {
              this.sourceGroupBlock(grp);
            }, (grp: SourceGroupMeta) => grp.code);

            // 自动折叠例行水贴开关
            Row() {
              Column({ space: 2 }) {
                Text('默认折叠例行低优先通知')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT);
                Text('自动折叠各学院心理辅导站预约表、消费帮扶、例行工会评选等，随时可一键展开')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1);

              Toggle({ type: ToggleType.Switch, isOn: this.hideRoutineNotices })
                .selectedColor(GradTheme.PRIMARY)
                .onChange((isOn: boolean) => {
                  this.hideRoutineNotices = isOn;
                });
            }
            .width('100%')
            .padding({ top: 6 });
          }
          .width('100%')
          .padding(14)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(16);

          // ==================== 区块 2：可选 AI 原文精读增强（无 Key 也能完整使用） ====================
          Column({ space: 10 }) {
            Row() {
              Column({ space: 2 }) {
                Text('可选：AI 官方原文精读增强（BYOK）')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text(this.apiKey.trim().length > 0
                  ? '已填入密钥 · 解锁检索读原文精准问答、单篇划重点与要事简报'
                  : '不填 Key 即为「纯官方极速模式」，不影响任何官网抓取与站内检索')
                  .fontSize(11)
                  .fontColor(this.apiKey.trim().length > 0 ? GradTheme.SUCCESS : GradTheme.TEXT_MUTED);
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1);
            }
            .width('100%');

            // 厂商一键预设
            Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
              ForEach(MARKET_AI_PRESETS, (preset: MarketAiPreset) => {
                Text(preset.name)
                  .fontSize(12)
                  .fontColor(this.baseUrl === preset.baseUrl ? Color.White : GradTheme.PRIMARY)
                  .backgroundColor(this.baseUrl === preset.baseUrl ? GradTheme.PRIMARY_FILL : GradTheme.PRIMARY_SOFT)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(999)
                  .onClick(() => {
                    this.baseUrl = preset.baseUrl;
                    this.model = preset.model;
                    this.statusTip = '已套用 ' + preset.name + ' 预设（' + preset.hint + '）';
                  });
              }, (preset: MarketAiPreset) => preset.name);
            }
            .width('100%');

            Text('Model ID（可自由修改）')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .width('100%');
            TextInput({ text: this.model, placeholder: '如 deepseek-chat / qwen-plus / gemini-2.5-flash' })
              .height(40)
              .fontSize(13)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .borderRadius(10)
              .onChange((v: string) => {
                this.model = v;
              });

            Text('API Key（仅保存在本机 Preferences，不上传任何开发者服务器）')
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY)
              .width('100%');
            TextInput({ text: this.apiKey, placeholder: '留空即纯官方模式；填入 sk-... 解锁 AI 读原文精准检索' })
              .height(42)
              .fontSize(13)
              .type(InputType.Password)
              .backgroundColor(GradTheme.SURFACE_ALT)
              .borderRadius(10)
              .onChange((v: string) => {
                this.apiKey = v;
              });

            Row() {
              Column({ space: 2 }) {
                Text('检索时自动运行 AI 读原文精准回答')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.TEXT);
                Text('开启后，有 API Key 时在顶部搜校内问题会自动综合官方正文作答')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED);
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1);

              Toggle({ type: ToggleType.Switch, isOn: this.enableAiSearch })
                .selectedColor(GradTheme.PRIMARY)
                .onChange((isOn: boolean) => {
                  this.enableAiSearch = isOn;
                });
            }
            .width('100%');

            Row({ space: 10 }) {
              Button(this.testingAi ? '测试中...' : '测试 AI 连通')
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontColor(GradTheme.PRIMARY)
                .backgroundColor(GradTheme.PRIMARY_SOFT)
                .borderRadius(10)
                .enabled(!this.testingAi && this.apiKey.trim().length > 0)
                .onClick(() => {
                  void this.testAi();
                });

              Button(this.showAdvanced ? '收起高级选项' : 'Base URL / 额外官网')
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .borderRadius(10)
                .onClick(() => {
                  this.showAdvanced = !this.showAdvanced;
                });
            }
            .width('100%');

            if (this.showAdvanced) {
              Column({ space: 8 }) {
                Text('Base URL（OpenAI 兼容接口地址）')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .width('100%');
                TextInput({ text: this.baseUrl, placeholder: 'https://api.deepseek.com/v1' })
                  .height(40)
                  .fontSize(13)
                  .backgroundColor(GradTheme.SURFACE_ALT)
                  .borderRadius(10)
                  .onChange((v: string) => {
                    this.baseUrl = v;
                  });

                Text('关键词高亮雷达（逗号分隔）')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .width('100%');
                TextInput({ text: this.keywordsText, placeholder: '封楼, 正心楼, 硕士, 博士, 答辩, 奖学金' })
                  .height(40)
                  .fontSize(13)
                  .backgroundColor(GradTheme.SURFACE_ALT)
                  .borderRadius(10)
                  .onChange((v: string) => {
                    this.keywordsText = v;
                  });

                Text('额外自定义校内网页或 RSS 链接（每行一条）')
                  .fontSize(12)
                  .fontColor(GradTheme.TEXT_SECONDARY)
                  .width('100%');
                TextArea({
                  text: this.customRssText,
                  placeholder: '可填入课题组/重点实验室或特定栏目链接，例如 https://xxx.hit.edu.cn/tzgg/list.htm'
                })
                  .height(74)
                  .fontSize(12)
                  .backgroundColor(GradTheme.SURFACE_ALT)
                  .borderRadius(10)
                  .onChange((v: string) => {
                    this.customRssText = v;
                  });
              }
              .width('100%')
              .padding({ top: 6 });
            }
          }
          .width('100%')
          .padding(14)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(16);

          // ==================== 区块 3：就业查询默认设置 ====================
          Column({ space: 6 }) {
            Row() {
              Column({ space: 2 }) {
                Text('就业查询默认优先硕博岗位')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT);
                Text('直连 job.hit.edu.cn，可在「就业查询」页随时输入单位或关键词检索')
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
          .width('100%')
          .padding(14)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(16);
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: this.navBarInset + 24 });
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private presetActionChip(label: string, onTap: () => void) {
    Text(label)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor(GradTheme.PRIMARY)
      .backgroundColor(GradTheme.PRIMARY_SOFT)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(999)
      .onClick(onTap);
  }

  @Builder
  private sourceGroupBlock(grp: SourceGroupMeta) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(grp.label + '（' + this.enabledCountInGroup(grp.code).toString() + '/' +
            this.totalCountInGroup(grp.code).toString() + '）')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text(grp.desc)
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .onClick(() => this.toggleGroupExpanded(grp.code));

        Text(this.enabledCountInGroup(grp.code) === this.totalCountInGroup(grp.code) ? '全取消' : '全选')
          .fontSize(11)
          .fontColor(GradTheme.PRIMARY)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(8)
          .onClick(() => {
            const allOn: boolean = this.enabledCountInGroup(grp.code) === this.totalCountInGroup(grp.code);
            this.setGroupEnabled(grp.code, !allOn);
          });

        Text(this.isGroupExpanded(grp.code) ? '收起' : '展开')
          .fontSize(11)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .onClick(() => this.toggleGroupExpanded(grp.code));
      }
      .width('100%');

      if (this.isGroupExpanded(grp.code)) {
        if (this.sourcesByGroup(grp.code).length === 0) {
          Text('当前搜索词在该分组下无匹配项')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED)
            .width('100%');
        } else {
          Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
            ForEach(this.sourcesByGroup(grp.code), (src: PublicSourceDef) => {
              Text((this.isSourceOn(src.id) ? '✓ ' : '+ ') + src.name)
                .fontSize(12)
                .fontColor(this.isSourceOn(src.id) ? Color.White : GradTheme.TEXT_SECONDARY)
                .backgroundColor(this.isSourceOn(src.id) ? GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(999)
                .onClick(() => this.toggleSource(src.id));
            }, (src: PublicSourceDef) => src.id);
          }
          .width('100%');
        }
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(GradTheme.BG)
    .borderRadius(12);
  }
}
