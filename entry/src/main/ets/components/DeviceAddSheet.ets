import { AppTheme } from '../common/AppTheme';
import { DeviceInfo } from '../domain/device-info';
import { ScanResult, ScanStatus } from '../services/device-service';
import { DeviceListVM, DeviceScanSession } from '../viewmodels/DeviceListVM';

/**
 * 扫描页面只读视图状态：每次界面 transition 整体替换新实例，
 * 不直接修改内部字段，保证 @State 对象可观察性。
 */
class DeviceScanViewState {
  readonly scanning: boolean;
  readonly scanned: boolean;
  readonly found: DeviceInfo[];
  readonly nearby: number;
  readonly scanError: number;

  constructor(scanning: boolean, scanned: boolean, found: DeviceInfo[], nearby: number,
    scanError: number) {
    this.scanning = scanning;
    this.scanned = scanned;
    this.found = found;
    this.nearby = nearby;
    this.scanError = scanError;
  }

  static idle(): DeviceScanViewState {
    return new DeviceScanViewState(false, false, [], 0, ScanStatus.OK);
  }
}

/**
 * 添加设备（底部加号 / 设备页“添加设备”弹出的半模态卡片）。
 *
 * 与旧搜索页逻辑一致：不自动扫描，点击后进入搜索；结果点按即加入我的设备。
 */
@Component
export struct DeviceAddSheet {
  onClose: (added: boolean) => void = () => {};
  @State private scanView: DeviceScanViewState = DeviceScanViewState.idle();
  private scanToken: number = 0;
  private activeSession: DeviceScanSession | null = null;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.cancelOwnScan();
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private scanErrorText(status: number): Resource {
    if (status === ScanStatus.NOT_SUPPORTED) {
      return $r('app.string.bleNotSupported');
    }
    if (status === ScanStatus.PERMISSION_DENIED) {
      return $r('app.string.blePermissionDenied');
    }
    if (status === ScanStatus.BLUETOOTH_OFF) {
      return $r('app.string.bleUnavailable');
    }
    return $r('app.string.bleScanFailed');
  }

  private reportScanStatus(status: number): void {
    if (status === ScanStatus.OK || status === ScanStatus.CANCELED) {
      return;
    }
    this.toast(this.scanErrorText(status));
  }

  /** 使本组件的旧结果失效，并立即取消自己持有的会话。 */
  private cancelOwnScan(): void {
    this.scanToken++;
    const session: DeviceScanSession | null = this.activeSession;
    this.activeSession = null;
    if (session !== null) {
      try {
        session.cancel();
      } catch (error) {
        // 已结束的会话再次取消按幂等处理。
      }
    }
  }

  private applyScanView(next: DeviceScanViewState): void {
    this.scanView = next;
  }

  private resetScanView(): void {
    this.applyScanView(DeviceScanViewState.idle());
  }

  private close(): void {
    this.disposed = true;
    this.cancelOwnScan();
    this.resetScanView();
    this.onClose(false);
  }

  private async onScan(): Promise<void> {
    if (this.scanView.scanning || this.disposed) {
      return;
    }
    const token: number = ++this.scanToken;
    this.applyScanView(new DeviceScanViewState(true, false, [], 0, ScanStatus.OK));
    let scan: DeviceScanSession | null = null;
    try {
      scan = DeviceListVM.startScan();
    } catch (error) {
      if (token !== this.scanToken || this.disposed) {
        return;
      }
      this.applyScanView(new DeviceScanViewState(false, false, [], 0, ScanStatus.START_FAILED));
      this.reportScanStatus(ScanStatus.START_FAILED);
      return;
    }
    if (scan === null) {
      return;
    }
    const current: DeviceScanSession = scan;
    this.activeSession = current;
    let result: ScanResult;
    try {
      result = await current.result;
    } catch (error) {
      if (token !== this.scanToken || this.disposed) {
        return;
      }
      if (this.activeSession === current) {
        this.activeSession = null;
      }
      if (DeviceListVM.isScanCurrent(current.id)) {
        this.applyScanView(new DeviceScanViewState(false, false, [], 0, ScanStatus.START_FAILED));
        this.reportScanStatus(ScanStatus.START_FAILED);
      } else {
        this.applyScanView(new DeviceScanViewState(false, false, [], 0, ScanStatus.OK));
      }
      return;
    }
    if (token !== this.scanToken || this.disposed) {
      return;
    }
    if (this.activeSession === current) {
      this.activeSession = null;
    }
    if (result.status === ScanStatus.CANCELED || !DeviceListVM.isScanCurrent(current.id)) {
      this.resetScanView();
      return;
    }
    if (result.status !== ScanStatus.OK) {
      this.applyScanView(new DeviceScanViewState(false, false, [], 0, result.status));
      this.reportScanStatus(result.status);
      return;
    }
    const nearby: number = result.devices.length === 0 ? result.nearby : 0;
    this.applyScanView(new DeviceScanViewState(false, true, result.devices, nearby, ScanStatus.OK));
  }

  private onAdd(device: DeviceInfo): void {
    this.disposed = true;
    this.cancelOwnScan();
    DeviceListVM.addDevice(device);
    this.toast($r('app.string.deviceAdded'));
    this.onClose(true);
  }

