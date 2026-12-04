import { abilityAccessCtrl, Permissions } from '@kit.AbilityKit';
import { ConnectFailure } from '../domain/device-state';
import { MockConfig } from '../domain/mock-config';
import { MockDeviceInfo } from './mock-device';
import { StorageService } from './storage';
import { BleConstants, BleScanDevice } from './ble/ble-constants';
import { BleTransport } from './ble/ble-transport';
import { HarmonyBleTransport } from './ble/harmony-ble-transport';
import { LoopbackBleTransport } from './ble/loopback-ble-transport';
import { PcmLink } from './ble/pcm-link';
import { PcmDeviceSnapshot, PcmTempSetting, PcmWorkParams } from './ble/pcm-commands';

/** 连接方式：本地演示 / 真实蓝牙。 */
export enum DeviceLinkMode {
  MOCK = 0,
  BLE = 1
}

export class DeviceLinkKeys {
  static readonly MODE: string = 'deviceLinkMode';
}

const BLE_PERMISSION: Permissions = 'ohos.permission.ACCESS_BLUETOOTH';

/**
 * 设备接入层：把“演示模式（本地模拟）”与“真实 BLE”收在同一入口。
 *
 * 页面与 ViewModel 只调用本类，不直接碰传输层；
 * 演示模式保持原有 Mock 时序，真实模式走 PcmLink（协议层 + 蓝牙传输）。
 */
export class DeviceService {
  private static instance: PcmLink | null = null;
  private static transport: BleTransport | null = null;

  static init(): void {
    if (AppStorage.get<number>(DeviceLinkKeys.MODE) === undefined) {
      AppStorage.setOrCreate(DeviceLinkKeys.MODE, DeviceLinkMode.MOCK);
    }
  }

  static mode(): number {
    const value: number | undefined = AppStorage.get<number>(DeviceLinkKeys.MODE);
    return value === undefined ? DeviceLinkMode.MOCK : value;
  }

  static isReal(): boolean {
    return DeviceService.mode() === DeviceLinkMode.BLE;
  }

  static async setMode(mode: number): Promise<void> {
    AppStorage.setOrCreate(DeviceLinkKeys.MODE, mode);
    await StorageService.saveLinkMode(mode);
  }

  /** 本机是否具备 BLE 能力（系统能力 + 蓝牙开关）。 */
  static isBleSupported(): boolean {
    if (!canIUse('SystemCapability.Communication.Bluetooth.Core')) {
      return false;
    }
    const transport: BleTransport = DeviceService.ensureTransport();
    return transport.isAvailable();
  }

  /** 申请蓝牙权限（每次调用都会确认授权结果）。 */
  static async ensurePermission(): Promise<boolean> {
    if (!canIUse('SystemCapability.Communication.Bluetooth.Core')) {
      return false;
    }
    const context = StorageService.appContext();
    if (context === null) {
      return false;
    }
    try {
      const manager = abilityAccessCtrl.createAtManager();
      const result = await manager.requestPermissionsFromUser(context, [BLE_PERMISSION]);
      for (let index = 0; index < result.authResults.length; index++) {
        if (result.authResults[index] === 0) {
          return true;
        }
      }
      return false;
    } catch (error) {
      return false;
    }
  }

  private static ensureTransport(): BleTransport {
    if (DeviceService.transport === null) {
      DeviceService.transport = canIUse('SystemCapability.Communication.Bluetooth.Core')
        ? new HarmonyBleTransport()
        : new LoopbackBleTransport();
    }
    return DeviceService.transport;
  }

  static link(): PcmLink {
    if (DeviceService.instance === null) {
      DeviceService.instance = new PcmLink(DeviceService.ensureTransport());
    }
    return DeviceService.instance;
  }

