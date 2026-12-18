import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar } from '../common/HdsTitleBar';
import { modeText } from '../common/ModeText';
import { AppointmentStatus, AppointmentVM } from '../viewmodels/AppointmentVM';
import { ModeButtons } from '../components/ModeButtons';
import { FloatingActionBar, ActionBarKind } from '../components/FloatingActionBar';

/**
 * 预约设置（控制页磁贴进入）。
 *
 * 编辑与已确认任务严格分离：开启开关只进入编辑态（待确认），
 * 必须显式点击「确认预约」后才创建绑定当前设备的一次性任务；
 * 失败/过期会明确展示状态，可重新预约。
 */
@Component
export struct AppointmentPage {
  @StorageProp('appointmentEnabled') enabledState: boolean = false;
  @StorageProp('appointmentTime') timeText: string = '08:00';
  @StorageProp('appointmentMode') mode: number = 0;
  @StorageProp('appointmentStatus') status: number = AppointmentStatus.NONE;
  @StorageProp('appointmentEditing') editingState: boolean = false;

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

  private isEditing(): boolean {
    return this.editingState || this.status === AppointmentStatus.EDITING;
  }

  private isScheduled(): boolean {
    return this.enabledState;
  }

  private switchOn(): boolean {
    return this.enabledState || this.isEditing();
  }

  private statusTitle(): Resource {
    if (this.status === AppointmentStatus.FAILED) {
      return $r('app.string.appointmentStatusFailed');
    }
    if (this.status === AppointmentStatus.EXPIRED) {
      return $r('app.string.appointmentStatusExpired');
    }
    if (this.status === AppointmentStatus.EXECUTED) {
      return $r('app.string.appointmentStatusExecuted');
    }
    if (this.status === AppointmentStatus.SCHEDULED) {
      return $r('app.string.appointmentScheduled');
    }
    return $r('app.string.appointmentStatusEditing');
  }

  private statusHint(): Resource {
    if (this.status === AppointmentStatus.FAILED) {
      return $r('app.string.appointmentFailedHint');
    }
    if (this.status === AppointmentStatus.EXPIRED) {
      return $r('app.string.appointmentExpiredHint');
    }
    if (this.status === AppointmentStatus.EXECUTED) {
      return $r('app.string.appointmentExecutedHint');
    }
    if (this.status === AppointmentStatus.SCHEDULED) {
      return $r('app.string.appointmentScheduledHint');
    }
    return $r('app.string.appointmentEditingHint');
  }

  private statusColor(): ResourceColor {
    if (this.status === AppointmentStatus.FAILED || this.status === AppointmentStatus.EXPIRED) {
      return AppTheme.ERROR;
    }
    if (this.status === AppointmentStatus.EXECUTED) {
      return AppTheme.SUCCESS;
    }
    if (this.status === AppointmentStatus.SCHEDULED) {
      return AppTheme.ACCENT;
    }
    return AppTheme.WARNING;
  }

  private statusBackground(): ResourceColor {
    if (this.status === AppointmentStatus.FAILED || this.status === AppointmentStatus.EXPIRED) {
      return AppTheme.ERROR_SOFT;
    }
    if (this.status === AppointmentStatus.EDITING) {
      return AppTheme.WARNING_SOFT;
    }
    return AppTheme.ACCENT_SOFT;
  }

  private statusIcon(): Resource {
    if (this.status === AppointmentStatus.FAILED || this.status === AppointmentStatus.EXPIRED) {
      return $r('sys.symbol.exclamationmark_triangle_fill');
    }
    if (this.status === AppointmentStatus.EXECUTED) {
      return $r('sys.symbol.checkmark');
    }
    return $r('sys.symbol.clock');
  }

  private hasPrimaryAction(): boolean {
    return this.isEditing() || this.isScheduled() || this.status === AppointmentStatus.FAILED ||
      this.status === AppointmentStatus.EXPIRED || this.status === AppointmentStatus.EXECUTED;
  }

  private actionLabel(): Resource {
    if (this.isEditing()) {
      return $r('app.string.appointmentConfirm');
    }
    if (this.isScheduled()) {
      return $r('app.string.appointmentEdit');
    }
    return $r('app.string.appointmentRetry');
  }

