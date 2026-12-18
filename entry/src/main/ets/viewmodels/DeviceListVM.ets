import { DeviceListPhase, PendingAction } from '../domain/device-state';
import { DeviceInfo } from '../domain/device-info';
import { DeviceService } from '../services/device-service';
import { StorageService } from '../services/storage';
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
  private static selectedDevice: DeviceInfo | null = null;
  /** 上次成功连接的设备 ID：独立于 CONNECTED_ID，意外断连清空连接态后仍可用于重连。 */
  private static lastConnectedDeviceId: string = '';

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
  }

  static phase(): number {
    const value: number | undefined = AppStorage.get<number>(DeviceKeys.PHASE);
    return value === undefined ? DeviceListPhase.IDLE : value;
  }

  static isConnected(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(DeviceKeys.CONNECTED);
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
        list.push(new DeviceInfo(parts[0], parts[1], Number(parts[2])));
      }
    }
    return list;
  }

  private static encodeDevices(list: DeviceInfo[]): string {
    const segments: string[] = [];
    for (let index = 0; index < list.length; index++) {
      const device: DeviceInfo = list[index];
      // 第 4 段是历史充电态字段：机型不回传充电态，固定写 0 以兼容旧编码。
      segments.push(`${device.id}|${device.name}|${device.battery}|0`);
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

  /** 当前连接选择保存在 DeviceInfo 对象，不用展示名或临时 AppStorage 字段推导身份。 */
  static setTarget(device: DeviceInfo): void {
    DeviceListVM.selectedDevice = device;
    if (!DeviceListVM.isConnected()) {
      AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, device.name);
    }
  }

  static selectedTarget(): DeviceInfo | null {
    return DeviceListVM.selectedDevice;
  }

  /** 重连仅允许沿用上次成功设备的独立 ID；不按同名候选替代，身份缺失时要求重新选择。 */
  static prepareReconnect(): void {
    const lastId: string = DeviceListVM.lastConnectedDeviceId.length > 0
      ? DeviceListVM.lastConnectedDeviceId : DeviceListVM.connectedId();
    const list: DeviceInfo[] = DeviceListVM.devices();
    DeviceListVM.selectedDevice = null;
    if (lastId.length === 0) {
      return;
    }
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === lastId) {
        DeviceListVM.setTarget(list[index]);
        return;
      }
    }
  }


  static connectedId(): string {
    const value: string | undefined = AppStorage.get<string>(DeviceKeys.CONNECTED_ID);
    return value === undefined ? '' : value;
  }

  static markConnected(device: DeviceInfo): void {
    DeviceListVM.lastConnectedDeviceId = device.id;
    DeviceListVM.selectedDevice = device;
    AppStorage.setOrCreate(DeviceKeys.CONNECTED_ID, device.id);
    AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, device.name);
  }

  /** 清除当前连接态与设备专属缓存；保留 PENDING 与 selectedDevice，供连接失败后重试。 */
  static clearConnection(): void {
    AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
    AppStorage.setOrCreate(DeviceKeys.CONNECTED_ID, '');
    AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, '');
    AppStorage.setOrCreate(DeviceKeys.FIRMWARE, '');
    AppStorage.setOrCreate(DeviceKeys.MODEL, '');
    AppStorage.setOrCreate(DeviceKeys.BATTERY, 0);
    ControlVM.enterStandby();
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
    if (DeviceListVM.connectedId() === deviceId) {
      if (DeviceListVM.isConnected()) {
        const ok: boolean = await DeviceListVM.disconnect();
        if (!ok && DeviceListVM.isConnected()) {
          return false;
        }
      } else {
        DeviceListVM.clearConnection();
      }
    }
    if (DeviceListVM.lastConnectedDeviceId === deviceId) {
      DeviceListVM.lastConnectedDeviceId = '';
    }
    if (DeviceListVM.selectedDevice !== null && DeviceListVM.selectedDevice.id === deviceId) {
      DeviceListVM.selectedDevice = null;
    }
    DeviceListVM.saveDevices(next);
    if (next.length === 0) {
      AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.IDLE);
    }
    if (!DeviceListVM.isConnected() && DeviceListVM.selectedDevice === null) {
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
        DeviceListVM.clearConnection();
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
    ControlVM.enterStandby();
    AppStorage.setOrCreate(DeviceKeys.PHASE, DeviceListPhase.IDLE);
    AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, false);
    AppStorage.setOrCreate(DeviceKeys.CONNECTED, false);
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
    AppStorage.setOrCreate(DeviceKeys.BATTERY, 0);
    AppStorage.setOrCreate(DeviceKeys.DEVICE_NAME, '');
    AppStorage.setOrCreate(DeviceKeys.DEVICES, '');
    AppStorage.setOrCreate(DeviceKeys.CONNECTED_ID, '');
    AppStorage.setOrCreate(DeviceKeys.TARGET_ID, '');
    AppStorage.setOrCreate(DeviceKeys.TARGET_NAME, '');
    AppStorage.setOrCreate(DeviceKeys.FIRMWARE, '');
    AppStorage.setOrCreate(DeviceKeys.MODEL, '');
    DeviceListVM.selectedDevice = null;
    DeviceListVM.lastConnectedDeviceId = '';
  }
}
