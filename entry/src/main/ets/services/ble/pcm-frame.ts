import { BleConstants } from './ble-constants';

/** 一条解析完成的 PCM 帧：命令号 + 负载 + 原始字节。 */
export class PcmFrame {
  readonly command: number;
  readonly payload: number[];
  readonly raw: number[];

  constructor(command: number, payload: number[], raw: number[]) {
    this.command = command;
    this.payload = payload;
    this.raw = raw;
  }
}

/** 带 rollingCode 的帧（XOR 变体）：解包结果 + 回放序号。 */
export class RolledFrame {
  readonly frame: number[];
  readonly rollingCode: number;

  constructor(frame: number[], rollingCode: number) {
    this.frame = frame;
    this.rollingCode = rollingCode;
  }
}

/**
 * PCM 帧编解码。
 *
 * 线格式（A，来自 PcmProtocolCodec._validate）：
 *   [0]     magic：0x7E（legacy）/ 0x7F（new）
 *   [1]     长度高 6 位（长度低 8 位之外的部分）
 *   [2]     长度低 8 位
 *   [3]     校验和 = 除本字节外全部字节之和的低 8 位
 *   [4]     命令号
 *   [5..]   负载
 * 长度字段统计的是整帧字节数（含帧头与命令号）。
 *
 * XOR 变体（A/B，来自 PcmProtocolCodec._encode）：
 *   在整帧之后追加 4 字节 [randomA, randomB, rollingCode>>8, rollingCode&0xFF]，
 *   把长度字段改成新总长，并把校验和折叠成
 *   ((sum + 4 个追加字节) & 0xFF) ^ randomA ^ randomB。
 *   该变体用于新协议尝试阶段（PcmDevice._usesXor），回退 legacy 时关闭。
 */
export class PcmFrameCodec {
  /** 组装一帧（checksum 自动计算）。 */
  static build(command: number, payload: number[], useNewMagic: boolean): number[] {
    const total: number = BleConstants.FRAME_HEADER + 1 + payload.length;
    if (total > BleConstants.FRAME_MAX_LENGTH) {
      throw new Error('PCM frame too long: ' + total);
    }
    const frame: number[] = new Array<number>(total).fill(0);
    frame[0] = useNewMagic ? BleConstants.FRAME_MAGIC_NEW : BleConstants.FRAME_MAGIC_LEGACY;
    frame[1] = (total >> 8) & BleConstants.FRAME_LENGTH_MASK;
    frame[2] = total & 0xff;
    frame[3] = 0;
    frame[4] = command & 0xff;
    for (let index = 0; index < payload.length; index++) {
      frame[5 + index] = payload[index] & 0xff;
    }
    frame[BleConstants.CHECKSUM_INDEX] = PcmFrameCodec.checksum(frame);
    return frame;
  }

  /** 除第 4 字节外全部字节之和的低 8 位。 */
  static checksum(bytes: number[]): number {
    let sum: number = 0;
    for (let index = 0; index < bytes.length; index++) {
      if (index === BleConstants.CHECKSUM_INDEX) {
        continue;
      }
      sum = (sum + bytes[index]) & 0xff;
    }
    return sum;
  }

  /** 解析一帧；不合法（魔数/长度/校验和不符）返回 null。 */
  static parse(bytes: number[]): PcmFrame | null {
    if (bytes.length < BleConstants.FRAME_HEADER + 1) {
      return null;
    }
    const magic: number = bytes[0];
    if (magic !== BleConstants.FRAME_MAGIC_LEGACY && magic !== BleConstants.FRAME_MAGIC_NEW) {
      return null;
    }
    const declared: number = ((bytes[1] & BleConstants.FRAME_LENGTH_MASK) << 8) | bytes[2];
    if (declared !== bytes.length) {
      return null;
    }
    if (PcmFrameCodec.checksum(bytes) !== bytes[BleConstants.CHECKSUM_INDEX]) {
      return null;
    }
    return new PcmFrame(bytes[4], bytes.slice(5), bytes.slice(0));
  }

  /** 判断字节流开头是否是一条完整帧（长度字段已满足）。 */
  static declaredLength(bytes: number[]): number {
    if (bytes.length < 3) {
      return 0;
    }
    return ((bytes[1] & BleConstants.FRAME_LENGTH_MASK) << 8) | bytes[2];
  }

