/**
 * 一台已扫描/已添加的设备（只保留界面需要的字段）。
 *
 * 电量只有连接后才有意义：扫描阶段未知（battery = -1）。
 */
export class DeviceInfo {
  readonly id: string;
  readonly name: string;
  readonly battery: number;

  constructor(id: string, name: string, battery: number) {
    this.id = id;
    this.name = name;
    this.battery = battery;
  }
}
