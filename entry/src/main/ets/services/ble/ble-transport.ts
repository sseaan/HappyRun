import { BleScanDevice } from './ble-constants';

export type ScanListener = (device: BleScanDevice) => void;
export type BytesListener = (bytes: number[]) => void;
export type ConnectionListener = (connected: boolean, reason: number) => void;

/**
 * 传输层抽象：真实 BLE 与回环测试传输共用。
 *
 * 协议层（pcm-link）只依赖本接口，因此没有蓝牙权限/硬件时，
 * 依然可以用 LoopbackBleTransport 走完整条链路。
 */
export interface BleTransport {
  /** 手机蓝牙是否可用（关闭/无权限时为 false）。 */
  isAvailable(): boolean;

  /** 开始扫描；每发现一台设备回调一次。返回是否成功启动。 */
  startScan(listener: ScanListener): Promise<boolean>;

  stopScan(): void;

  /**
   * 连接并完成服务/特征发现与通知订阅。
   * 返回 ConnectFailure 码：0 表示成功，否则是具体失败原因（链路 / 服务 / 通知）。
   */
  connect(deviceId: string): Promise<number>;

  disconnect(): Promise<void>;

  /** 写入一帧（内部按 MTU 分包）。 */
  write(bytes: number[]): Promise<boolean>;

  onNotification(listener: BytesListener): void;

  onConnectionChange(listener: ConnectionListener): void;

  /** 当前可用于单次写入的负载字节数。 */
  payloadSize(): number;
}
