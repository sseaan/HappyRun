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
import { DeviceInfo } from '../../entry/src/main/ets/domain/device-info';
import {
  ScanCandidates,
  ScanMatch,
  displayNameOf,
  matchScanDevice
} from '../../entry/src/main/ets/services/ble/ble-scan-match';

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

function idsOf(list: DeviceInfo[]): string[] {
  const ids: string[] = [];
  for (let index = 0; index < list.length; index++) {
    ids.push(list[index].id);
  }
  return ids;
}

function namesOf(list: DeviceInfo[]): string[] {
  const names: string[] = [];
  for (let index = 0; index < list.length; index++) {
    names.push(list[index].name);
  }
  return names;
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

  // —— 空名 + 厂商数据兼容；负载必须与 0xFFFF 配对，不能取无关厂商后缀 ——
  const emptyFactory = new BleScanDevice('AA:BB:CC:DD:EE:07', '', -50, [], [], '',
    [0x004c, 0xffff], ['deadbeef', '5a40b4a56678'], true);
  eq('匹配：空名 + 配对厂商数据', matchScanDevice(emptyFactory), ScanMatch.MANUFACTURER);
  eq('展示名：空名从配对的 FFFF 负载取后缀',
    displayNameOf(emptyFactory, ScanMatch.MANUFACTURER), 'PCM03_405A');

  const unrelatedManufacturer = new BleScanDevice('AA:BB:CC:DD:EE:08', '', -50, [], [], '',
    [0x004c], ['5a40b4a56678'], true);
  eq('匹配：非 FFFF 厂商负载不算目标', matchScanDevice(unrelatedManufacturer), ScanMatch.NONE);
  eq('展示名：不从未配对厂商负载取后缀',
    displayNameOf(unrelatedManufacturer, ScanMatch.MANUFACTURER), '');

  const unpairedManufacturer = new BleScanDevice('AA:BB:CC:DD:EE:09', '', -50, [], [], '',
    [0x004c, 0xffff], ['5a40b4a56678'], true);
  eq('匹配：厂商 ID 与负载按下标严格配对', matchScanDevice(unpairedManufacturer), ScanMatch.NONE);

  // —— 名称展示：AD 名、无关平台名不覆盖命中的产品名 ——
  const adNameOnly = new BleScanDevice('AA:BB:CC:DD:EE:0A', '', -70, ['PCM03_405A']);
  eq('匹配：仅 AD 名', matchScanDevice(adNameOnly), ScanMatch.ADV_DATA_NAME);
  eq('展示名：仅 AD 名展示 AD 名', displayNameOf(adNameOnly, ScanMatch.ADV_DATA_NAME), 'PCM03_405A');

  const unrelatedPlatformName = new BleScanDevice('AA:BB:CC:DD:EE:0B', 'Mi Band', -70, ['BL_PCM03S']);
  eq('匹配：AD 名优先于无关平台名', matchScanDevice(unrelatedPlatformName), ScanMatch.ADV_DATA_NAME);
  eq('展示名：使用命中的 AD 名', displayNameOf(unrelatedPlatformName, ScanMatch.ADV_DATA_NAME), 'BL_PCM03S');

  // —— 同时带 FFF0 的厂商设备仍归厂商，不降级为服务兜底 ——
  const factoryWithFff0 = new BleScanDevice('AC:8E:F1:57:30:D2', 'Hi-t-1292G0_405A', -48, [], ['fff0'], '',
    [0xffff], ['5a40b4a56678'], true);
  eq('匹配：工厂名 + 厂商 + FFF0 仍为厂商', matchScanDevice(factoryWithFff0), ScanMatch.MANUFACTURER);
  eq('展示名：FFFF 工厂名归一化', displayNameOf(factoryWithFff0, ScanMatch.MANUFACTURER), 'PCM03_405A');

  // —— 聚合：同 ID 多份广播合并，保留优质名称，空 ID 忽略 ——
  const multi = new ScanCandidates();
  multi.add(new BleScanDevice('AA:BB:CC:DD:EE:10', '', -80, ['BL_PCM03S']));
  multi.add(new BleScanDevice('AA:BB:CC:DD:EE:10', 'PCM03_405A', -55));
  multi.add(new BleScanDevice('AA:BB:CC:DD:EE:10', '', -60));
  eq('候选：同 ID 多份广播聚合并计数', multi.nearby(), 1);
  eq('候选：保留优质名称', namesOf(multi.matches()), ['PCM03_405A']);
  eq('候选：同 ID 去重', idsOf(multi.matches()), ['AA:BB:CC:DD:EE:10']);

  const completeName = new ScanCandidates();
  completeName.add(new BleScanDevice('AA:BB:CC:DD:EE:11', '', -60, ['M14']));
  completeName.add(new BleScanDevice('AA:BB:CC:DD:EE:11', '', -60, ['M14PRO']));
  eq('候选：后续更完整 AD 名替换短名', namesOf(completeName.matches()), ['M14PRO']);

  const emptyIds = new ScanCandidates();
  emptyIds.add(new BleScanDevice('', 'PCM03_405A', -50));
  eq('候选：空 ID 不聚合', emptyIds.nearby(), 0);
  eq('候选：空 ID 不展示', emptyIds.matches().length, 0);

  // —— 聚合：同 ID 分片证据可合并，厂商 ID/payload 仍逐份严格配对 ——
  const splitEvidence = new ScanCandidates();
  splitEvidence.add(new BleScanDevice('AA:BB:CC:DD:EE:12', 'Hi-t-1292G0_405A', -70, [], [], '', [], [], true));
  splitEvidence.add(new BleScanDevice('AA:BB:CC:DD:EE:12', '', -65, [], [], '',
    [0x004c, 0xffff], ['deadbeef', '5a40b4a56678'], true));
  eq('候选：同 ID 分片合并工厂证据', namesOf(splitEvidence.matches()), ['PCM03_405A']);

  const splitConnectable = new ScanCandidates();
  splitConnectable.add(new BleScanDevice('AA:BB:CC:DD:EE:13', '', -70, [], ['fff0'], '',
    [0xffff], ['5a40b4a56678'], false));
  splitConnectable.add(new BleScanDevice('AA:BB:CC:DD:EE:13', 'Hi-t-1292G0_405A', -60, [], [], '', [], [], true));
  eq('候选：跨广播合并可连接与厂商证据且仍归厂商',
    namesOf(splitConnectable.matches()), ['PCM03_405A']);

  const emptyMerge = new ScanCandidates();
  emptyMerge.add(new BleScanDevice('AA:BB:CC:DD:EE:14', '', -70, [], [], '', [], [], true));
  emptyMerge.add(new BleScanDevice('AA:BB:CC:DD:EE:14', '', -60, [], [], '',
    [0xffff], ['5a40b4a56678'], true));
  eq('候选：空名分片合并仍兼容厂商', namesOf(emptyMerge.matches()), ['PCM03_405A']);

  const otherThenEmpty = new ScanCandidates();
  otherThenEmpty.add(new BleScanDevice('AA:BB:CC:DD:EE:15', 'Mi Band', -60));
  otherThenEmpty.add(new BleScanDevice('AA:BB:CC:DD:EE:15', '', -55, [], [], '',
    [0xffff], ['5a40b4a56678'], true));
  eq('候选：明确其他名后补空名厂商不误报', otherThenEmpty.matches().length, 0);

  const emptyThenOther = new ScanCandidates();
  emptyThenOther.add(new BleScanDevice('AA:BB:CC:DD:EE:16', '', -55, [], [], '',
    [0xffff], ['5a40b4a56678'], true));
  emptyThenOther.add(new BleScanDevice('AA:BB:CC:DD:EE:16', '', -60, ['Mi Band'], []));
  eq('候选：空名厂商后补 AD 其他名不误报', emptyThenOther.matches().length, 0);

  // —— 列表：名称（含 AD 名）+ 工厂名都列出，名称优先，仅 FFF0 仅在无强匹配时回退 ——
  const mixed = new ScanCandidates();
  mixed.add(new BleScanDevice('AA:BB:CC:DD:EE:21', 'Hi-t-1292G0_405A', -45, [], ['fff0'], '',
    [0xffff], ['5a40b4a56678'], true));
  mixed.add(new BleScanDevice('AA:BB:CC:DD:EE:22', 'PCM03_1111', -80));
  mixed.add(new BleScanDevice('AA:BB:CC:DD:EE:23', '', -70, [], ['fff0']));
  eq('候选：名称在前厂商在后并排除仅服务兜底', idsOf(mixed.matches()),
    ['AA:BB:CC:DD:EE:22', 'AA:BB:CC:DD:EE:21']);
  eq('候选：名称与工厂设备都列出', namesOf(mixed.matches()), ['PCM03_1111', 'PCM03_405A']);

  const adNamed = new ScanCandidates();
  adNamed.add(new BleScanDevice('AA:BB:CC:DD:EE:24', '', -70, ['BL_PCM03S'], []));
  eq('候选：AD 名作为强匹配列出', namesOf(adNamed.matches()), ['BL_PCM03S']);

  const serviceOnly = new ScanCandidates();
  serviceOnly.add(new BleScanDevice('AA:BB:CC:DD:EE:31', '', -70, [], ['fff0']));
  serviceOnly.add(new BleScanDevice('AA:BB:CC:DD:EE:32', 'Other', -75, [],
    ['0000fff0-0000-1000-8000-00805f9b34fb']));
  eq('候选：无强匹配时回退仅服务 FFF0', idsOf(serviceOnly.matches()),
    ['AA:BB:CC:DD:EE:31', 'AA:BB:CC:DD:EE:32']);
  eq('候选：服务回退展示名', namesOf(serviceOnly.matches()),
    ['AA:BB:CC:DD:EE:31', 'Other']);
  eq('候选：服务回退电量未知', serviceOnly.matches()[0].battery, -1);

  // —— 不混合同名设备、不从不同 ID 组合证据 ——
  const sameName = new ScanCandidates();
  sameName.add(new BleScanDevice('AA:BB:CC:DD:EE:41', 'PCM03_405A', -50));
  sameName.add(new BleScanDevice('AA:BB:CC:DD:EE:42', 'PCM03_405A', -60));
  eq('候选：同名不同 ID 不合并', idsOf(sameName.matches()),
    ['AA:BB:CC:DD:EE:41', 'AA:BB:CC:DD:EE:42']);

  const crossId = new ScanCandidates();
  crossId.add(new BleScanDevice('AA:BB:CC:DD:EE:51', 'PCM03_405A', -60));
  crossId.add(new BleScanDevice('AA:BB:CC:DD:EE:52', 'Hi-t-1292G0_405A', -50, [], [], '',
    [0xffff], [], true));
  crossId.add(new BleScanDevice('AA:BB:CC:DD:EE:53', '', -50, [], [], '',
    [0x004c], ['5a40b4a56678'], true));
  eq('候选：不同 ID 的厂商 ID 与负载不会组合', idsOf(crossId.matches()),
    ['AA:BB:CC:DD:EE:51']);

  // —— 重复广播去重与内存有界（聚合后只保留一份） ——
  const repeated = new ScanCandidates();
  const repeatedId = 'AA:BB:CC:DD:EE:61';
  repeated.add(new BleScanDevice(repeatedId, '', -90));
  for (let index = 0; index < 2000; index++) {
    repeated.add(new BleScanDevice(repeatedId, '', -90, ['PCM03_405A'], ['fff0'], '',
      [0xffff], ['5a40b4a56678'], true));
  }
  repeated.add(new BleScanDevice(repeatedId, '', -90));
  eq('候选：大量重复广播只保留一台', repeated.nearby(), 1);
  eq('候选：重复广播结果去重', repeated.matches().length, 1);
  eq('候选：重复广播后名称仍正确', repeated.matches()[0].name, 'PCM03_405A');

  // —— 设备名分隔符不污染设备列表持久化编码 ——
  const unsafeName = new ScanCandidates();
  unsafeName.add(new BleScanDevice('AA:BB:CC:DD:EE:71', 'PCM03_405A|evil;drop', -50));
  const safeDevice = unsafeName.matches()[0];
  const encoded = safeDevice.id + '|' + safeDevice.name + '|' + safeDevice.battery + '|0';
  eq('候选：名称不含持久化分隔符',
    safeDevice.name.indexOf('|') < 0 && safeDevice.name.indexOf(';') < 0, true);
  eq('候选：名称不切开设备记录', encoded.split(';').length, 1);
  eq('候选：名称不增加字段段', encoded.split('|').length, 4);

  if (failed > 0) {
    console.log('\n' + failed + ' case(s) failed');
    process.exit(1);
  }
  console.log('\nall adv cases passed');
}

main();
