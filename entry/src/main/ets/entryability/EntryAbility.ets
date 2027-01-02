import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  DATA_REVISION_KEY,
  NAV_BAR_KEY,
  STATUS_BAR_KEY,
  SYSTEM_DARK_KEY,
  WIDGET_TARGET_TAB_KEY,
  WINDOW_WIDTH_VP_KEY
} from '../common/theme/GradTheme';
import { GradStorage } from '../common/store/GradStorage';
import { WidgetBridge } from '../widget/WidgetBridge';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradAbility';

export default class EntryAbility extends UIAbility {
  private handleWidgetWant(want: Want): void {
    try {
      const params: Record<string, Object> | undefined = want.parameters;
      if (params !== undefined && params['targetTab'] !== undefined) {
        const tabIdx: number = Number(params['targetTab']);
        if (Number.isFinite(tabIdx) && tabIdx >= 0 && tabIdx <= 4) {
          AppStorage.setOrCreate(WIDGET_TARGET_TAB_KEY, tabIdx);
        }
      }
    } catch (_) {
    }
  }

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    AppStorage.setOrCreate(STATUS_BAR_KEY, 38);
    AppStorage.setOrCreate(NAV_BAR_KEY, 24);
    AppStorage.setOrCreate(DATA_REVISION_KEY, 0);
    AppStorage.setOrCreate(WINDOW_WIDTH_VP_KEY, 390);
    AppStorage.setOrCreate(WIDGET_TARGET_TAB_KEY, -1);
    AppStorage.setOrCreate(SYSTEM_DARK_KEY,
      this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    this.handleWidgetWant(want);
    void GradStorage.getInstance().init(this.context);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.handleWidgetWant(want);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      AppStorage.setOrCreate(SYSTEM_DARK_KEY,
        newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.setupWindow(windowStage);
    void this.loadMainContent(windowStage);
  }

  onForeground(): void {
    void WidgetBridge.syncFromStorage(this.context);
  }

  private async loadMainContent(windowStage: window.WindowStage): Promise<void> {
    try {
      await GradStorage.getInstance().init(this.context);
      const appearance = await GradStorage.getInstance().loadAppearance();
      const targetMode: ConfigurationConstant.ColorMode = appearance.themeMode === 'dark'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : (appearance.themeMode === 'system'
          ? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
          : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      this.context.getApplicationContext().setColorMode(targetMode);
      void WidgetBridge.syncFromStorage(this.context);
    } catch (_) {
    }
    windowStage.loadContent('pages/Home', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load Home: %{public}s', JSON.stringify(err));
      }
    });
  }

  private async setupWindow(windowStage: window.WindowStage): Promise<void> {
    try {
      const mainWindow: window.Window = await windowStage.getMainWindow();
      await mainWindow.setWindowLayoutFullScreen(true);
      this.updateInsets(mainWindow);
      this.updateWindowWidth(mainWindow);
      mainWindow.on('avoidAreaChange', (data: window.AvoidAreaOptions) => {
        if (data.type === window.AvoidAreaType.TYPE_SYSTEM ||
          data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
          this.updateInsets(mainWindow);
        }
      });
      mainWindow.on('windowSizeChange', (size: window.Size) => {
        this.applyWindowPixelWidth(size.width);
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Window setup warning: %{public}s', String(e));
    }
  }

  private updateWindowWidth(mainWindow: window.Window): void {
    try {
      const props: window.WindowProperties = mainWindow.getWindowProperties();
      if (props.windowRect.width > 0) {
        this.applyWindowPixelWidth(props.windowRect.width);
      }
    } catch (_) {
    }
  }

  private applyWindowPixelWidth(widthPx: number): void {
    try {
      const density: number = display.getDefaultDisplaySync().densityPixels;
      if (density > 0 && widthPx > 0) {
        AppStorage.setOrCreate(WINDOW_WIDTH_VP_KEY, Math.round(widthPx / density));
      }
    } catch (_) {
    }
  }

  private updateInsets(mainWindow: window.Window): void {
    let topVp: number = 38;
    let bottomVp: number = 24;
    try {
      const density: number = display.getDefaultDisplaySync().densityPixels;
      const sys: window.AvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const nav: window.AvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      if (density > 0) {
        if (sys.topRect.height > 0) {
          topVp = sys.topRect.height / density;
        }
        const bPx: number = Math.max(sys.bottomRect.height, nav.bottomRect.height);
        if (bPx > 0) {
          bottomVp = bPx / density;
        }
      }
    } catch (_) {
    }
    AppStorage.setOrCreate(STATUS_BAR_KEY, Math.max(28, topVp));
    AppStorage.setOrCreate(NAV_BAR_KEY, Math.max(16, bottomVp));
  }
}
