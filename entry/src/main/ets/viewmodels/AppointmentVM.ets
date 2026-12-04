import { MockConfig } from '../domain/mock-config';
import { WorkMode, isWorkingState } from '../domain/device-state';
import { ControlVM } from './ControlVM';
import { DeviceKeys } from './DeviceKeys';

export class AppointmentKeys {
  static readonly ENABLED: string = 'appointmentEnabled';
  static readonly TIME: string = 'appointmentTime';
  static readonly MODE: string = 'appointmentMode';
}

/**
 * 预约设置（控制页磁贴进入）。
 *
 * 简化规则（C）：只保存时/分，设备已连接且空闲时，每到预约时刻触发一次所选模式，
 * 触发后自动关闭预约；不跨天补触发。仅存在内存（Mock）。
 */
export class AppointmentVM {
  private static timerId: number = -1;

  static init(): void {
    if (AppStorage.get<boolean>(AppointmentKeys.ENABLED) === undefined) {
      AppStorage.setOrCreate(AppointmentKeys.ENABLED, false);
    }
    if (AppStorage.get<string>(AppointmentKeys.TIME) === undefined) {
      AppStorage.setOrCreate(AppointmentKeys.TIME, '08:00');
    }
    if (AppStorage.get<number>(AppointmentKeys.MODE) === undefined) {
      AppStorage.setOrCreate(AppointmentKeys.MODE, WorkMode.HOT_EXTRACTION);
    }
  }

  static enabled(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(AppointmentKeys.ENABLED);
    return value === undefined ? false : value;
  }

  static timeText(): string {
    const value: string | undefined = AppStorage.get<string>(AppointmentKeys.TIME);
    return value === undefined ? '08:00' : value;
  }

  static mode(): number {
    const value: number | undefined = AppStorage.get<number>(AppointmentKeys.MODE);
    return value === undefined ? WorkMode.HOT_EXTRACTION : value;
  }

  static setEnabled(enabled: boolean): void {
    AppStorage.setOrCreate(AppointmentKeys.ENABLED, enabled);
  }

  static setTime(time: string): void {
    AppStorage.setOrCreate(AppointmentKeys.TIME, time);
  }

  static setMode(mode: number): void {
    AppStorage.setOrCreate(AppointmentKeys.MODE, mode);
  }

  static clear(): void {
    AppointmentVM.setEnabled(false);
  }

  /** 每分钟检查一次（实际按 10s 轮询），到点且已连接空闲时启动。 */
  static startWatch(): void {
    if (AppointmentVM.timerId !== -1) {
      return;
    }
    AppointmentVM.timerId = setInterval(() => {
      AppointmentVM.check();
    }, MockConfig.APPOINTMENT_CHECK_MS);
  }

  private static pad(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  private static check(): void {
    if (!AppointmentVM.enabled()) {
      return;
    }
    const connected: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.CONNECTED);
    if (connected !== true || isWorkingState(ControlVM.deviceState())) {
      return;
    }
    const now: Date = new Date();
    const current: string = `${AppointmentVM.pad(now.getHours())}:${AppointmentVM.pad(now.getMinutes())}`;
    if (current === AppointmentVM.timeText()) {
      ControlVM.startRun(AppointmentVM.mode());
      AppointmentVM.setEnabled(false);
    }
  }
}
