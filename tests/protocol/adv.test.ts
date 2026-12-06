/**
 * 广播解析与匹配自测（无 HarmonyOS 依赖）。
 *
 * 覆盖：AD 结构拆分（本地名 / 16 位服务 UUID / 厂商数据）、
 * 目标设备匹配优先级（广播名 > 广播数据名 > FFF0 兜底）。
 *
 * 运行：scripts/run-protocol-tests.sh
 */

declare const process: { exit(code: number): void };

import { AdvInfo, parseAdvData } from '../../entry/src/main/ets/services/ble/ble-adv';
import { BleScanDevice } from '../../entry/src/main/ets/services/ble/ble-constants';
import { ScanMatch, displayNameOf, matchScanDevice } from '../../entry/src/main/ets/services/ble/ble-scan-match';

let failed: number = 0;

function eq(name: string, actual: unknown, expected: unknown): void {
  const a: string = JSON.stringify(actual);
  const e: string = JSON.stringify(expected);
  if (a === e) {
    console.log('PASS ' + name);
    return;
  }
  failed += 1;
  console.log('FAIL ' + name + '\n  got ' + a + '\n  exp ' + e);
}

/** AD 结构：长度字节 + 类型 + 数据。 */
function ad(type: number, data: number[]): number[] {
  return [data.length + 1, type].concat(data);
}

/** ASCII → 字节。 */
function ascii(text: string): number[] {
  const out: number[] = [];
  for (let index = 0; index < text.length; index++) {
    out.push(text.charCodeAt(index));
  }
  return out;
}

function bufferOf(bytes: number[]): ArrayBuffer {
  return new Uint8Array(bytes).buffer;
}

function hexOf(bytes: number[]): string {
  const out: string[] = [];
  for (let index = 0; index < bytes.length; index++) {
    const text: string = bytes[index].toString(16);
    out.push(text.length === 1 ? '0' + text : text);
  }
  return out.join('');
}

function main(): void {
  // —— 解析：完整名 + 16 位服务 UUID + 厂商数据 ——
  const fullAdv: number[] = ad(0x09, ascii('BL_PCM03SMAX')).concat(ad(0x03, [0xf0, 0xff]))
    .concat(ad(0xff, [0x4c, 0x00, 0x02]));
  const full: AdvInfo = parseAdvData(bufferOf(fullAdv));
  eq('解析：完整本地名', full.names, ['BL_PCM03SMAX']);
  eq('解析：16 位服务 UUID 短码', full.serviceUuids, ['fff0']);
  eq('解析：厂商 ID 小端', full.manufacturerIds, [0x004c]);
  eq('解析：保留原始 hex', full.hex, hexOf(fullAdv));

  // —— 解析：短名 + 广播名缺失（deviceName 为空）——
  const shortAdv: AdvInfo = parseAdvData(bufferOf(ad(0x08, ascii('M14PRO'))));
  eq('解析：短本地名', shortAdv.names, ['M14PRO']);
  eq('解析：无 UUID', shortAdv.serviceUuids, []);
  eq('解析：无厂商数据', shortAdv.manufacturerIds, []);

  // —— 解析：截断 / 空数据不抛错 ——
  const truncated: AdvInfo = parseAdvData(bufferOf([0x05, 0x09, 0x41]));
  eq('解析：截断数据不越界', truncated.names, []);
  const empty: AdvInfo = parseAdvData(bufferOf([]));
  eq('解析：空数据', empty.hex, '');

  // —— 匹配优先级 ——
  const byAdvName = new BleScanDevice('AA:BB:CC:DD:EE:01', 'BL_PCM03SMAX', -60);
  eq('匹配：广播名', matchScanDevice(byAdvName), ScanMatch.ADV_NAME);

  const byAdvDataName = new BleScanDevice('AA:BB:CC:DD:EE:02', '', -70, ['BL_PCM03S'], []);
  eq('匹配：广播数据里的本地名', matchScanDevice(byAdvDataName), ScanMatch.ADV_DATA_NAME);

  const byService = new BleScanDevice('AA:BB:CC:DD:EE:03', '', -80, [], ['fff0']);
  eq('匹配：FFF0 兜底', matchScanDevice(byService), ScanMatch.SERVICE_FFF0);

  const byFullService = new BleScanDevice('AA:BB:CC:DD:EE:04', '', -80, [],
    ['0000fff0-0000-1000-8000-00805f9b34fb']);
  eq('匹配：FFF0 全码兜底', matchScanDevice(byFullService), ScanMatch.SERVICE_FFF0);

  const unrelated = new BleScanDevice('AA:BB:CC:DD:EE:05', 'Mi Band', -90, ['Mi Band'], ['fe95']);
  eq('匹配：无关设备', matchScanDevice(unrelated), ScanMatch.NONE);

  // —— 真机实证：工厂名 + 厂商 ID 0xFFFF + 6 字节负载 ——
  const machineAdv: number[] = ad(0x06, []) // flags
    .concat(ad(0xff, [0xff, 0xff, 0x5a, 0x40, 0xb4, 0xa5, 0x66, 0x78]))
    .concat(ad(0x09, ascii('Hi-t-1292G0_405A')));
  const machineAdvInfo: AdvInfo = parseAdvData(bufferOf(machineAdv));
  eq('解析：厂商 ID 0xFFFF', machineAdvInfo.manufacturerIds, [0xffff]);
  eq('解析：厂商负载', machineAdvInfo.manufacturerPayloads, ['5a40b4a56678']);

  const machine = new BleScanDevice('AC:8E:F1:57:30:D0', 'Hi-t-1292G0_405A', -48, machineAdvInfo.names, [],
    machineAdvInfo.hex, machineAdvInfo.manufacturerIds, machineAdvInfo.manufacturerPayloads, true);
  eq('匹配：工厂名 + 厂商数据', matchScanDevice(machine), ScanMatch.MANUFACTURER);
  eq('展示名归一化', displayNameOf(machine, ScanMatch.MANUFACTURER), 'PCM03_405A');

  const machineNotConnectable = new BleScanDevice('AC:8E:F1:57:30:D1', 'Hi-t-1292G0_405B', -80,
    machineAdvInfo.names, [], machineAdvInfo.hex, machineAdvInfo.manufacturerIds,
    machineAdvInfo.manufacturerPayloads, false);
  eq('匹配：不可连接的工厂名设备不算目标', matchScanDevice(machineNotConnectable), ScanMatch.NONE);

  const namedMachine = new BleScanDevice('AA:BB:CC:DD:EE:06', 'PCM03_405A', -50);
  eq('匹配：真实广播名 PCM03_405A', matchScanDevice(namedMachine), ScanMatch.ADV_NAME);

  if (failed > 0) {
    console.log('\n' + failed + ' case(s) failed');
    process.exit(1);
  }
  console.log('\nall adv cases passed');
}

main();
