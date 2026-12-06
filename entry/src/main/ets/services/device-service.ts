import { abilityAccessCtrl, bundleManager, Permissions } from '@kit.AbilityKit';
import { ConnectFailure } from '../domain/device-state';
import { DeviceInfo } from '../domain/device-info';
import { StorageService } from './storage';
import { BleConstants, BleScanDevice } from './ble/ble-constants';
import { BleLog } from './ble/ble-log';
import {
  displayNameOf,
  isManufacturerMatch,
  isNameMatch,
  matchScanDevice,
  ScanMatch,
  scanMatchText
} from './ble/ble-scan-match';
import { BleTransport } from './ble/ble-transport';
import { HarmonyBleTransport } from './ble/harmony-ble-transport';
import { PcmLink } from './ble/pcm-link';
import { PcmDeviceInfo, PcmDeviceSnapshot, PcmTempSetting, PcmWorkParams } from './ble/pcm-commands';

/** 一次扫描的结果分类（页面据此选择提示文案）。 */
export enum ScanStatus {
  OK = 0,
  NOT_SUPPORTED = 1,
  BLUETOOTH_OFF = 2,
  PERMISSION_DENIED = 3,
  START_FAILED = 4
}

const BLE_PERMISSION: Permissions = 'ohos.permission.ACCESS_BLUETOOTH';
/** 重扫刷新地址的窗口（比正常搜索短，连接失败后用来快速恢复）。 */
const RESOLVE_WINDOW_MS: number = 5000;

/**
 * 设备接入层（真实 BLE 唯一入口）。
 *
 * 页面与 ViewModel 只调用本类，不直接碰传输层；
 * 内部由 PcmLink 负责协议、HarmonyBleTransport 负责蓝牙读写。
 */
export class DeviceService {
  private static instance: PcmLink | null = null;
  private static transport: BleTransport | null = null;
  /** 最近一次扫描的分类结果与统计（页面提示用，不持久化）。 */
  private static lastStatus: number = ScanStatus.OK;
  private static lastNearby: number = 0;
  private static lastMatched: number = 0;

  static scanStatus(): number {
    return DeviceService.lastStatus;
  }

  /** 最近一次扫描里看到的 BLE 设备总数（含不匹配的）。 */
  static scanNearbyCount(): number {
    return DeviceService.lastNearby;
  }

  static scanMatchedCount(): number {
    return DeviceService.lastMatched;
  }

  /** 本机是否具备 BLE 能力（系统能力 + 蓝牙开关）。 */
  static isBleSupported(): boolean {
    if (!canIUse('SystemCapability.Communication.Bluetooth.Core')) {
      return false;
    }
    const transport: BleTransport = DeviceService.ensureTransport();
    return transport.isAvailable();
  }

