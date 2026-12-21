import { BleScanDevice, isSupportedAdvName } from './ble-constants';
import { DeviceInfo } from '../../domain/device-info';
/** PCM03S 匹配：名称（含 AD 名）> 厂商 0xFFFF 数据（含 FFF0 仍归厂商）> FFF0 兜底。 */
export enum ScanMatch {
  NONE = 0,
  ADV_NAME = 1,
  ADV_DATA_NAME = 2,
  SERVICE_FFF0 = 3,
  MANUFACTURER = 4
}
const MANUFACTURER_CUSTOM_ID: number = 0xFFFF;
const MANUFACTURER_PAYLOAD_HEX_LENGTH: number = 12;
const DISPLAY_PREFIX: string = 'PCM03_';
/** 名字类匹配（可信度高）。 */
export function isNameMatch(match: number): boolean {
  return match === ScanMatch.ADV_NAME || match === ScanMatch.ADV_DATA_NAME;
}

/** 厂商数据匹配（可信度中，真机实证）。 */
export function isManufacturerMatch(match: number): boolean {
  return match === ScanMatch.MANUFACTURER;
}
function hasFff0Service(serviceUuids: string[]): boolean {
  for (let index = 0; index < serviceUuids.length; index++) {
    const uuid: string = serviceUuids[index].toLowerCase();
    if (uuid === 'fff0' || uuid.startsWith('0000fff0-')) {
      return true;
    }
  }
  return false;
}
/** `Hi-t-1292G0_405A` 这类工厂名：最后一截是 4 位十六进制。 */
function looksLikeFactoryName(name: string): boolean {
  const index: number = name.lastIndexOf('_');
  if (index <= 0 || index !== name.length - 5) {
    return false;
  }
  const suffix: string = name.substring(index + 1);
  for (let cursor = 0; cursor < suffix.length; cursor++) {
    const code: string = suffix.substring(cursor, cursor + 1);
    const isHex: boolean = (code >= '0' && code <= '9') || (code >= 'a' && code <= 'f') ||
      (code >= 'A' && code <= 'F');
    if (!isHex) {
      return false;
    }
  }
  return true;
}
/** 设备名不能包含设备列表持久化使用的 `|` / `;` 及控制字符。 */
function sanitizeDisplayName(name: string): string {
  let safe: string = '';
  for (let index = 0; index < name.length; index++) {
    const code: number = name.charCodeAt(index);
    const ch: string = name.charAt(index);
    if (ch === '|' || ch === ';' || code < 0x20 || code === 0x7f) {
      safe += '_';
    } else {
      safe += ch;
    }
  }
  return safe;
}
/** 单包与同 ID 聚合共用的匹配状态；只存最优名称、证据与一个配对厂商负载。 */
class ScanCandidate {
  productName: string = '';
  productFromDevice: boolean = false;
  factoryName: string = '';
  otherName: string = '';
  connectable: boolean = false;
  serviceFff0: boolean = false;
  manufacturerPayload: string = '';
  private considerName(name: string, fromDevice: boolean): void {
    if (name.length === 0) {
      return;
    }
    if (isSupportedAdvName(name)) {
      if (this.productName.length === 0 || name.length > this.productName.length ||
        (name.length === this.productName.length && fromDevice && !this.productFromDevice)) {
        this.productName = name;
        this.productFromDevice = fromDevice;
      }
      return;
    }
    if (looksLikeFactoryName(name)) {
      if (name.length > this.factoryName.length) {
        this.factoryName = name;
      }
      return;
    }
    if (name.length > this.otherName.length) {
      this.otherName = name;
    }
  }
  merge(device: BleScanDevice): void {
    this.considerName(device.name, true);
    for (let index = 0; index < device.advNames.length; index++) {
      this.considerName(device.advNames[index], false);
    }
    if (device.connectable) {
      this.connectable = true;
    }
    if (hasFff0Service(device.serviceUuids)) {
      this.serviceFff0 = true;
    }
    // 厂商 ID 与负载严格按同一数组下标配对。
    const pairs: number = device.manufacturerIds.length < device.manufacturerPayloads.length ?
      device.manufacturerIds.length : device.manufacturerPayloads.length;
    if (this.manufacturerPayload.length === 0) {
      for (let index = 0; index < pairs; index++) {
        if (device.manufacturerIds[index] === MANUFACTURER_CUSTOM_ID &&
          device.manufacturerPayloads[index].length === MANUFACTURER_PAYLOAD_HEX_LENGTH) {
          this.manufacturerPayload = device.manufacturerPayloads[index];
          break;
        }
      }
    }
  }
  match(): number {
    if (this.productName.length > 0) {
      return this.productFromDevice ? ScanMatch.ADV_NAME : ScanMatch.ADV_DATA_NAME;
    }
    // 只有“空名”（没有产品名、工厂名或其他显式名称，含 AD 名）才兼容空名 + 厂商。
    if (this.connectable && this.manufacturerPayload.length > 0 &&
      (this.factoryName.length > 0 || this.otherName.length === 0)) {
      return ScanMatch.MANUFACTURER;
    }
    if (this.serviceFff0) {
      return ScanMatch.SERVICE_FFF0;
    }
    return ScanMatch.NONE;
  }
  private rawName(): string {
    if (this.productName.length > 0) {
      return this.productName;
    }
    if (this.factoryName.length > 0) {
      return this.factoryName;
    }
    return this.otherName;
  }
  displayName(match: number): string {
    if (match === ScanMatch.MANUFACTURER) {
      if (this.factoryName.length > 0) {
        const index: number = this.factoryName.lastIndexOf('_');
        if (index > 0) {
          return sanitizeDisplayName(DISPLAY_PREFIX + this.factoryName.substring(index + 1).toUpperCase());
        }
      }
      if (this.manufacturerPayload.length >= 4) {
        const suffix: string = this.manufacturerPayload.substring(2, 4) +
          this.manufacturerPayload.substring(0, 2);
        return sanitizeDisplayName(DISPLAY_PREFIX + suffix.toUpperCase());
      }
      return sanitizeDisplayName(this.rawName());
    }
    if (isNameMatch(match) && this.productName.length > 0) {
      return sanitizeDisplayName(this.productName);
    }
    return sanitizeDisplayName(this.rawName());
  }
}
/** 返回匹配方式；未命中返回 ScanMatch.NONE。 */
export function matchScanDevice(device: BleScanDevice): number {
  const candidate: ScanCandidate = new ScanCandidate();
  candidate.merge(device);
  return candidate.match();
}
/** 展示名：名称类优先命中的产品名；厂商类从工厂名或配对的 0xFFFF 负载取后缀。 */
export function displayNameOf(device: BleScanDevice, match: number): string {
  const candidate: ScanCandidate = new ScanCandidate();
  candidate.merge(device);
  return candidate.displayName(match);
}
/** 一轮扫描候选聚合器：仅按非空 ID 聚合，不同 ID 不混合证据，Map.forEach 保序。 */
export class ScanCandidates {
  private readonly byId: Map<string, ScanCandidate> = new Map<string, ScanCandidate>();
  add(device: BleScanDevice): void {
    if (device === undefined || device === null || device.id === undefined || device.id === null ||
      device.id.length === 0) {
      return;
    }
    let candidate: ScanCandidate | undefined = this.byId.get(device.id);
    if (candidate === undefined) {
      candidate = new ScanCandidate();
      this.byId.set(device.id, candidate);
    }
    candidate.merge(device);
  }
  /** 本轮扫描看到的非空 ID 设备数（含未匹配设备）。 */
  nearby(): number {
    return this.byId.size;
  }
  /** 名称类优先、厂商类其次；仅 FFF0 服务候选只在完全没有强匹配时兜底返回。 */
  matches(): DeviceInfo[] {
    const named: DeviceInfo[] = [];
    const manufacturer: DeviceInfo[] = [];
    const serviceOnly: DeviceInfo[] = [];
    this.byId.forEach((candidate: ScanCandidate, id: string) => {
      const match: number = candidate.match();
      if (match === ScanMatch.NONE) {
        return;
      }
      const display: string = candidate.displayName(match);
      const name: string = display.length > 0 ? display : sanitizeDisplayName(id);
      // 电量在连接后才可信，扫描阶段用 -1 表示未知。
      const info: DeviceInfo = new DeviceInfo(id, name, -1);
      if (isNameMatch(match)) {
        named.push(info);
      } else if (isManufacturerMatch(match)) {
        manufacturer.push(info);
      } else if (match === ScanMatch.SERVICE_FFF0) {
        serviceOnly.push(info);
      }
    });
    if (named.length > 0 || manufacturer.length > 0) {
      return named.concat(manufacturer);
    }
    return serviceOnly;
  }
}
