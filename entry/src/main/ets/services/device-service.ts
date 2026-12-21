import { abilityAccessCtrl, bundleManager, Permissions } from '@kit.AbilityKit';
import { ConnectFailure } from '../domain/device-state';
import { DeviceInfo } from '../domain/device-info';
import { StorageService } from './storage';
import { BleConstants, BleScanDevice } from './ble/ble-constants';
import { BleLog } from './ble/ble-log';
import { ScanCandidates } from './ble/ble-scan-match';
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
  START_FAILED = 4,
  CANCELED = 5
}

/** 一次扫描会话的最终结果。 */
export interface ScanResult {
  devices: DeviceInfo[];
  status: ScanStatus;
  nearby: number;
}

/** 扫描会话句柄：结果只结算一次，取消是幂等的。 */
export interface ScanSession {
  readonly result: Promise<ScanResult>;
  cancel(): void;
}

class ActiveScanSession implements ScanSession {
  readonly result: Promise<ScanResult>;
  private cancelAction: (() => void) | null;
  private canceled: boolean = false;

  constructor(result: Promise<ScanResult>, cancelAction: (() => void) | null) {
    this.result = result;
    this.cancelAction = cancelAction;
  }

  cancel(): void {
    if (this.canceled) {
      return;
    }
    this.canceled = true;
    const action: (() => void) | null = this.cancelAction;
    this.cancelAction = null;
    if (action !== null) {
      action();
    }
  }
}

interface ErrorWithScanCode {
  code?: number;
}

class ScanTask {
  readonly session: ScanSession;
  readonly candidates: ScanCandidates = new ScanCandidates();
  timerId: number = -1;
  settled: boolean = false;
  scanStarted: boolean = false;
  scanLink: PcmLink | null = null;
  private readonly resolveResult: (result: ScanResult) => void;

  constructor(onCancel: (task: ScanTask) => void) {
    let resolve: (result: ScanResult) => void = () => {
    };
    const result: Promise<ScanResult> = new Promise<ScanResult>((done: (value: ScanResult) => void) => {
      resolve = done;
    });
    this.resolveResult = resolve;
    this.session = new ActiveScanSession(result, () => {
      onCancel(this);
    });
  }

  settle(result: ScanResult): void {
    if (this.settled) {
      return;
    }
    this.settled = true;
    this.clearTimer();
    this.resolveResult(result);
  }

  clearTimer(): void {
    if (this.timerId !== -1) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
  }
}

const BLE_PERMISSION: Permissions = 'ohos.permission.ACCESS_BLUETOOTH';
const SCAN_ERROR_PERMISSION_DENIED: number = 201;
const SCAN_ERROR_NOT_SUPPORTED: number = 801;
const SCAN_ERROR_BLUETOOTH_OFF: number = 2900003;
/**
 * 设备接入层（真实 BLE 唯一入口）。
 *
 * 页面与 ViewModel 只调用本类，不直接碰传输层；
 * 内部由 PcmLink 负责协议、HarmonyBleTransport 负责蓝牙读写。
 */
export class DeviceService {
  private static instance: PcmLink | null = null;
  private static transport: BleTransport | null = null;
  private static activeScan: ScanTask | null = null;
  private static connectAttempt: number = 0;
  private static linkConnectAttempt: number = -1;

  /** 本机是否具备 BLE 能力（系统能力 + 蓝牙开关）。 */
  static isBleSupported(): boolean {
    if (!DeviceService.hasBluetoothCapability()) {
      return false;
    }
    return DeviceService.isBluetoothOn();
  }

  private static hasBluetoothCapability(): boolean {
    return canIUse('SystemCapability.Communication.Bluetooth.Core');
  }

