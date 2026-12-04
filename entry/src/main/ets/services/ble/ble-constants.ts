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

  /** 设备广播名前缀（A：扫描解析日志中的 advName 前缀）。 */
  static readonly ADV_NAME_PREFIXES: string[] = ['BL_PCM03', 'M14PRO'];

  /** 命令重试与超时（A：PcmDevice 默认 resendTimes = 3、timeout = 4s）。 */
  static readonly RESEND_TIMES: number = 3;
  static readonly COMMAND_TIMEOUT_MS: number = 4000;

  /** 扫描窗口（B：APK 由 UI 手动停止，这里给一个固定窗口）。 */
  static readonly SCAN_WINDOW_MS: number = 8000;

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
  readonly name: string;
  readonly rssi: number;

  constructor(id: string, name: string, rssi: number) {
    this.id = id;
    this.name = name;
    this.rssi = rssi;
  }
}

/** 广播名是否属于本项目支持的产品线。 */
export function isSupportedAdvName(name: string): boolean {
  if (name.length === 0) {
    return false;
  }
  for (let index = 0; index < BleConstants.ADV_NAME_PREFIXES.length; index++) {
    if (name.startsWith(BleConstants.ADV_NAME_PREFIXES[index])) {
      return true;
    }
  }
  return false;
}
