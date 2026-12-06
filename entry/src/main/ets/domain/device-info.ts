/**
 * 一台已扫描/已添加的设备（只保留界面需要的字段）。
 *
 * 这些数值只有连接后才有意义：扫描阶段电量与充电态未知（battery = -1）。
 */
export class DeviceInfo {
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
