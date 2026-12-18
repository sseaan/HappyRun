import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppNav } from '../common/AppRoutes';
import { AppTheme } from '../common/AppTheme';
import { immersiveTitleBar, titleBarAction } from '../common/HdsTitleBar';
import { AppConfig } from '../domain/app-config';
import { PendingAction, isWorkingState } from '../domain/device-state';
import { RunCommand } from '../domain/run-control';
import {
  TemperatureUnit,
  displayTempMax,
  displayTempMin,
  flowLevel,
  isValidPresetTemperature,
  modelTemperature
} from '../domain/device-params';
import { AltitudePoint, altitudeReference } from '../domain/altitude-reference';
import { SettingVM, SaveResult, ResetResult } from '../viewmodels/SettingVM';
import { FloatingActionBar, ActionBarKind } from '../components/FloatingActionBar';

const FIELD_PRE_SOAK: number = 1;
const FIELD_STANDSTILL: number = 2;
const FIELD_EXTRACTION: number = 3;

/**
 * 个性设置（萃取参数）。
 *
 * 只放萃取相关参数：预设加热温度、流速、预浸泡 / 停顿 / 萃取时间，以及海拔参考表；
 * 设备信息与本地数据移到“更多设置”（控制页磁贴）。
 */
@Component
export struct SettingPage {
  @StorageProp('settingDraftTempF') draftTempF: number = 0;
  @StorageProp('settingDraftPreSoak') draftPreSoak: number = 0;
  @StorageProp('settingDraftStandstill') draftStandstill: number = 0;
  @StorageProp('settingDraftExtraction') draftExtraction: number = 0;
  @StorageProp('settingDraftFlow') draftFlow: number = AppConfig.FLOW_DEFAULT;
  @StorageProp('settingSaving') saving: boolean = false;
  @StorageProp('deviceListConnected') connected: boolean = false;
  @StorageProp('controlDeviceState') deviceState: number = 0;
  @StorageProp('controlCommand') command: number = RunCommand.NONE;
  @StorageProp('deviceListPending') pending: number = PendingAction.NONE;
  @StorageProp('paramsUnit') unit: number = TemperatureUnit.CELSIUS;
  @StorageProp('safeAreaBottomPx') safeAreaBottomPx: number = 0;

  private altitudes: AltitudePoint[] = altitudeReference();

  aboutToAppear(): void {
    SettingVM.begin();
  }

  private editable(): boolean {
    return this.connected && !isWorkingState(this.deviceState) &&
      this.command === RunCommand.NONE && !this.saving;
  }

