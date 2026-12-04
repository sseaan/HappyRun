import { MockConfig } from '../domain/mock-config';
import {
  PcmDeviceState,
  PendingAction,
  RunPhase,
  WorkMode,
  completeStateOfRunning,
  isCompleteState,
  isWorkingState,
  modeOfCompleteState,
  modeOfStoppingState,
  runStateOfMode
} from '../domain/device-state';
import { TemperatureUnit, celsiusToFahrenheit } from '../domain/device-params';
import { DeviceKeys } from './DeviceKeys';
import { DeviceParamsVM } from './DeviceParamsVM';
import { CupStatsVM } from './CupStatsVM';
import { StorageService } from '../services/storage';
import { DeviceService } from '../services/device-service';
import { PcmDeviceSnapshot } from '../services/ble/pcm-commands';

export class ControlKeys {
  static readonly SELECTED_MODE: string = 'controlSelectedMode';
  static readonly STATE: string = 'controlDeviceState';
  static readonly COUNTDOWN: string = 'controlCountdown';
  static readonly CURRENT_TEMP_F: string = 'controlCurrentTempF';
  static readonly PHASE: string = 'controlPhase';
  static readonly ERROR_CODE: string = 'controlErrorCode';
}

/**
 * 控制首页 ViewModel / 运行态状态机（M4 + 逆向阶段修正）。
 *
 * 阶段（规格 8.3）：先加热到预设温度，再按 预浸泡 → 停顿 → 萃取 推进；
 * 「仅加热」只走加热段，「仅萃取」不加热。倒计时显示剩余总时长（当前阶段剩余 + 后续阶段）。
 */
export class ControlVM {
  private static timerId: number = -1;
  private static readonly NO_TIMER: number = -1;
  private static phases: RunPhase[] = [];
  private static phaseIndex: number = 0;
  private static phaseRemaining: number = 0;
  /** 真实设备：状态由回包决定，tick 只推进倒计时。 */
  private static countdownOnly: boolean = false;
  /** 真实设备上一帧状态，用于“工作中 → 完成态”的计杯边沿。 */
  private static lastDeviceState: number = PcmDeviceState.STANDBY;

  static init(): void {
    ControlVM.ensure(ControlKeys.SELECTED_MODE, WorkMode.HOT_EXTRACTION);
    ControlVM.ensure(ControlKeys.STATE, PcmDeviceState.STANDBY);
    ControlVM.ensure(ControlKeys.COUNTDOWN, 0);
    ControlVM.ensure(ControlKeys.CURRENT_TEMP_F, celsiusToFahrenheit(MockConfig.AMBIENT_TEMP_C));
    ControlVM.ensure(ControlKeys.PHASE, RunPhase.NONE);
    ControlVM.ensure(ControlKeys.ERROR_CODE, 0);
  }

  private static ensure(key: string, value: number): void {
    if (AppStorage.get<number>(key) === undefined) {
      AppStorage.setOrCreate(key, value);
    }
  }