  /** XOR 变体：追加随机字节与 rollingCode，并重算长度与校验和。 */
  static wrapRollingCode(frame: number[], rollingCode: number, randomA: number,
    randomB: number): number[] {
    const innerLength: number = frame.length;
    const total: number = innerLength + 4;
    const wrapped: number[] = frame.slice(0);
    wrapped.push(randomA & 0xff);
    wrapped.push(randomB & 0xff);
    wrapped.push((rollingCode >> 8) & 0xff);
    wrapped.push(rollingCode & 0xff);
    wrapped[1] = (total >> 8) & BleConstants.FRAME_LENGTH_MASK;
    wrapped[2] = total & 0xff;
    wrapped[BleConstants.CHECKSUM_INDEX] = PcmFrameCodec.checksum(wrapped.slice(0, innerLength));
    let sum: number = wrapped[BleConstants.CHECKSUM_INDEX];
    sum = (sum + (rollingCode >> 8) + (rollingCode & 0xff)) & 0xff;
    wrapped[BleConstants.CHECKSUM_INDEX] = (sum ^ (randomA & 0xff) ^ (randomB & 0xff)) & 0xff;
    return wrapped;
  }

  /** XOR 变体解包：剥离尾部 4 字节并还原长度与校验和。 */
  static unwrapRollingCode(bytes: number[]): RolledFrame | null {
    if (bytes.length < BleConstants.FRAME_HEADER + 5) {
      return null;
    }
    const total: number = PcmFrameCodec.declaredLength(bytes);
    if (total !== bytes.length) {
      return null;
    }
    const innerLength: number = bytes.length - 4;
    const inner: number[] = bytes.slice(0, innerLength);
    const randomA: number = bytes[innerLength];
    const randomB: number = bytes[innerLength + 1];
    const rollingCode: number = (bytes[innerLength + 2] << 8) | bytes[innerLength + 3];
    const wireChecksum: number = bytes[BleConstants.CHECKSUM_INDEX];
    // 发送方按“已改成长度的内层帧”计算校验和，校验时必须用同一口径。
    const wrappedSums: number = PcmFrameCodec.checksum(inner);
    let sum: number = (wrappedSums + (rollingCode >> 8) + (rollingCode & 0xff)) & 0xff;
    const expected: number = (sum ^ randomA ^ randomB) & 0xff;
    if (expected !== wireChecksum) {
      return null;
    }
    // 还原成一条自洽的内层帧（长度与校验和都按内层长度重算）。
    inner[1] = (innerLength >> 8) & BleConstants.FRAME_LENGTH_MASK;
    inner[2] = innerLength & 0xff;
    inner[BleConstants.CHECKSUM_INDEX] = PcmFrameCodec.checksum(inner);
    return new RolledFrame(inner, rollingCode);
  }
}

/** 发送方向：把一帧按 MTU 拆成若干次写入。 */
export class FrameFragmenter {
  static split(frame: number[], mtu: number): number[][] {
    const size: number = Math.max(BleConstants.ATT_HEADER + 1, mtu - BleConstants.ATT_HEADER);
    const chunks: number[][] = [];
    for (let offset = 0; offset < frame.length; offset += size) {
      chunks.push(frame.slice(offset, Math.min(frame.length, offset + size)));
    }
    return chunks;
  }
}

/**
 * 接收方向：按帧头长度字段重组。
 *
 * 设备可能把一帧拆成多条通知（比 BLE 包更长的响应），
 * 这里只依赖长度字段，不依赖分包状态字节（A：长度字段硬校验）。
 */
export class FrameReassembler {
  private buffer: number[] = [];

  reset(): void {
    this.buffer = [];
  }

  /** 追加一条通知（不解析）。 */
  push(chunk: number[]): void {
    for (let index = 0; index < chunk.length; index++) {
      this.buffer.push(chunk[index] & 0xff);
    }
  }

  /** 取出一条完整帧；不足一帧时返回空数组。 */
  next(): number[] {
    while (this.buffer.length >= BleConstants.FRAME_HEADER + 1) {
      const declared: number = PcmFrameCodec.declaredLength(this.buffer);
      const plausible: boolean = declared >= BleConstants.FRAME_HEADER + 1 &&
        declared <= BleConstants.FRAME_MAX_LENGTH &&
        (this.buffer[0] === BleConstants.FRAME_MAGIC_LEGACY ||
          this.buffer[0] === BleConstants.FRAME_MAGIC_NEW);
      if (!plausible) {
        // 帧头不可信：丢掉首字节重新同步。
        this.buffer.shift();
        continue;
      }
      if (this.buffer.length < declared) {
        return [];
      }
      const complete: number[] = this.buffer.slice(0, declared);
      this.buffer = this.buffer.slice(declared);
      return complete;
    }
    return [];
  }
}
