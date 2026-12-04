import { ble, access, constant } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { BleConstants, BleScanDevice, isSupportedAdvName } from './ble-constants';
import { BleTransport, BytesListener, ConnectionListener, ScanListener } from './ble-transport';

/** UUID 归一化比较：允许短码（FFF0）与 128 位全码混用。 */
function uuidMatches(uuid: string, shortUuid: string): boolean {
  const lower: string = uuid.toLowerCase();
  if (lower === shortUuid) {
    return true;
  }
  return lower.startsWith('0000' + shortUuid + '-');
}

function shortOf(uuid: string): string {
  return uuid.substring(4, 8).toLowerCase();
}

/** ArrayBuffer → number[]（ArkTS 不允许 Uint8Array 直接当 number[] 用）。 */
function toBytes(buffer: ArrayBuffer): number[] {
  const view: Uint8Array = new Uint8Array(buffer);
  const bytes: number[] = [];
  for (let index = 0; index < view.length; index++) {
    bytes.push(view[index]);
  }
  return bytes;
}

/**
 * HarmonyOS 真实 BLE 传输（@kit.ConnectivityKit）。
 *
 * - 扫描：不加过滤器，按广播名前缀过滤（A：BL_PCM03 / M14PRO）；
 * - 连接：createGattClientDevice → connect → getServices；
 * - 特征：服务 FFF0，通知 FFF1，写入 FFF2，写类型 withoutResponse（A/B）；
 * - MTU：请求 247，按 ATT 头 3 字节换算单次负载（B）。
 */
export class HarmonyBleTransport implements BleTransport {
  private device: ble.GattClientDevice | null = null;
  private writeChar: ble.BLECharacteristic | null = null;
  private notifyChar: ble.BLECharacteristic | null = null;
  private scanListener: ScanListener | null = null;
  private bytesListener: BytesListener | null = null;
  private connectionListener: ConnectionListener | null = null;
  private deviceFindCallback: ((results: Array<ble.ScanResult>) => void) | null = null;
  private connectionCallback: ((state: ble.BLEConnectionChangeState) => void) | null = null;
  private changeCallback: ((characteristic: ble.BLECharacteristic) => void) | null = null;
  private mtuCallback: ((mtu: number) => void) | null = null;
  private currentMtu: number = BleConstants.DEFAULT_MTU;
  private connected: boolean = false;

  isAvailable(): boolean {
    try {
      return access.getState() === access.BluetoothState.STATE_ON;
    } catch (error) {
      // 无权限或蓝牙服务不可用时按不可用处理。
      return false;
    }
  }

  async startScan(listener: ScanListener): Promise<boolean> {
    if (!this.isAvailable()) {
      return false;
    }
    this.scanListener = listener;
    const callback = (results: Array<ble.ScanResult>): void => {
      for (let index = 0; index < results.length; index++) {
        const result: ble.ScanResult = results[index];
        if (!isSupportedAdvName(result.deviceName)) {
          continue;
        }
        const target: ScanListener | null = this.scanListener;
        if (target !== null) {
          target(new BleScanDevice(result.deviceId, result.deviceName, result.rssi));
        }
      }
    };
    this.deviceFindCallback = callback;
    try {
      ble.on('BLEDeviceFind', callback);
      const options: ble.ScanOptions = {
        dutyMode: ble.ScanDuty.SCAN_MODE_LOW_LATENCY,
        matchMode: ble.MatchMode.MATCH_MODE_AGGRESSIVE
      };
      ble.startBLEScan([], options);
      return true;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      console.warn('BLE scan failed: ' + failure.code + ' ' + failure.message);
      this.stopScan();
      return false;
    }
  }

  stopScan(): void {
    try {
      const callback = this.deviceFindCallback;
      if (callback !== null) {
        ble.off('BLEDeviceFind', callback);
      }
    } catch (error) {
      // 忽略取消注册失败。
    }
    this.deviceFindCallback = null;
    try {
      ble.stopBLEScan();
    } catch (error) {
      // 未在扫描时停止会抛错，忽略。
    }
  }