  private static isBluetoothOn(): boolean {
    try {
      const transport: BleTransport = DeviceService.ensureTransport();
      return transport.isAvailable();
    } catch (error) {
      return false;
    }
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
      BleLog.warn('permission check failed');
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
      BleLog.warn('bluetooth permission denied');
      return false;
    } catch (error) {
      BleLog.warn('bluetooth permission request failed');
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

  /** 开始一次新扫描：旧会话立即取消，旧超时器与旧回调不再影响新会话。 */
  static startScan(): ScanSession {
    const previous: ScanTask | null = DeviceService.activeScan;
    if (previous !== null) {
      DeviceService.cancelTask(previous);
    }
    const task: ScanTask = new ScanTask((value: ScanTask): void => {
      DeviceService.cancelTask(value);
    });
    DeviceService.activeScan = task;
    BleLog.info('scan requested');
    DeviceService.runScan(task).catch(() => {
      if (DeviceService.isCurrentScan(task)) {
        DeviceService.finishTask(task, ScanStatus.START_FAILED);
      }
    });
    return task.session;
  }

  /** 取消当前扫描会话（没有会话时无操作）。 */
  static cancelScan(): void {
    const task: ScanTask | null = DeviceService.activeScan;
    if (task !== null) {
      DeviceService.cancelTask(task);
    }
  }

  private static isCurrentScan(task: ScanTask): boolean {
    return DeviceService.activeScan === task && !task.settled;
  }

  private static async runScan(task: ScanTask): Promise<void> {
    try {
      if (!DeviceService.hasBluetoothCapability()) {
        DeviceService.finishTask(task, ScanStatus.NOT_SUPPORTED);
        return;
      }
      let granted: boolean = false;
      try {
        granted = await DeviceService.ensurePermission();
      } catch (error) {
        if (!DeviceService.isCurrentScan(task)) {
          return;
        }
        DeviceService.finishTask(task, DeviceService.scanFailureStatus(error as Object));
        return;
      }
      if (!DeviceService.isCurrentScan(task)) {
        return;
      }
      if (!granted) {
        DeviceService.finishTask(task, ScanStatus.PERMISSION_DENIED);
        return;
      }
      if (!DeviceService.isBluetoothOn()) {
        DeviceService.finishTask(task, ScanStatus.BLUETOOTH_OFF);
        return;
      }
      const link: PcmLink = DeviceService.link();
      task.scanLink = link;
      task.scanStarted = true;
      let started: boolean = false;
      try {
        started = await link.scan((device: BleScanDevice): void => {
          if (!DeviceService.isCurrentScan(task)) {
            return;
          }
          try {
            task.candidates.add(device);
          } catch (error) {
            BleLog.warn('scan candidate ignored');
          }
        });
      } catch (error) {
        if (!DeviceService.isCurrentScan(task)) {
          return;
        }
        DeviceService.finishTask(task, DeviceService.scanFailureStatus(error as Object));
        return;
      }
      if (!DeviceService.isCurrentScan(task)) {
        return;
      }
      if (!started) {
        DeviceService.finishTask(task, ScanStatus.START_FAILED);
        return;
      }
      task.timerId = setTimeout((): void => {
        if (!DeviceService.isCurrentScan(task)) {
          return;
        }
        DeviceService.finishTask(task, ScanStatus.OK);
      }, BleConstants.SCAN_WINDOW_MS);
    } catch (error) {
      if (DeviceService.isCurrentScan(task)) {
        DeviceService.finishTask(task, DeviceService.scanFailureStatus(error as Object));
      }
    }
  }

  private static scanFailureStatus(error: Object): ScanStatus {
    try {
      const detail: ErrorWithScanCode = error as ErrorWithScanCode;
      if (detail.code === SCAN_ERROR_PERMISSION_DENIED) {
        return ScanStatus.PERMISSION_DENIED;
      }
      if (detail.code === SCAN_ERROR_NOT_SUPPORTED) {
        return ScanStatus.NOT_SUPPORTED;
      }
      if (detail.code === SCAN_ERROR_BLUETOOTH_OFF) {
        return ScanStatus.BLUETOOTH_OFF;
      }
    } catch (readError) {
      return ScanStatus.START_FAILED;
    }
    return ScanStatus.START_FAILED;
  }

  private static cancelTask(task: ScanTask): void {
    if (task.settled) {
      return;
    }
    if (DeviceService.activeScan === task) {
      DeviceService.activeScan = null;
      DeviceService.stopTaskScan(task);
    }
    const result: ScanResult = DeviceService.buildResult(task, ScanStatus.CANCELED);
    task.settle(result);
    BleLog.info('scan canceled');
  }

  private static finishTask(task: ScanTask, status: ScanStatus): void {
    if (task.settled) {
      return;
    }
    if (DeviceService.activeScan === task) {
      DeviceService.activeScan = null;
      DeviceService.stopTaskScan(task);
    }
    const result: ScanResult = DeviceService.buildResult(task, status);
    task.settle(result);
    BleLog.info('scan finished status=' + status + ' nearby=' + result.nearby +
      ' matched=' + result.devices.length);
  }

  private static stopTaskScan(task: ScanTask): void {
    if (!task.scanStarted) {
      return;
    }
    task.scanStarted = false;
    const link: PcmLink | null = task.scanLink;
    task.scanLink = null;
    if (link === null) {
      return;
    }
    try {
      link.stopScan();
    } catch (error) {
      BleLog.warn('scan stop failed');
    }
  }

  private static buildResult(task: ScanTask, status: ScanStatus): ScanResult {
    let devices: DeviceInfo[] = [];
    let nearby: number = 0;
    try {
      devices = task.candidates.matches();
    } catch (error) {
      devices = [];
      BleLog.warn('scan matches unavailable');
    }
    try {
      nearby = task.candidates.nearby();
    } catch (error) {
      nearby = 0;
      BleLog.warn('scan nearby unavailable');
    }
    return {
      devices: devices,
      status: status,
      nearby: nearby
    };
  }

  /** 连接并初始化。返回 null 表示成功，否则是 ConnectFailure 的原因。 */
  static async connect(deviceId: string): Promise<number | null> {
    const attempt: number = ++DeviceService.connectAttempt;
    DeviceService.cancelScan();
    if (!DeviceService.hasBluetoothCapability()) {
      BleLog.warn('connect failed: not supported');
      return ConnectFailure.NOT_SUPPORTED;
    }
    let granted: boolean = false;
    try {
      granted = await DeviceService.ensurePermission();
    } catch (error) {
      granted = false;
    }
    if (attempt !== DeviceService.connectAttempt) {
      BleLog.info('connect canceled');
      return ConnectFailure.CANCELED;
    }
    if (!granted) {
      BleLog.warn('connect failed: permission denied');
      return ConnectFailure.PERMISSION_DENIED;
    }
    if (!DeviceService.isBluetoothOn()) {
      BleLog.warn('connect failed: bluetooth off');
      return ConnectFailure.BLUETOOTH_OFF;
    }
    DeviceService.cancelScan();
    if (attempt !== DeviceService.connectAttempt) {
      BleLog.info('connect canceled');
      return ConnectFailure.CANCELED;
    }
    const link: PcmLink = DeviceService.link();
    DeviceService.linkConnectAttempt = attempt;
    try {
      BleLog.info('connect requested');
      await link.connect(deviceId);
    } catch (error) {
      if (DeviceService.linkConnectAttempt === attempt) {
        DeviceService.linkConnectAttempt = -1;
      }
      if (attempt !== DeviceService.connectAttempt) {
        BleLog.info('connect canceled');
        return ConnectFailure.CANCELED;
      }
      const failure: number = DeviceService.connectFailureCode(error as Error);
      BleLog.warn('connect failed: code=' + failure);
      return failure;
    }
    const ownsLink: boolean = DeviceService.linkConnectAttempt === attempt;
    if (ownsLink) {
      DeviceService.linkConnectAttempt = -1;
    }
    if (attempt !== DeviceService.connectAttempt) {
      if (ownsLink) {
        try {
          await link.disconnect();
        } catch (error) {
          // 旧连接清理失败不覆盖取消结果。
        }
      }
      BleLog.info('connect canceled');
      return ConnectFailure.CANCELED;
    }
    BleLog.info('connect ok');
    return null;
  }

  private static connectFailureCode(error: Error): number {
    try {
      const message: string = error.message;
      const parsed: number = Number(message);
      if (!isNaN(parsed) && parsed > 0 && parsed <= 999 && Math.floor(parsed) === parsed) {
        return parsed;
      }
    } catch (parseError) {
      return ConnectFailure.GENERIC;
    }
    return ConnectFailure.GENERIC;
  }

  static async disconnect(): Promise<boolean> {
    DeviceService.connectAttempt += 1;
    DeviceService.linkConnectAttempt = -1;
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
}
