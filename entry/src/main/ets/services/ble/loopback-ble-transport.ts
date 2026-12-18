import { PcmDeviceState, runStateOfMode } from '../../domain/device-state';
import { BleScanDevice } from './ble-constants';
import { PcmCommandId } from './pcm-commands';
import { PcmFrameCodec } from './pcm-frame';
import { BleTransport, ScanListener } from './ble-transport';

/**
 * 回环 Mock 传输：不碰蓝牙硬件，用于无设备环境下验证协议层。
 *
 * 行为：接收写入的帧 → 用 PcmFrameCodec 解析 → 按命令号回一条合法帧。
 * 设备状态回包按真机布局构造（电量/水温/状态/错误码）。
 */
export class LoopbackBleTransport implements BleTransport {
  private state: PcmDeviceState = PcmDeviceState.STANDBY;
  private presetF: number = 140;
  private params: number[] = [8, 1, 0, 10, 2, 0, 10, 120, 30, 250, 1, 15];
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

  async connect(deviceId: string): Promise<number> {
    const listener = this.connectionListener;
    if (listener !== null) {
      listener(true, 2);
    }
    return 0;
  }

  async disconnect(): Promise<void> {
    const listener = this.connectionListener;
    if (listener !== null) {
      listener(false, 0);
    }
  }

  async write(bytes: number[]): Promise<boolean> {
    const reply: number[] = this.reply(bytes);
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

  /** 生成设备响应，测试传输可单独控制通知和写入完成的顺序。 */
  protected reply(request: number[]): number[] {
    const frame = PcmFrameCodec.parse(request);
    if (frame === null) {
      return [];
    }
    const command = frame.command;
    const data = frame.payload;
    switch (command) {
      case PcmCommandId.DEVICE_STATE:
        return LoopbackBleTransport.wrap(command, [1, 78, 0xc4, 25, this.state, 0]);
      case PcmCommandId.SET_WORK_STATE:
        if (data.length !== 2) {
          return [];
        }
        this.state = data[1] === 1 ? runStateOfMode(data[0]) : PcmDeviceState.STANDBY;
        return LoopbackBleTransport.wrap(command, [1]);
      case PcmCommandId.SET_TIME:
        return LoopbackBleTransport.wrap(command, [1]);
      case PcmCommandId.GET_DEVICE_INFO:
        // 两段合并后的 0.0.2 / 0.0.2 / PCM03SMAXP。
        return LoopbackBleTransport.wrap(command, [25, 5, 48, 46, 48, 46, 50, 5, 48, 46, 48, 46, 50,
          10, 80, 67, 77, 48, 51, 83, 77, 65, 88, 80, 9, 0, 0, 0, 0, 0]);
      case PcmCommandId.GET_TEMP_SETTING:
        return LoopbackBleTransport.wrap(command, [100, 208, this.presetF]);
      case PcmCommandId.SET_TEMP_SETTING:
        if (data.length !== 1) {
          return [];
        }
        this.presetF = data[0];
        return LoopbackBleTransport.wrap(command, [this.presetF]);
      case PcmCommandId.GET_WORK_PARAM:
        return LoopbackBleTransport.wrap(command, this.params);
      case PcmCommandId.SET_WORK_PARAM:
        if (data.length !== 4) {
          return [];
        }
        this.params[0] = data[0];
        this.params[1] = data[1];
        this.params[4] = data[2];
        this.params[7] = data[3];
        return LoopbackBleTransport.wrap(command, [1]);
      case PcmCommandId.WORK_PARAM_TAIL:
        this.params = [8, 1, 0, 10, 2, 0, 10, 120, 30, 250, 1, 15];
        this.presetF = 140;
        return LoopbackBleTransport.wrap(command, [1]);
      default:
        return LoopbackBleTransport.wrap(command, []);
    }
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