  private toast(message: Resource): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      // Toast 属于可选反馈。
    }
  }

  private numberRange(min: number, max: number, step: number): string[] {
    const values: string[] = [];
    for (let value = min; value <= max; value += step) {
      values.push(value.toString());
    }
    return values;
  }

  /** 仅列出能换算回合法华氏预设值的显示档位，避免摄氏度边界产生 205℉。 */
  private tempDisplays(): number[] {
    const min: number = displayTempMin(this.unit);
    const max: number = displayTempMax(this.unit);
    const displays: number[] = [];
    for (let display = min; display <= max; display++) {
      if (isValidPresetTemperature(modelTemperature(display, this.unit))) {
        displays.push(display);
      }
    }
    return displays;
  }

  private tempRange(): string[] {
    const displays: number[] = this.tempDisplays();
    const values: string[] = [];
    for (let index = 0; index < displays.length; index++) {
      values.push(displays[index].toString());
    }
    return values;
  }

  private tempIndex(): number {
    const displays: number[] = this.tempDisplays();
    let bestIndex: number = 0;
    let bestDiff: number = -1;
    for (let index = 0; index < displays.length; index++) {
      const diff: number = Math.abs(modelTemperature(displays[index], this.unit) - this.draftTempF);
      if (bestDiff < 0 || diff < bestDiff) {
        bestDiff = diff;
        bestIndex = index;
      }
    }
    return bestIndex;
  }

  private onTempPicked(index: number): void {
    const displays: number[] = this.tempDisplays();
    if (!Number.isInteger(index) || index < 0 || index >= displays.length) {
      return;
    }
    const value: number = modelTemperature(displays[index], this.unit);
    if (!isValidPresetTemperature(value)) {
      return;
    }
    SettingVM.setDraftTempF(value);
  }

  private timeRange(field: number): string[] {
    if (field === FIELD_PRE_SOAK) {
      return this.numberRange(AppConfig.PRE_SOAK_MIN, AppConfig.PRE_SOAK_MAX, AppConfig.PRE_SOAK_STEP);
    }
    if (field === FIELD_STANDSTILL) {
      return this.numberRange(AppConfig.STANDSTILL_MIN, AppConfig.STANDSTILL_MAX, AppConfig.STANDSTILL_STEP);
    }
    return this.numberRange(AppConfig.EXTRACTION_TIME_MIN, AppConfig.EXTRACTION_TIME_MAX,
      AppConfig.EXTRACTION_TIME_STEP);
  }

  private timeValue(field: number): number {
    if (field === FIELD_PRE_SOAK) {
      return this.draftPreSoak;
    }
    if (field === FIELD_STANDSTILL) {
      return this.draftStandstill;
    }
    return this.draftExtraction;
  }

  private timeMin(field: number): number {
    if (field === FIELD_PRE_SOAK) {
      return AppConfig.PRE_SOAK_MIN;
    }
    if (field === FIELD_STANDSTILL) {
      return AppConfig.STANDSTILL_MIN;
    }
    return AppConfig.EXTRACTION_TIME_MIN;
  }

  private timeStep(field: number): number {
    if (field === FIELD_EXTRACTION) {
      return AppConfig.EXTRACTION_TIME_STEP;
    }
    return FIELD_PRE_SOAK === field ? AppConfig.PRE_SOAK_STEP : AppConfig.STANDSTILL_STEP;
  }

  private timeIndex(field: number): number {
    const count: number = this.timeRange(field).length;
    const raw: number = Math.round((this.timeValue(field) - this.timeMin(field)) / this.timeStep(field));
    return Math.max(0, Math.min(Math.max(0, count - 1), raw));
  }

  private onTimePicked(field: number, index: number): void {
    const count: number = this.timeRange(field).length;
    if (!Number.isInteger(index) || index < 0 || index >= count) {
      return;
    }
    const value: number = this.timeMin(field) + index * this.timeStep(field);
    if (field === FIELD_PRE_SOAK) {
      SettingVM.setDraftPreSoak(value);
    } else if (field === FIELD_STANDSTILL) {
      SettingVM.setDraftStandstill(value);
    } else {
      SettingVM.setDraftExtraction(value);
    }
  }

  private async onSave(): Promise<void> {
    if (this.saving) {
      return;
    }
    if (!this.connected) {
      this.toast($r('app.string.notConnectDeviceTip'));
      AppNav.back();
      return;
    }
    if (isWorkingState(this.deviceState)) {
      this.toast($r('app.string.markingTip'));
      return;
    }
    const result: number = await SettingVM.save();
    if (result === SaveResult.OK) {
      this.toast($r('app.string.globalSuccessMessage'));
    } else if (result === SaveResult.FAILED) {
      this.toast($r('app.string.globalErrorMessage'));
    } else if (result === SaveResult.NOT_CONNECTED) {
      this.toast($r('app.string.notConnectDeviceTip'));
    } else {
      this.toast($r('app.string.markingTip'));
    }
  }

  private onResetTap(): void {
    if (this.saving) {
      return;
    }
    if (!this.connected) {
      this.toast($r('app.string.notConnectDeviceTip'));
      return;
    }
    if (isWorkingState(this.deviceState)) {
      this.toast($r('app.string.markingTip'));
      return;
    }
    this.getUIContext().showAlertDialog({
      title: $r('app.string.resetSetTip'),
      message: $r('app.string.resetSet'),
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.cancelTitle'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.confirmTitle'),
        fontColor: AppTheme.ACCENT,
        action: () => {
          this.runReset();
        }
      }
    });
  }

  private async runReset(): Promise<void> {
    const result: number = await SettingVM.resetToDefaults();
    if (result === ResetResult.OK) {
      this.toast($r('app.string.globalSuccessMessage'));
    } else if (result === ResetResult.NOT_CONNECTED) {
      this.toast($r('app.string.notConnectDeviceTip'));
    } else if (result === ResetResult.WORKING) {
      this.toast($r('app.string.markingTip'));
    } else {
      this.toast($r('app.string.globalErrorMessage'));
    }
  }

  private bottomInset(): number {
    return this.safeAreaBottomPx > 0
      ? this.getUIContext().px2vp(this.safeAreaBottomPx)
      : 0;
  }

  private titleBarOptions(): Record<string, Object> {
    return immersiveTitleBar($r('app.string.personSetting'), [
      titleBarAction($r('app.string.resetSet'), $r('sys.symbol.arrow_counterclockwise'), () => {
        this.onResetTap();
      })
    ]);
  }

  @Builder
  sectionTitle(title: Resource) {
    Text(title)
      .fontSize(AppTheme.FONT_TITLE)
      .fontWeight(AppTheme.WEIGHT_MEDIUM)
      .fontColor(AppTheme.TEXT_PRIMARY)
  }

  @Builder
  loadingOverlay() {
    Column({ space: AppTheme.SPACE_MD }) {
      LoadingProgress()
        .width(AppTheme.LOADING_INDICATOR)
        .height(AppTheme.LOADING_INDICATOR)
        .color(AppTheme.ACCENT)
      Text($r('app.string.globalWaitingTitle'))
        .fontSize(AppTheme.FONT_BODY)
        .fontColor(AppTheme.TEXT_PRIMARY)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(AppTheme.SCRIM)
    .onClick(() => {
    })
  }

  @Builder
  timeWheel(field: number, label: Resource) {
    Column({ space: AppTheme.SPACE_XS }) {
      Text(label)
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .textAlign(TextAlign.Center)
      TextPicker({
        range: this.timeRange(field),
        selected: this.timeIndex(field)
      })
        .width('100%')
        .height(AppTheme.TIME_WHEEL_HEIGHT)
        .canLoop(false)
        .defaultPickerItemHeight(AppTheme.RECOMMENDED_TOUCH)
        .selectedTextStyle({ color: AppTheme.ACCENT, font: { size: AppTheme.FONT_TITLE } })
        .textStyle({ color: AppTheme.TEXT_SECONDARY })
        .disappearTextStyle({ color: AppTheme.TEXT_TERTIARY })
        .enabled(this.editable())
        .onChange((value: string | string[], index: number | number[]) => {
          this.onTimePicked(field, typeof index === 'number' ? index : index[0]);
        })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  altitudeCell(point: AltitudePoint) {
    Column({ space: 1 }) {
      Text(point.altitudeM.toString())
        .fontSize(AppTheme.FONT_TINY)
        .fontColor(AppTheme.TEXT_TERTIARY)
      Row({ space: 1 }) {
        Text(point.maxC.toString())
          .fontSize(AppTheme.FONT_BODY)
          .fontWeight(AppTheme.WEIGHT_MEDIUM)
          .fontColor(AppTheme.TEXT_PRIMARY)
        Text($r('app.string.unitCelsius'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
      }
      .alignItems(VerticalAlign.Bottom)
      Row({ space: 1 }) {
        Text(point.maxF.toString())
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
        Text($r('app.string.unitFahrenheit'))
          .fontSize(AppTheme.FONT_TINY)
          .fontColor(AppTheme.TEXT_TERTIARY)
      }
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Bottom }) {
        Scroll() {
          Column({ space: AppTheme.SPACE_MD }) {
            // 预设加热温度（compact 滚轮）
            Column({ space: AppTheme.SPACE_XS }) {
              this.sectionTitle($r('app.string.tempSetTitle'))
              TextPicker({
                range: this.tempRange(),
                selected: this.tempIndex()
              })
                .width('100%')
                .height(AppTheme.COMPACT_WHEEL_HEIGHT)
                .canLoop(false)
                .defaultPickerItemHeight(AppTheme.RECOMMENDED_TOUCH)
                .selectedTextStyle({ color: AppTheme.ACCENT, font: { size: AppTheme.FONT_HEADING } })
                .textStyle({ color: AppTheme.TEXT_SECONDARY })
                .disappearTextStyle({ color: AppTheme.TEXT_TERTIARY })
                .enabled(this.editable())
                .onChange((value: string | string[], index: number | number[]) => {
                  this.onTempPicked(typeof index === 'number' ? index : index[0]);
                })
            }
            .width('100%')
            .padding(AppTheme.CARD_PADDING)
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CARD_RADIUS)
            .alignItems(HorizontalAlign.Center)

            // 流速（滑杆）
            Column({ space: AppTheme.SPACE_SM }) {
              Row() {
                this.sectionTitle($r('app.string.extractionPressure'))
                Blank()
                Text(this.draftFlow.toString())
                  .fontSize(AppTheme.FONT_TITLE)
                  .fontWeight(AppTheme.WEIGHT_MEDIUM)
                  .fontColor(AppTheme.TEXT_PRIMARY)
              }
              .width('100%')

              Slider({
                value: this.draftFlow,
                min: AppConfig.FLOW_MIN,
                max: AppConfig.FLOW_MAX,
                step: AppConfig.FLOW_STEP,
                style: SliderStyle.OutSet
              })
                .width('100%')
                .selectedColor(AppTheme.ACCENT)
                .trackColor(AppTheme.GAUGE_TRACK)
                .blockColor(AppTheme.ACCENT)
                .enabled(this.editable())
                .onChange((value: number) => {
                  SettingVM.setDraftFlow(Math.round(value));
                })

              // 低 / 中 / 高 等分滑杆长度
              Row() {
                Text($r('app.string.flowLow'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(flowLevel(this.draftFlow) === 0 ? AppTheme.ACCENT : AppTheme.TEXT_TERTIARY)
                  .fontWeight(flowLevel(this.draftFlow) === 0 ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                Text($r('app.string.flowMedium'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(flowLevel(this.draftFlow) === 1 ? AppTheme.ACCENT : AppTheme.TEXT_TERTIARY)
                  .fontWeight(flowLevel(this.draftFlow) === 1 ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                Text($r('app.string.flowHigh'))
                  .fontSize(AppTheme.FONT_TINY)
                  .fontColor(flowLevel(this.draftFlow) === 2 ? AppTheme.ACCENT : AppTheme.TEXT_TERTIARY)
                  .fontWeight(flowLevel(this.draftFlow) === 2 ? AppTheme.WEIGHT_MEDIUM : AppTheme.WEIGHT_REGULAR)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
              }
              .width('100%')
              .padding({ left: AppTheme.SPACE_SM, right: AppTheme.SPACE_SM })
            }
            .width('100%')
            .padding(AppTheme.CARD_PADDING)
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CARD_RADIUS)
            .alignItems(HorizontalAlign.Start)

            // 预浸泡 / 停顿 / 萃取时间（compact 滚轮）
            Row({ space: AppTheme.SPACE_SM }) {
              this.timeWheel(FIELD_PRE_SOAK, $r('app.string.preSoakTime'))
              this.timeWheel(FIELD_STANDSTILL, $r('app.string.standstillTime'))
              this.timeWheel(FIELD_EXTRACTION, $r('app.string.extractionTime'))
            }
            .width('100%')
            .padding(AppTheme.CARD_PADDING)
            .backgroundColor(AppTheme.CARD_BG)
            .borderRadius(AppTheme.CARD_RADIUS)
            .alignItems(VerticalAlign.Top)

            // 海拔参考值
            Column({ space: AppTheme.SPACE_SM }) {
              this.sectionTitle($r('app.string.referenceTitle'))
              Row({ space: AppTheme.SPACE_XS }) {
                ForEach(this.altitudes, (point: AltitudePoint) => {
                  this.altitudeCell(point)
                }, (point: AltitudePoint) => point.altitudeM.toString())
              }
              .width('100%')
              Text($r('app.string.altitudeNotice'))
                .fontSize(AppTheme.FONT_TINY)
                .fontColor(AppTheme.TEXT_TERTIARY)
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

        FloatingActionBar({
          label: $r('app.string.saveTitle'),
          icon: $r('sys.symbol.checkmark'),
          kind: ActionBarKind.PRIMARY,
          isEnabled: !isWorkingState(this.deviceState) && this.command === RunCommand.NONE &&
            this.pending === PendingAction.NONE && !this.saving,
          loading: this.saving,
          onTap: () => {
            this.onSave();
          }
        })

        if (this.saving) {
          this.loadingOverlay()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.BG)
    }
    .titleBar(this.titleBarOptions())
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .systemTransition(NavigationSystemTransitionType.SLIDE_RIGHT)
    .backgroundColor(AppTheme.BG)
  }
}
