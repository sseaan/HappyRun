import { AppNav, AppRoutes } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { MockConfig } from '../domain/mock-config';
import { PendingAction, RunPhase, WorkMode, isWorkingState } from '../domain/device-state';
import { TemperatureUnit, displayTemperature } from '../domain/device-params';
import { deviceStateText, isCompleteState } from '../common/DeviceStateText';
import { workErrorText } from '../common/WorkErrorText';
import { modeText } from '../common/ModeText';
import { formatMmSs } from '../common/TimeFormat';
import { ControlVM } from '../viewmodels/ControlVM';
import { DeviceListVM } from '../viewmodels/DeviceListVM';
import { TemperatureGauge } from '../components/TemperatureGauge';
import { BatteryRing } from '../components/BatteryRing';
import { ModeButtons } from '../components/ModeButtons';
import { ControlTile } from '../components/ControlTile';
import { FloatingActionBar, ActionBarKind } from '../components/FloatingActionBar';
import { DeviceLinkMode } from '../services/device-service';

/**
 * 控制首页（按截图逻辑、用原生布局重排）。
 *
 * - 温度只读：环 + 当前温度 + 状态胶囊；预设温度与剩余时间放在卡片下方一行；
 * - 单位切换是卡片右下角的小胶囊，不压圆环；
 * - 紧急停止用统一悬浮操作栏（工作中为危险态），未连接时给“重新连接”；
 * - 磁贴入口：个性设置、健康管理（杯数统计）。
 */
@Component
export struct ControlPage {
  @StorageProp('deviceListDeviceName') deviceName: string = '';
  @StorageProp('deviceListConnected') connected: boolean = false;
  @StorageProp('deviceListBattery') battery: number = 0;
  @StorageProp('deviceListCharging') charging: boolean = false;
  @StorageProp('deviceListPending') pending: number = PendingAction.NONE;
  @StorageProp('paramsPresetTempF') presetF: number = 0;
  @StorageProp('paramsUnit') unit: number = TemperatureUnit.CELSIUS;
  @StorageProp('controlSelectedMode') selectedMode: number = WorkMode.HOT_EXTRACTION;
  @StorageProp('controlDeviceState') deviceState: number = 0;
  @StorageProp('controlCountdown') countdown: number = 0;
  @StorageProp('controlCurrentTempF') currentF: number = 0;
  @StorageProp('controlPhase') phase: number = RunPhase.NONE;
  @StorageProp('controlErrorCode') errorCode: number = 0;
  @StorageProp('deviceLinkMode') linkMode: number = DeviceLinkMode.MOCK;
  @StorageProp('appointmentEnabled') appointmentEnabled: boolean = false;
  @StorageProp('appointmentTime') appointmentTime: string = '08:00';
  @StorageProp('appointmentMode') appointmentMode: number = WorkMode.HOT_EXTRACTION;

  private isWorking(): boolean {
    return isWorkingState(this.deviceState);
  }

  private statusText(): Resource {
    if (!this.connected) {
      return $r('app.string.unconnected');
    }
    return deviceStateText(this.deviceState);
  }

  private phaseText(): Resource {
    if (this.phase === RunPhase.PRE_SOAK) {
      return $r('app.string.phasePreSoak');
    }
    if (this.phase === RunPhase.STANDSTILL) {
      return $r('app.string.phaseStandstill');
    }
    if (this.phase === RunPhase.EXTRACTION) {
      return $r('app.string.phaseExtraction');
    }
    return $r('app.string.phaseHeating');
  }

