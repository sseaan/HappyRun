import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppNav } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { SettingVM } from '../viewmodels/SettingVM';
import { ShellTab, ShellVM } from '../viewmodels/ShellVM';

/**
 * 更多设置：设备名称 / 固件 / 型号（全部来自设备回包）、清除本地设置。
 * 个性设置页只保留萃取参数。
 */
@Component
export struct MoreSettingsPage {
  @StorageProp('deviceListDeviceName') deviceName: string = '';
  @StorageProp('deviceFirmware') firmware: string = '';
  @StorageProp('deviceModel') model: string = '';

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
    ShellVM.select(ShellTab.DEVICES);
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

  build() {
    HdsNavDestination() {
      Scroll() {
        Column({ space: AppTheme.SPACE_MD }) {
          Column({ space: AppTheme.SPACE_XS }) {
            Text($r('app.string.deviceInfoSectionTitle'))
              .fontSize(AppTheme.FONT_TINY)
              .fontColor(AppTheme.TEXT_TERTIARY)
              .width('100%')
            this.infoRow($r('app.string.deviceNameLabel'), this.deviceName)
            Divider().color(AppTheme.DIVIDER)
            this.infoRow($r('app.string.firmwareVersion'), this.firmware)
            Divider().color(AppTheme.DIVIDER)
            this.infoRow($r('app.string.hardwareModel'), this.model)
          }
          .width('100%')
          .padding(AppTheme.SPACE_MD)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)
          .alignItems(HorizontalAlign.Start)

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
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
  }
}
