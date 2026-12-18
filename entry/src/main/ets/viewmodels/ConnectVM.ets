import { PcmDeviceInfo, PcmTempSetting, PcmWorkParams } from '../services/ble/pcm-commands';
import { DeviceParamsVM } from './DeviceParamsVM';
import { DeviceParams, defaultDeviceParams } from '../domain/device-params';
import { ConnectFailure, ConnectStage, PendingAction } from '../domain/device-state';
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
 * 连接 / 初始化 ViewModel。
 *
 * 时序：连接（GATT + 服务发现 + MTU + 通知 + 时间戳握手）→ 读初始设置 → 进入控制页。
 * 状态只写 AppStorage，页面用 @StorageProp 订阅；失败原因供页面映射文案。
 */
export class ConnectVM {
  private static attempt: number = 0;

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
    if (DeviceListVM.pending() !== PendingAction.NONE) {
      return false;
    }
    const device = DeviceListVM.selectedTarget();
    if (device === null || device.id.length === 0) {
      ConnectVM.failWith(ConnectFailure.NOT_FOUND);
      return false;
    }
    const attempt: number = ++ConnectVM.attempt;
    AppStorage.setOrCreate(ConnectKeys.FAILURE, ConnectFailure.NONE);
    AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.CONNECTING);
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.CONNECTING);

    try {
      // A→B 必须先终止 A 的 GATT 会话，并移除 UI 的旧身份与运行态。
      await DeviceService.disconnect();
      if (attempt !== ConnectVM.attempt) {
        return false;
      }
      DeviceListVM.clearConnection();
      const failure: number | null = await DeviceService.connect(device.id);
      if (attempt !== ConnectVM.attempt) {
        return false;
      }
      if (failure !== null) {
        return await ConnectVM.failAndClose(failure, attempt);
      }

      AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.INITIALIZING);
      const link = DeviceService.link();
      const session: number = link.sessionId();
      if (!link.isConnected() || !link.hasFreshState()) {
        return await ConnectVM.failAndClose(ConnectFailure.INIT_FAILED, attempt);
      }

      const defaults: DeviceParams = defaultDeviceParams();
      const setting: PcmTempSetting | null = link.tempSetting;
      const work: PcmWorkParams | null = link.workParams;
      // 设备回读缺失时回退默认参数，不能沿用上一台设备（A）的设置；单位始终沿用用户选择。
      const params: DeviceParams = new DeviceParams(
        setting !== null && setting.presetF > 0 ? setting.presetF : defaults.presetTemperatureF,
        work !== null ? work.preSoakSeconds : defaults.preSoakSeconds,
        work !== null ? work.standstillSeconds : defaults.standstillSeconds,
        work !== null ? work.extractionSeconds : defaults.extractionSeconds,
        work !== null ? work.flow : defaults.flow,
        DeviceParamsVM.unit()
      );
      DeviceParamsVM.apply(params);

      const info: PcmDeviceInfo | null = link.deviceInfo();
      if (info !== null) {
        AppStorage.setOrCreate(DeviceKeys.FIRMWARE, info.firmware);
        AppStorage.setOrCreate(DeviceKeys.MODEL, info.model.length > 0 ? info.model : info.hardware);
      }
      const snapshot = link.latestSnapshot();
      if (snapshot === null || !link.hasFreshState() || link.sessionId() !== session || attempt !== ConnectVM.attempt) {
        return await ConnectVM.failAndClose(ConnectFailure.INIT_FAILED, attempt);
      }

      AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, true);
      AppStorage.setOrCreate(DeviceKeys.CONNECTED, true);
      DeviceListVM.markConnected(device);
      // 监听先注册，并在内部立即应用这份新鲜快照；不再覆盖真实设备状态为待机。
      ControlVM.attachRealDevice();
      StorageService.saveLastDevice(device.id, device.name).catch(() => {
      });
      AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
      AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.IDLE);
      return true;
    } catch (error) {
      return await ConnectVM.failAndClose(ConnectFailure.GENERIC, attempt);
    }
  }

  private static async failAndClose(failure: number, attempt: number): Promise<boolean> {
    if (attempt === ConnectVM.attempt) {
      await DeviceService.disconnect();
      DeviceListVM.clearConnection();
      ConnectVM.failWith(failure);
    }
    return false;
  }

  private static failWith(failure: number): void {
    AppStorage.setOrCreate(ConnectKeys.FAILURE, failure);
    AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.IDLE);
    AppStorage.setOrCreate(DeviceKeys.PENDING, PendingAction.NONE);
  }
}