  private unitLabel(): Resource {
    return this.unit === TemperatureUnit.CELSIUS
      ? $r('app.string.unitCelsius')
      : $r('app.string.unitFahrenheit');
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private modeTip(mode: number): Resource {
    if (mode === WorkMode.HOT_WATER) {
      return $r('app.string.heatingTip');
    }
    if (mode === WorkMode.EXTRACTION) {
      return $r('app.string.onlyExtractionTip');
    }
    return $r('app.string.heatingExtractionTip');
  }

  private onModeSelect(mode: number): void {
    if (!this.connected) {
      return;
    }
    if (this.isWorking()) {
      if (mode === this.selectedMode) {
        this.confirmStop();
      } else {
        this.toast($r('app.string.deviceIsWorkTip'));
      }
      return;
    }
    this.confirmStart(mode);
  }

  private confirmStart(mode: number): void {
    this.getUIContext().showAlertDialog({
      title: this.modeTip(mode),
      message: this.deviceName,
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.cancelTitle'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.startTitle'),
        fontColor: AppTheme.ACCENT,
        action: () => {
          this.afterStartConfirmed(mode);
        }
      }
    });
  }

  private afterStartConfirmed(mode: number): void {
    const lowBattery: boolean = Math.round(this.battery) < MockConfig.LOW_BATTERY_PERCENT &&
      (mode === WorkMode.HOT_WATER || mode === WorkMode.HOT_EXTRACTION);
    if (!lowBattery) {
      ControlVM.startRun(mode);
      return;
    }
    this.getUIContext().showAlertDialog({
      title: $r('app.string.lowBatteryHeatingWarning'),
      message: this.deviceName,
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.cancelTitle'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.startTitle'),
        fontColor: AppTheme.ACCENT,
        action: () => {
          ControlVM.startRun(mode);
        }
      }
    });
  }

  private confirmStop(): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.deviceWorkStopTip'),
      message: this.deviceName,
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.cancelTitle'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.stopTitle'),
        fontColor: AppTheme.ERROR,
        action: () => {
          ControlVM.stopRun();
        }
      }
    });
  }

  private confirmDisconnect(): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.whetherDisconnect'),
      message: this.deviceName,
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
    if (ok) {
      DeviceListVM.leaveControl();
    } else {
      this.toast($r('app.string.deviceDisconnectFailure'));
    }
  }

  private onStatusTap(): void {
    if (this.pending !== PendingAction.NONE) {
      return;
    }
    if (this.connected) {
      this.confirmDisconnect();
    } else {
      AppNav.push(AppRoutes.RECONNECT);
    }
  }

  @Builder
  connectionPill() {
    Text(this.connected ? $r('app.string.connected') : $r('app.string.unconnected'))
      .fontSize(AppTheme.FONT_CAPTION)
      .fontColor(this.connected ? AppTheme.ON_ACCENT : AppTheme.TEXT_SECONDARY)
      .backgroundColor(this.connected ? AppTheme.ACCENT : AppTheme.GAUGE_TRACK)
      .borderRadius(AppTheme.ROW_RADIUS)
      .padding({
        left: AppTheme.SPACE_MD,
        right: AppTheme.SPACE_MD,
        top: AppTheme.SPACE_XS,
        bottom: AppTheme.SPACE_XS
      })
      .accessibilityText(this.connected ? $r('app.string.whetherDisconnect') : $r('app.string.reconnectTitle'))
      .onClick(() => {
        this.onStatusTap();
      })
  }

  /** 演示模式标识：模拟数据必须一眼可辨（验收要点 9）。 */
  @Builder
  simulationChip() {
    Text($r('app.string.simulationDataTag'))
      .fontSize(AppTheme.FONT_TINY)
      .fontColor(AppTheme.ACCENT)
      .padding({
        left: AppTheme.SPACE_XS,
        right: AppTheme.SPACE_XS,
        top: 2,
        bottom: 2
      })
      .borderRadius(AppTheme.SPACE_XS)
      .backgroundColor(AppTheme.ACCENT_SOFT)
      .accessibilityText($r('app.string.simulationDataTag'))
  }

  @Builder
  unitPill() {
    Row({ space: 1 }) {
      Text($r('app.string.unitFahrenheit'))
        .fontSize(this.unit === TemperatureUnit.FAHRENHEIT ? AppTheme.FONT_CAPTION : AppTheme.FONT_TINY)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(this.unit === TemperatureUnit.FAHRENHEIT ? AppTheme.ACCENT : AppTheme.TEXT_TERTIARY)
      Text('/')
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
      Text($r('app.string.unitCelsius'))
        .fontSize(this.unit === TemperatureUnit.CELSIUS ? AppTheme.FONT_CAPTION : AppTheme.FONT_TINY)
        .fontWeight(AppTheme.WEIGHT_MEDIUM)
        .fontColor(this.unit === TemperatureUnit.CELSIUS ? AppTheme.ACCENT : AppTheme.TEXT_TERTIARY)
    }
    .padding({
      left: AppTheme.SPACE_MD,
      right: AppTheme.SPACE_MD,
      top: AppTheme.SPACE_XS,
      bottom: AppTheme.SPACE_XS
    })
    .borderRadius(AppTheme.ROW_RADIUS)
    .backgroundColor(AppTheme.GAUGE_TRACK)
    .accessibilityText($r('app.string.temperatureUnitSectionTitle'))
    .onClick(() => {
      ControlVM.toggleUnit();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column({ space: AppTheme.SPACE_MD }) {
        // 状态行（直接放在页面背景上）
        Row({ space: AppTheme.SPACE_SM }) {
          this.connectionPill()
          if (this.linkMode !== DeviceLinkMode.BLE) {
            this.simulationChip()
          }
          Blank()
          BatteryRing({
            battery: Math.round(this.battery),
            charging: this.charging,
            connected: this.connected
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 设备错误码提示（A：PcmWorkErrorCode 1–5，仅真实设备会给出非 0 值）
        if (workErrorText(this.errorCode) !== null) {
          Row({ space: AppTheme.SPACE_SM }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
              .fontSize(AppTheme.ICON_SM)
              .fontColor([AppTheme.ERROR])
            Text(workErrorText(this.errorCode))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.ERROR)
              .layoutWeight(1)
          }
          .width('100%')
          .padding(AppTheme.SPACE_MD)
          .backgroundColor(AppTheme.ERROR_SOFT)
          .borderRadius(AppTheme.ROW_RADIUS)
          .alignItems(VerticalAlign.Center)
        }

        // 缺口温度环（无卡片背景，水平居中）
        Row() {
          TemperatureGauge({
            currentF: this.currentF,
            presetF: this.presetF,
            unit: this.unit,
            statusText: this.statusText(),
            statusSuccess: isCompleteState(this.deviceState),
            showPhase: this.isWorking(),
            phaseText: this.phaseText(),
            isConnected: this.connected
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)

        Row({ space: AppTheme.SPACE_SM }) {
          Column({ space: 0 }) {
            Text($r('app.string.presetTemperatureCaption'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
            Row({ space: AppTheme.SPACE_XS }) {
              Text(displayTemperature(this.presetF, this.unit).toString())
                .fontSize(AppTheme.FONT_DISPLAY)
                .fontWeight(AppTheme.WEIGHT_BOLD)
                .fontColor(AppTheme.TEXT_PRIMARY)
              Text(this.unitLabel())
                .fontSize(AppTheme.FONT_CAPTION)
                .fontColor(AppTheme.TEXT_TERTIARY)
                .padding({ bottom: AppTheme.SPACE_XS })
            }
            .alignItems(VerticalAlign.Bottom)
          }
          .alignItems(HorizontalAlign.Start)

          Blank()

          if (this.countdown > 0) {
            Column({ space: 0 }) {
              Text($r('app.string.countdownRemaining'))
                .fontSize(AppTheme.FONT_CAPTION)
                .fontColor(AppTheme.TEXT_TERTIARY)
              Text(formatMmSs(this.countdown))
                .fontSize(AppTheme.FONT_DISPLAY)
                .fontWeight(AppTheme.WEIGHT_MEDIUM)
                .fontColor(this.isWorking() ? AppTheme.ACCENT : AppTheme.TEXT_TERTIARY)
            }
            .alignItems(HorizontalAlign.End)
          }

          this.unitPill()
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)

        ModeButtons({
          selected: this.selectedMode,
          isEnabled: this.connected,
          working: this.isWorking(),
          onSelect: (mode: number) => {
            this.onModeSelect(mode);
          }
        })

        Row({ space: AppTheme.SPACE_SM }) {
          Column() {
            ControlTile({
              label: $r('app.string.personSetting'),
              icon: $r('sys.symbol.gearshape'),
              onTap: () => {
                AppNav.push(AppRoutes.SETTING);
              }
            })
          }
          .layoutWeight(1)

          Column() {
            ControlTile({
              label: $r('app.string.appointmentTitle'),
              icon: $r('sys.symbol.clock'),
              onTap: () => {
                AppNav.push(AppRoutes.APPOINTMENT);
              }
            })
          }
          .layoutWeight(1)
        }
        .width('100%')

        Row({ space: AppTheme.SPACE_SM }) {
          Column() {
            ControlTile({
              label: $r('app.string.healthTitle'),
              icon: $r('sys.symbol.heart_fill'),
              onTap: () => {
                AppNav.push(AppRoutes.CUP_STATS);
              }
            })
          }
          .layoutWeight(1)

          Column() {
            ControlTile({
              label: $r('app.string.moreSettingsTitle'),
              icon: $r('sys.symbol.wrench_and_screwdriver'),
              onTap: () => {
                AppNav.push(AppRoutes.MORE_SETTINGS);
              }
            })
          }
          .layoutWeight(1)
        }
        .width('100%')

        if (this.appointmentEnabled) {
          Row({ space: AppTheme.SPACE_XS }) {
            Text($r('app.string.appointmentScheduled'))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
            Text(this.appointmentTime)
              .fontSize(AppTheme.FONT_CAPTION)
              .fontWeight(AppTheme.WEIGHT_MEDIUM)
              .fontColor(AppTheme.ACCENT)
            Text('·')
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_TERTIARY)
            Text(modeText(this.appointmentMode))
              .fontSize(AppTheme.FONT_CAPTION)
              .fontColor(AppTheme.TEXT_SECONDARY)
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: AppTheme.SPACE_XS })
          .accessibilityText($r('app.string.appointmentScheduled'))
        }

        Blank()
      }
      .width('100%')
      .height('100%')
      .padding({
        left: AppTheme.PAGE_PADDING,
        right: AppTheme.PAGE_PADDING,
        top: AppTheme.TITLE_BAR_CONTENT_INSET,
        bottom: AppTheme.CONTENT_BOTTOM_INSET
      })
      .alignItems(HorizontalAlign.Start)
      .backgroundColor(AppTheme.BG)

      if (this.isWorking()) {
        FloatingActionBar({
          label: $r('app.string.stopTip'),
          icon: $r('sys.symbol.xmark'),
          kind: ActionBarKind.DANGER,
          isEnabled: true,
          loading: false,
          onTap: () => {
            this.confirmStop();
          }
        })
      } else if (!this.connected) {
        FloatingActionBar({
          label: $r('app.string.reconnectTitle'),
          icon: $r('sys.symbol.bolt'),
          kind: ActionBarKind.PRIMARY,
          isEnabled: this.pending === PendingAction.NONE,
          loading: this.pending !== PendingAction.NONE,
          onTap: () => {
            DeviceListVM.prepareReconnect();
            AppNav.push(AppRoutes.RECONNECT);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
  }
}
