import {
  PcmDeviceState,
  PendingAction,
  RunPhase,
  WorkMode,
  isWorkingState,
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
  static readonly CURRENT_TEMP_F: string = 'controlCurrentTempF';
  static readonly PHASE: string = 'controlPhase';
  static readonly ERROR_CODE: string = 'controlErrorCode';
}

/**
 * 控制首页 ViewModel。
 *
 * 真机口径：状态 / 温度 / 电量 / 充电 / 错误码 **全部来自设备回包**，
 * 本地不做加热时长估算、不做温度爬升模拟、不做倒计时；
 * 阶段（加热中 / 制作中）只按「是否工作中 + 当前温度是否到预设」推导。
 */
export class ControlVM {
  /** 上一帧的工作态，用于「工作中 → 待机」的计杯边沿。 */
  private static lastWorkingMode: number = -1;

  static init(): void {
    ControlVM.ensure(ControlKeys.SELECTED_MODE, WorkMode.HOT_EXTRACTION);
    ControlVM.ensure(ControlKeys.STATE, PcmDeviceState.STANDBY);
    ControlVM.ensure(ControlKeys.CURRENT_TEMP_F, 0);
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

  static phase(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.PHASE);
    return value === undefined ? RunPhase.NONE : value;
  }

  static currentTemperatureF(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.CURRENT_TEMP_F);
    return value === undefined ? 0 : value;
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
   * 把设备回包投影到界面状态。
   *
   * - 状态、温度（℃）、电量、充电、错误码直接写 AppStorage；
   * - 阶段：工作中且当前温度 < 预设 → 加热中；工作中且已到温 → 制作中；否则无阶段；
   * - 计杯：上一帧工作中、本帧回到待机 → 记一杯（仅加热不计）。
   */
  static attachRealDevice(): void {
    DeviceService.onSnapshot((snapshot: PcmDeviceSnapshot) => {
      const working: boolean = isWorkingState(snapshot.state);
      const temperatureF: number = celsiusToFahrenheit(snapshot.temperatureC);
      AppStorage.setOrCreate(ControlKeys.STATE, snapshot.state);
      AppStorage.setOrCreate(ControlKeys.CURRENT_TEMP_F, temperatureF);
      AppStorage.setOrCreate(DeviceKeys.BATTERY, snapshot.battery);
      AppStorage.setOrCreate(DeviceKeys.CHARGING, snapshot.chargeState !== 0);
      AppStorage.setOrCreate(ControlKeys.ERROR_CODE, snapshot.errorCode);
      if (working) {
        ControlVM.lastWorkingMode = modeOfStoppingState(snapshot.state);
        const reached: boolean = temperatureF >= DeviceParamsVM.presetTemperatureF() - 0.5;
        AppStorage.setOrCreate(ControlKeys.PHASE, reached ? RunPhase.EXTRACTION : RunPhase.HEATING);
      } else {
        // 设备回到待机：上一帧还在工作且是萃取类模式，记一杯。
        if (ControlVM.lastWorkingMode >= 0 && ControlVM.lastWorkingMode !== WorkMode.HOT_WATER) {
          CupStatsVM.recordCompletedRun(ControlVM.lastWorkingMode);
        }
        ControlVM.lastWorkingMode = -1;
        AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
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

  /** 开始一次运行（调用方已完成确认弹窗与低电量检查）。 */
  static startRun(mode: number): void {
    if (!ControlVM.isConnected() || ControlVM.isWorking()) {
      return;
    }
    AppStorage.setOrCreate(ControlKeys.SELECTED_MODE, mode);
    // 先乐观置为运行态，设备回包（state=1/3/5）随后校正。
    AppStorage.setOrCreate(ControlKeys.STATE, runStateOfMode(mode));
    ControlVM.lastWorkingMode = mode;
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.HEATING);
    DeviceService.setWorkState(mode, true).catch(() => {
    });
  }

  /** 停止：回待机，参数与模式保留，不调用 reset（规格 6.6）。 */
  static stopRun(): void {
    if (!ControlVM.isWorking()) {
      return;
    }
    const mode: number = modeOfStoppingState(ControlVM.deviceState());
    ControlVM.lastWorkingMode = -1;
    AppStorage.setOrCreate(ControlKeys.STATE, PcmDeviceState.STANDBY);
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
    DeviceService.setWorkState(mode, false).catch(() => {
    });
  }

  /**
   * 意外断连：标记未连接，温度/电量冻结在最后一刻；
   * 状态回待机，重连后不会自动续跑（规格 6.6）。
   */
  static handleUnexpectedDisconnect(): void {
    ControlVM.lastWorkingMode = -1;
    AppStorage.setOrCreate(ControlKeys.STATE, PcmDeviceState.STANDBY);
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
    AppStorage.setOrCreate(ControlKeys.ERROR_CODE, 0);
    AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
  }

  /** 连接成功后进入待机：清掉上一次运行的残留。 */
  static enterStandby(): void {
    ControlVM.lastWorkingMode = -1;
    AppStorage.setOrCreate(ControlKeys.STATE, PcmDeviceState.STANDBY);
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
    AppStorage.setOrCreate(ControlKeys.ERROR_CODE, 0);
  }
}
