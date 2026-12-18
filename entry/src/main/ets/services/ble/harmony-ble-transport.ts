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
const WRITE_TIMEOUT_MS: number = 4000;

/** 每次连接独占回调、特征和等待项。关闭后平台仍可能投递旧事件。 */
class GattSession {
  readonly device: ble.GattClientDevice;
  connected: boolean = false;
  mtu: number = BleConstants.DEFAULT_MTU;
  writeChar: ble.BLECharacteristic | null = null;
  connectionCallback: ((state: ble.BLEConnectionChangeState) => void) | null = null;
  changeCallback: ((characteristic: ble.BLECharacteristic) => void) | null = null;
  mtuCallback: ((mtu: number) => void) | null = null;
  connectResolver: (() => void) | null = null;
  mtuResolver: (() => void) | null = null;
  private waits: Set<() => void> = new Set<() => void>();

  constructor(device: ble.GattClientDevice) {
    this.device = device;
  }

  /** 先注册取消操作再调用平台，兼容同步回调和永不返回的原生 Promise。 */
  wait<T>(timeout: number, start: (resolve: (value: T) => void, reject: (error: Error) => void) => void): Promise<T> {
    return new Promise<T>((resolve, reject) => {
      let timer: number = -1;
      const fail = (error: Error): void => {
        if (this.waits.delete(cancel)) {
          clearTimeout(timer);
          reject(error);
        }
      };
      const cancel = (): void => fail(new Error('GATT session closed'));
      this.waits.add(cancel);
      timer = setTimeout(() => fail(new Error('GATT timeout')), timeout);
      try {
        start((value: T): void => {
          if (this.waits.delete(cancel)) {
            clearTimeout(timer);
            resolve(value);
          }
        }, fail);
      } catch (error) {
        fail(error as Error);
      }
    });
  }

  delay(milliseconds: number): Promise<void> {
    return new Promise<void>((resolve) => {
      const finish = (): void => {
        this.waits.delete(finish);
        clearTimeout(timer);
        resolve();
      };
      const timer: number = setTimeout(finish, milliseconds);
      this.waits.add(finish);
    });
  }

