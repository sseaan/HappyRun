/**
 * 设备相关状态键（AppStorage 唯一来源）。
 *
 * 页面里的装饰器必须写字面量键名（ArkTS 限制），字符串必须与这里保持一致：
 * - deviceListPhase / deviceListHasDevice / deviceListDeviceName
 * - deviceListConnected / deviceListBattery
 * - deviceListPending
 */
export class DeviceKeys {
  static readonly PHASE: string = 'deviceListPhase';
  static readonly HAS_DEVICE: string = 'deviceListHasDevice';
  static readonly DEVICE_NAME: string = 'deviceListDeviceName';
  static readonly CONNECTED: string = 'deviceListConnected';
  static readonly BATTERY: string = 'deviceListBattery';
  static readonly PENDING: string = 'deviceListPending';
  /**
   * 已添加设备列表（编码 `id|name|battery|legacy;...`），支持多设备。
   * 第 4 段是历史充电态字段：机型不回传充电态，固定写 0，解码时忽略。
   */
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