  private actionIcon(): Resource {
    if (this.isEditing()) {
      return $r('sys.symbol.checkmark');
    }
    if (this.isScheduled()) {
      return $r('sys.symbol.clock');
    }
    return $r('sys.symbol.arrow_counterclockwise');
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private onConfirm(): void {
    const ok: boolean = AppointmentVM.confirm();
    this.toast(ok ? $r('app.string.appointmentConfirmed') : $r('app.string.appointmentConfirmFailed'));
  }

  private onPrimaryAction(): void {
    if (this.isEditing()) {
      this.onConfirm();
      return;
    }
    if (this.isScheduled()) {
      // 进入编辑只生成草稿，不会提前创建或触发任务。
      AppointmentVM.setEnabled(true);
      return;
    }
    if (this.status === AppointmentStatus.FAILED || this.status === AppointmentStatus.EXPIRED ||
      this.status === AppointmentStatus.EXECUTED) {
      AppointmentVM.setEnabled(true);
    }
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Bottom }) {
        Scroll() {
          Column({ space: AppTheme.SPACE_MD }) {
            Text($r('app.string.appointmentHint'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
              .width('100%')

            // 状态卡：待确认 / 已预约 / 已执行 / 已过期 / 预约失败
            if (this.status !== AppointmentStatus.NONE) {
              Column({ space: AppTheme.SPACE_XS }) {
                Row({ space: AppTheme.SPACE_SM }) {
                  SymbolGlyph(this.statusIcon())
                    .fontSize(AppTheme.ICON_MD)
                    .fontColor([this.statusColor()])
                  Column({ space: AppTheme.SPACE_XS }) {
                    Row({ space: AppTheme.SPACE_XS }) {
                      Text(this.statusTitle())
                        .fontSize(AppTheme.FONT_TITLE)
                        .fontWeight(AppTheme.WEIGHT_MEDIUM)
                        .fontColor(this.statusColor())
                      if (this.status === AppointmentStatus.SCHEDULED || this.status === AppointmentStatus.EDITING ||
                        this.status === AppointmentStatus.FAILED || this.status === AppointmentStatus.EXPIRED) {
                        Text(this.timeText)
                          .fontSize(AppTheme.FONT_TITLE)
                          .fontWeight(AppTheme.WEIGHT_MEDIUM)
                          .fontColor(AppTheme.TEXT_PRIMARY)
                        Text('·')
                          .fontSize(AppTheme.FONT_CAPTION)
                          .fontColor(AppTheme.TEXT_TERTIARY)
                        Text(modeText(this.mode))
                          .fontSize(AppTheme.FONT_CAPTION)
                          .fontColor(AppTheme.TEXT_SECONDARY)
                      }
                    }
                    .alignItems(VerticalAlign.Center)

                    Text(this.statusHint())
                      .fontSize(AppTheme.FONT_CAPTION)
                      .fontColor(AppTheme.TEXT_SECONDARY)
                      .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .accessibilityText(this.statusTitle())
              }
              .width('100%')
              .padding(AppTheme.CARD_PADDING)
              .backgroundColor(this.statusBackground())
              .borderRadius(AppTheme.CARD_RADIUS)
              .alignItems(HorizontalAlign.Start)
            }

            // 启用开关：开启仅进入待确认编辑态，关闭即取消当前预约/草稿
            Row({ space: AppTheme.SPACE_SM }) {
              Text($r('app.string.appointmentEnable'))
                .fontSize(AppTheme.FONT_BODY)
                .fontColor(AppTheme.TEXT_PRIMARY)
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.switchOn() })
                .selectedColor(AppTheme.ACCENT)
                .onChange((value: boolean) => {
                  if (value === this.switchOn()) {
                    return;
                  }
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
                .enabled(this.isEditing())
                .onChange((value: TimePickerResult) => {
                  this.onTimeChange(value.hour, value.minute);
                })
            }
            .width('100%')
            .padding(AppTheme.CARD_PADDING)
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CARD_RADIUS)
            .alignItems(HorizontalAlign.Start)
            .opacity(this.isEditing() ? 1 : 0.6)

            // 模式
            Column({ space: AppTheme.SPACE_SM }) {
              Text($r('app.string.appointmentMode'))
                .fontSize(AppTheme.FONT_TITLE)
                .fontWeight(AppTheme.WEIGHT_MEDIUM)
                .fontColor(AppTheme.TEXT_PRIMARY)
                .width('100%')
              ModeButtons({
                selected: this.mode,
                isEnabled: this.isEditing(),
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
            .opacity(this.isEditing() ? 1 : 0.6)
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

        if (this.hasPrimaryAction()) {
          FloatingActionBar({
            label: this.actionLabel(),
            icon: this.actionIcon(),
            kind: ActionBarKind.PRIMARY,
            isEnabled: true,
            loading: false,
            onTap: () => {
              this.onPrimaryAction();
            }
          })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.BG)
    }
    .titleBar(immersiveTitleBar($r('app.string.appointmentTitle')))
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
  }
}