  /** 当前是否已获得蓝牙权限（不触发弹窗）。 */
  static isPermissionGranted(): boolean {
    try {
      const info: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const tokenId: number = info.appInfo.accessTokenId;
      const manager = abilityAccessCtrl.createAtManager();
      return manager.checkAccessTokenSync(tokenId, BLE_PERMISSION) ===
        abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (error) {
      BleLog.warn('permission check failed: ' + JSON.stringify(error));
      return false;
    }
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
    if (DeviceService.isPermissionGranted()) {
      return true;
    }
    try {
      const manager = abilityAccessCtrl.createAtManager();
      const result = await manager.requestPermissionsFromUser(context, [BLE_PERMISSION]);
      for (let index = 0; index < result.authResults.length; index++) {
        if (result.authResults[index] === 0) {
          BleLog.info('bluetooth permission granted');
          return true;
        }
      }
      BleLog.warn('bluetooth permission denied: ' + JSON.stringify(result.authResults));
      return false;
    } catch (error) {
      BleLog.warn('bluetooth permission request failed: ' + JSON.stringify(error));
      return false;
    }
  }

  private static ensureTransport(): BleTransport {
    if (DeviceService.transport === null) {
      DeviceService.transport = new HarmonyBleTransport();
    }
    return DeviceService.transport;
  }

  static link(): PcmLink {
    if (DeviceService.instance === null) {
      DeviceService.instance = new PcmLink(DeviceService.ensureTransport());
    }
    return DeviceService.instance;
  }

  /** 扫描设备：在扫描窗口内收集广播，按匹配规则挑选目标。 */
  static async scan(): Promise<DeviceInfo[]> {
    DeviceService.lastStatus = ScanStatus.OK;
    DeviceService.lastNearby = 0;
    DeviceService.lastMatched = 0;
    if (!canIUse('SystemCapability.Communication.Bluetooth.Core')) {
      DeviceService.lastStatus = ScanStatus.NOT_SUPPORTED;
      return [];
    }
    const granted: boolean = await DeviceService.ensurePermission();
    if (!granted) {
      DeviceService.lastStatus = ScanStatus.PERMISSION_DENIED;
      return [];
    }
    if (!DeviceService.isBleSupported()) {
      DeviceService.lastStatus = ScanStatus.BLUETOOTH_OFF;
      return [];
    }
    const all: BleScanDevice[] = [];
    const seen: string[] = [];
    const target: PcmLink = DeviceService.link();
    const started: boolean = await target.scan((device: BleScanDevice) => {
      if (seen.indexOf(device.id) >= 0) {
        return;
      }
      seen.push(device.id);
      all.push(device);
    });
    if (!started) {
      DeviceService.lastStatus = ScanStatus.START_FAILED;
      return [];
    }
    await DeviceService.delay(BleConstants.SCAN_WINDOW_MS);
    target.stopScan();
    return DeviceService.collectMatches(all);
  }

  /**
   * 三轮匹配：
   * 1. 名字（广播名 / 广播数据里的本地名）——可信度最高；
   * 2. 厂商数据特征（工厂名批次，见 ble-scan-match）；
   * 3. 广播里带 FFF0 服务——兜底。
   * 每条结果都写诊断日志，便于真机核对到底收到了什么广播。
   */
  private static collectMatches(all: BleScanDevice[]): DeviceInfo[] {
    const named: BleScanDevice[] = [];
    const manufacturerMatched: BleScanDevice[] = [];
    const serviceOnly: BleScanDevice[] = [];
    for (let index = 0; index < all.length; index++) {
      const device: BleScanDevice = all[index];
      const match: number = matchScanDevice(device);
      BleLog.info('candidate id=' + device.id + ' name="' + device.name + '" rssi=' + device.rssi +
        ' match=' + scanMatchText(match));
      if (isNameMatch(match)) {
        named.push(device);
      } else if (isManufacturerMatch(match)) {
        manufacturerMatched.push(device);
      } else if (match === ScanMatch.SERVICE_FFF0) {
        serviceOnly.push(device);
      }
    }
    let used: BleScanDevice[] = named;
    if (used.length === 0) {
      used = manufacturerMatched;
    }
    if (used.length === 0) {
      used = serviceOnly;
    }
    DeviceService.lastNearby = all.length;
    DeviceService.lastMatched = used.length;
    BleLog.info('scan done: nearby=' + all.length + ' nameMatched=' + named.length +
      ' manufacturerMatched=' + manufacturerMatched.length + ' serviceMatched=' + serviceOnly.length +
      ' used=' + used.length);
    const found: DeviceInfo[] = [];
    for (let index = 0; index < used.length; index++) {
      const device: BleScanDevice = used[index];
      const display: string = displayNameOf(device, matchScanDevice(device));
      // 电量在连接后才可信，这里用 -1 表示“未知”。
      found.push(new DeviceInfo(device.id, display.length > 0 ? display : device.id, -1, false));
    }
    return found;
  }

  /** 连接并初始化。返回 null 表示成功，否则是 ConnectFailure 的原因。 */
  static async connect(deviceId: string): Promise<number | null> {
    if (!DeviceService.isBleSupported()) {
      return ConnectFailure.BLUETOOTH_OFF;
    }
    const granted: boolean = await DeviceService.ensurePermission();
    if (!granted) {
      return ConnectFailure.BLUETOOTH_OFF;
    }
    try {
      BleLog.info('connect requested: ' + deviceId);
      await DeviceService.link().connect(deviceId);
      BleLog.info('connect ok: ' + deviceId);
      return null;
    } catch (error) {
      const message: string = (error as Error).message;
      BleLog.warn('connect failed: ' + message);
      const parsed: number = Number(message);
      if (!isNaN(parsed) && parsed > 0) {
        return parsed;
      }
      return ConnectFailure.GENERIC;
    }
  }

  /**
   * 按展示名重新解析设备地址。
   *
   * HarmonyOS 的 `ScanResult.deviceId` 是虚拟 MAC（底层再做真实地址映射），
   * 会随广播/配对状态轮换；保存过的 ID 过期后连接必然失败。
   * 这里做一次短扫描，用名字（如 `PCM03_405A`）换回当前地址。
   */
  static async resolveAddressByName(name: string): Promise<string> {
    if (name.length === 0) {
      return '';
    }
    const granted: boolean = await DeviceService.ensurePermission();
    if (!granted) {
      return '';
    }
    const target: PcmLink = DeviceService.link();
    const found: string[] = [];
    const seen: string[] = [];
    const started: boolean = await target.scan((device: BleScanDevice) => {
      if (seen.indexOf(device.id) >= 0) {
        return;
      }
      seen.push(device.id);
      const match: number = matchScanDevice(device);
      if (match === ScanMatch.NONE) {
        return;
      }
      if (displayNameOf(device, match) === name) {
        found.push(device.id);
      }
    });
    if (!started) {
      return '';
    }
    await DeviceService.delay(RESOLVE_WINDOW_MS);
    target.stopScan();
    const resolved: string = found.length > 0 ? found[0] : '';
    BleLog.info('resolveAddressByName("' + name + '") -> "' + resolved + '"');
    return resolved;
  }

  static async disconnect(): Promise<boolean> {
    try {
      await DeviceService.link().disconnect();
      return true;
    } catch (error) {
      return false;
    }
  }

  static isConnected(): boolean {
    return DeviceService.link().isConnected();
  }

  // —— 控制命令 ——

  static async setWorkState(mode: number, running: boolean): Promise<boolean> {
    return DeviceService.link().setWorkState(mode, running);
  }

  static async setTemperature(fahrenheit: number): Promise<boolean> {
    return DeviceService.link().setTemperature(fahrenheit);
  }

  static async setWorkParams(preSoak: number, standstill: number, extraction: number,
    flow: number): Promise<boolean> {
    return DeviceService.link().setWorkParams(preSoak, standstill, extraction, flow);
  }

  /** 恢复默认（下发 reset 序列）。 */
  static async resetDevice(): Promise<boolean> {
    return DeviceService.link().resetDevice();
  }

  /** 读回温度设置（保存后的回读校验，规格 4.4 第 3 步）。 */
  static async readTempSetting(): Promise<PcmTempSetting | null> {
    return DeviceService.link().requestTempSetting();
  }

  /** 读回工作参数（保存后的回读校验，规格 4.4 第 4 步）。 */
  static async readWorkParams(): Promise<PcmWorkParams | null> {
    return DeviceService.link().requestWorkParams();
  }

  /** 设备信息（固件/硬件/型号，来自 0x08 回包）。 */
  static deviceInfo(): PcmDeviceInfo | null {
    return DeviceService.link().deviceInfo();
  }

  /** 主动刷新一次状态（回前台、手动刷新）。 */
  static refresh(): void {
    DeviceService.link().requestState().catch(() => {
    });
  }

  static latestSnapshot(): PcmDeviceSnapshot | null {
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