  async connect(deviceId: string): Promise<boolean> {
    await this.disconnect();
    try {
      const device: ble.GattClientDevice = ble.createGattClientDevice(deviceId);
      this.device = device;
      const connectionCallback = (state: ble.BLEConnectionChangeState): void => {
        const isConnected: boolean = state.state === constant.ProfileConnectionState.STATE_CONNECTED;
        this.connected = isConnected;
        const listener: ConnectionListener | null = this.connectionListener;
        if (listener !== null) {
          listener(isConnected, state.state);
        }
      };
      this.connectionCallback = connectionCallback;
      device.on('BLEConnectionStateChange', connectionCallback);
      const changeCallback = (characteristic: ble.BLECharacteristic): void => {
        const listener: BytesListener | null = this.bytesListener;
        if (listener === null) {
          return;
        }
        if (this.notifyChar !== null &&
          !uuidMatches(characteristic.characteristicUuid, shortOf(this.notifyChar.characteristicUuid))) {
          return;
        }
        listener(toBytes(characteristic.characteristicValue));
      };
      this.changeCallback = changeCallback;
      device.on('BLECharacteristicChange', changeCallback);
      const mtuCallback = (mtu: number): void => {
        this.currentMtu = mtu;
      };
      this.mtuCallback = mtuCallback;
      device.on('BLEMtuChange', mtuCallback);

      device.connect();
      const ready: boolean = await this.discover(device);
      if (!ready) {
        await this.disconnect();
        return false;
      }
      this.connected = true;
      return true;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      console.warn('BLE connect failed: ' + failure.code + ' ' + failure.message);
      await this.disconnect();
      return false;
    }
  }

  /** 服务发现 + 通知订阅 + MTU 协商（失败即连接不可用）。 */
  private async discover(device: ble.GattClientDevice): Promise<boolean> {
    let services: Array<ble.GattService> = [];
    try {
      services = await device.getServices();
    } catch (error) {
      console.warn('BLE service discovery failed: ' + JSON.stringify(error));
      return false;
    }
    let writeChar: ble.BLECharacteristic | null = null;
    let notifyChar: ble.BLECharacteristic | null = null;
    for (let s = 0; s < services.length; s++) {
      const service: ble.GattService = services[s];
      if (!uuidMatches(service.serviceUuid, 'fff0')) {
        continue;
      }
      for (let c = 0; c < service.characteristics.length; c++) {
        const characteristic: ble.BLECharacteristic = service.characteristics[c];
        if (uuidMatches(characteristic.characteristicUuid, 'fff1')) {
          notifyChar = characteristic;
        } else if (uuidMatches(characteristic.characteristicUuid, 'fff2')) {
          writeChar = characteristic;
        }
      }
    }
    if (writeChar === null || notifyChar === null) {
      return false;
    }
    this.writeChar = writeChar;
    this.notifyChar = notifyChar;
    try {
      // MTU 协商与通知订阅都可能失败：失败即按“无法访问所需特征”处理。
      device.setBLEMtuSize(BleConstants.REQUEST_MTU);
    } catch (error) {
      console.warn('BLE MTU request failed: ' + JSON.stringify(error));
    }
    try {
      await device.setCharacteristicChangeNotification(notifyChar, true);
    } catch (error) {
      console.warn('BLE notify failed: ' + JSON.stringify(error));
      return false;
    }
    return true;
  }

  async disconnect(): Promise<void> {
    const device: ble.GattClientDevice | null = this.device;
    this.device = null;
    this.writeChar = null;
    this.notifyChar = null;
    this.connected = false;
    this.currentMtu = BleConstants.DEFAULT_MTU;
    if (device === null) {
      return;
    }
    try {
      const connectionCallback = this.connectionCallback;
      if (connectionCallback !== null) {
        device.off('BLEConnectionStateChange', connectionCallback);
      }
      const changeCallback = this.changeCallback;
      if (changeCallback !== null) {
        device.off('BLECharacteristicChange', changeCallback);
      }
      const mtuCallback = this.mtuCallback;
      if (mtuCallback !== null) {
        device.off('BLEMtuChange', mtuCallback);
      }
      device.disconnect();
      device.close();
    } catch (error) {
      // 断开失败不阻塞界面。
    }
    this.connectionCallback = null;
    this.changeCallback = null;
    this.mtuCallback = null;
  }

  async write(bytes: number[]): Promise<boolean> {
    const device: ble.GattClientDevice | null = this.device;
    const target: ble.BLECharacteristic | null = this.writeChar;
    if (device === null || target === null || !this.connected) {
      return false;
    }
    try {
      const buffer: ArrayBuffer = new Uint8Array(bytes).buffer;
      const characteristic: ble.BLECharacteristic = {
        serviceUuid: target.serviceUuid,
        characteristicUuid: target.characteristicUuid,
        characteristicValue: buffer,
        descriptors: []
      };
      await device.writeCharacteristicValue(characteristic, ble.GattWriteType.WRITE_NO_RESPONSE);
      return true;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      console.warn('BLE write failed: ' + failure.code + ' ' + failure.message);
      return false;
    }
  }

  onNotification(listener: BytesListener): void {
    this.bytesListener = listener;
  }

  onConnectionChange(listener: ConnectionListener): void {
    this.connectionListener = listener;
  }

  payloadSize(): number {
    return Math.max(BleConstants.ATT_HEADER + 1, this.currentMtu - BleConstants.ATT_HEADER);
  }
}
