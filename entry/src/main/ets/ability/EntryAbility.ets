import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { MaterialPolicy } from '../common/MaterialPolicy';
import { SafeArea } from '../common/SafeArea';
import { StorageService } from '../services/storage';
import { DeviceParamsVM } from '../viewmodels/DeviceParamsVM';
import { DeviceListVM } from '../viewmodels/DeviceListVM';
import { CupStatsVM } from '../viewmodels/CupStatsVM';
import { DeviceService } from '../services/device-service';

const DOMAIN: number = 0x0000;
const TAG: string = 'HappyRun';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'EntryAbility onCreate');
    // 材质总开关默认开启。
    AppStorage.setOrCreate(MaterialPolicy.KEY_ENABLED, true);
    // 持久化：只恢复单位/工作参数/上次设备，连接态与运行态不恢复（规格 6.7）。
    StorageService.init(this.context);
    StorageService.loadParams().then((params) => {
      if (params !== null) {
        DeviceParamsVM.apply(params);
      }
    }).catch(() => {
    });
    CupStatsVM.load().catch(() => {
    });
    StorageService.loadDevices().then((encoded) => {
      if (encoded !== null) {
        // 已添加设备列表随重启恢复（支持多设备）。
        DeviceListVM.restoreDevices(encoded);
      }
    }).catch(() => {
    });
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'EntryAbility onDestroy');
    DeviceListVM.cancelScan();
    DeviceService.cancelScan();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. code=%{public}d', err.code);
        return;
      }
      hilog.info(DOMAIN, TAG, '%{public}s', 'Succeeded in loading the content.');
    });

    try {
      // 全屏布局：让沉浸材质与内容自然叠压（docs/design.md 3.1）。
      const mainWindow: window.Window = windowStage.getMainWindowSync();
      mainWindow.setWindowLayoutFullScreen(true);
      SafeArea.capture(windowStage);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'Failed to enable full-screen layout');
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'EntryAbility onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'EntryAbility onForeground');
    // 回到前台补一次设备状态，避免后台期间的状态滞后（真实模式）。
    DeviceService.refresh();
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'EntryAbility onBackground');
    // 进入后台立即取消扫描；不触碰权限申请与已建立的连接。
    DeviceListVM.cancelScan();
    DeviceService.cancelScan();
  }
}
