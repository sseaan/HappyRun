import { BleScanDevice } from './ble-constants';
import { BleTransport, ScanListener } from './ble-transport';

/**
 * 回环 Mock 传输：不碰蓝牙硬件，用于无设备环境下验证协议层。
 *
 * 行为：接收写入的帧 → 用 PcmFrameCodec 解析 → 按命令号回一条合法帧。
 * 设备状态回包按 A 级字节布局构造（电量/充电/温度/状态/错误码）。
 */
export class LoopbackBleTransport implements BleTransport {
  private scanListener: ScanListener | null = null;
  private bytesListener: ((bytes: number[]) => void) | null = null;
  private connectionListener: ((connected: boolean, reason: number) => void) | null = null;

  isAvailable(): boolean {
    return true;
  }

  async startScan(listener: ScanListener): Promise<boolean> {
    this.scanListener = listener;
    listener(new BleScanDevice('loopback-pcm03s-max', 'BL_PCM03S-MAX', -50));
    return true;
  }

  stopScan(): void {
    this.scanListener = null;
  }

  async connect(deviceId: string): Promise<boolean> {
    const listener = this.connectionListener;
    if (listener !== null) {
      listener(true, 2);
    }
    return true;
  }

  async disconnect(): Promise<void> {
    const listener = this.connectionListener;
    if (listener !== null) {
      listener(false, 0);
    }
  }

  async write(bytes: number[]): Promise<boolean> {
    const reply: number[] = LoopbackBleTransport.reply(bytes);
    if (reply.length === 0) {
      return true;
    }
    const listener = this.bytesListener;
    if (listener !== null) {
      setTimeout(() => {
        listener(reply);
      }, 60);
    }
    return true;
  }

  onNotification(listener: (bytes: number[]) => void): void {
    this.bytesListener = listener;
  }

  onConnectionChange(listener: (connected: boolean, reason: number) => void): void {
    this.connectionListener = listener;
  }

  payloadSize(): number {
    return 20;
  }

  /** 极简回包：状态/温度/时间/其它命令一律回固定布局。 */
  private static reply(request: number[]): number[] {
    if (request.length < 5) {
      return [];
    }
    const command: number = request[4];
    if (command === 0x00) {
      return LoopbackBleTransport.wrap(command, [0, 78, 0, 158, 0, 0]);
    }
    if (command === 0x15) {
      return LoopbackBleTransport.wrap(command, [100, 208, 140]);
    }
    if (command === 0x04) {
      return LoopbackBleTransport.wrap(command, []);
    }
    return LoopbackBleTransport.wrap(command, []);
  }

  /** 供测试用：把负载封成一帧（不带 XOR 变体）。 */
  static wrap(command: number, payload: number[]): number[] {
    const total: number = 5 + payload.length;
    const frame: number[] = [0x7e, (total >> 8) & 0x3f, total & 0xff, 0, command];
    for (let index = 0; index < payload.length; index++) {
      frame.push(payload[index]);
    }
    let sum: number = 0;
    for (let index = 0; index < frame.length; index++) {
      if (index !== 3) {
        sum = (sum + frame[index]) & 0xff;
      }
    }
    frame[3] = sum;
    return frame;
  }
}
