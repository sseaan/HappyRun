import { BleScanDevice, BleConstants, isSupportedAdvName } from './ble-constants';

/**
 * 扫描结果匹配目标设备（PCM03S 系列）。
 *
 * 优先级（命中即返回）：
 * 1. 广播名以 BL_PCM03 / PCM03 / M14PRO / M14 开头（A：APK 日志里的 advName 前缀）；
 * 2. 广播数据里的本地名（AD 0x08/0x09）同前缀 —— 设备只发扫描响应名时走这条；
 * 3. 广播里带 FFF0 服务 —— 兜底；
 * 4. 厂商数据特征 —— **真机实证**：PCM03S-MAX 实机广播名为工厂名 `Hi-t-1292G0_405A`，
 *    厂商 ID 0xFFFF、负载 `5a40b4a56678`，官方 App 显示为 `PCM03_405A`。
 *    因此「厂商 ID 0xFFFF + 6 字节负载 + 可连接 + 名字形如 xxx_XXXX」按目标设备处理。
 *
 * 第 4 条是为了兼容工厂名与产品名不一致的批次；识别后仍以 GATT 服务 FFF0 为准。
 */
export enum ScanMatch {
  NONE = 0,
  ADV_NAME = 1,
  ADV_DATA_NAME = 2,
  SERVICE_FFF0 = 3,
  MANUFACTURER = 4
}

const MANUFACTURER_CUSTOM_ID: number = 0xFFFF;
const MANUFACTURER_PAYLOAD_HEX_LENGTH: number = 12;

/** 名字类匹配（可信度高）。 */
export function isNameMatch(match: number): boolean {
  return match === ScanMatch.ADV_NAME || match === ScanMatch.ADV_DATA_NAME;
}

/** 名字没命中时的厂商数据匹配（可信度中，真机实证）。 */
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
    const isHex: boolean = (code >= '0' && code <= '9') || (code >= 'a' && code <= 'f') || (code >= 'A' && code <= 'F');
    if (!isHex) {
      return false;
    }
  }
  return true;
}

function hasCustomManufacturerData(device: BleScanDevice): boolean {
  for (let index = 0; index < device.manufacturerIds.length; index++) {
    if (device.manufacturerIds[index] !== MANUFACTURER_CUSTOM_ID) {
      continue;
    }
    if (index >= device.manufacturerPayloads.length) {
      continue;
    }
    if (device.manufacturerPayloads[index].length === MANUFACTURER_PAYLOAD_HEX_LENGTH) {
      return true;
    }
  }
  return false;
}

/** 返回匹配方式；未命中返回 ScanMatch.NONE。 */
export function matchScanDevice(device: BleScanDevice): number {
  if (isSupportedAdvName(device.name)) {
    return ScanMatch.ADV_NAME;
  }
  for (let index = 0; index < device.advNames.length; index++) {
    if (isSupportedAdvName(device.advNames[index])) {
      return ScanMatch.ADV_DATA_NAME;
    }
  }
  if (hasFff0Service(device.serviceUuids)) {
    return ScanMatch.SERVICE_FFF0;
  }
  if (device.connectable && hasCustomManufacturerData(device) &&
    (looksLikeFactoryName(device.name) || device.name.length === 0)) {
    return ScanMatch.MANUFACTURER;
  }
  return ScanMatch.NONE;
}

/**
 * 展示名：工厂名统一显示成官方 App 的写法（`PCM03_405A`）。
 * 前缀按产品线定，目前只确证 PCM03 系列；其余保留广播名。
 */
export function displayNameOf(device: BleScanDevice, match: number): string {
  if (match !== ScanMatch.MANUFACTURER) {
    return device.name;
  }
  const index: number = device.name.lastIndexOf('_');
  if (index > 0) {
    return 'PCM03_' + device.name.substring(index + 1).toUpperCase();
  }
  // 没有名字时用厂商数据前两字节（小端）拼后缀。
  for (let cursor = 0; cursor < device.manufacturerPayloads.length; cursor++) {
    const payload: string = device.manufacturerPayloads[cursor];
    if (payload.length >= 4) {
      return 'PCM03_' + (payload.substring(2, 4) + payload.substring(0, 2)).toUpperCase();
    }
  }
  return device.name;
}

/** 日志用短标签。 */
export function scanMatchText(match: number): string {
  if (match === ScanMatch.ADV_NAME) {
    return 'advName';
  }
  if (match === ScanMatch.ADV_DATA_NAME) {
    return 'advDataName';
  }
  if (match === ScanMatch.SERVICE_FFF0) {
    return 'serviceFFF0';
  }
  if (match === ScanMatch.MANUFACTURER) {
    return 'manufacturer';
  }
  return 'none';
}

/** 受支持机型的前缀（日志用）。 */
export function supportedPrefixText(): string {
  return BleConstants.ADV_NAME_PREFIXES.join('/');
}
