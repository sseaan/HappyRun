import { DeviceListPhase, PendingAction } from '../domain/device-state';
import { DeviceInfo } from '../domain/device-info';
import { DeviceService } from '../services/device-service';
import { StorageService } from '../services/storage';
import { BleLog } from '../services/ble/ble-log';
import { DeviceKeys } from './DeviceKeys';
import { ControlVM } from './ControlVM';

/**
 * 设备列表 ViewModel。
 *
 * 约束：
 * - 不在页面里写定时器或扫描规则；
 * - 扫描不自动触发，只能由用户点击触发；
 * - 连接/初始化由 ConnectVM 负责，本 VM 只维护“发现 + 断开”；
 * - 连接态只存在内存，进程重启后回到“未扫描 + 未连接”。
 */
export class DeviceListVM {
  /** 应用启动时写入默认值；已在运行中则不覆盖。 */
  static init(): void {
    if (AppStorage.get<number>(DeviceKeys.PHASE) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.IDLE);
    }
    if (AppStorage.get<boolean>(DeviceKeys.HAS_DEVICE) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, false);
    }
    if (AppStorage.get<string>(DeviceKeys.DEVICE_NAME) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, '');
    }
    if (AppStorage.get<boolean>(DeviceKeys.CONNECTED) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
    }
    if (AppStorage.get<number>(DeviceKeys.BATTERY) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.BATTERY, 0);
    }
    if (AppStorage.get<boolean>(DeviceKeys.CHARGING) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.CHARGING, false);
    }
    if (AppStorage.get<number>(DeviceKeys.PENDING) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
    }
    if (AppStorage.get<string>(DeviceKeys.DEVICES) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.DEVICES, '');
    }
    if (AppStorage.get<number>(DeviceKeys.REVISION) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.REVISION, 0);
    }
    if (AppStorage.get<string>(DeviceKeys.CONNECTED_ID) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.CONNECTED_ID, '');
    }
    if (AppStorage.get<string>(DeviceKeys.TARGET_ID) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.TARGET_ID, '');
    }
    if (AppStorage.get<string>(DeviceKeys.TARGET_NAME) === undefined) {
      AppStorage.setOrCreate(DeviceKeys.TARGET_NAME, '');
    }
  }

  static phase(): number {
    const value: number | undefined = AppStorage.get<number>(DeviceKeys.PHASE);
    return value === undefined ? DeviceListPhase.IDLE : value;
  }

  static isConnected(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.CONNECTED);
    return value === undefined ? false : value;
  }

  static hasDevice(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.HAS_DEVICE);
    return value === undefined ? false : value;
  }

  static pending(): number {
    const value: number | undefined = AppStorage.get<number>(DeviceKeys.PENDING);
    return value === undefined ? PendingAction.NONE : value;
  }

  static battery(): number {
    const value: number | undefined = AppStorage.get<number>(DeviceKeys.BATTERY);
    return value === undefined ? 0 : value;
  }

  static charging(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.CHARGING);
    return value === undefined ? false : value;
  }

  static deviceName(): string {
    const value: string | undefined = AppStorage.get<string>(DeviceKeys.DEVICE_NAME);
    return value === undefined ? '' : value;
  }

  /**
   * 扫描：进入 SCANNING → 延迟 → FOUND。
   * 返回是否发现设备，供页面决定是否提示。
   */
  static async scan(): Promise<boolean> {
    if (DeviceListVM.phase() === DeviceListPhase.SCANNING ||
      DeviceListVM.pending() !== PendingAction.NONE || DeviceListVM.isConnected()) {
      return false;
    }
    AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.SCANNING);
    try {
      const devices: DeviceInfo[] = await DeviceService.scan();
      if (devices.length === 0) {
        AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, false);
        AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.FOUND);
        return false;
      }
      const device: DeviceInfo = devices[0];
      AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, device.name);
      if (device.battery >= 0) {
        AppStorage.setOrCreate(DeviceKeys.BATTERY, device.battery);
        AppStorage.setOrCreate(DeviceKeys.CHARGING, device.charging);
      }
      AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
      AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, true);
      AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.FOUND);
      return true;
    } catch (error) {
      AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, false);
      AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.FOUND);
      return false;
    }
  }

  private static rawDevices(): string {
    const value: string | undefined = AppStorage.get<string>(DeviceKeys.DEVICES);
    return value === undefined ? '' : value;
  }

  /** 已添加设备列表（支持多设备）。 */
  static devices(): DeviceInfo[] {
    const encoded: string = DeviceListVM.rawDevices();
    if (encoded.length === 0) {
      return [];
    }
    const list: DeviceInfo[] = [];
    const segments: string[] = encoded.split(';');
    for (let index = 0; index < segments.length; index++) {
      const parts: string[] = segments[index].split('|');
      if (parts.length >= 4) {
        list.push(new DeviceInfo(parts[0], parts[1], Number(parts[2]), parts[3] === '1'));
      }
    }
    return list;
  }

  private static encodeDevices(list: DeviceInfo[]): string {
    const segments: string[] = [];
    for (let index = 0; index < list.length; index++) {
      const device: DeviceInfo = list[index];
      segments.push(`${device.id}|${device.name}|${device.battery}|${device.charging ? '1' : '0'}`);
    }
    return segments.join(';');
  }

  private static saveDevices(list: DeviceInfo[]): void {
    const encoded: string = DeviceListVM.encodeDevices(list);
    AppStorage.setOrCreate(DeviceKeys.DEVICES, encoded);
    AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, list.length > 0);
    DeviceListVM.bumpRevision();
    StorageService.saveDevices(encoded).catch(() => {
    });
  }

  private static bumpRevision(): void {
    const revision: number | undefined = AppStorage.get<number>(DeviceKeys.REVISION);
    AppStorage.setOrCreate(DeviceKeys.REVISION, (revision === undefined ? 0 : revision) + 1);
  }

  /** 以编码串形式恢复设备列表（启动时）。 */
  static restoreDevices(encoded: string): void {
    AppStorage.setOrCreate(DeviceKeys.DEVICES, encoded);
    AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, encoded.length > 0);
    if (encoded.length > 0) {
      const list: DeviceInfo[] = DeviceListVM.devices();
      if (list.length > 0) {
        AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, list[0].name);
        AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.FOUND);
      }
    }
  }

  /** 连接目标（列表卡片点连接时设置；重连沿用上次设备）。 */
  static setTarget(device: DeviceInfo): void {
    AppStorage.setOrCreate(DeviceKeys.TARGET_ID, device.id);
    AppStorage.setOrCreate(DeviceKeys.TARGET_NAME, device.name);
    AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, device.name);
  }

  static prepareReconnect(): void {
    const connectedId: string | undefined = AppStorage.get<string>(DeviceKeys.CONNECTED_ID);
    const list: DeviceInfo[] = DeviceListVM.devices();
    if (connectedId !== undefined && connectedId.length > 0) {
      for (let index = 0; index < list.length; index++) {
        if (list[index].id === connectedId) {
          DeviceListVM.setTarget(list[index]);
          return;
        }
      }
    }
    if (list.length > 0) {
      DeviceListVM.setTarget(list[0]);
    }
  }

  /** 设备地址轮换后，把列表里那条设备的 ID 换成新 ID（名字不变）。 */
  static replaceDeviceId(oldId: string, newId: string): void {
    if (oldId === newId) {
      return;
    }
    const list: DeviceInfo[] = DeviceListVM.devices();
    let changed: boolean = false;
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === oldId) {
        list[index] = new DeviceInfo(newId, list[index].name, list[index].battery, list[index].charging);
        changed = true;
      }
    }
    if (!changed) {
      return;
    }
    DeviceListVM.saveDevices(list);
    StorageService.saveLastDevice(newId, DeviceListVM.targetName()).catch(() => {
    });
    AppStorage.setOrCreate(DeviceKeys.TARGET_ID, newId);
    BleLog.info('device address refreshed: ' + oldId + ' -> ' + newId);
  }

  static targetId(): string {
    const value: string | undefined = AppStorage.get<string>(DeviceKeys.TARGET_ID);
    return value === undefined ? '' : value;
  }

  static targetName(): string {
    const value: string | undefined = AppStorage.get<string>(DeviceKeys.TARGET_NAME);
    return value === undefined ? '' : value;
  }

  static connectedId(): string {
    const value: string | undefined = AppStorage.get<string>(DeviceKeys.CONNECTED_ID);
    return value === undefined ? '' : value;
  }

  static markConnected(): void {
    AppStorage.setOrCreate(DeviceKeys.CONNECTED_ID, DeviceListVM.targetId());
    AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, DeviceListVM.targetName());
  }

  /** 搜索页的一次性扫描：只返回结果，不改列表状态。 */
  static async searchDevices(): Promise<DeviceInfo[]> {
    try {
      return await DeviceService.scan();
    } catch (error) {
      return [];
    }
  }

  /** 把搜索结果加入“我的设备”（按 id 去重），并持久化。 */
  static addDevice(device: DeviceInfo): void {
    const list: DeviceInfo[] = DeviceListVM.devices();
    let exists: boolean = false;
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === device.id) {
        exists = true;
      }
    }
    if (!exists) {
      list.push(device);
      DeviceListVM.saveDevices(list);
    }
    AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.FOUND);
    StorageService.saveLastDevice(device.id, device.name).catch(() => {
    });
  }

  /**
   * 删除已添加设备（APK `deleteDeviceTip`「是否删除设备？」）。
   * 删的是连接中的设备时先断开，避免留下“已连接但没有卡片”的状态。
   */
  static async removeDevice(deviceId: string): Promise<boolean> {
    const list: DeviceInfo[] = DeviceListVM.devices();
    const next: DeviceInfo[] = [];
    let removed: boolean = false;
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === deviceId) {
        removed = true;
      } else {
        next.push(list[index]);
      }
    }
    if (!removed) {
      return false;
    }
    if (DeviceListVM.isConnected() && DeviceListVM.connectedId() === deviceId) {
      await DeviceListVM.disconnect();
    }
    DeviceListVM.saveDevices(next);
    if (next.length === 0) {
      AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.IDLE);
      AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, '');
    }
    return true;
  }

  /** 断开：保留已发现设备卡片，只把连接态置回未连接。 */
  static async disconnect(): Promise<boolean> {
    if (!DeviceListVM.isConnected() || DeviceListVM.pending() !== PendingAction.NONE) {
      return false;
    }
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.DISCONNECTING);
    try {
      const ok: boolean = await DeviceService.disconnect();
      if (ok) {
        AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
        AppStorage.setOrCreate(DeviceKeys.CONNECTED_ID, '');
        // 断开后回到待机状态（规格 6.6）。
        ControlVM.enterStandby();
      }
      return ok;
    } catch (error) {
      return false;
    } finally {
      AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
    }
  }

  /** 回到“未扫描”状态（供 M6 清除本地设置复用）。 */
  static reset(): void {
    AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.IDLE);
    AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, false);
    AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
    AppStorage.setOrCreate(DeviceKeys.BATTERY, 0);
    AppStorage.setOrCreate(DeviceKeys.CHARGING, false);
    AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, '');
    AppStorage.setOrCreate(DeviceKeys.DEVICES, '');
    AppStorage.setOrCreate(DeviceKeys.CONNECTED_ID, '');
    AppStorage.setOrCreate(DeviceKeys.TARGET_ID, '');
    AppStorage.setOrCreate(DeviceKeys.TARGET_NAME, '');
  }
}
