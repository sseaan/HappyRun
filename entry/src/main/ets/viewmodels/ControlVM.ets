import {
  PcmDeviceState, PendingAction, RunPhase, WorkMode, isWorkingState,
  modeOfStoppingState, runStateOfMode
} from '../domain/device-state';
import {
  RunCommand, RunCompletion, isIdleSnapshot, isStopping, phaseOfRun, validWorkMode
} from '../domain/run-control';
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
  static readonly COMMAND: string = 'controlCommand';
}

/** 控制 ViewModel；设备状态仅由快照确认，命令状态单独投影给 UI。 */
export class ControlVM {
  private static attachedSession: number = -1;
  private static snapshotRevision: number = 0;
  private static completion: RunCompletion = new RunCompletion();
  private static startMode: number = -1;
  private static startPromise: Promise<boolean> | null = null;
  private static stopPromise: Promise<boolean> | null = null;
  private static stopMode: number = WorkMode.HOT_EXTRACTION;
  private static startTimer: number = -1;
  private static stopTimer: number = -1;
  private static appointmentResetter: (() => void) | null = null;
  private static startSettledRevision: number = -1;
  private static stopSettledRevision: number = -1;
  private static startAckSucceeded: boolean = false;
  private static startRequestId: number = 0;
  private static stopRequestId: number = 0;
  private static startCallback: ((ok: boolean) => void) | null = null;

  static init(): void {
    ControlVM.ensure(ControlKeys.SELECTED_MODE, WorkMode.HOT_EXTRACTION);
    ControlVM.ensure(ControlKeys.STATE, PcmDeviceState.STANDBY);
    ControlVM.ensure(ControlKeys.CURRENT_TEMP_F, 0);
    ControlVM.ensure(ControlKeys.PHASE, RunPhase.NONE);
    ControlVM.ensure(ControlKeys.ERROR_CODE, 0);
    ControlVM.ensure(ControlKeys.COMMAND, RunCommand.NONE);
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

  static selectedMode(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.SELECTED_MODE);
    return value === undefined ? WorkMode.HOT_EXTRACTION : value;
  }

