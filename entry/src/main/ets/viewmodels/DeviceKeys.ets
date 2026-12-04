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
  /**
   * 是否处于控制页（原 APK 连接成功后会把设备列表 pop 掉）。
   * 与“是否连接”分开：意外断连时仍停在控制页，显式断开才回列表。
   */
  static readonly IN_CONTROL: string = 'deviceInControl';
  /** 已添加设备列表（编码 `id|name|battery|charging;...`），支持多设备。 */
  static readonly DEVICES: string = 'deviceListDevices';
  static readonly CONNECTED_ID: string = 'deviceConnectedId';
  static readonly TARGET_ID: string = 'deviceTargetId';
  static readonly TARGET_NAME: string = 'deviceTargetName';
}