  /**
   * 扫描设备。
   * 演示模式返回唯一 Mock 设备；真实模式在扫描窗口内收集广播。
   */
  static async scan(): Promise<MockDeviceInfo[]> {
    if (!DeviceService.isReal()) {
      return [
        new MockDeviceInfo(MockConfig.DEVICE_ID, MockConfig.DEVICE_NAME,
          MockConfig.BATTERY_INITIAL, MockConfig.BATTERY_CHARGING)
      ];
    }
    const granted: boolean = await DeviceService.ensurePermission();
    if (!granted) {
      return [];
    }
    const found: MockDeviceInfo[] = [];
    const seen: string[] = [];
    const target: PcmLink = DeviceService.link();
    const started: boolean = await target.scan((device: BleScanDevice) => {
      if (seen.indexOf(device.id) >= 0) {
        return;
      }
      seen.push(device.id);
      // 真实设备的电量在连接后才可信，这里用 -1 表示“未知”。
      found.push(new MockDeviceInfo(device.id, device.name, -1, false));
    });
    if (!started) {
      return [];
    }
    await DeviceService.delay(BleConstants.SCAN_WINDOW_MS);
    target.stopScan();
    return found;
  }

  /**
   * 连接并初始化。
   * 返回 null 表示成功，否则是 ConnectFailure 的原因。
   */
  static async connect(deviceId: string): Promise<number | null> {
    if (!DeviceService.isReal()) {
      return null;
    }
    if (!DeviceService.isBleSupported()) {
      return ConnectFailure.BLUETOOTH_OFF;
    }
    const granted: boolean = await DeviceService.ensurePermission();
    if (!granted) {
      return ConnectFailure.BLUETOOTH_OFF;
    }
    try {
      await DeviceService.link().connect(deviceId);
      return null;
    } catch (error) {
      const message: string = (error as Error).message;
      const parsed: number = Number(message);
      if (!isNaN(parsed) && parsed > 0) {
        return parsed;
      }
      return ConnectFailure.GENERIC;
    }
  }

  static async disconnect(): Promise<boolean> {
    if (!DeviceService.isReal()) {
      return true;
    }
    try {
      await DeviceService.link().disconnect();
      return true;
    } catch (error) {
      return false;
    }
  }

  static isConnected(): boolean {
    if (!DeviceService.isReal()) {
      return true;
    }
    return DeviceService.link().isConnected();
  }

  // —— 控制命令（仅真实模式生效）——

  static async setWorkState(mode: number, running: boolean): Promise<boolean> {
    if (!DeviceService.isReal()) {
      return true;
    }
    return DeviceService.link().setWorkState(mode, running);
  }

  static async setTemperature(fahrenheit: number): Promise<boolean> {
    if (!DeviceService.isReal()) {
      return true;
    }
    return DeviceService.link().setTemperature(fahrenheit);
  }

  static async setWorkParams(preSoak: number, standstill: number, extraction: number,
    flow: number): Promise<boolean> {
    if (!DeviceService.isReal()) {
      return true;
    }
    return DeviceService.link().setWorkParams(preSoak, standstill, extraction, flow);
  }

  /** 恢复默认（真实设备下发 reset 序列；演示模式只改本地）。 */
  static async resetDevice(): Promise<boolean> {
    if (!DeviceService.isReal()) {
      return true;
    }
    return DeviceService.link().resetDevice();
  }

  /** 读回温度设置（保存后的回读校验，规格 4.4 第 3 步）。 */
  static async readTempSetting(): Promise<PcmTempSetting | null> {
    if (!DeviceService.isReal()) {
      return null;
    }
    return DeviceService.link().requestTempSetting();
  }

  /** 读回工作参数（保存后的回读校验，规格 4.4 第 4 步）。 */
  static async readWorkParams(): Promise<PcmWorkParams | null> {
    if (!DeviceService.isReal()) {
      return null;
    }
    return DeviceService.link().requestWorkParams();
  }

  /** 主动刷新一次状态（回前台、手动刷新）。 */
  static refresh(): void {
    if (!DeviceService.isReal()) {
      return;
    }
    DeviceService.link().requestState().catch(() => {
    });
  }

  static latestSnapshot(): PcmDeviceSnapshot | null {
    if (!DeviceService.isReal()) {
      return null;
    }
    return DeviceService.link().latestSnapshot();
  }

  static onSnapshot(listener: (snapshot: PcmDeviceSnapshot) => void): void {
    DeviceService.link().setSnapshotListener(listener);
  }

  static onLinkLost(listener: (reason: number) => void): void {
    DeviceService.link().setLinkLostListener(listener);
  }

  private static delay(milliseconds: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, milliseconds);
    });
  }
}
