import { AppConfig } from '../domain/app-config';
import { WorkMode } from '../domain/device-state';
import { ControlVM } from './ControlVM';
import { DeviceKeys } from './DeviceKeys';
import { DeviceService } from '../services/device-service';

export class AppointmentKeys {
  static readonly ENABLED: string = 'appointmentEnabled';
  static readonly TIME: string = 'appointmentTime';
  static readonly MODE: string = 'appointmentMode';
  static readonly TARGET_ID: string = 'appointmentTargetId';
  static readonly EXECUTE_AT: string = 'appointmentExecuteAt';
  static readonly STATUS: string = 'appointmentStatus';
  static readonly EDITING: string = 'appointmentEditing';
}

export enum AppointmentStatus {
  NONE = 0,
  EDITING = 1,
  SCHEDULED = 2,
  EXECUTED = 3,
  EXPIRED = 4,
  FAILED = 5
}

/** 本地一次性预约：编辑与已确认的设备绑定日期任务严格分开。 */
export class AppointmentVM {
  private static timerId: number = -1;
  private static taskRevision: number = 0;

  static init(): void {
    AppointmentVM.ensureBoolean(AppointmentKeys.ENABLED, false);
    AppointmentVM.ensureString(AppointmentKeys.TIME, '08:00');
    AppointmentVM.ensureNumber(AppointmentKeys.MODE, WorkMode.HOT_EXTRACTION);
    AppointmentVM.ensureString(AppointmentKeys.TARGET_ID, '');
    AppointmentVM.ensureNumber(AppointmentKeys.EXECUTE_AT, 0);
    AppointmentVM.ensureNumber(AppointmentKeys.STATUS, AppointmentStatus.NONE);
    AppointmentVM.ensureBoolean(AppointmentKeys.EDITING, false);
    ControlVM.setAppointmentResetter(() => AppointmentVM.clear());
  }

  private static ensureBoolean(key: string, value: boolean): void {
    if (AppStorage.get<boolean>(key) === undefined) AppStorage.setOrCreate(key, value);
  }

  private static ensureString(key: string, value: string): void {
    if (AppStorage.get<string>(key) === undefined) AppStorage.setOrCreate(key, value);
  }

  private static ensureNumber(key: string, value: number): void {
    if (AppStorage.get<number>(key) === undefined) AppStorage.setOrCreate(key, value);
  }

  static enabled(): boolean {
    return AppStorage.get<boolean>(AppointmentKeys.ENABLED) === true;
  }

  static timeText(): string {
    return AppStorage.get<string>(AppointmentKeys.TIME) ?? '08:00';
  }

  static mode(): number {
    return AppStorage.get<number>(AppointmentKeys.MODE) ?? WorkMode.HOT_EXTRACTION;
  }

  static status(): number {
    return AppStorage.get<number>(AppointmentKeys.STATUS) ?? AppointmentStatus.NONE;
  }

  static editing(): boolean {
    return AppStorage.get<boolean>(AppointmentKeys.EDITING) === true;
  }

  /** 开关开启只进入编辑态；用户必须显式确认后才会创建可执行任务。 */
  static setEnabled(enabled: boolean): void {
    if (!enabled) {
      AppointmentVM.clear();
      return;
    }
    AppointmentVM.taskRevision++;
    AppStorage.setOrCreate(AppointmentKeys.ENABLED, false);
    AppStorage.setOrCreate(AppointmentKeys.EDITING, true);
    AppStorage.setOrCreate(AppointmentKeys.STATUS, AppointmentStatus.EDITING);
  }

  static setTime(time: string): void {
    if (!AppointmentVM.validTime(time)) return;
    AppStorage.setOrCreate(AppointmentKeys.TIME, time);
    if (AppointmentVM.enabled()) {
      AppointmentVM.clear();
    } else {
      AppointmentVM.taskRevision++;
    }
  }

  static setMode(mode: number): void {
    if (mode !== WorkMode.HOT_EXTRACTION && mode !== WorkMode.EXTRACTION && mode !== WorkMode.HOT_WATER) return;
    AppStorage.setOrCreate(AppointmentKeys.MODE, mode);
    if (AppointmentVM.enabled()) {
      AppointmentVM.clear();
    } else {
      AppointmentVM.taskRevision++;
    }
  }