  static deviceState(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.STATE);
    return value === undefined ? PcmDeviceState.STANDBY : value;
  }

  static countdown(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.COUNTDOWN);
    return value === undefined ? 0 : value;
  }

  static phase(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.PHASE);
    return value === undefined ? RunPhase.NONE : value;
  }

  static currentTemperatureF(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.CURRENT_TEMP_F);
    return value === undefined ? celsiusToFahrenheit(MockConfig.AMBIENT_TEMP_C) : value;
  }

  static selectedMode(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.SELECTED_MODE);
    return value === undefined ? WorkMode.HOT_EXTRACTION : value;
  }

  static isConnected(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.CONNECTED);
    return value === undefined ? false : value;
  }

  static isWorking(): boolean {
    return isWorkingState(ControlVM.deviceState());
  }

  static selectMode(mode: number): void {
    AppStorage.setOrCreate(ControlKeys.SELECTED_MODE, mode);
  }

  /**
   * 真实设备的链路：快照直接写回状态/温度/电量，不用本地 tick。
   * 演示模式仍然是 ControlVM 自己的模拟推进。
   */
  static attachRealDevice(): void {
    if (!DeviceService.isReal()) {
      return;
    }
    DeviceService.onSnapshot((snapshot: PcmDeviceSnapshot) => {
      const previous: number = ControlVM.lastDeviceState;
      ControlVM.lastDeviceState = snapshot.state;
      AppStorage.setOrCreate(ControlKeys.STATE, snapshot.state);
      AppStorage.setOrCreate(ControlKeys.CURRENT_TEMP_F, snapshot.temperatureF);
      AppStorage.setOrCreate(DeviceKeys.BATTERY, snapshot.battery);
      AppStorage.setOrCreate(DeviceKeys.CHARGING, snapshot.chargeState !== 0);
      AppStorage.setOrCreate(ControlKeys.ERROR_CODE, snapshot.errorCode);
      // 计杯：工作中 → 完成态（手动停止/断连不计，仅加热不计）。
      if (isWorkingState(previous) && isCompleteState(snapshot.state)) {
        CupStatsVM.recordCompletedRun(modeOfCompleteState(snapshot.state));
      }
      if (!isWorkingState(snapshot.state)) {
        ControlVM.stopTimer();
        ControlVM.phases = [];
        ControlVM.countdownOnly = false;
        AppStorage.setOrCreate(ControlKeys.COUNTDOWN, 0);
        AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
      } else if (ControlVM.phases.length === 0) {
        // 设备在被别的客户端/预约启动时，本地也要有阶段与倒计时。
        ControlVM.buildPhases(ControlVM.selectedMode());
        ControlVM.countdownOnly = true;
        ControlVM.lastDeviceState = snapshot.state;
        AppStorage.setOrCreate(ControlKeys.COUNTDOWN, ControlVM.totalRemaining());
        ControlVM.startTimer();
      }
    });
    DeviceService.onLinkLost(() => {
      ControlVM.handleUnexpectedDisconnect();
    });
  }

  /** 控制页 ℃/℉ 切换：立即生效并持久化。 */
  static toggleUnit(): void {
    const next: number = DeviceParamsVM.unit() === TemperatureUnit.CELSIUS
      ? TemperatureUnit.FAHRENHEIT
      : TemperatureUnit.CELSIUS;
    DeviceParamsVM.setUnit(next);
    StorageService.saveParams(DeviceParamsVM.current()).catch(() => {
    });
  }

  // —— 阶段与时长 ——

  private static heatingStepF(): number {
    return MockConfig.TEMP_RISE_PER_SECOND_C * 1.8;
  }

  /** 加热段预计耗时（秒）：按当前温度到预设温度的差值估算。 */
  private static heatingSeconds(): number {
    const diff: number = DeviceParamsVM.presetTemperatureF() - ControlVM.currentTemperatureF();
    if (diff <= 0) {
      return 0;
    }
    return Math.max(1, Math.ceil(diff / ControlVM.heatingStepF()));
  }

  private static durationOf(phase: number): number {
    if (phase === RunPhase.HEATING) {
      return ControlVM.heatingSeconds();
    }
    if (phase === RunPhase.PRE_SOAK) {
      return DeviceParamsVM.preSoak();
    }
    if (phase === RunPhase.STANDSTILL) {
      return DeviceParamsVM.standstill();
    }
    if (phase === RunPhase.EXTRACTION) {
      return DeviceParamsVM.extraction();
    }
    return 0;
  }

  /**
   * 剩余总时长（规格 8.3）：萃取类模式的加热段不计入倒计时，
   * 只有「仅加热」把加热段作为总时长；进入预浸泡/萃取后从 0 开始重新计时。
   */
  private static totalRemaining(): number {
    if (ControlVM.phases.length === 0) {
      return 0;
    }
    const phase: number = ControlVM.phases[ControlVM.phaseIndex];
    if (phase === RunPhase.HEATING && modeOfStoppingState(ControlVM.deviceState()) !== WorkMode.HOT_WATER) {
      return 0;
    }
    let total: number = ControlVM.phaseRemaining;
    for (let index = ControlVM.phaseIndex + 1; index < ControlVM.phases.length; index++) {
      total += ControlVM.durationOf(ControlVM.phases[index]);
    }
    return Math.max(0, total);
  }

  /** 按模式与规格生成阶段序列：加热萃取 = 加热 → 预浸泡 → 停顿 → 萃取。 */
  private static buildPhases(mode: number): void {
    const list: RunPhase[] = [];
    if (mode === WorkMode.HOT_EXTRACTION || mode === WorkMode.HOT_WATER) {
      if (ControlVM.currentTemperatureF() < DeviceParamsVM.presetTemperatureF()) {
        list.push(RunPhase.HEATING);
      }
    }
    if (mode !== WorkMode.HOT_WATER) {
      if (DeviceParamsVM.preSoak() > 0) {
        list.push(RunPhase.PRE_SOAK);
      }
      if (DeviceParamsVM.standstill() > 0) {
        list.push(RunPhase.STANDSTILL);
      }
      list.push(RunPhase.EXTRACTION);
    }
    ControlVM.phases = list;
    ControlVM.phaseIndex = 0;
    ControlVM.phaseRemaining = list.length > 0 ? ControlVM.durationOf(list[0]) : 0;
    AppStorage.setOrCreate(ControlKeys.PHASE, list.length > 0 ? list[0] : RunPhase.NONE);
  }

  private static advancePhase(): void {
    if (ControlVM.phaseIndex + 1 < ControlVM.phases.length) {
      ControlVM.phaseIndex += 1;
      ControlVM.phaseRemaining = ControlVM.durationOf(ControlVM.phases[ControlVM.phaseIndex]);
      AppStorage.setOrCreate(ControlKeys.PHASE, ControlVM.phases[ControlVM.phaseIndex]);
      AppStorage.setOrCreate(ControlKeys.COUNTDOWN, ControlVM.totalRemaining());
      if (ControlVM.phaseRemaining <= 0) {
        ControlVM.advancePhase();
      }
    } else {
      ControlVM.finishRun();
    }
  }

  private static finishRun(): void {
    const state: number = ControlVM.deviceState();
    CupStatsVM.recordCompletedRun(modeOfStoppingState(state));
    AppStorage.setOrCreate(ControlKeys.STATE, completeStateOfRunning(state));
    AppStorage.setOrCreate(ControlKeys.COUNTDOWN, 0);
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
    ControlVM.stopTimer();
  }

  /** 开始一次运行（调用方已完成确认弹窗与低电量检查）。 */
  static startRun(mode: number): void {
    if (!ControlVM.isConnected() || ControlVM.isWorking()) {
      return;
    }
    AppStorage.setOrCreate(ControlKeys.SELECTED_MODE, mode);
    if (DeviceService.isReal()) {
      // 真实设备：状态以回包为准，本地只维护阶段与倒计时（A：countdownTime 由客户端维护）。
      AppStorage.setOrCreate(ControlKeys.STATE, runStateOfMode(mode));
      ControlVM.buildPhases(mode);
      ControlVM.countdownOnly = true;
      ControlVM.lastDeviceState = runStateOfMode(mode);
      AppStorage.setOrCreate(ControlKeys.COUNTDOWN, ControlVM.totalRemaining());
      if (ControlVM.phases.length === 0) {
        ControlVM.stopTimer();
      } else {
        ControlVM.startTimer();
      }
      DeviceService.setWorkState(mode, true).catch(() => {
      });
      return;
    }
    AppStorage.setOrCreate(ControlKeys.STATE, runStateOfMode(mode));
    ControlVM.buildPhases(mode);
    if (ControlVM.phases.length === 0) {
      ControlVM.finishRun();
      return;
    }
    AppStorage.setOrCreate(ControlKeys.COUNTDOWN, ControlVM.totalRemaining());
    ControlVM.startTimer();
  }

  /** 停止：回待机，参数与模式保留，不调用 reset（规格 6.6）。 */
  static stopRun(): void {
    if (!ControlVM.isWorking()) {
      return;
    }
    ControlVM.stopTimer();
    ControlVM.countdownOnly = false;
    ControlVM.phases = [];
    if (DeviceService.isReal()) {
      const mode: number = modeOfStoppingState(ControlVM.deviceState());
      DeviceService.setWorkState(mode, false).catch(() => {
      });
    }
    AppStorage.setOrCreate(ControlKeys.STATE, PcmDeviceState.STANDBY);
    AppStorage.setOrCreate(ControlKeys.COUNTDOWN, 0);
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
  }

  /**
   * 意外断连：立即停表并标记未连接，倒计时/温度/电量保持在最后一刻（冻结）。
   * 状态回待机，重连后不会自动续跑（规格 6.6）。
   */
  static handleUnexpectedDisconnect(): void {
    ControlVM.stopTimer();
    ControlVM.countdownOnly = false;
    ControlVM.phases = [];
    AppStorage.setOrCreate(ControlKeys.STATE, PcmDeviceState.STANDBY);
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
    AppStorage.setOrCreate(ControlKeys.ERROR_CODE, 0);
    AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
  }

  /** 连接成功后进入待机：清掉上一次运行的残留（温度回到环境温度、倒计时清零）。 */
  static enterStandby(): void {
    ControlVM.stopTimer();
    ControlVM.countdownOnly = false;
    ControlVM.phases = [];
    ControlVM.lastDeviceState = PcmDeviceState.STANDBY;
    AppStorage.setOrCreate(ControlKeys.STATE, PcmDeviceState.STANDBY);
    AppStorage.setOrCreate(ControlKeys.COUNTDOWN, 0);
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
    AppStorage.setOrCreate(ControlKeys.ERROR_CODE, 0);
    if (!DeviceService.isReal()) {
      AppStorage.setOrCreate(ControlKeys.CURRENT_TEMP_F, celsiusToFahrenheit(MockConfig.AMBIENT_TEMP_C));
    }
  }

  private static startTimer(): void {
    if (ControlVM.timerId !== ControlVM.NO_TIMER) {
      return;
    }
    ControlVM.timerId = setInterval(() => {
      ControlVM.tick();
    }, MockConfig.TICK_INTERVAL_MS);
  }

  private static stopTimer(): void {
    if (ControlVM.timerId === ControlVM.NO_TIMER) {
      return;
    }
    clearInterval(ControlVM.timerId);
    ControlVM.timerId = ControlVM.NO_TIMER;
  }

  /** 真实设备：只推进阶段与倒计时，状态/温度/电量全部以回包为准。 */
  private static tickCountdownOnly(): void {
    if (!ControlVM.countdownOnly) {
      return;
    }
    const state: number = ControlVM.deviceState();
    if (!isWorkingState(state) || ControlVM.phases.length === 0) {
      ControlVM.stopTimer();
      ControlVM.countdownOnly = false;
      AppStorage.setOrCreate(ControlKeys.COUNTDOWN, 0);
      return;
    }
    ControlVM.phaseRemaining = Math.max(0, ControlVM.phaseRemaining - 1);
    if (ControlVM.phaseRemaining <= 0 && ControlVM.phaseIndex + 1 < ControlVM.phases.length) {
      ControlVM.phaseIndex += 1;
      ControlVM.phaseRemaining = ControlVM.durationOf(ControlVM.phases[ControlVM.phaseIndex]);
      AppStorage.setOrCreate(ControlKeys.PHASE, ControlVM.phases[ControlVM.phaseIndex]);
    }
    AppStorage.setOrCreate(ControlKeys.COUNTDOWN, ControlVM.totalRemaining());
  }

  /** 单次推进：阶段倒计时 → 加热段升温 → 电量下降 → 阶段切换/完成。 */
  private static tick(): void {
    if (ControlVM.countdownOnly) {
      ControlVM.tickCountdownOnly();
      return;
    }
    const state: number = ControlVM.deviceState();
    if (!isWorkingState(state)) {
      ControlVM.stopTimer();
      return;
    }

    if (ControlVM.phases.length === 0) {
      ControlVM.finishRun();
      return;
    }

    const phase: number = ControlVM.phases[ControlVM.phaseIndex];
    if (phase === RunPhase.HEATING) {
      const targetF: number = DeviceParamsVM.presetTemperatureF();
      const currentF: number = ControlVM.currentTemperatureF();
      const nextF: number = Math.min(targetF, currentF + ControlVM.heatingStepF());
      AppStorage.setOrCreate(ControlKeys.CURRENT_TEMP_F, nextF);
    }

    ControlVM.phaseRemaining = Math.max(0, ControlVM.phaseRemaining - 1);

    const battery: number | undefined = AppStorage.get<number>(DeviceKeys.BATTERY);
    const nextBattery: number = Math.max(0,
      (battery === undefined ? MockConfig.BATTERY_INITIAL : battery) - MockConfig.BATTERY_DRAIN_PER_SECOND);
    AppStorage.setOrCreate(DeviceKeys.BATTERY, nextBattery);

    if (phase === RunPhase.HEATING &&
      ControlVM.currentTemperatureF() >= DeviceParamsVM.presetTemperatureF()) {
      ControlVM.phaseRemaining = 0;
    }

    if (ControlVM.phaseRemaining <= 0) {
      ControlVM.advancePhase();
      return;
    }
    AppStorage.setOrCreate(ControlKeys.COUNTDOWN, ControlVM.totalRemaining());
  }
}
