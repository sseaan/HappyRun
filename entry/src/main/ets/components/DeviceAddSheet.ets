import { AppTheme } from '../common/AppTheme';
import { DeviceInfo } from '../domain/device-info';
import { DeviceService, ScanStatus } from '../services/device-service';
import { DeviceListVM } from '../viewmodels/DeviceListVM';

/**
 * 添加设备（底部加号 / 设备页“添加设备”弹出的半模态卡片）。
 *
 * 与旧搜索页逻辑一致：不自动扫描，点击后进入搜索；结果点按即加入我的设备。
 */
@Component
export struct DeviceAddSheet {
  onClose: (added: boolean) => void = () => {};
  @State private scanning: boolean = false;
  @State private scanned: boolean = false;
  @State private found: DeviceInfo[] = [];
  @State private nearby: number = 0;

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private reportScanStatus(): void {
    const status: number = DeviceService.scanStatus();
    if (status === ScanStatus.PERMISSION_DENIED) {
      this.toast($r('app.string.blePermissionDenied'));
    } else if (status === ScanStatus.BLUETOOTH_OFF) {
      this.toast($r('app.string.bleUnavailable'));
    } else if (status === ScanStatus.NOT_SUPPORTED || status === ScanStatus.START_FAILED) {
      this.toast($r('app.string.bleScanFailed'));
    }
  }

  private async onScan(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    this.found = await DeviceListVM.searchDevices();
    this.nearby = this.found.length === 0 ? DeviceService.scanNearbyCount() : 0;
    this.scanned = true;
    this.scanning = false;
    this.reportScanStatus();
  }

  private onAdd(device: DeviceInfo): void {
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
        this.onClose(false);
      })

      Text($r('app.string.addMenuDevice'))
        .fontSize(AppTheme.FONT_HEADING)
        .fontWeight(AppTheme.WEIGHT_BOLD)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .layoutWeight(1)

      Text(this.scanning ? $r('app.string.scaning') : $r('app.string.reScan'))
        .fontSize(AppTheme.FONT_TITLE)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(this.scanning ? AppTheme.TEXT_TERTIARY : AppTheme.ACCENT)
        .height(AppTheme.MIN_TOUCH)
        .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
        .enabled(!this.scanning)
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

          if (this.scanning) {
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
          } else if (this.scanned && this.found.length === 0) {
            Column({ space: AppTheme.SPACE_SM }) {
              SymbolGlyph($r('sys.symbol.cup'))
                .fontSize(AppTheme.EMPTY_ART_ICON)
                .fontColor([AppTheme.TEXT_TERTIARY])
              Text($r('app.string.noDeviceSearched'))
                .fontSize(AppTheme.FONT_BODY)
                .fontColor(AppTheme.TEXT_SECONDARY)
              if (this.nearby > 0) {
                Text($r('app.string.bleNearbyUnsuitable', this.nearby))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                  .textAlign(TextAlign.Center)
              }
            }
            .width('100%')
            .padding({ top: AppTheme.SPACE_XL, bottom: AppTheme.SPACE_XL })
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CARD_RADIUS)
          } else if (this.scanned) {
            ForEach(this.found, (device: DeviceInfo) => {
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
