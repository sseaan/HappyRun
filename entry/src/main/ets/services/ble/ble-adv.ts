/**
 * BLE 广播数据（AD structure）解析。
 *
 * 为什么要自己解析：
 * HarmonyOS 的 ScanResult.deviceName 只在广播/扫描响应真的带名字时才有值，
 * 对端把名字放在别的 AD 结构（或只发短名）时它就是空串。
 * 因此这里把 ScanResult.data 按 AD 结构拆出本地名 / 服务 UUID / 厂商数据，
 * 既用于匹配目标设备，也用于真机日志核对原始广播。
 *
 * 规则来源：Bluetooth Core Specification, Supplement to the Bluetooth Core Specification, Part A。
 */

const AD_TYPE_UUID16_INCOMPLETE: number = 0x02;
const AD_TYPE_UUID16_COMPLETE: number = 0x03;
const AD_TYPE_UUID32_INCOMPLETE: number = 0x04;
const AD_TYPE_UUID32_COMPLETE: number = 0x05;
const AD_TYPE_UUID128_INCOMPLETE: number = 0x06;
const AD_TYPE_UUID128_COMPLETE: number = 0x07;
const AD_TYPE_NAME_SHORT: number = 0x08;
const AD_TYPE_NAME_COMPLETE: number = 0x09;
const AD_TYPE_MANUFACTURER: number = 0xFF;

function hexByte(value: number): string {
  const text: string = (value & 0xff).toString(16).toLowerCase();
  return text.length === 1 ? '0' + text : text;
}

function toHex(bytes: Uint8Array): string {
  let text: string = '';
  for (let index = 0; index < bytes.length; index++) {
    text += hexByte(bytes[index]);
  }
  return text;
}

/** 只保留可打印 ASCII，避免把二进制当名字。 */
function readName(bytes: Uint8Array, start: number, end: number): string {
  let text: string = '';
  for (let index = start; index < end; index++) {
    const code: number = bytes[index];
    if (code >= 0x20 && code <= 0x7e) {
      text += String.fromCharCode(code);
    }
  }
  return text;
}

function uuid16(lo: number, hi: number): string {
  let text: string = ((hi << 8) | lo).toString(16).toLowerCase();
  while (text.length < 4) {
    text = '0' + text;
  }
  return text;
}

function uuid32(b0: number, b1: number, b2: number, b3: number): string {
  let text: string = ((b3 << 24) | (b2 << 16) | (b1 << 8) | b0).toString(16).toLowerCase();
  while (text.length < 8) {
    text = '0' + text;
  }
  return text;
}

/** 128 位 UUID 在广播里是小端字节序，拼回标准形式 8-4-4-4-12。 */
function uuid128(bytes: Uint8Array, start: number, end: number): string {
  const parts: string[] = [];
  for (let index = end - 1; index >= start; index--) {
    parts.push(hexByte(bytes[index]));
  }
  const raw: string = parts.join('');
  if (raw.length !== 32) {
    return raw;
  }
  return raw.substring(0, 8) + '-' + raw.substring(8, 12) + '-' + raw.substring(12, 16) + '-' +
    raw.substring(16, 20) + '-' + raw.substring(20);
}

/** 一次广播解析结果（纯数据，便于日志与单测）。 */
export class AdvInfo {
  /** AD 0x08 / 0x09 里的本地名。 */
  readonly names: string[];
  /** 广播里出现的服务 UUID：16 位为 4 位短码（fff0），其余为标准全码。 */
  readonly serviceUuids: string[];
  /** AD 0xFF 的厂商 ID（小端）。 */
  readonly manufacturerIds: number[];
  /** 与 manufacturerIds 一一对应的厂商数据（不含 2 字节厂商 ID），十六进制小写。 */
  readonly manufacturerPayloads: string[];
  /** 原始数据十六进制，真机日志用。 */
  readonly hex: string;

  constructor(names: string[], serviceUuids: string[], manufacturerIds: number[], manufacturerPayloads: string[],
    hex: string) {
    this.names = names;
    this.serviceUuids = serviceUuids;
    this.manufacturerIds = manufacturerIds;
    this.manufacturerPayloads = manufacturerPayloads;
    this.hex = hex;
  }

  describe(): string {
    return 'names=[' + this.names.join('|') + '] uuids=[' + this.serviceUuids.join('|') +
      '] mfr=[' + this.manufacturerIds.join('|') + '] mfrData=[' + this.manufacturerPayloads.join('|') +
      '] hex=' + this.hex;
  }
}

/** 解析一段广播数据；空数据返回空结果（不抛错）。 */
export function parseAdvData(buffer: ArrayBuffer): AdvInfo {
  const names: string[] = [];
  const serviceUuids: string[] = [];
  const manufacturerIds: number[] = [];
  const manufacturerPayloads: string[] = [];
  if (buffer === undefined || buffer === null || buffer.byteLength === 0) {
    return new AdvInfo(names, serviceUuids, manufacturerIds, manufacturerPayloads, '');
  }
  const bytes: Uint8Array = new Uint8Array(buffer);
  const hex: string = toHex(bytes);
  let index: number = 0;
  while (index + 1 < bytes.length) {
    const length: number = bytes[index];
    if (length === 0) {
      break;
    }
    const typeIndex: number = index + 1;
    const end: number = typeIndex + length;
    if (end > bytes.length) {
      break;
    }
    const type: number = bytes[typeIndex];
    const start: number = typeIndex + 1;
    if (type === AD_TYPE_NAME_SHORT || type === AD_TYPE_NAME_COMPLETE) {
      const name: string = readName(bytes, start, end);
      if (name.length > 0) {
        names.push(name);
      }
    } else if (type === AD_TYPE_UUID16_INCOMPLETE || type === AD_TYPE_UUID16_COMPLETE) {
      for (let cursor = start; cursor + 1 < end; cursor += 2) {
        serviceUuids.push(uuid16(bytes[cursor], bytes[cursor + 1]));
      }
    } else if (type === AD_TYPE_UUID32_INCOMPLETE || type === AD_TYPE_UUID32_COMPLETE) {
      for (let cursor = start; cursor + 3 < end; cursor += 4) {
        serviceUuids.push(uuid32(bytes[cursor], bytes[cursor + 1], bytes[cursor + 2], bytes[cursor + 3]));
      }
    } else if (type === AD_TYPE_UUID128_INCOMPLETE || type === AD_TYPE_UUID128_COMPLETE) {
      for (let cursor = start; cursor + 15 < end; cursor += 16) {
        serviceUuids.push(uuid128(bytes, cursor, cursor + 16));
      }
    } else if (type === AD_TYPE_MANUFACTURER) {
      if (end - start >= 2) {
        manufacturerIds.push(bytes[start] | (bytes[start + 1] << 8));
        let payload: string = '';
        for (let cursor = start + 2; cursor < end; cursor++) {
          payload += hexByte(bytes[cursor]);
        }
        manufacturerPayloads.push(payload);
      }
    }
    index = end;
  }
  return new AdvInfo(names, serviceUuids, manufacturerIds, manufacturerPayloads, hex);
}