  /** 生成日期明确、仅执行一次的本地任务；过去的钟点默认安排到下一自然日。 */
  static confirm(): boolean {
    AppointmentVM.taskRevision++;
    const deviceId: string | undefined = AppStorage.get<string>(DeviceKeys.CONNECTED_ID);
    if (deviceId === undefined || deviceId.length === 0 ||
      !ControlVM.canStartRun(AppointmentVM.mode())) {
      AppStorage.setOrCreate(AppointmentKeys.STATUS, AppointmentStatus.FAILED);
      return false;
    }
    const parts: string[] = AppointmentVM.timeText().split(':');
    if (parts.length !== 2 || !AppointmentVM.validTime(AppointmentVM.timeText())) return false;
    const now: Date = new Date();
    const executeAt: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate(), Number(parts[0]),
      Number(parts[1]), 0, 0);
    if (executeAt.getTime() <= now.getTime()) {
      executeAt.setDate(executeAt.getDate() + 1);
    }
    AppStorage.setOrCreate(AppointmentKeys.TARGET_ID, deviceId);
    AppStorage.setOrCreate(AppointmentKeys.EXECUTE_AT, executeAt.getTime());
    AppStorage.setOrCreate(AppointmentKeys.EDITING, false);
    AppStorage.setOrCreate(AppointmentKeys.ENABLED, true);
    AppStorage.setOrCreate(AppointmentKeys.STATUS, AppointmentStatus.SCHEDULED);
    return true;
  }

  static clear(): void {
    AppointmentVM.taskRevision++;
    AppStorage.setOrCreate(AppointmentKeys.ENABLED, false);
    AppStorage.setOrCreate(AppointmentKeys.EDITING, false);
    AppStorage.setOrCreate(AppointmentKeys.TARGET_ID, '');
    AppStorage.setOrCreate(AppointmentKeys.EXECUTE_AT, 0);
    AppStorage.setOrCreate(AppointmentKeys.STATUS, AppointmentStatus.NONE);
  }

  static startWatch(): void {
    if (AppointmentVM.timerId !== -1) return;
    AppointmentVM.timerId = setInterval(() => AppointmentVM.check(), AppConfig.APPOINTMENT_CHECK_MS);
  }

  private static validTime(value: string): boolean {
    const parts: string[] = value.split(':');
    if (parts.length !== 2) return false;
    const hour: number = Number(parts[0]);
    const minute: number = Number(parts[1]);
    return Number.isInteger(hour) && Number.isInteger(minute) && hour >= 0 && hour <= 23 && minute >= 0 &&
      minute <= 59;
  }

  /** 暴露给测试和前台恢复流程；每项任务最多消费一次，过期/忙碌均不会顺延到次日。 */
  static check(): void {
    if (!AppointmentVM.enabled()) return;
    const executeAt: number = AppStorage.get<number>(AppointmentKeys.EXECUTE_AT) ?? 0;
    const targetId: string = AppStorage.get<string>(AppointmentKeys.TARGET_ID) ?? '';
    const now: number = Date.now();
    const expiryWindowMs: number = 60 * 1000;
    if (executeAt <= 0 || now >= executeAt + expiryWindowMs) {
      AppointmentVM.expire();
      return;
    }
    const connectedId: string = AppStorage.get<string>(DeviceKeys.CONNECTED_ID) ?? '';
    if (targetId.length === 0 || connectedId !== targetId || !ControlVM.isConnected()) {
      AppointmentVM.clear();
      return;
    }
    if (now < executeAt) return;

    if (!DeviceService.link().hasFreshState() || ControlVM.errorCode() !== 0 ||
      ControlVM.isWorking() || AppStorage.get<boolean>('settingSaving') === true) {
      AppointmentVM.expire();
      return;
    }
    const mode: number = AppointmentVM.mode();
    if (!ControlVM.canStartRun(mode)) {
      // 到期时目标设备状态不新鲜或忙碌，按错过处理，不在未来某天补触发。
      AppointmentVM.expire();
      return;
    }
    const token: number = ++AppointmentVM.taskRevision;
    AppStorage.setOrCreate(AppointmentKeys.ENABLED, false);
    ControlVM.startRun(mode, (ok: boolean) => {
      AppointmentVM.onStartResult(token, ok);
    });
  }

  private static onStartResult(token: number, ok: boolean): void {
    if (AppointmentVM.taskRevision !== token) return;
    AppStorage.setOrCreate(AppointmentKeys.ENABLED, false);
    AppStorage.setOrCreate(AppointmentKeys.STATUS,
      ok ? AppointmentStatus.EXECUTED : AppointmentStatus.FAILED);
  }

  private static expire(): void {
    AppointmentVM.taskRevision++;
    AppStorage.setOrCreate(AppointmentKeys.ENABLED, false);
    AppStorage.setOrCreate(AppointmentKeys.STATUS, AppointmentStatus.EXPIRED);
  }
}