  static command(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.COMMAND);
    return value === undefined ? RunCommand.NONE : value;
  }

  static errorCode(): number {
    const value: number | undefined = AppStorage.get<number>(ControlKeys.ERROR_CODE);
    return value === undefined ? 0 : value;
  }

  static isConnected(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.CONNECTED);
    return value === true && DeviceService.isConnected();
  }

  /** 设置页使用：设备确认工作或启停命令仍待确认期间均视为锁定。 */
  static isWorking(): boolean {
    const command: number = ControlVM.command();
    return isWorkingState(ControlVM.deviceState()) || command === RunCommand.STARTING ||
      command === RunCommand.START_UNCONFIRMED || command === RunCommand.STOPPING ||
      command === RunCommand.STOP_UNCONFIRMED;
  }

  static setAppointmentResetter(resetter: () => void): void {
    ControlVM.appointmentResetter = resetter;
  }

  /** 新连接会话：先订阅再立即投影链路内最新快照，避免漏掉首次状态通知。 */
  static attachRealDevice(): void {
    const session: number = DeviceService.link().sessionId();
    if (ControlVM.attachedSession === session) {
      return;
    }
    ControlVM.attachedSession = session;
    DeviceService.onSnapshot((snapshot: PcmDeviceSnapshot) => {
      if (!ControlVM.isCurrentSession(session) || !ControlVM.isConnected()) {
        return;
      }
      ControlVM.applySnapshot(snapshot, session);
    });
    DeviceService.onLinkLost(() => {
      if (ControlVM.attachedSession === session) {
        ControlVM.handleUnexpectedDisconnect();
      }
    });
    const latest: PcmDeviceSnapshot | null = DeviceService.latestSnapshot();
    if (latest !== null && DeviceService.link().hasFreshState()) {
      ControlVM.applySnapshot(latest, session);
    }
  }

  private static isCurrentSession(session: number): boolean {
    return ControlVM.attachedSession === session && DeviceService.link().sessionId() === session;
  }

  private static finishStart(ok: boolean): void {
    const callback: ((ok: boolean) => void) | null = ControlVM.startCallback;
    ControlVM.startCallback = null;
    if (callback !== null) {
      callback(ok);
    }
  }

  private static applySnapshot(snapshot: PcmDeviceSnapshot, session: number): void {
    if (!ControlVM.isCurrentSession(session) || !ControlVM.isConnected()) {
      return;
    }
    ControlVM.snapshotRevision++;
    const temperatureF: number = celsiusToFahrenheit(snapshot.temperatureC);
    AppStorage.setOrCreate(ControlKeys.STATE, snapshot.state);
    AppStorage.setOrCreate(ControlKeys.CURRENT_TEMP_F, temperatureF);
    AppStorage.setOrCreate(DeviceKeys.BATTERY, snapshot.battery);
    AppStorage.setOrCreate(ControlKeys.ERROR_CODE, snapshot.errorCode);

    const completionMode: number = ControlVM.completion.observe(snapshot.state, snapshot.errorCode);
    if (completionMode >= 0) {
      CupStatsVM.recordCompletedRun(completionMode);
    }

    if (isWorkingState(snapshot.state)) {
      const mode: number = modeOfStoppingState(snapshot.state);
      AppStorage.setOrCreate(ControlKeys.SELECTED_MODE, mode);
      AppStorage.setOrCreate(ControlKeys.PHASE,
        phaseOfRun(snapshot.state, temperatureF, DeviceParamsVM.presetTemperatureF()));
      if (isStopping(ControlVM.command())) {
        // 工作态迟到通知仍不能撤销停止意图或恢复计杯。
        ControlVM.completion.interrupt();
      } else if (ControlVM.command() === RunCommand.STARTING ||
        ControlVM.command() === RunCommand.START_UNCONFIRMED) {
        const matched: boolean = snapshot.errorCode === 0 && ControlVM.startMode >= 0 &&
          snapshot.state === runStateOfMode(ControlVM.startMode);
        ControlVM.finishStart(matched);
        ControlVM.clearCommandAndTimers();
      }
      return;
    }

    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
    if (isIdleSnapshot(snapshot.state)) {
      const command: number = ControlVM.command();
      if (isStopping(command)) {
        // 停止请求在途期间的旧待机不能解锁；结算后到达的新快照才确认停止。
        if (ControlVM.stopSettledRevision >= 0 &&
          ControlVM.snapshotRevision > ControlVM.stopSettledRevision) {
          ControlVM.clearCommandAndTimers();
        }
      } else if (command === RunCommand.START_UNCONFIRMED) {
        // 启动 ACK 成功后过早待机不解锁，等匹配工作态或启动超时。
        if (!ControlVM.startAckSucceeded && ControlVM.startPromise === null &&
          ControlVM.startSettledRevision >= 0 &&
          ControlVM.snapshotRevision > ControlVM.startSettledRevision) {
          ControlVM.clearCommandAndTimers();
        }
      }
    }
  }

  static toggleUnit(): void {
    const next: number = DeviceParamsVM.unit() === TemperatureUnit.CELSIUS
      ? TemperatureUnit.FAHRENHEIT : TemperatureUnit.CELSIUS;
    DeviceParamsVM.setUnit(next);
    StorageService.saveParams(DeviceParamsVM.current()).catch(() => {});
  }

  /** 启动与预约共用的安全门；仅根据新鲜设备快照和未在保存的参数判断。 */
  static canStartRun(mode: number): boolean {
    return validWorkMode(mode) && ControlVM.isConnected() && DeviceService.link().hasFreshState() &&
      ControlVM.errorCode() === 0 && !ControlVM.isWorking() && ControlVM.startPromise === null &&
      ControlVM.command() === RunCommand.NONE && AppStorage.get<boolean>('settingSaving') !== true &&
      isIdleSnapshot(ControlVM.deviceState());
  }

  /** 保持既有 void 入口；所有启动结果由新快照确认，不乐观改写设备状态。 */
  static startRun(mode: number, callback?: (ok: boolean) => void): void {
    if (!ControlVM.canStartRun(mode)) {
      if (callback !== undefined) {
        callback(false);
      }
      return;
    }
    const session: number = DeviceService.link().sessionId();
    const requestId: number = ++ControlVM.startRequestId;
    ControlVM.startMode = mode;
    ControlVM.startSettledRevision = -1;
    ControlVM.startAckSucceeded = false;
    ControlVM.startCallback = callback === undefined ? null : callback;
    AppStorage.setOrCreate(ControlKeys.SELECTED_MODE, mode);
    AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.STARTING);
    ControlVM.armStartTimeout(session, requestId);
    let request: Promise<boolean>;
    try {
      request = DeviceService.setWorkState(mode, true);
    } catch (error) {
      request = Promise.resolve(false);
    }
    let attempt: Promise<boolean>;
    attempt = request.then((ok: boolean): boolean => {
      if (!ControlVM.isCurrentSession(session) || ControlVM.startRequestId !== requestId) {
        return false;
      }
      ControlVM.startSettledRevision = ControlVM.snapshotRevision;
      const command: number = ControlVM.command();
      if (isStopping(command)) {
        return ok;
      }
      if (ok) {
        if (command === RunCommand.STARTING || command === RunCommand.START_UNCONFIRMED) {
          // 发包 ACK 不是运行确认；仍保留停止入口，等待匹配工作态或超时。
          ControlVM.startAckSucceeded = true;
          AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.START_UNCONFIRMED);
          ControlVM.armStartTimeout(session, requestId);
        }
      } else {
        ControlVM.startAckSucceeded = false;
        ControlVM.clearTimer(false);
        if (command === RunCommand.STARTING || command === RunCommand.START_UNCONFIRMED) {
          AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.START_UNCONFIRMED);
          ControlVM.finishStart(false);
          DeviceService.refresh();
        }
      }
      return ok;
    }).catch((): boolean => {
      if (!ControlVM.isCurrentSession(session) || ControlVM.startRequestId !== requestId) {
        return false;
      }
      ControlVM.startSettledRevision = ControlVM.snapshotRevision;
      ControlVM.startAckSucceeded = false;
      ControlVM.clearTimer(false);
      const command: number = ControlVM.command();
      if (command === RunCommand.STARTING || command === RunCommand.START_UNCONFIRMED) {
        AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.START_UNCONFIRMED);
        ControlVM.finishStart(false);
        DeviceService.refresh();
      }
      return false;
    });
    ControlVM.startPromise = attempt;
    attempt.then(() => {
      if (ControlVM.startPromise === attempt) {
        ControlVM.startPromise = null;
      }
    }, () => {
      if (ControlVM.startPromise === attempt) {
        ControlVM.startPromise = null;
      }
    });
  }

  private static armStartTimeout(session: number, requestId: number): void {
    ControlVM.clearTimer(false);
    ControlVM.startTimer = setTimeout(() => {
      ControlVM.startTimer = -1;
      if (!ControlVM.isCurrentSession(session) || ControlVM.startRequestId !== requestId) {
        return;
      }
      const command: number = ControlVM.command();
      if (command === RunCommand.STARTING) {
        AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.START_UNCONFIRMED);
        ControlVM.finishStart(false);
        DeviceService.refresh();
      } else if (command === RunCommand.START_UNCONFIRMED && ControlVM.startAckSucceeded) {
        // ACK 后超时：保留停止入口，等待 refresh 后的新待机快照确认解锁。
        ControlVM.finishStart(false);
        ControlVM.startAckSucceeded = false;
        ControlVM.startSettledRevision = ControlVM.snapshotRevision;
        DeviceService.refresh();
      }
    }, 10000);
  }

  /** 停止立即发包以抢占链路；不等待启动 ACK，也不重复发送在途停止。 */
  static stopRun(): void {
    if (!ControlVM.isConnected() || !ControlVM.isWorking()) {
      return;
    }
    const command: number = ControlVM.command();
    if (isStopping(command)) {
      if (command === RunCommand.STOPPING || ControlVM.stopPromise !== null) {
        return;
      }
    }
    ControlVM.completion.interrupt();
    const retryStop: boolean = command === RunCommand.STOP_UNCONFIRMED;
    const pendingStart: boolean = command === RunCommand.STARTING ||
      command === RunCommand.START_UNCONFIRMED;
    if (pendingStart) {
      ControlVM.finishStart(false);
    }
    const mode: number = retryStop ? ControlVM.stopMode :
      (pendingStart ? ControlVM.startMode : modeOfStoppingState(ControlVM.deviceState()));
    ControlVM.stopMode = mode;
    const session: number = DeviceService.link().sessionId();
    ControlVM.clearTimer(false);
    ControlVM.stopSettledRevision = -1;
    AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.STOPPING);
    ControlVM.armStopTimeout(session);
    ControlVM.sendStop(mode, session);
  }

  private static sendStop(mode: number, session: number): void {
    if (!ControlVM.isCurrentSession(session) || !isStopping(ControlVM.command()) ||
      ControlVM.stopPromise !== null) {
      return;
    }
    const requestId: number = ++ControlVM.stopRequestId;
    ControlVM.stopSettledRevision = -1;
    let request: Promise<boolean>;
    try {
      request = DeviceService.setWorkState(mode, false);
    } catch (error) {
      request = Promise.resolve(false);
    }
    let attempt: Promise<boolean>;
    attempt = request.then((ok: boolean): boolean => {
      if (ControlVM.stopPromise === attempt) {
        ControlVM.stopPromise = null;
      }
      if (!ControlVM.isCurrentSession(session) || ControlVM.stopRequestId !== requestId) {
        return false;
      }
      ControlVM.stopSettledRevision = ControlVM.snapshotRevision;
      if (ok) {
        // 写入成功也不等于已停；等待结算后到达的新非工作快照。
        return true;
      }
      if (ControlVM.command() === RunCommand.STOPPING) {
        AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.STOP_UNCONFIRMED);
      }
      ControlVM.clearTimer(true);
      DeviceService.refresh();
      return false;
    }).catch((): boolean => {
      if (ControlVM.stopPromise === attempt) {
        ControlVM.stopPromise = null;
      }
      if (!ControlVM.isCurrentSession(session) || ControlVM.stopRequestId !== requestId) {
        return false;
      }
      ControlVM.stopSettledRevision = ControlVM.snapshotRevision;
      if (ControlVM.command() === RunCommand.STOPPING) {
        AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.STOP_UNCONFIRMED);
      }
      ControlVM.clearTimer(true);
      DeviceService.refresh();
      return false;
    });
    ControlVM.stopPromise = attempt;
  }

  private static armStopTimeout(session: number): void {
    ControlVM.clearTimer(true);
    ControlVM.stopTimer = setTimeout(() => {
      ControlVM.stopTimer = -1;
      if (ControlVM.isCurrentSession(session) && ControlVM.command() === RunCommand.STOPPING) {
        ControlVM.stopSettledRevision = ControlVM.snapshotRevision;
        ControlVM.stopRequestId++;
        ControlVM.stopPromise = null;
        AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.STOP_UNCONFIRMED);
        DeviceService.refresh();
      }
    }, 15000);
  }

  private static clearTimer(stop: boolean): void {
    if (stop) {
      if (ControlVM.stopTimer !== -1) {
        clearTimeout(ControlVM.stopTimer);
        ControlVM.stopTimer = -1;
      }
    } else if (ControlVM.startTimer !== -1) {
      clearTimeout(ControlVM.startTimer);
      ControlVM.startTimer = -1;
    }
  }

  private static clearCommandAndTimers(): void {
    ControlVM.clearTimer(false);
    ControlVM.clearTimer(true);
    ControlVM.startRequestId++;
    ControlVM.stopRequestId++;
    ControlVM.startSettledRevision = -1;
    ControlVM.stopSettledRevision = -1;
    ControlVM.startAckSucceeded = false;
    ControlVM.startMode = -1;
    ControlVM.startCallback = null;
    AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.NONE);
  }

  /** 断开/待机共用的会话重置：使所有旧异步续体失效。 */
  private static resetSessionState(): void {
    ControlVM.attachedSession = -1;
    ControlVM.clearTimer(false);
    ControlVM.clearTimer(true);
    ControlVM.startRequestId++;
    ControlVM.stopRequestId++;
    ControlVM.startPromise = null;
    ControlVM.stopPromise = null;
    ControlVM.startSettledRevision = -1;
    ControlVM.stopSettledRevision = -1;
    ControlVM.startAckSucceeded = false;
    ControlVM.startMode = -1;
    ControlVM.startCallback = null;
    ControlVM.completion.interrupt();
    ControlVM.completion = new RunCompletion();
    AppStorage.setOrCreate(ControlKeys.PHASE, RunPhase.NONE);
    AppStorage.setOrCreate(ControlKeys.COMMAND, RunCommand.NONE);
  }

  /** 意外断开：冻结最后温度/电量；清除运行资格和预约，旧异步结果不再投影。 */
  static handleUnexpectedDisconnect(): void {
    ControlVM.resetSessionState();
    AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
    AppStorage.setOrCreate(DeviceKeys.CONNECTED_ID, '');
    ControlVM.resetAppointment();
  }

  /** 显式断开、切换设备和清除设置统一走此处：不把它伪装成设备快照。 */
  static enterStandby(): void {
    ControlVM.resetSessionState();
    AppStorage.setOrCreate(ControlKeys.STATE, PcmDeviceState.STANDBY);
    AppStorage.setOrCreate(ControlKeys.ERROR_CODE, 0);
    if (!ControlVM.isConnected()) {
      ControlVM.resetAppointment();
    }
  }

  private static resetAppointment(): void {
    const resetter: (() => void) | null = ControlVM.appointmentResetter;
    if (resetter !== null) {
      resetter();
    }
  }
}
