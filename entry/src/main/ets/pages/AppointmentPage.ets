import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { modeText } from '../common/ModeText';
import { AppointmentVM } from '../viewmodels/AppointmentVM';
import { ModeButtons } from '../components/ModeButtons';

/**
 * 预约设置（控制页磁贴进入）。
 *
 * 简化规则（C）：保存时/分；设备已连接且空闲时，到点自动按所选模式开始一次，
 * 触发后自动关闭预约。修改即时生效（仅内存）。
 */
@Component
export struct AppointmentPage {
  @StorageProp('appointmentEnabled') enabledState: boolean = false;
  @StorageProp('appointmentTime') timeText: string = '08:00';
  @StorageProp('appointmentMode') mode: number = 0;

  private pad(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  private selectedDate(): Date {
    const parts: string[] = this.timeText.split(':');
    const date: Date = new Date();
    const hour: number = parts.length > 0 ? Number(parts[0]) : 8;
    const minute: number = parts.length > 1 ? Number(parts[1]) : 0;
    date.setHours(hour, minute, 0, 0);
    return date;
  }

  private onTimeChange(hour: number, minute: number): void {
    AppointmentVM.setTime(`${this.pad(hour)}:${this.pad(minute)}`);
  }

  build() {
    HdsNavDestination() {
      Scroll() {
        Column({ space: AppTheme.SPACE_MD }) {
          Text($r('app.string.appointmentHint'))
            .fontSize(AppTheme.FONT_CAPTION)
            .fontColor(AppTheme.TEXT_TERTIARY)
            .width('100%')

          // 启用开关
          Row({ space: AppTheme.SPACE_SM }) {
            Text($r('app.string.appointmentEnable'))
              .fontSize(AppTheme.FONT_BODY)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.enabledState })
              .selectedColor(AppTheme.ACCENT)
              .onChange((value: boolean) => {
                AppointmentVM.setEnabled(value);
              })
          }
          .width('100%')
          .height(AppTheme.SETTING_ROW_HEIGHT)
          .padding({ left: AppTheme.CARD_PADDING, right: AppTheme.CARD_PADDING })
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)

          // 时间
          Column({ space: AppTheme.SPACE_SM }) {
            Text($r('app.string.appointmentTime'))
              .fontSize(AppTheme.FONT_TITLE)
              .fontWeight(AppTheme.WEIGHT_MEDIUM)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .width('100%')
            TimePicker({ selected: this.selectedDate() })
              .useMilitaryTime(true)
              .width('100%')
              .height(AppTheme.PICKER_HEIGHT)
              .enabled(this.enabledState)
              .onChange((value: TimePickerResult) => {
                this.onTimeChange(value.hour, value.minute);
              })
          }
          .width('100%')
          .padding(AppTheme.CARD_PADDING)
          .backgroundColor(AppTheme.CARD_BG)
          .borderRadius(AppTheme.CARD_RADIUS)
          .alignItems(HorizontalAlign.Start)

          // 模式
          Column({ space: AppTheme.SPACE_SM }) {
            Text($r('app.string.appointmentMode'))
              .fontSize(AppTheme.FONT_TITLE)
              .fontWeight(AppTheme.WEIGHT_MEDIUM)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .width('100%')
            ModeButtons({
              selected: this.mode,
              isEnabled: this.enabledState,
              working: false,
              onSelect: (mode: number) => {
                AppointmentVM.setMode(mode);
              }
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
    .titleBar(immersiveTitleBar($r('app.string.appointmentTitle')))
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
  }
}
