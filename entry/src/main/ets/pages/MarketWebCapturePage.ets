/**
 * MarketWebCapturePage.ets — 校园集市/论坛内置浏览器 + 一键 AI 提取当前页可见文本。
 *
 * 用户可自行访问并登录校园集市网页版、校园论坛或校内公告页，浏览到目标列表后点击底部「AI 总结当前页」，
 * 仅读取当前屏幕上已渲染的可见文本交由用户自己配置的 OpenAI 兼容模型归纳分类。
 */
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { webview } from '@kit.ArkWeb';
import {
  MARKET_WEB_PRESETS,
  MarketAiConfig,
  MarketFeedMeta,
  MarketIntelItem,
  MarketWebPreset
} from '../common/model/MarketModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY } from '../common/theme/GradTheme';
import { MarketIntelService, MarketParseResult } from '../feature/market/MarketIntelService';

interface WebExtractPayload {
  title: string;
  url: string;
  text: string;
}

@Entry
@Component
struct MarketWebCapturePage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;

  @State config: MarketAiConfig = new MarketAiConfig();
  @State urlInput: string = 'https://today.hit.edu.cn/';
  @State loadedUrl: string = 'https://today.hit.edu.cn/';
  @State pageTitle: string = '公开网页提取';
  @State progress: number = 0;
  @State busy: boolean = false;
  @State bannerText: string = '';
  @State lastCount: number = 0;

  private webCtrl: webview.WebviewController = new webview.WebviewController();

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    this.config = await GradStorage.getInstance().loadMarketConfig();

    const params: Object | undefined = this.getUIContext().getRouter().getParams();
    let initialUrl: string = this.config.marketWebUrl.trim();
    if (params !== undefined && params !== null) {
      const rec: Record<string, string> = params as Record<string, string>;
      if (rec['url'] && rec['url'].trim().length > 0) {
        initialUrl = rec['url'].trim();
      }
    }
    if (!initialUrl.startsWith('http://') && !initialUrl.startsWith('https://')) {
      initialUrl = 'https://today.hit.edu.cn/';
    }
    this.urlInput = initialUrl;
    this.loadedUrl = initialUrl;
  }

  private showToast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  private navigateTo(raw: string): void {
    let target: string = raw.trim();
    if (target.length === 0) {
      return;
    }
    if (!target.startsWith('http://') && !target.startsWith('https://')) {
      target = 'https://' + target;
    }
    this.urlInput = target;
    this.loadedUrl = target;
    try {
      this.webCtrl.loadUrl(target);
    } catch (_) {
    }
  }

  private async extractPagePayload(): Promise<WebExtractPayload> {
    const rawRes: string = await this.webCtrl.runJavaScript(MarketIntelService.buildWebExtractionScript());
    let jsonStr: string = rawRes;
    // ArkWeb runJavaScript 返回的 JSON 字符串外层通常带有双引号转义
    if (jsonStr.startsWith('"') && jsonStr.endsWith('"')) {
      try {
        jsonStr = JSON.parse(jsonStr) as string;
      } catch (_) {
      }
    }
    const rec: Record<string, Object> = JSON.parse(jsonStr) as Record<string, Object>;
    return {
      title: String(rec['title'] ?? ''),
      url: String(rec['url'] ?? this.loadedUrl),
      text: String(rec['text'] ?? '')
    };
  }

  private async summarizeCurrentPage(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.config = await GradStorage.getInstance().loadMarketConfig();
    if (!this.config.hasAiReady()) {
      this.showToast('请先配置 AI 接口与 API Key');
      this.getUIContext().getRouter().pushUrl({ url: 'pages/MarketSettingsPage' });
      return;
    }

    this.busy = true;
    this.lastCount = 0;
    this.bannerText = '正在提取当前页面可见正文…';
    try {
      const payload: WebExtractPayload = await this.extractPagePayload();
      if (payload.text.trim().length < 20) {
        this.bannerText = '当前页面提取到的有效文本过少，请确认页面已加载完成或已登录';
        this.showToast('未提取到足够正文，请等待页面加载完成后重试');
        return;
      }
      this.bannerText = '已提取 ' + payload.text.length.toString() + ' 字，正在调用 AI 分类总结…';
      const sourceName: string = payload.title.length > 0 ? payload.title : '网页提取';
      const parsed: MarketParseResult = await MarketIntelService.summarizeWithAi(
        payload.text,
        sourceName,
        payload.url,
        this.config
      );
      const store: GradStorage = GradStorage.getInstance();
      const existing: MarketIntelItem[] = await store.loadMarketItems();
      const merged: MarketIntelItem[] = MarketIntelService.mergeIntelItems(existing, parsed.items);
      const meta: MarketFeedMeta = new MarketFeedMeta();
      meta.digestSummary = parsed.digestSummary;
      meta.updatedAt = Date.now();
      meta.sourceLabel = sourceName;
      await store.saveMarketItems(merged);
      await store.saveMarketMeta(meta);

      this.lastCount = parsed.items.length;
      this.bannerText = '成功提炼 ' + parsed.items.length.toString() + ' 条情报并已存入「情报」看板';
      this.showToast('AI 已提炼 ' + parsed.items.length.toString() + ' 条校园情报');
    } catch (e) {
      const msg: string = (e as Error)?.message ?? '页面提取或 AI 总结失败';
      this.bannerText = msg;
      this.showToast(msg);
    } finally {
      this.busy = false;
    }
  }

  private async copyExtractedText(): Promise<void> {
    if (this.busy) {
      return;
    }
    try {
      const payload: WebExtractPayload = await this.extractPagePayload();
      if (payload.text.trim().length === 0) {
        this.showToast('当前页面暂无可提取正文');
        return;
      }
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, payload.text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.showToast('已复制当前页正文（' + payload.text.length.toString() + ' 字）');
    } catch (_) {
      this.showToast('提取页面正文失败');
    }
  }

  build() {
    Column() {
      // 顶部地址栏
      Row({ space: 6 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([GradTheme.TEXT]);
        }
        .width(36)
        .height(36)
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

        TextInput({ text: this.urlInput, placeholder: '输入任意公开网站、论坛或资讯网址…' })
          .fontSize(13)
          .height(36)
          .borderRadius(10)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .layoutWeight(1)
          .onChange((v: string) => {
            this.urlInput = v;
          })
          .onSubmit(() => {
            this.navigateTo(this.urlInput);
          });

        Button('前往')
          .fontSize(12)
          .height(34)
          .fontColor('#FFFFFF')
          .backgroundColor(GradTheme.PRIMARY)
          .onClick(() => {
            this.navigateTo(this.urlInput);
          });

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.repeat_1'))
            .fontSize(16)
            .fontColor([GradTheme.PRIMARY]);
        }
        .width(34)
        .height(34)
        .backgroundColor(GradTheme.PRIMARY_SOFT)
        .onClick(() => {
          try {
            this.webCtrl.refresh();
          } catch (_) {
          }
        });
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: this.statusBarInset + 8, bottom: 8 })
      .backgroundColor(GradTheme.SURFACE);

      // 快捷站点胶囊栏
      Scroll() {
        Row({ space: 8 }) {
          ForEach(MARKET_WEB_PRESETS, (preset: MarketWebPreset) => {
            Text(preset.label)
              .fontSize(11)
              .fontColor(this.loadedUrl === preset.url ? '#FFFFFF' : GradTheme.PRIMARY)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(12)
              .backgroundColor(this.loadedUrl === preset.url ? GradTheme.PRIMARY : GradTheme.PRIMARY_SOFT)
              .onClick(() => {
                this.navigateTo(preset.url);
              });
          }, (preset: MarketWebPreset): string => preset.url);

          Text('退出浏览')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_SECONDARY)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(12)
            .backgroundColor(GradTheme.SURFACE_ALT)
            .onClick(() => {
              this.getUIContext().getRouter().back();
            });
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 8 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 1 }, color: GradTheme.DIVIDER });

      if (this.progress > 0 && this.progress < 100) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(3)
          .color(GradTheme.PRIMARY);
      }

      if (this.bannerText.length > 0) {
        Row({ space: 8 }) {
          Text(this.bannerText)
            .fontSize(12)
            .fontColor(this.lastCount > 0 ? GradTheme.SUCCESS : GradTheme.PRIMARY)
            .layoutWeight(1);
          if (this.lastCount > 0) {
            Text('返回看板 ›')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(GradTheme.SUCCESS)
              .onClick(() => {
                this.getUIContext().getRouter().back();
              });
          }
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
        .backgroundColor(this.lastCount > 0 ? GradTheme.SUCCESS_BG : GradTheme.PRIMARY_SOFT);
      }

      Web({ src: this.loadedUrl, controller: this.webCtrl })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .mixedMode(MixedMode.All)
        .multiWindowAccess(true)
        .allowWindowOpenMethod(true)
        .onWindowNew((event) => {
          if (event && event.targetUrl && event.targetUrl.length > 0) {
            this.navigateTo(event.targetUrl);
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
          if (event && event.url && event.url.trim().length > 0) {
            this.loadedUrl = event.url.trim();
            this.urlInput = event.url.trim();
          }
        })
        .width('100%')
        .layoutWeight(1);

      // 底部 AI 采集控制栏
      Row({ space: 10 }) {
        Button('仅复制正文')
          .fontSize(13)
          .height(42)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .enabled(!this.busy)
          .onClick(() => {
            void this.copyExtractedText();
          });

        Button(this.busy ? 'AI 提取与总结中…' : 'AI 总结当前页')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .height(42)
          .layoutWeight(1)
          .backgroundColor(GradTheme.PRIMARY)
          .enabled(!this.busy)
          .onClick(() => {
            void this.summarizeCurrentPage();
          });
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 + this.navBarInset })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { top: 1 }, color: GradTheme.DIVIDER });
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }
}
