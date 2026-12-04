import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppNav } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { MockDeviceInfo } from '../services/mock-device';
import { DeviceListVM } from '../viewmodels/DeviceListVM';
import { DeviceService } from '../services/device-service';
import { FloatingActionBar, ActionBarKind } from '../components/FloatingActionBar';

/**
 * 搜索设备页（设备列表页的“加号”进入）。
 *
 * 列表页不再直接扫描：这里提供搜索按钮、扫描进度与结果，点结果即添加到“我的设备”。
 */
@Component
export struct DeviceSearchPage {
  @State private scanning: boolean = false;
  @State private scanned: boolean = false;
  @State private found: MockDeviceInfo[] = [];

  private async onScan(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    this.found = await DeviceListVM.searchDevices();
    this.scanned = true;
    this.scanning = false;
  }

  private onAdd(device: MockDeviceInfo): void {
    DeviceListVM.addDevice(device);
    try {
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.deviceAdded') });
    } catch (error) {
      // Toast 属于可选反馈。
    }
    AppNav.back();
  }

  @Builder
  deviceRow(device: MockDeviceInfo) {
    Row({ space: AppTheme.SPACE_MD }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.cup_fill'))
          .fontSize(AppTheme.DEVICE_THUMB_ICON)
          .fontColor([AppTheme.ACCENT])
      }
      .width(AppTheme.DEVICE_THUMB_SIZE)
      .height(AppTheme.DEVICE_THUMB_SIZE)
      .borderRadius(AppTheme.ROW_RADIUS)
      .backgroundColor(AppTheme.ACCENT_SOFT)

      Column({ space: AppTheme.SPACE_XS }) {
        Text(device.name)
          .fontSize(AppTheme.FONT_TITLE)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        if (device.battery >= 0) {
          Row({ space: AppTheme.SPACE_XS }) {
            SymbolGlyph($r('sys.symbol.battery'))
              .fontSize(AppTheme.ICON_SM)
              .fontColor([AppTheme.TEXT_SECONDARY])
            Text(Math.round(device.battery).toString())
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
            Text($r('app.string.percentUnit'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
          }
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
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Bottom }) {
        Scroll() {
          Column({ space: AppTheme.SPACE_MD }) {
            Text($r('app.string.selectDeviceHint'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
              .width('100%')

            if (DeviceService.isReal()) {
              Text($r('app.string.bleScanHint'))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_TERTIARY)
                .width('100%')
            }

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
              }
              .width('100%')
              .padding({ top: AppTheme.SPACE_XL, bottom: AppTheme.SPACE_XL })
              .backgroundColor(AppTheme.CARD_BG)
              .borderRadius(AppTheme.CARD_RADIUS)
            } else {
              ForEach(this.found, (device: MockDeviceInfo) => {
                this.deviceRow(device)
              }, (device: MockDeviceInfo) => device.id)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({
            left: AppTheme.PAGE_PADDING,
            right: AppTheme.PAGE_PADDING,
            top: AppTheme.TITLE_BAR_CONTENT_INSET,
            bottom: AppTheme.CONTENT_BOTTOM_INSET
          })
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.TopStart)
        .backgroundColor(AppTheme.BG)

        FloatingActionBar({
          label: this.scanning ? $r('app.string.scaning') : $r('app.string.reScan'),
          icon: $r('sys.symbol.magnifyingglass'),
          kind: ActionBarKind.PRIMARY,
          isEnabled: !this.scanning,
          loading: this.scanning,
          onTap: () => {
            this.onScan();
          }
        })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.BG)
    }
    .titleBar(immersiveTitleBar($r('app.string.searchDeviceTitle')))
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .backgroundColor(AppTheme.BG)
  }
}