  @Builder
  header() {
    Row({ space: AppTheme.SPACE_MD }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(AppTheme.ICON_MD)
          .fontColor([AppTheme.TEXT_PRIMARY])
      }
      .width(AppTheme.MIN_TOUCH)
      .height(AppTheme.MIN_TOUCH)
      .borderRadius(AppTheme.MIN_TOUCH / 2)
      .backgroundColor(AppTheme.GAUGE_TRACK)
      .accessibilityText($r('app.string.backTitle'))
      .onClick(() => {
        this.close();
      })

      Text($r('app.string.addMenuDevice'))
        .fontSize(AppTheme.FONT_HEADING)
        .fontWeight(AppTheme.WEIGHT_BOLD)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .layoutWeight(1)

      Text(this.scanView.scanning ? $r('app.string.scaning') : $r('app.string.reScan'))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(this.scanView.scanning ? AppTheme.TEXT_TERTIARY : AppTheme.ACCENT)
        .height(AppTheme.MIN_TOUCH)
        .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
        .enabled(!this.scanView.scanning)
        .onClick(() => {
          this.onScan();
        })
    }
    .width('100%')
    .padding({
      left: AppTheme.PAGE_PADDING,
      right: AppTheme.PAGE_PADDING,
      top: AppTheme.SPACE_SM,
      bottom: AppTheme.SPACE_SM
    })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  deviceRow(device: DeviceInfo) {
    Row({ space: AppTheme.SPACE_MD }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.cup_fill'))
          .fontSize(AppTheme.ICON_LG)
          .fontColor([AppTheme.ACCENT])
      }
      .width(AppTheme.BEAN_THUMB_SIZE)
      .height(AppTheme.BEAN_THUMB_SIZE)
      .borderRadius(AppTheme.ROW_RADIUS)
      .backgroundColor(AppTheme.ACCENT_SOFT)

      Column({ space: AppTheme.SPACE_XS }) {
        Text(device.name)
          .fontSize(AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(1)
        if (device.battery >= 0) {
          Row({ space: AppTheme.SPACE_XS }) {
            SymbolGlyph($r('sys.symbol.battery'))
              .fontSize(AppTheme.ICON_SM)
              .fontColor([AppTheme.TEXT_SECONDARY])
            Text(`${Math.round(device.battery)}%`)
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
          }
        } else {
          Text($r('app.string.bleScanHint'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .maxLines(1)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text($r('app.string.addDevice'))
        .fontSize(AppTheme.FONT_BODY)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(AppTheme.ACCENT)
        .padding({
          left: AppTheme.SPACE_MD,
          right: AppTheme.SPACE_MD,
          top: AppTheme.SPACE_SM,
          bottom: AppTheme.SPACE_SM
        })
        .borderRadius(AppTheme.ROW_RADIUS)
        .backgroundColor(AppTheme.ACCENT_SOFT)
    }
    .width('100%')
    .padding(AppTheme.CARD_PADDING)
    .backgroundColor(AppTheme.CARD_BG)
    .borderRadius(AppTheme.CARD_RADIUS)
    .accessibilityText(device.name)
    .onClick(() => {
      this.onAdd(device);
    })
  }

  build() {
    Column() {
      this.header()
      Scroll() {
        Column({ space: AppTheme.SPACE_MD }) {
          Text($r('app.string.selectDeviceHint'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')
          Text($r('app.string.bleScanHint'))
            .fontSize(AppTheme.FONT_TINY)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')

          if (this.scanView.scanning) {
            Column({ space: AppTheme.SPACE_MD }) {
              LoadingProgress()
                .width(AppTheme.LOADING_INDICATOR)
                .height(AppTheme.LOADING_INDICATOR)
                .color(AppTheme.ACCENT)
              Text($r('app.string.scaning'))
                .fontSize(AppTheme.FONT_TITLE)
                .fontWeight(AppTheme.WEIGHT_MEDIUM)
                .fontColor(AppTheme.TEXT_PRIMARY)
              Text($r('app.string.scanningHint'))
                .fontSize(AppTheme.FONT_CAPTION)
                .fontColor(AppTheme.TEXT_TERTIARY)
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .padding({ top: AppTheme.SPACE_XL, bottom: AppTheme.SPACE_XL })
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CARD_RADIUS)
          } else if (this.scanView.scanError !== ScanStatus.OK) {
            Column({ space: AppTheme.SPACE_SM }) {
              SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
                .fontSize(AppTheme.EMPTY_ART_ICON)
                .fontColor([AppTheme.ERROR])
              Text(this.scanErrorText(this.scanView.scanError))
                .fontSize(AppTheme.FONT_BODY)
                .fontColor(AppTheme.TEXT_SECONDARY)
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .padding({
              left: AppTheme.CARD_PADDING,
              right: AppTheme.CARD_PADDING,
              top: AppTheme.SPACE_XL,
              bottom: AppTheme.SPACE_XL
            })
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CARD_RADIUS)
          } else if (this.scanView.scanned && this.scanView.found.length === 0) {
            Column({ space: AppTheme.SPACE_SM }) {
              SymbolGlyph($r('sys.symbol.cup'))
                .fontSize(AppTheme.EMPTY_ART_ICON)
                .fontColor([AppTheme.TEXT_TERTIARY])
              Text($r('app.string.noDeviceSearched'))
                .fontSize(AppTheme.FONT_BODY)
                .fontColor(AppTheme.TEXT_SECONDARY)
              if (this.scanView.nearby > 0) {
                Text($r('app.string.bleNearbyUnsuitable', this.scanView.nearby))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                  .textAlign(TextAlign.Center)
              }
            }
            .width('100%')
            .padding({ top: AppTheme.SPACE_XL, bottom: AppTheme.SPACE_XL })
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CARD_RADIUS)
          } else if (this.scanView.scanned) {
            ForEach(this.scanView.found, (device: DeviceInfo) => {
              this.deviceRow(device)
            }, (device: DeviceInfo) => device.id)
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({
          left: AppTheme.PAGE_PADDING,
          right: AppTheme.PAGE_PADDING,
          top: AppTheme.SPACE_SM,
          bottom: AppTheme.SPACE_XL
        })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
  }
}
