import { MockConfig } from '../domain/mock-config';
import { ConnectFailure } from '../domain/device-state';
import { DemoInjection, DemoScenario } from './demo-injection';

/** 一次扫描发现的设备快照（演示数据，不含真实 BLE 字段）。 */
export class MockDeviceInfo {
  readonly id: string;
  readonly name: string;
  readonly battery: number;
  readonly charging: boolean;

  constructor(id: string, name: string, battery: number, charging: boolean) {
    this.id = id;
    this.name = name;
    this.battery = battery;
    this.charging = charging;
  }
}

/** 连接结果：成功 / 失败原因（规格 6.3 映射）。 */
export class MockConnectResult {
  readonly ok: boolean;
  readonly failure: ConnectFailure;

  constructor(ok: boolean, failure: ConnectFailure) {
    this.ok = ok;
    this.failure = failure;
  }
}

/**
 * 本地 Mock 设备服务：扫描 / 连接 / 初始化 / 断开。
 *
 * - 延迟统一来自 mock-config，页面不自己写 setTimeout；
 * - DemoInjection 在这里分支：无设备 / 连接失败 / 蓝牙不可用（M6 完整化）；
 * - 只负责“像设备一样”异步返回结果，状态由 ViewModel 维护。
 */
export class MockDeviceService {
  private static connectedId: string | null = null;

  static async scan(): Promise<MockDeviceInfo[]> {
    await MockDeviceService.delay(MockConfig.SCAN_DURATION_MS);
    if (DemoInjection.is(DemoScenario.NO_DEVICE)) {
      // 一次性注入：演示空态后自动恢复，避免停在“无设备”无法回到演示页。
      DemoInjection.clear();
      return [];
    }
    return [
      new MockDeviceInfo(
        MockConfig.DEVICE_ID,
        MockConfig.DEVICE_NAME,
        MockConfig.BATTERY_INITIAL,
        MockConfig.BATTERY_CHARGING
      )
    ];
  }

  /** 第一阶段：建立连接（蓝牙不可用会被提前拦截，不等待延迟）。 */
  static async connect(deviceId: string): Promise<MockConnectResult> {
    if (DemoInjection.is(DemoScenario.BLUETOOTH_OFF)) {
      // 一次性注入：提示后恢复，避免无法再次连接。
      DemoInjection.clear();
      return new MockConnectResult(false, ConnectFailure.BLUETOOTH_OFF);
    }
    await MockDeviceService.delay(MockConfig.CONNECT_DURATION_MS);
    if (DemoInjection.is(DemoScenario.CONNECT_FAIL)) {
      // 一次性注入：失败一次后自动恢复，重试即可成功。
      DemoInjection.clear();
      return new MockConnectResult(false, ConnectFailure.TIMEOUT);
    }
    MockDeviceService.connectedId = deviceId;
    return new MockConnectResult(true, ConnectFailure.NONE);
  }

  /** 第二阶段：读取初始设置（本期固定成功，M6 可注入失败）。 */
  static async initialize(): Promise<boolean> {
    await MockDeviceService.delay(MockConfig.INIT_DURATION_MS);
    return true;
  }

  static async disconnect(): Promise<boolean> {
    await MockDeviceService.delay(MockConfig.DISCONNECT_DURATION_MS);
    MockDeviceService.connectedId = null;
    return true;
  }

  static isConnected(): boolean {
    return MockDeviceService.connectedId !== null;
  }

  private static delay(milliseconds: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, milliseconds);
    });
  }
}
