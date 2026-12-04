import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import { AppRoutes, AppNav } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { MaterialPolicy } from '../common/MaterialPolicy';
import { DeviceListVM } from '../viewmodels/DeviceListVM';
import { ConnectVM } from '../viewmodels/ConnectVM';
import { ControlVM } from '../viewmodels/ControlVM';
import { DeviceParamsVM } from '../viewmodels/DeviceParamsVM';
import { DemoInjection } from '../services/demo-injection';
import { DeviceListPage } from './DeviceListPage';
import { ConnectPage } from './ConnectPage';
import { ControlPage } from './ControlPage';
import { SettingPage } from './SettingPage';
import { DemoTestsPage } from './DemoTestsPage';
import { CupStatsPage } from './CupStatsPage';
import { DeviceSearchPage } from './DeviceSearchPage';
import { MoreSettingsPage } from './MoreSettingsPage';
import { AppointmentPage } from './AppointmentPage';
import { AppointmentVM } from '../viewmodels/AppointmentVM';
import { CupStatsVM } from '../viewmodels/CupStatsVM';

/**
 * 唯一 Activity 级页面：持有 NavPathStack，设备列表是导航根。
 *
 * 设计约束（PLAN 第 8 节）：
 * - 页面不直接持有计时器或模拟状态；
 * - 路由集中在 AppRoutes/routeMap，页面通过 AppNav 跳转。
 */
@Entry
@Component
struct Index {
  private stack: NavPathStack = new NavPathStack();
  /** 已连接时导航根换成控制页（原 APK 连接后会把设备列表 pop 掉）。 */
  @StorageProp('deviceInControl') inControl: boolean = false;
  @StorageProp('deviceListDeviceName') deviceName: string = '';

  aboutToAppear(): void {
    AppStorage.setOrCreate(MaterialPolicy.KEY_ENABLED, MaterialPolicy.enabled());
    DeviceListVM.init();
    ConnectVM.init();
    DeviceParamsVM.init();
    ControlVM.init();
    CupStatsVM.init();
    AppointmentVM.init();
    AppointmentVM.startWatch();
    DemoInjection.init();
    AppNav.attach(this.stack);
  }

  private rootTitleBar(): Record<string, Object> {
    const title: ResourceStr = this.deviceName.length > 0
      ? this.deviceName
      : $r('app.string.controlTitle');
    if (!this.inControl) {
      return immersiveTitleBar(title);
    }
    // 控制页标题栏只显示设备名；“更多设置”改为首页磁贴。
    return immersiveTitleBar(title);
  }

  @Builder
  routeMap(name: string, param: Object) {
    if (name === AppRoutes.CONNECT) {
      ConnectPage({ fromControl: false })
    } else if (name === AppRoutes.RECONNECT) {
      ConnectPage({ fromControl: true })
    } else if (name === AppRoutes.SETTING) {
      SettingPage()
    } else if (name === AppRoutes.DEMO_TESTS) {
      DemoTestsPage()
    } else if (name === AppRoutes.CUP_STATS) {
      CupStatsPage()
    } else if (name === AppRoutes.DEVICE_SEARCH) {
      DeviceSearchPage()
    } else if (name === AppRoutes.MORE_SETTINGS) {
      MoreSettingsPage()
    } else if (name === AppRoutes.APPOINTMENT) {
      AppointmentPage()
    }
  }

  build() {
    HdsNavigation(this.stack) {
      if (this.inControl) {
        ControlPage()
      } else {
        DeviceListPage()
      }
    }
    .titleBar(this.rootTitleBar())
    .titleMode(HdsNavigationTitleMode.MINI)
    .hideTitleBar(!this.inControl)
    .mode(NavigationMode.Stack)
    .navDestination(this.routeMap)
    .hideBackButton(true)
    .backgroundColor(AppTheme.BG)
    .width('100%')
    .height('100%')
  }
}
