/**
 * 设备相关状态键（AppStorage 唯一来源）。
 *
 * 页面里的装饰器必须写字面量键名（ArkTS 限制），字符串必须与这里保持一致：
 * - deviceListPhase / deviceListHasDevice / deviceListDeviceName
 * - deviceListConnected / deviceListBattery / deviceListCharging
 * - deviceListPending
 */
export class DeviceKeys {
  static readonly PHASE: string = 'deviceListPhase';
  static readonly HAS_DEVICE: string = 'deviceListHasDevice';
  static readonly DEVICE_NAME: string = 'deviceListDeviceName';
  static readonly CONNECTED: string = 'deviceListConnected';
  static readonly BATTERY: string = 'deviceListBattery';
  static readonly CHARGING: string = 'deviceListCharging';
  static readonly PENDING: string = 'deviceListPending';
  /** 已添加设备列表（编码 `id|name|battery|charging;...`），支持多设备。 */
  static readonly DEVICES: string = 'deviceListDevices';
  /** 设备列表增删时自增，用于根页面强制重建。 */
  static readonly REVISION: string = 'deviceListRevision';
  static readonly CONNECTED_ID: string = 'deviceConnectedId';
  static readonly TARGET_ID: string = 'deviceTargetId';
  static readonly TARGET_NAME: string = 'deviceTargetName';
  /** 设备信息（0x08 回包）：固件版本 / 硬件型号。 */
  static readonly FIRMWARE: string = 'deviceFirmware';
  static readonly MODEL: string = 'deviceModel';
}
