import { ble, access, constant } from '@kit.ConnectivityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { ConnectFailure } from '../../domain/device-state';
import { AdvInfo, parseAdvData } from './ble-adv';
import { BleConstants, BleScanDevice } from './ble-constants';
import { BleLog } from './ble-log';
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
function toHexText(bytes: number[]): string {
  let text: string = '';
  for (let index = 0; index < bytes.length; index++) {
    const value: number = bytes[index] & 0xff;
    text += (value < 16 ? '0' : '') + value.toString(16);
  }
  return text;
}

function toBytes(buffer: ArrayBuffer): number[] {
  const view: Uint8Array = new Uint8Array(buffer);
  const bytes: number[] = [];
  for (let index = 0; index < view.length; index++) {
    bytes.push(view[index]);
  }
  return bytes;
}

/** 设备 ID 必须是蓝牙地址（AA:BB:CC:DD:EE:FF），否则底层只会返回 401。 */
function isBluetoothAddress(deviceId: string): boolean {
  if (deviceId.length !== 17) {
    return false;
  }
  for (let index = 0; index < deviceId.length; index++) {
    const code: string = deviceId.substring(index, index + 1);
    const isSeparator: boolean = index % 3 === 2;
    if (isSeparator) {
      if (code !== ':' && code !== '-') {
        return false;
      }
      continue;
    }
    const isHex: boolean = (code >= '0' && code <= '9') || (code >= 'a' && code <= 'f') || (code >= 'A' && code <= 'F');
    if (!isHex) {
      return false;
    }
  }
  return true;
}

/** 等链路上报 STATE_CONNECTED 的上限（真机通常 1–3 s）。 */
const CONNECT_TIMEOUT_MS: number = 12000;

