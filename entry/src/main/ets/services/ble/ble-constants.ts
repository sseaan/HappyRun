/**
 * BLE 常量与协议枚举（唯一来源）。
 *
 * 证据级别：A = 反汇编/对象池直接读出；B = 反汇编有线索但语义待硬件验证。
 * 依据：docs/prototype.md 第 6 节（PCM03S 逆向汇总）。
 */
export class BleConstants {
  // —— GATT（A：短 UUID FFF0/FFF1/FFF2 + CCCD 全码）——
  static readonly SERVICE_UUID: string = '0000FFF0-0000-1000-8000-00805F9B34FB';
  static readonly NOTIFY_UUID: string = '0000FFF1-0000-1000-8000-00805F9B34FB';
  static readonly WRITE_UUID: string = '0000FFF2-0000-1000-8000-00805F9B34FB';
  static readonly CCCD_UUID: string = '00002902-0000-1000-8000-00805F9B34FB';

  /**
   * 设备广播名 / 本地名前缀。
   *
   * A 级（APK 日志）：BL_PCM03 / M14PRO。
   * 真机实测（PCM03S-MAX 实机，HarmonyOS 26.0.1）：实际广播名为 `PCM03_405A`，
   * 没有 BL_ 前缀，因此同时接受不带 BL_ 的 PCM03 / M14。
   */
  static readonly ADV_NAME_PREFIXES: string[] = ['BL_PCM03', 'PCM03', 'M14PRO', 'M14'];

  /** 命令重试与超时（A：PcmDevice 默认 resendTimes = 3、timeout = 4s）。 */
  static readonly RESEND_TIMES: number = 3;
  static readonly COMMAND_TIMEOUT_MS: number = 4000;

  /** 扫描窗口（B：APK 由 UI 手动停止，这里给一个固定窗口）。 */
  static readonly SCAN_WINDOW_MS: number = 12000;

  // —— MTU（B：ATT 头 3 字节，协商值 247）——
  static readonly ATT_HEADER: number = 3;
  static readonly DEFAULT_MTU: number = 23;
  static readonly REQUEST_MTU: number = 247;

  // —— 帧（A：PcmProtocolCodec._validate 的硬校验）——
  /** 帧首字节只可能是 0x7E / 0x7F。 */
  static readonly FRAME_MAGIC_LEGACY: number = 0x7e;
  static readonly FRAME_MAGIC_NEW: number = 0x7f;
  /** 长度字段为 12 位（0x3F << 8 | low）。 */
  static readonly FRAME_LENGTH_MASK: number = 0x3f;
  static readonly FRAME_MAX_LENGTH: number = 0x3fff;
  /** 帧头固定 4 字节：magic + lenHi + lenLo + checksum。 */
  static readonly FRAME_HEADER: number = 4;
  static readonly CHECKSUM_INDEX: number = 3;

  /** rollingCode 取值范围（A：checkValueInInterval(1, 65535)）。 */
  static readonly ROLLING_CODE_MIN: number = 1;
  static readonly ROLLING_CODE_MAX: number = 65535;
}

/** 分包状态（A：枚举名与数值来自对象快照）。 */
export enum FragStatus {
  NO_FRAG = 0,
  FIRST_PACK = 1,
  FRAGING = 2,
  LAST_PACK = 3
}

/** 两代协议 + XOR 变体（A：连接后先试新协议，失败回退旧协议）。 */
export enum ProtocolMode {
  UNKNOWN = 0,
  TRYING_NEW = 1,
  TRYING_LEGACY = 2,
  XOR = 3,
  LEGACY = 4
}

/** 充电状态（A：ChargeState）。 */
export enum ChargeState {
  NO_CHARGING = 0,
  CHARGING = 1,
  CHARGING_FULL = 2
}

/** 一次扫描到的设备（不含平台字段）。 */
export class BleScanDevice {
  readonly id: string;
  /** ScanResult.deviceName：广播/扫描响应没有带名字时为空串。 */
  readonly name: string;
  readonly rssi: number;
  /** 广播数据里解析出的本地名（可能为空）。 */
  readonly advNames: string[];
  /** 广播数据里出现的服务 UUID：16 位为 4 位短码（fff0），其余为标准全码。 */
  readonly serviceUuids: string[];
  /** 广播数据十六进制，真机排查用。 */
  readonly advHex: string;
  /** 广播里的厂商 ID（AD 0xFF）。 */
  readonly manufacturerIds: number[];
  /** 与 manufacturerIds 一一对应的厂商数据（十六进制小写）。 */
  readonly manufacturerPayloads: string[];
  /** 广播是否可连接（ADV_IND / ADV_DIRECT_IND / 扩展可连接广播）。 */
  readonly connectable: boolean;

  constructor(id: string, name: string, rssi: number,
    advNames: string[] = [], serviceUuids: string[] = [], advHex: string = '',
    manufacturerIds: number[] = [], manufacturerPayloads: string[] = [], connectable: boolean = false) {
    this.id = id;
    this.name = name;
    this.rssi = rssi;
    this.advNames = advNames;
    this.serviceUuids = serviceUuids;
    this.advHex = advHex;
    this.manufacturerIds = manufacturerIds;
    this.manufacturerPayloads = manufacturerPayloads;
    this.connectable = connectable;
  }
}

/** 广播名是否属于本项目支持的产品线（大小写不敏感）。 */
export function isSupportedAdvName(name: string): boolean {
  if (name.length === 0) {
    return false;
  }
  const upper: string = name.toUpperCase();
  for (let index = 0; index < BleConstants.ADV_NAME_PREFIXES.length; index++) {
    if (upper.startsWith(BleConstants.ADV_NAME_PREFIXES[index])) {
      return true;
    }
  }
  return false;
}