  cancelAll(): void {
    this.connected = false;
    this.connectResolver = null;
    this.mtuResolver = null;
    this.waits.forEach((cancel: () => void) => cancel());
  }
}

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
  private session: GattSession | null = null;
  private scanListener: ScanListener | null = null;
  private bytesListener: BytesListener | null = null;
  private connectionListener: ConnectionListener | null = null;
  private deviceFindCallback: ((results: Array<ble.ScanResult>) => void) | null = null;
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
    this.closeSession();
    if (!isBluetoothAddress(deviceId)) {
      // 非蓝牙地址直接判为链路失败，不要把 401 当成“服务缺失”。
      BleLog.warn('connect rejected: not a bluetooth address: ' + deviceId);
      return ConnectFailure.LINK_FAILED;
    }
    let session: GattSession;
    try {
      session = new GattSession(ble.createGattClientDevice(deviceId));
    } catch (error) {
      return ConnectFailure.LINK_FAILED;
    }
    this.session = session;
    const device: ble.GattClientDevice = session.device;
    try {
      session.connectionCallback = (state: ble.BLEConnectionChangeState): void => {
        if (this.session !== session) {
          return;
        }
        // STATE_CONNECTING / STATE_DISCONNECTING 只是过程态：当成结果会让刚发起的连接被立刻取消。
        const profileState: number = state.state;
        BleLog.info('connection state change: ' + profileState);
        if (profileState === constant.ProfileConnectionState.STATE_CONNECTED) {
          if (session.connected || session.connectResolver === null) {
            return;
          }
          session.connected = true;
          session.connectResolver();
          session.connectResolver = null;
          const listener: ConnectionListener | null = this.connectionListener;
          if (listener !== null) {
            listener(true, profileState);
          }
        } else if (profileState === constant.ProfileConnectionState.STATE_DISCONNECTED) {
          this.closeSession();
          const listener: ConnectionListener | null = this.connectionListener;
          if (listener !== null) {
            listener(false, profileState);
          }
        }
      };
      session.changeCallback = (characteristic: ble.BLECharacteristic): void => {
        const listener: BytesListener | null = this.bytesListener;
        if (this.session !== session || !session.connected || listener === null ||
          !uuidMatches(characteristic.characteristicUuid, 'fff1')) {
          return;
        }
        const received: number[] = toBytes(characteristic.characteristicValue);
        BleLog.info('rx< ' + toHexText(received));
        listener(received);
      };
      session.mtuCallback = (mtu: number): void => {
        if (this.session !== session || !session.connected) {
          return;
        }
        session.mtu = mtu;
        if (session.mtuResolver !== null) {
          session.mtuResolver();
          session.mtuResolver = null;
        }
      };
      device.on('BLECharacteristicChange', session.changeCallback);
      device.on('BLEMtuChange', session.mtuCallback);
      device.on('BLEConnectionStateChange', session.connectionCallback);
      if (this.session !== session) {
        return ConnectFailure.LINK_FAILED;
      }
      await session.wait<void>(CONNECT_TIMEOUT_MS, (resolve) => {
        session.connectResolver = resolve;
        device.connect();
      });
      if (this.session !== session) {
        return ConnectFailure.LINK_FAILED;
      }
      const discovered: number = await this.discover(session);
      if (this.session !== session) {
        return ConnectFailure.LINK_FAILED;
      }
      if (discovered !== ConnectFailure.NONE) {
        this.closeSession();
      }
      return discovered;
    } catch (error) {
      if (this.session === session) {
        this.closeSession();
        BleLog.warn('connect failed: ' + String(error));
      }
      return ConnectFailure.LINK_FAILED;
    }
  }

  /** 服务发现 + 通知订阅 + MTU 协商；返回 ConnectFailure 码（0 = 成功）。 */
  private async discover(session: GattSession): Promise<number> {
    const device: ble.GattClientDevice = session.device;
    let services: Array<ble.GattService> = [];
    try {
      services = await session.wait<ble.GattService[]>(CONNECT_TIMEOUT_MS, (resolve, reject) => {
        device.getServices().then(resolve, reject);
      });
      if (this.session !== session) {
        return ConnectFailure.LINK_FAILED;
      }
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
    await this.negotiateMtu(session);
    const target: ble.BLECharacteristic = HarmonyBleTransport.notifyTarget(notifyChar);
    // 订阅必须带上 CCCD 描述符；真机上若与 MTU 协商撞车会超时（2900099），失败重试一次。
    for (let attempt = 1; attempt <= 2; attempt++) {
      if (this.session !== session) {
        return ConnectFailure.LINK_FAILED;
      }
      try {
        await session.wait<void>(CONNECT_TIMEOUT_MS, (resolve, reject) => {
          device.setCharacteristicChangeNotification(target, true).then(resolve, reject);
        });
        if (this.session !== session) {
          return ConnectFailure.LINK_FAILED;
        }
        session.writeChar = writeChar;
        return ConnectFailure.NONE;
      } catch (error) {
        if (this.session !== session) {
          return ConnectFailure.LINK_FAILED;
        }
        BleLog.warn('notify subscribe attempt ' + attempt + ' failed: ' + String(error));
        if (attempt === 1) {
          await session.delay(300);
        }
      }
    }
    return ConnectFailure.NOTIFY_FAILED;
  }

  /** MTU 协商：等 BLEMtuChange 回调（最多 2 s），避免和 CCCD 写在 ATT 层互相打断。 */
  private async negotiateMtu(session: GattSession): Promise<void> {
    try {
      await session.wait<void>(2000, (resolve) => {
        session.mtuResolver = resolve;
        session.device.setBLEMtuSize(BleConstants.REQUEST_MTU);
      });
    } catch (error) {
      if (this.session === session) {
        BleLog.warn('mtu negotiation failed: ' + String(error));
      }
    } finally {
      session.mtuResolver = null;
    }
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
    this.closeSession();
  }

  /** 使当前连接立即失效，再结算所有等待项并尽力释放原生 GATT client。 */
  private closeSession(): void {
    const session: GattSession | null = this.session;
    if (session === null) {
      return;
    }
    this.session = null;
    session.cancelAll();
    const device: ble.GattClientDevice = session.device;
    try {
      if (session.connectionCallback !== null) {
        device.off('BLEConnectionStateChange', session.connectionCallback);
      }
    } catch (error) {
      // 继续清理其他回调和 client。
    }
    try {
      if (session.changeCallback !== null) {
        device.off('BLECharacteristicChange', session.changeCallback);
      }
    } catch (error) {
      // 继续清理。
    }
    try {
      if (session.mtuCallback !== null) {
        device.off('BLEMtuChange', session.mtuCallback);
      }
    } catch (error) {
      // 继续关闭 client。
    }
    try {
      device.disconnect();
    } catch (error) {
      // GATT 已断开时系统可能拒绝重复断开。
    }
    try {
      device.close();
    } catch (error) {
      // 关闭失败不阻塞上层断连结算。
    }
  }

  async write(bytes: number[]): Promise<boolean> {
    const session: GattSession | null = this.session;
    if (session === null || session.writeChar === null || !session.connected) {
      return false;
    }
    const target: ble.BLECharacteristic = session.writeChar;
    const buffer: ArrayBuffer = new Uint8Array(bytes).buffer;
    const characteristic: ble.BLECharacteristic = {
      serviceUuid: target.serviceUuid,
      characteristicUuid: target.characteristicUuid,
      characteristicValue: buffer,
      descriptors: []
    };
    const props: ble.GattProperties | undefined = target.properties;
    const writeType: ble.GattWriteType = props !== undefined && props.writeNoResponse !== true && props.write === true
      ? ble.GattWriteType.WRITE : ble.GattWriteType.WRITE_NO_RESPONSE;
    try {
      await session.wait<void>(WRITE_TIMEOUT_MS, (resolve, reject) => {
        session.device.writeCharacteristicValue(characteristic, writeType).then(resolve, reject);
      });
      if (this.session !== session || !session.connected) {
        return false;
      }
      BleLog.info('tx> (' + (writeType === ble.GattWriteType.WRITE ? 'ack' : 'noack') + ') ' + toHexText(bytes));
      return true;
    } catch (error) {
      if (this.session === session) {
        BleLog.warn('write failed: ' + String(error));
      }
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
    const session: GattSession | null = this.session;
    const mtu: number = session === null ? BleConstants.DEFAULT_MTU : session.mtu;
    return Math.max(BleConstants.ATT_HEADER + 1, mtu - BleConstants.ATT_HEADER);
  }
}
