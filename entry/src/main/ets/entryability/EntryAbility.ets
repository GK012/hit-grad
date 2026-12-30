import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DATA_REVISION_KEY, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradStorage } from '../common/store/GradStorage';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    AppStorage.setOrCreate(STATUS_BAR_KEY, 38);
    AppStorage.setOrCreate(NAV_BAR_KEY, 24);
    AppStorage.setOrCreate(DATA_REVISION_KEY, 0);
    AppStorage.setOrCreate(SYSTEM_DARK_KEY,
      this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    void GradStorage.getInstance().init(this.context);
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
      mainWindow.on('avoidAreaChange', (data: window.AvoidAreaOptions) => {
        if (data.type === window.AvoidAreaType.TYPE_SYSTEM ||
          data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
          this.updateInsets(mainWindow);
        }
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Window setup warning: %{public}s', String(e));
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
