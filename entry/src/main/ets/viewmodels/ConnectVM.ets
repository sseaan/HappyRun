import { PcmDeviceInfo, PcmTempSetting } from '../services/ble/pcm-commands';
import { DeviceParamsVM } from './DeviceParamsVM';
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
      const targetId: string = DeviceListVM.targetId();
      let failure: number | null = await DeviceService.connect(targetId);
      if (failure === ConnectFailure.LINK_FAILED) {
        // 虚拟 MAC 轮换后旧地址会连不上：按名字重扫一次，换新地址再试。
        const refreshed: string = await DeviceService.resolveAddressByName(DeviceListVM.targetName());
        if (refreshed.length > 0 && refreshed !== targetId) {
          DeviceListVM.replaceDeviceId(targetId, refreshed);
          failure = await DeviceService.connect(refreshed);
        }
      }
      if (failure !== null) {
        ConnectVM.failWith(failure);
        return false;
      }
      AppStorage.setOrCreate(ConnectKeys.STAGE, ConnectStage.INITIALIZING);
      // 刚连上时把设备侧设置读回来：预设温度 + 设备信息（固件/型号）。
      const setting: PcmTempSetting | null = await DeviceService.readTempSetting();
      if (setting !== null && setting.presetF > 0) {
        DeviceParamsVM.setPresetTemperatureF(setting.presetF);
      }
      const info: PcmDeviceInfo | null = DeviceService.deviceInfo();
      if (info !== null) {
        AppStorage.setOrCreate(DeviceKeys.FIRMWARE, info.firmware);
        AppStorage.setOrCreate(DeviceKeys.MODEL, info.model.length > 0 ? info.model : info.hardware);
      }

      AppStorage.setOrCreate(DeviceKeys.HAS_DEVICE, true);
      AppStorage.setOrCreate(DeviceKeys.CONNECTED, true);
      DeviceListVM.markConnected();
      // 重连后保持待机，不自动续跑（规格 6.6）。
      ControlVM.enterStandby();
      // 真实设备：把链路快照接到控制页，并处理意外断连。
      ControlVM.attachRealDevice();
      // 记录上次设备，重启后保留（规格 6.7）。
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
