import { AppNav, AppRoutes } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { DemoInjection, DemoScenario } from '../services/demo-injection';
import { PendingAction } from '../domain/device-state';
import { MockDeviceInfo } from '../services/mock-device';
import { DeviceService } from '../services/device-service';
import { DeviceListVM } from '../viewmodels/DeviceListVM';
import { DeviceCard } from '../components/DeviceCard';

/**
 * 设备列表（首页）。
 *
 * 支持多设备：已添加设备逐个展示，“添加设备”入口始终保留在列表里；
 * 点加号进入搜索设备页，选中后加入列表（按 id 去重）。列表只负责连接/断开。
 */
@Component
export struct DeviceListPage {
  @StorageProp('deviceListDevices') @Watch('refreshDevices') devicesData: string = '';
  @StorageProp('deviceListConnected') connected: boolean = false;
  @StorageProp('deviceListConnectedId') connectedId: string = '';
  @StorageProp('deviceListBattery') battery: number = 0;
  @StorageProp('deviceListCharging') charging: boolean = false;
  @StorageProp('deviceListPending') pending: number = PendingAction.NONE;
  @StorageProp('safeAreaTopPx') safeAreaTopPx: number = 0;
  @State private devices: MockDeviceInfo[] = [];

  aboutToAppear(): void {
    this.refreshDevices();
  }

  refreshDevices(): void {
    this.devices = DeviceListVM.devices();
  }

  private topInset(): number {
    if (this.safeAreaTopPx <= 0) {
      return AppTheme.SPACE_LG;
    }
    return this.getUIContext().px2vp(this.safeAreaTopPx) + AppTheme.SPACE_LG;
  }

  private batteryOf(device: MockDeviceInfo): number {
    if (this.connected && this.connectedId === device.id) {
      return Math.round(this.battery);
    }
    // -1 表示真实设备尚未上报电量（连接后才可信）。
    return device.battery < 0 ? -1 : Math.round(device.battery);
  }

  private chargingOf(device: MockDeviceInfo): boolean {
    if (this.connected && this.connectedId === device.id) {
      return this.charging;
    }
    return device.charging;
  }

  private isConnected(device: MockDeviceInfo): boolean {
    return this.connected && this.connectedId === device.id;
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private onConnect(device: MockDeviceInfo): void {
    if (DemoInjection.is(DemoScenario.BLUETOOTH_OFF)) {
      this.toast($r('app.string.openBtTip'));
      return;
    }
    if (DeviceService.isReal() && !DeviceService.isBleSupported()) {
      // 真实模式：系统蓝牙不可用时直接拦截（不做无意义的跳转）。
      this.toast($r('app.string.bleUnavailable'));
      return;
    }
    DeviceListVM.setTarget(device);
    AppNav.push(AppRoutes.CONNECT);
  }

  /** 长按删除：确认后从“我的设备”移除（规格：APK `deleteDeviceTip`）。 */
  private confirmDelete(device: MockDeviceInfo): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.deleteDeviceTip'),
      message: device.name,
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.cancelTitle'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.deleteTitle'),
        fontColor: AppTheme.ERROR,
        action: () => {
          this.runDelete(device);
        }
      }
    });
  }

  private async runDelete(device: MockDeviceInfo): Promise<void> {
    const ok: boolean = await DeviceListVM.removeDevice(device.id);
    if (ok) {
      this.refreshDevices();
      this.toast($r('app.string.deviceDeleted'));
    }
  }

  private confirmDisconnect(device: MockDeviceInfo): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.whetherDisconnect'),
      message: device.name,
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.cancelTitle'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.disconnectDevice'),
        fontColor: AppTheme.ERROR,
        action: () => {
          this.runDisconnect();
        }
      }
    });
  }

  private async runDisconnect(): Promise<void> {
    const ok: boolean = await DeviceListVM.disconnect();
    if (!ok) {
      this.toast($r('app.string.deviceDisconnectFailure'));
    }
  }

  @Builder
  emptyAddCard() {
    Column({ space: AppTheme.SPACE_MD }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(AppTheme.EMPTY_ART_ICON)
          .fontColor([AppTheme.ACCENT])
      }
      .width(AppTheme.CONNECT_ART_SIZE)
      .height(AppTheme.CONNECT_ART_SIZE)
      .borderRadius(AppTheme.CONNECT_ART_SIZE / 2)
      .backgroundColor(AppTheme.ACCENT_SOFT)

      Text($r('app.string.addDevice'))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)

      Text($r('app.string.emptyDeviceHint'))
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_TERTIARY)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: AppTheme.SPACE_XL, bottom: AppTheme.SPACE_XL })
    .border({
      width: 1,
      color: AppTheme.DIVIDER,
      style: BorderStyle.Dashed
    })
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .accessibilityText($r('app.string.addDevice'))
    .onClick(() => {
      AppNav.push(AppRoutes.DEVICE_SEARCH);
    })
  }

  @Builder
  addRow() {
    Row({ space: AppTheme.SPACE_SM }) {
      SymbolGlyph($r('sys.symbol.plus'))
        .fontSize(AppTheme.ICON_MD)
        .fontColor([AppTheme.ACCENT])
      Text($r('app.string.addDevice'))
        .fontSize(AppTheme.FONT_BODY)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.TEXT_PRIMARY)
      Blank()
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(AppTheme.ICON_SM)
        .fontColor([AppTheme.TEXT_TERTIARY])
    }
    .width('100%')
    .height(AppTheme.SETTING_ROW_HEIGHT)
    .padding({ left: AppTheme.CARD_PADDING, right: AppTheme.CARD_PADDING })
    .border({
      width: 1,
      color: AppTheme.DIVIDER,
      style: BorderStyle.Dashed
    })
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.ROW_RADIUS)
    .accessibilityText($r('app.string.addDevice'))
    .onClick(() => {
      AppNav.push(AppRoutes.DEVICE_SEARCH);
    })
  }

  build() {
    Scroll() {
      Column({ space: AppTheme.SPACE_MD }) {
        Text($r('app.string.deviceListTitle'))
          .fontSize(AppTheme.FONT_HEADING)
          .fontWeight(AppTheme.WEIGHT_BOLD)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .width('100%')

        if (this.devices.length === 0) {
          this.emptyAddCard()
        } else {
          Text($r('app.string.myDevices'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .width('100%')

          ForEach(this.devices, (device: MockDeviceInfo) => {
            DeviceCard({
              deviceName: device.name,
              battery: this.batteryOf(device),
              charging: this.chargingOf(device),
              simulated: !DeviceService.isReal(),
              connected: this.isConnected(device),
              busy: this.pending !== PendingAction.NONE,
              busyLabel: $r('app.string.disconnectingTitle'),
              onConnect: () => {
                this.onConnect(device);
              },
              onDisconnect: () => {
                this.confirmDisconnect(device);
              },
              onLongPress: () => {
                this.confirmDelete(device);
              }
            })
          }, (device: MockDeviceInfo) => device.id)

          this.addRow()

          Text($r('app.string.deviceListLongPressHint'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: AppTheme.PAGE_PADDING,
        right: AppTheme.PAGE_PADDING,
        top: this.topInset(),
        bottom: AppTheme.CONTENT_BOTTOM_INSET
      })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.TopStart)
    .backgroundColor(AppTheme.BG)
  }
}
