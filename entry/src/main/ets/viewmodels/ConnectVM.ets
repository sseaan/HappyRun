import { MockConfig } from '../domain/mock-config';
import { ConnectFailure, ConnectStage, PendingAction } from '../domain/device-state';
import { MockConnectResult, MockDeviceService } from '../services/mock-device';
import { DeviceService } from '../services/device-service';
import { DeviceKeys } from './DeviceKeys';
import { ControlVM } from './ControlVM';
import { DeviceListVM } from './DeviceListVM';
import { StorageService } from '../services/storage';

export class ConnectKeys {
  static readonly STAGE: string = 'connectStage';
  static readonly FAILURE: string = 'connectFailure';
}

/**
 * 连接 / 初始化 ViewModel（M2）。
 *
 * 时序（规格 4.2 / 8.2）：连接中 800 ms → 初始化中 800 ms → 成功进入控制页。
 * 状态只写 AppStorage，页面用 @StorageProp 订阅；失败原因供页面映射文案。
 */
export class ConnectVM {
  static init(): void {
    if (AppStorage.get<number>(ConnectKeys.STAGE) === undefined) {
      AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.IDLE);
    }
    if (AppStorage.get<number>(ConnectKeys.FAILURE) === undefined) {
      AppStorage.setOrCreate(ConnectKeys.FAILURE, ConnectFailure.NONE);
    }
  }

  static stage(): number {
    const value: number | undefined = AppStorage.get<number>(ConnectKeys.STAGE);
    return value === undefined ? ConnectStage.IDLE : value;
  }

  static failure(): number {
    const value: number | undefined = AppStorage.get<number>(ConnectKeys.FAILURE);
    return value === undefined ? ConnectFailure.NONE : value;
  }

  /**
   * 执行一次完整连接。
   * 返回 true 表示可以进入控制页；false 时页面保持失败态，可重试。
   */
  static async start(): Promise<boolean> {
    AppStorage.setOrCreate(ConnectKeys.FAILURE, ConnectFailure.NONE);
    AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.CONNECTING);

    try {
      AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.CONNECTING);
      if (DeviceService.isReal()) {
        const failure: number | null = await DeviceService.connect(DeviceListVM.targetId());
        if (failure !== null) {
          ConnectVM.failWith(failure);
          return false;
        }
      } else {
        const result: MockConnectResult = await MockDeviceService.connect(DeviceListVM.targetId());
        if (!result.ok) {
          ConnectVM.failWith(result.failure);
          return false;
        }

        AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.INITIALIZING);
        const initialized: boolean = await MockDeviceService.initialize();
        if (!initialized) {
          ConnectVM.failWith(ConnectFailure.INIT_FAILED);
          return false;
        }
      }

      AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, true);
      AppStorage.setOrCreate(DeviceKeys.CONNECTED, true);
      DeviceListVM.markConnected();
      // 连接成功后根内容切到控制页；设备列表不再回退（规格 4.1 / 6.2）。
      AppStorage.setOrCreate(DeviceKeys.IN_CONTROL, true);
      // 重连后保持待机，不自动续跑（规格 6.6）。
      ControlVM.enterStandby();
      // 真实设备：把链路快照接到控制页，并处理意外断连。
      ControlVM.attachRealDevice();
      // 记录上次设备（唯一 Mock 设备），重启后保留（规格 6.7）。
      await StorageService.saveLastDevice(DeviceListVM.targetId(), DeviceListVM.targetName());
      AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
      AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.IDLE);
      return true;
    } catch (error) {
      ConnectVM.failWith(ConnectFailure.GENERIC);
      return false;
    }
  }

  private static failWith(failure: number): void {
    AppStorage.setOrCreate(ConnectKeys.FAILURE, failure);
    AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.IDLE);
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
  }
}
