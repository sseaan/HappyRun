import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppNav, AppRoutes } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { MockConfig } from '../domain/mock-config';
import { SettingVM } from '../viewmodels/SettingVM';
import { DeviceLinkMode, DeviceService } from '../services/device-service';

/**
 * 更多设置（控制页右上角进入）：设备名称、演示测试、本地数据。
 * 个性设置页只保留萃取参数。
 */
@Component
export struct MoreSettingsPage {
  @StorageProp('deviceListDeviceName') deviceName: string = MockConfig.DEVICE_NAME;
  @StorageProp('deviceLinkMode') linkMode: number = DeviceLinkMode.MOCK;
  @State private switching: boolean = false;

  private isRealLink(): boolean {
    return this.linkMode === DeviceLinkMode.BLE;
  }

  /** 切换演示 / 真实蓝牙：真实模式需系统蓝牙可用且授权成功。 */
  private async toggleLink(enable: boolean): Promise<void> {
    if (this.switching) {
      return;
    }
    this.switching = true;
    try {
      if (!enable) {
        await DeviceService.disconnect();
        await DeviceService.setMode(DeviceLinkMode.MOCK);
        AppStorage.setOrCreate('deviceLinkMode', DeviceLinkMode.MOCK);
        this.toast($r('app.string.linkModeSwitched'));
        return;
      }
      if (!canIUse('SystemCapability.Communication.Bluetooth.Core') || !DeviceService.isBleSupported()) {
        AppStorage.setOrCreate('deviceLinkMode', DeviceLinkMode.MOCK);
        this.toast($r('app.string.bleUnavailable'));
        return;
      }
      const granted: boolean = await DeviceService.ensurePermission();
      if (!granted) {
        AppStorage.setOrCreate('deviceLinkMode', DeviceLinkMode.MOCK);
        this.toast($r('app.string.blePermissionDenied'));
        return;
      }
      await DeviceService.disconnect();
      await DeviceService.setMode(DeviceLinkMode.BLE);
      AppStorage.setOrCreate('deviceLinkMode', DeviceLinkMode.BLE);
      this.toast($r('app.string.linkModeSwitched'));
    } finally {
      this.switching = false;
    }
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private confirmClear(): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.clearLocalSettingsTip'),
      message: $r('app.string.clearLocalSettingsDetail'),
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.cancelTitle'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.clearTitle'),
        fontColor: AppTheme.ERROR,
        action: () => {
          this.runClear();
        }
      }
    });
  }

  private async runClear(): Promise<void> {
    await SettingVM.clearAll();
    this.toast($r('app.string.clearedLocalSettings'));
    AppNav.toRoot();
  }

  @Builder
  infoRow(label: Resource, value: string) {
    Row({ space: AppTheme.SPACE_MD }) {
      Text(label)
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .layoutWeight(1)
      Text(value)
        .fontSize(AppTheme.FONT_CAPTION)
        .fontColor(AppTheme.TEXT_PRIMARY)
    }
    .width('100%')
    .height(AppTheme.MIN_TOUCH)
    .accessibilityText(label)
  }

  @Builder
  linkRow(label: Resource, action: () => void) {
    Row({ space: AppTheme.SPACE_MD }) {
      Text(label)
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(AppTheme.ICON_SM)
        .fontColor([AppTheme.TEXT_TERTIARY])
    }
    .width('100%')
    .height(AppTheme.MIN_TOUCH)
    .accessibilityText(label)
    .onClick(() => {
      action();
    })
  }

  build() {
    HdsNavDestination() {
      Scroll() {
        Column({ space: AppTheme.SPACE_MD }) {
          Column({ space: AppTheme.SPACE_XS }) {
            Text($r('app.string.linkModeSectionTitle'))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(AppTheme.TEXT_TERTIARY)
              .width('100%')
            Row({ space: AppTheme.SPACE_MD }) {
              Column({ space: 2 }) {
                Text(this.isRealLink() ? $r('app.string.linkModeBle') : $r('app.string.linkModeMock'))
                  .fontSize(AppTheme.FONT_BODY)
                  .fontColor(AppTheme.TEXT_PRIMARY)
                Text(this.isRealLink() ? $r('app.string.linkModeBleHint') : $r('app.string.linkModeMockHint'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                  .maxLines(2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: this.isRealLink() })
                .selectedColor(AppTheme.ACCENT)
                .onChange((value: boolean) => {
                  this.toggleLink(value).catch(() => {
                  });
                })
            }
            .width('100%')
            .height(AppTheme.MIN_TOUCH)
          }
          .width('100%')
          .padding(AppTheme.CARD_PADDING)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)
          .alignItems(HorizontalAlign.Start)

          Column({ space: AppTheme.SPACE_XS }) {
            Text($r('app.string.deviceInfoSectionTitle'))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(AppTheme.TEXT_TERTIARY)
              .width('100%')
            this.infoRow($r('app.string.deviceNameLabel'), this.deviceName)
            Divider().color(AppTheme.DIVIDER)
            this.infoRow($r('app.string.firmwareVersion'), MockConfig.FIRMWARE_VERSION)
            Divider().color(AppTheme.DIVIDER)
            this.infoRow($r('app.string.hardwareModel'), MockConfig.HARDWARE_MODEL)
          }
          .width('100%')
          .padding(AppTheme.SPACE_MD)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)
          .alignItems(HorizontalAlign.Start)

          Column() {
            this.linkRow($r('app.string.demoTestsTitle'), () => {
              AppNav.push(AppRoutes.DEMO_TESTS);
            })
          }
          .width('100%')
          .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)

          Column({ space: AppTheme.SPACE_SM }) {
            Text($r('app.string.localDataSectionTitle'))
              .fontSize(AppTheme.FONT_TITLE)
              .fontWeight(AppTheme.WEIGHT_MEDIUM)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .width('100%')
            Row({ space: AppTheme.SPACE_SM }) {
              Column({ space: 2 }) {
                Text($r('app.string.clearLocalSettings'))
                  .fontSize(AppTheme.FONT_BODY)
                  .fontColor(AppTheme.ERROR)
                Text($r('app.string.clearLocalSettingsDetail'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(AppTheme.TEXT_TERTIARY)
                  .maxLines(2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(AppTheme.ICON_SM)
                .fontColor([AppTheme.TEXT_TERTIARY])
            }
            .width('100%')
            .padding({ top: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
            .onClick(() => {
              this.confirmClear();
            })
          }
          .width('100%')
          .padding(AppTheme.CARD_PADDING)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)
          .alignItems(HorizontalAlign.Start)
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
    }
    .titleBar(immersiveTitleBar($r('app.string.moreSettingsTitle')))
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .backgroundColor(AppTheme.BG)
  }
}