/**
 * HarmonyOS 真实 BLE 传输（@kit.ConnectivityKit）。
 *
 * - 扫描：不加过滤器，按广播名 / 广播数据里的本地名 / FFF0 服务匹配（见 ble-scan-match）；
 * - 连接：createGattClientDevice → connect → 等 STATE_CONNECTED → getServices；
 * - 特征：服务 FFF0，通知 FFF1，写入 FFF2，写类型 withoutResponse（A/B）；
 * - MTU：请求 247，按 ATT 头 3 字节换算单次负载（B）。
 *
 * 真机注意：`startBLEScan` 的 filters 不能传空数组（native 会返回 401 Invalid parameter），
 * 无过滤器时必须传 null。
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
  private connectResolver: ((connected: boolean) => void) | null = null;
  private connectTimerId: number = -1;
  private mtuResolver: ((mtu: number) => void) | null = null;
  private currentMtu: number = BleConstants.DEFAULT_MTU;
  private connected: boolean = false;
  private foundCount: number = 0;

  isAvailable(): boolean {
    try {
      const state: access.BluetoothState = access.getState();
      if (state !== access.BluetoothState.STATE_ON) {
        BleLog.warn('bluetooth state=' + state + ' (not ON)');
        return false;
      }
      return true;
    } catch (error) {
      // 无权限或蓝牙服务不可用时按不可用处理。
      const failure: BusinessError = error as BusinessError;
      BleLog.warn('bluetooth state unavailable: ' + failure.code + ' ' + failure.message);
      return false;
    }
  }

  async startScan(listener: ScanListener): Promise<boolean> {
    if (!this.isAvailable()) {
      BleLog.warn('scan skipped: bluetooth not available');
      return false;
    }
    this.scanListener = listener;
    this.foundCount = 0;
    const callback = (results: Array<ble.ScanResult>): void => {
      for (let index = 0; index < results.length; index++) {
        this.handleScanResult(results[index]);
      }
    };
    this.deviceFindCallback = callback;
    try {
      ble.on('BLEDeviceFind', callback);
    } catch (error) {
      BleLog.warn('subscribe BLEDeviceFind failed: ' + JSON.stringify(error));
      this.stopScan();
      return false;
    }
    // 优先用扩展扫描（BLE 5 扩展广播只有打开它才会上报），被拒绝时回退到普通扫描。
    if (this.tryStartScan(true)) {
      BleLog.info('scan started (extended): prefix=' + BleConstants.ADV_NAME_PREFIXES.join('/') + ', window=' +
        BleConstants.SCAN_WINDOW_MS + 'ms');
      return true;
    }
    if (this.tryStartScan(false)) {
      BleLog.info('scan started (legacy): prefix=' + BleConstants.ADV_NAME_PREFIXES.join('/') + ', window=' +
        BleConstants.SCAN_WINDOW_MS + 'ms');
      return true;
    }
    this.stopScan();
    return false;
  }

  private static scanOptions(extended: boolean): ble.ScanOptions {
    const options: ble.ScanOptions = {
      interval: 0,
      dutyMode: ble.ScanDuty.SCAN_MODE_LOW_LATENCY,
      matchMode: ble.MatchMode.MATCH_MODE_AGGRESSIVE,
      phyType: ble.PhyType.PHY_LE_ALL_SUPPORTED,
      reportMode: ble.ScanReportMode.NORMAL
    };
    // `isExtended` 自 API 26 起提供，兼容基线是 6.1.0(23)：低版本设备不设置该字段，
    // 否则低版本会直接报参数错误（真机上相当于丢掉整个扫描）。
    if (deviceInfo.apiAvailable('26.0.0')) {
      options.isExtended = extended;
    }
    return options;
  }

  /** 启动一次扫描；空数组会被底层判为非法参数（401），无过滤器必须传 null。 */
  private tryStartScan(extended: boolean): boolean {
    try {
      ble.startBLEScan(null, HarmonyBleTransport.scanOptions(extended));
      return true;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      BleLog.warn('scan start failed (extended=' + extended + '): ' + failure.code + ' ' + failure.message);
      return false;
    }
  }

  /** 单条扫描结果：解析广播 + 打印明细（真机定位靠这条日志）。 */
  private handleScanResult(result: ble.ScanResult): void {
    this.foundCount++;
    const name: string = result.deviceName === undefined ? '' : result.deviceName;
    let adv: AdvInfo = parseAdvData(result.data);
    BleLog.info('scan #' + this.foundCount + ' id=' + result.deviceId + ' name="' + name + '" rssi=' + result.rssi +
      ' connectable=' + result.connectable + ' ' + adv.describe());
    const listener: ScanListener | null = this.scanListener;
    if (listener !== null) {
      listener(new BleScanDevice(result.deviceId, name, result.rssi, adv.names, adv.serviceUuids, adv.hex,
        adv.manufacturerIds, adv.manufacturerPayloads, result.connectable === true));
    }
  }

  stopScan(): void {
    const callback = this.deviceFindCallback;
    this.deviceFindCallback = null;
    if (callback !== null) {
      try {
        ble.off('BLEDeviceFind', callback);
      } catch (error) {
        // 忽略取消注册失败。
      }
    }
    try {
      ble.stopBLEScan();
      BleLog.info('scan stopped, ' + this.foundCount + ' report(s) seen');
    } catch (error) {
      // 未在扫描时停止会抛错，忽略。
    }
  }

  async connect(deviceId: string): Promise<number> {
    await this.disconnect();
    if (!isBluetoothAddress(deviceId)) {
      // 非蓝牙地址直接判为链路失败，不要把 401 当成“服务缺失”。
      BleLog.warn('connect rejected: not a bluetooth address: ' + deviceId);
      return ConnectFailure.LINK_FAILED;
    }
    try {
      const device: ble.GattClientDevice = ble.createGattClientDevice(deviceId);
      this.device = device;
      this.connectionCallback = (state: ble.BLEConnectionChangeState): void => {
        // STATE_CONNECTING / STATE_DISCONNECTING 只是过程态：当成结果会让刚发起的连接被立刻取消。
        const profileState: number = state.state;
        BleLog.info('connection state change: ' + profileState);
        if (profileState === constant.ProfileConnectionState.STATE_CONNECTED) {
          this.connected = true;
          this.resolveConnect(true);
          const listener: ConnectionListener | null = this.connectionListener;
          if (listener !== null) {
            listener(true, profileState);
          }
        } else if (profileState === constant.ProfileConnectionState.STATE_DISCONNECTED) {
          this.connected = false;
          this.resolveConnect(false);
          const listener: ConnectionListener | null = this.connectionListener;
          if (listener !== null) {
            listener(false, profileState);
          }
        }
      };
      device.on('BLEConnectionStateChange', this.connectionCallback);
      this.changeCallback = (characteristic: ble.BLECharacteristic): void => {
        const listener: BytesListener | null = this.bytesListener;
        if (listener === null) {
          return;
        }
        if (this.notifyChar !== null &&
          !uuidMatches(characteristic.characteristicUuid, shortOf(this.notifyChar.characteristicUuid))) {
          return;
        }
        const received: number[] = toBytes(characteristic.characteristicValue);
        BleLog.info('rx< ' + toHexText(received));
        listener(received);
      };
      device.on('BLECharacteristicChange', this.changeCallback);
      this.mtuCallback = (mtu: number): void => {
        this.currentMtu = mtu;
        BleLog.info('mtu changed: ' + mtu);
        const resolver: ((mtu: number) => void) | null = this.mtuResolver;
        if (resolver !== null) {
          this.mtuResolver = null;
          resolver(mtu);
        }
      };
      device.on('BLEMtuChange', this.mtuCallback);

      const reached: boolean = await new Promise<boolean>((resolve: (value: boolean) => void) => {
        this.connectResolver = resolve;
        this.connectTimerId = setTimeout(() => {
          BleLog.warn('connect wait timeout after ' + CONNECT_TIMEOUT_MS + 'ms');
          this.resolveConnect(false);
        }, CONNECT_TIMEOUT_MS);
        BleLog.info('connecting to ' + deviceId);
        device.connect();
      });
      if (!reached) {
        BleLog.warn('connect failed: no STATE_CONNECTED');
        await this.disconnect();
        return ConnectFailure.LINK_FAILED;
      }
      const discovered: number = await this.discover(device);
      if (discovered !== ConnectFailure.NONE) {
        await this.disconnect();
        return discovered;
      }
      this.connected = true;
      return ConnectFailure.NONE;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      BleLog.warn('connect error: ' + failure.code + ' ' + failure.message);
      await this.disconnect();
      return ConnectFailure.LINK_FAILED;
    }
  }

  private resolveConnect(connected: boolean): void {
    const resolver: ((connected: boolean) => void) | null = this.connectResolver;
    if (resolver === null) {
      return;
    }
    this.connectResolver = null;
    if (this.connectTimerId >= 0) {
      clearTimeout(this.connectTimerId);
      this.connectTimerId = -1;
    }
    resolver(connected);
  }

  /** 服务发现 + 通知订阅 + MTU 协商；返回 ConnectFailure 码（0 = 成功）。 */
  private async discover(device: ble.GattClientDevice): Promise<number> {
    let services: Array<ble.GattService> = [];
    try {
      services = await device.getServices();
    } catch (error) {
      BleLog.warn('service discovery failed: ' + JSON.stringify(error));
      return ConnectFailure.SERVICES_UNAVAILABLE;
    }
    let writeChar: ble.BLECharacteristic | null = null;
    let notifyChar: ble.BLECharacteristic | null = null;
    for (let s = 0; s < services.length; s++) {
      const service: ble.GattService = services[s];
      BleLog.info('service ' + service.serviceUuid + ' chars=' + service.characteristics.length);
      if (!uuidMatches(service.serviceUuid, 'fff0')) {
        continue;
      }
      for (let c = 0; c < service.characteristics.length; c++) {
        const characteristic: ble.BLECharacteristic = service.characteristics[c];
        const props: ble.GattProperties | undefined = characteristic.properties;
        const propText: string = props === undefined ? '?' :
          ('notify=' + (props.notify === true) + ',indicate=' + (props.indicate === true) +
            ',write=' + (props.write === true) + ',writeNoResponse=' + (props.writeNoResponse === true) +
            ',read=' + (props.read === true));
        BleLog.info('  characteristic ' + characteristic.characteristicUuid + ' ' + propText);
        if (uuidMatches(characteristic.characteristicUuid, 'fff1')) {
          notifyChar = characteristic;
        } else if (uuidMatches(characteristic.characteristicUuid, 'fff2')) {
          writeChar = characteristic;
        }
      }
    }
    if (writeChar === null || notifyChar === null) {
      BleLog.warn('fff0/fff1/fff2 not found (write=' + (writeChar !== null) + ' notify=' + (notifyChar !== null) + ')');
      return ConnectFailure.SERVICES_UNAVAILABLE;
    }
    this.writeChar = writeChar;
    this.notifyChar = notifyChar;
    await this.negotiateMtu(device);
    // 订阅必须带上 CCCD 描述符；真机上若与 MTU 协商撞车会超时（2900099），失败重试一次。
    let subscribed: boolean = false;
    for (let attempt = 1; attempt <= 2 && !subscribed; attempt++) {
      try {
        await device.setCharacteristicChangeNotification(HarmonyBleTransport.notifyTarget(notifyChar), true);
        subscribed = true;
        BleLog.info('notify enabled on ' + notifyChar.characteristicUuid + ' (attempt ' + attempt + ')');
      } catch (error) {
        BleLog.warn('notify subscribe attempt ' + attempt + ' failed: ' + JSON.stringify(error));
        await HarmonyBleTransport.sleep(300);
      }
    }
    if (!subscribed) {
      return ConnectFailure.NOTIFY_FAILED;
    }
    return ConnectFailure.NONE;
  }

  private static sleep(milliseconds: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, milliseconds);
    });
  }

  /** MTU 协商：等 BLEMtuChange 回调（最多 2 s），避免和 CCCD 写在 ATT 层互相打断。 */
  private async negotiateMtu(device: ble.GattClientDevice): Promise<void> {
    const changed: Promise<number> = new Promise<number>((resolve: (value: number) => void) => {
      this.mtuResolver = resolve;
    });
    try {
      device.setBLEMtuSize(BleConstants.REQUEST_MTU);
    } catch (error) {
      BleLog.warn('mtu request failed: ' + JSON.stringify(error));
      this.mtuResolver = null;
      return;
    }
    const timeout: Promise<number> = new Promise<number>((resolve: (value: number) => void) => {
      setTimeout(() => {
        resolve(BleConstants.DEFAULT_MTU);
      }, 2000);
    });
    const mtu: number = await Promise.race([changed, timeout]);
    this.mtuResolver = null;
    BleLog.info('mtu settle: ' + mtu);
  }

  /** 通知订阅用的特征：把 CCCD 描述符（0x2902 = 0x0001 notify）显式填进去。 */
  private static notifyTarget(source: ble.BLECharacteristic): ble.BLECharacteristic {
    const props: ble.GattProperties | undefined = source.properties;
    const notify: boolean = props !== undefined && props.notify === true;
    const indicate: boolean = props !== undefined && props.indicate === true;
    const value: Uint8Array = new Uint8Array(2);
    // 只有 indicate 时 CCCD 必须写 0x0002，否则设备无法回包。
    value[0] = (indicate && !notify) ? 0x02 : 0x01;
    value[1] = 0x00;
    const descriptor: ble.BLEDescriptor = {
      serviceUuid: source.serviceUuid,
      characteristicUuid: source.characteristicUuid,
      descriptorUuid: BleConstants.CCCD_UUID,
      descriptorValue: value.buffer
    };
    const target: ble.BLECharacteristic = {
      serviceUuid: source.serviceUuid,
      characteristicUuid: source.characteristicUuid,
      characteristicValue: new Uint8Array(0).buffer,
      descriptors: [descriptor]
    };
    return target;
  }

  async disconnect(): Promise<void> {
    const device: ble.GattClientDevice | null = this.device;
    this.device = null;
    this.writeChar = null;
    this.notifyChar = null;
    this.connected = false;
    this.connectResolver = null;
    this.mtuResolver = null;
    if (this.connectTimerId >= 0) {
      clearTimeout(this.connectTimerId);
      this.connectTimerId = -1;
    }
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
      BleLog.info('disconnected');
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
    const buffer: ArrayBuffer = new Uint8Array(bytes).buffer;
    const characteristic: ble.BLECharacteristic = {
      serviceUuid: target.serviceUuid,
      characteristicUuid: target.characteristicUuid,
      characteristicValue: buffer,
      descriptors: []
    };
    // 优先无响应写（协议证据是 withoutResponse，且 FFF2 属性只声明 writeNoResponse）；
    // 失败再退到带响应写。
    const types: ble.GattWriteType[] = [ble.GattWriteType.WRITE_NO_RESPONSE, ble.GattWriteType.WRITE];
    for (let index = 0; index < types.length; index++) {
      try {
        await device.writeCharacteristicValue(characteristic, types[index]);
        BleLog.info('tx> (' + (types[index] === ble.GattWriteType.WRITE ? 'ack' : 'noack') + ') ' + toHexText(bytes));
        return true;
      } catch (error) {
        const failure: BusinessError = error as BusinessError;
        BleLog.warn('write failed (type=' + types[index] + '): ' + failure.code + ' ' + failure.message);
      }
    }
    return false;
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
