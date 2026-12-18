/**
 * 协议层自测（无 HarmonyOS 依赖）：帧编解码 / 分包重组 / 命令包 / 回环传输。
 *
 * 运行：scripts/run-protocol-tests.sh
 */


declare const process: { exit(code: number): void };

import { PcmFrameCodec, FrameFragmenter, FrameReassembler } from '../../entry/src/main/ets/services/ble/pcm-frame';
import { BrewMode, PcmCommands, toBrewMode } from '../../entry/src/main/ets/services/ble/pcm-commands';
import { LoopbackBleTransport } from '../../entry/src/main/ets/services/ble/loopback-ble-transport';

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

function asciiOf(text: string): number[] {
  const out: number[] = [];
  for (let index = 0; index < text.length; index++) {
    out.push(text.charCodeAt(index));
  }
  return out;
}

function hex(bytes: number[]): string {
  return bytes.map((b: number) => b.toString(16).padStart(2, '0')).join(' ');
}

async function main(): Promise<void> {
  // —— 帧往返 ——
  const tempPacket = PcmCommands.setTemperature(140);
  const tempFrame: number[] = PcmFrameCodec.build(tempPacket.command, tempPacket.payload, false);
  console.log('frame: ' + hex(tempFrame));
  const parsed = PcmFrameCodec.parse(tempFrame);
  eq('帧往返：命令号', parsed === null ? null : parsed.command, 0x16);
  eq('帧往返：负载', parsed === null ? null : parsed.payload, [140]);
  eq('帧长度字段 == 实际长度', PcmFrameCodec.declaredLength(tempFrame), tempFrame.length);

  // —— 坏帧必须被拒 ——
  const badChecksum: number[] = tempFrame.slice(0);
  badChecksum[5] = 0;
  eq('坏校验和被拒', PcmFrameCodec.parse(badChecksum), null);
  eq('长度不一致被拒', PcmFrameCodec.parse(tempFrame.slice(0, tempFrame.length - 1)), null);
  eq('坏魔数被拒', PcmFrameCodec.parse([0x00, 0x00, 0x06, 0x26, 0x16, 0x8c]), null);
  eq('空帧被拒', PcmFrameCodec.parse([]), null);
  eq('过短帧被拒', PcmFrameCodec.parse([0x7e, 0x00, 0x04]), null);
  eq('多余尾字节被拒', PcmFrameCodec.parse(tempFrame.concat([0x00])), null);

  // —— XOR 变体（rollingCode + 随机字节）——
  const wrapped: number[] = PcmFrameCodec.wrapRollingCode(tempFrame, 4660, 0x12, 0x34);
  const unwrapped = PcmFrameCodec.unwrapRollingCode(wrapped);
  eq('XOR：rollingCode', unwrapped === null ? null : unwrapped.rollingCode, 4660);
  eq('XOR：还原后可解析', unwrapped === null ? null : PcmFrameCodec.parse(unwrapped.frame)?.payload, [140]);
  const tampered: number[] = wrapped.slice(0);
  tampered[tampered.length - 1] = 0;
  eq('XOR：被篡改的 rollingCode 拒绝解包', PcmFrameCodec.unwrapRollingCode(tampered), null);

  // —— 分包与重组 ——
  const chunks: number[][] = FrameFragmenter.split(tempFrame, 8);
  eq('分包：按 MTU 切成 2 段', chunks.length, 2);
  const reassembler: FrameReassembler = new FrameReassembler();
  let assembled: number[] = [];
  for (let index = 0; index < chunks.length; index++) {
    reassembler.push(chunks[index]);
    assembled = reassembler.next();
    if (assembled.length > 0) {
      break;
    }
  }
  eq('重组：与原帧一致', assembled, tempFrame);

  // —— 两帧粘包 + 噪声重同步 ——
  const sticky: FrameReassembler = new FrameReassembler();
  sticky.push(tempFrame.concat(tempFrame));
  eq('粘包：第一帧', sticky.next(), tempFrame);
  eq('粘包：第二帧', sticky.next(), tempFrame);
  eq('粘包：没有第三帧', sticky.next(), []);
  const noisy: FrameReassembler = new FrameReassembler();
  noisy.push([0x00, 0xff, 0x33].concat(tempFrame));
  eq('噪声后可重同步', noisy.next(), tempFrame);

  // —— 回包解析（真机布局 + 第三方 Web 控制器 v1.2.0 对照）——
  // 真机：7e 00 0b c5 00 01 55 c4 22 00 00 → 85% / 机型字节 0xc4 / 当前34℃ / 待机 / 无错误
  // 注意：首字节 01 是固定值，不是充电态（未充电时同样为 01）。
  eq('设备状态解析（真机样例）',
    PcmCommands.parseDeviceState([0x01, 0x55, 0xc4, 0x22, 0x00, 0x00]),
    { battery: 0x55, temperatureC: 0x22, state: 0, errorCode: 0 });
  eq('设备状态解析：首字节不参与电量/温度',
    PcmCommands.parseDeviceState([0x09, 78, 196, 34, 3, 0]),
    { battery: 78, temperatureC: 34, state: 3, errorCode: 0 });
  eq('设备状态解析：电量 101 被拒',
    PcmCommands.parseDeviceState([0x01, 101, 196, 34, 0, 0]), null);
  eq('设备状态解析：电量 -1 被拒',
    PcmCommands.parseDeviceState([0x01, -1, 196, 34, 0, 0]), null);
  eq('设备状态解析：状态 7 被拒',
    PcmCommands.parseDeviceState([0x01, 78, 196, 34, 7, 0]), null);
  eq('设备状态解析：短包被拒',
    PcmCommands.parseDeviceState([0x01, 78, 196, 34, 0]), null);
  eq('设备状态解析：边界值有效且首字节任意',
    PcmCommands.parseDeviceState([0xff, 0, 0, 0, 6, 0]),
    { battery: 0, temperatureC: 0, state: 6, errorCode: 0 });
  eq('设备状态解析：电量 100 有效',
    PcmCommands.parseDeviceState([0x00, 100, 255, 100, 6, 255]),
    { battery: 100, temperatureC: 100, state: 6, errorCode: 255 });
  eq('温度设置解析',
    PcmCommands.parseTempSetting([100, 208, 140]),
    { minF: 100, maxF: 208, presetF: 140 });
  eq('温度设置解析：长度 2 被拒', PcmCommands.parseTempSetting([100, 208]), null);
  eq('温度设置解析：长度 4 被拒', PcmCommands.parseTempSetting([100, 208, 140, 0]), null);
  // —— 官方 App 真机抓包对照（2026-12-06 16:40:10，周日）——
  const officialTime = new Date(2026, 11, 6, 16, 40, 10);
  eq('setTime 负载与真机一致', PcmCommands.setTime(officialTime).payload,
    [0x07, 0x0c, 0x06, 0x06, 0x10, 0x28, 0x0a]);
  eq('setTime 整帧与真机一致',
    PcmFrameCodec.build(0x04, PcmCommands.setTime(officialTime).payload, true),
    [0x7f, 0x00, 0x0c, 0xf0, 0x04, 0x07, 0x0c, 0x06, 0x06, 0x10, 0x28, 0x0a]);
  const ack = PcmFrameCodec.parse([0x7e, 0x00, 0x06, 0x89, 0x04, 0x01]);
  eq('设备 ack 可解析', ack === null ? null : [ack.command, ack.payload], [0x04, [0x01]]);
  const firstFrag = PcmFrameCodec.parse(
    [0x7e, 0x40, 0x14, 0x33, 0x08, 0x19, 0x05, 0x30, 0x2e, 0x30, 0x2e, 0x32,
      0x05, 0x30, 0x2e, 0x30, 0x2e, 0x32, 0x0a, 0x50]);
  eq('分片标志位不影响长度与校验',
    firstFrag === null ? null : [firstFrag.command, firstFrag.payload.length], [0x08, 15]);
  const stateFrame = PcmFrameCodec.parse([0x7e, 0x00, 0x0b, 0xc5, 0x00, 0x01, 0x55, 0xc4, 0x22, 0x00, 0x00]);
  eq('真机状态帧可解析',
    stateFrame === null ? null : PcmCommands.parseDeviceState(stateFrame.payload),
    { battery: 0x55, temperatureC: 0x22, state: 0, errorCode: 0 });
  const params = PcmCommands.parseWorkParams([8, 1, 0, 10, 2, 0, 10, 120, 30, 250, 1, 15]);
  eq('工作参数：流速', params === null ? null : params.flow, 8);
  eq('工作参数：预浸', params === null ? null : params.preSoakSeconds, 1);
  eq('工作参数：停顿', params === null ? null : params.standstillSeconds, 2);
  eq('工作参数：萃取', params === null ? null : params.extractionSeconds, 120);
  eq('工作参数：短包拒绝', PcmCommands.parseWorkParams([8, 1, 0, 10, 2, 0, 10]), null);
  eq('工作参数：长度 11 拒绝',
    PcmCommands.parseWorkParams([8, 1, 0, 10, 2, 0, 10, 120, 30, 250, 1]), null);
  eq('工作参数：长度 13 拒绝',
    PcmCommands.parseWorkParams([8, 1, 0, 10, 2, 0, 10, 120, 30, 250, 1, 15, 0]), null);
  eq('0x18 负载：[流速, 预浸, 停顿, 萃取]',
    PcmCommands.setWorkParams(1, 2, 120, 8)[0].payload, [8, 1, 2, 120]);

  eq('250 秒按单字节原值编码', PcmCommands.setWorkParams(1, 2, 250, 8)[0]?.payload, [8, 1, 2, 250]);
  for (const seconds of [255, 256, 260, 300, 360]) {
    eq(`${seconds} 秒越界，不生成 0x18`, PcmCommands.setWorkParams(1, 2, seconds, 8), []);
  }

  // —— WorkMode → BrewMode（0x02 首字节：0 加热 / 1 加热萃取 / 2 仅萃取）——
  eq('hotWater(0) → BrewMode.HEAT(0)', toBrewMode(0), BrewMode.HEAT);
  eq('hotExtraction(1) → BrewMode.HEAT_AND_EXTRACT(1)', toBrewMode(1), BrewMode.HEAT_AND_EXTRACT);
  eq('extraction(2) → BrewMode.ONLY_EXTRACTION(2)', toBrewMode(2), BrewMode.ONLY_EXTRACTION);
  eq('0x02 加热负载', PcmCommands.setWorkState(toBrewMode(0), true).payload, [0, 1]);
  eq('0x02 加热萃取负载', PcmCommands.setWorkState(toBrewMode(1), true).payload, [1, 1]);
  eq('0x02 停止负载', PcmCommands.setWorkState(toBrewMode(2), false).payload, [2, 0]);

  // —— 回环传输：写入后收到合法回包 ——
  const loopback: LoopbackBleTransport = new LoopbackBleTransport();
  async function exchange(cmd: number, payload: number[]): Promise<number[] | undefined> {
    const reply = await new Promise<number[]>((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error(`回环超时 0x${cmd.toString(16)}`)), 1000);
      loopback.onNotification(bytes => {
        clearTimeout(timer);
        resolve(bytes);
      });
      loopback.write(PcmFrameCodec.build(cmd, payload, false)).catch(reject);
    });
    const frame = PcmFrameCodec.parse(reply);
    eq(`回环命令号 0x${cmd.toString(16)}`, frame?.command, cmd);
    return frame?.payload;
  }
  eq('温度回显', await exchange(0x16, [168]), [168]);
  eq('时间握手应答', await exchange(0x04, [7, 12, 6, 6, 16, 40, 10]), [1]);
  eq('启动应答', await exchange(0x02, [1, 1]), [1]);
  eq('默认参数完整布局', await exchange(0x17, []), [8, 1, 0, 10, 2, 0, 10, 120, 30, 250, 1, 15]);
  eq('写工作参数应答', await exchange(0x18, [9, 3, 4, 250]), [1]);
  eq('回读保留范围字节', await exchange(0x17, []), [9, 3, 0, 10, 4, 0, 10, 250, 30, 250, 1, 15]);

  // —— 设备信息 0x08（真机两段分片合并后的负载）——
  const infoPayload: number[] = [25, 5].concat(asciiOf('0.0.2')).concat([5]).concat(asciiOf('0.0.2'))
    .concat([10]).concat(asciiOf('PCM03SMAXP')).concat([9, 0, 0, 0, 0, 0]);
  const info = PcmCommands.parseDeviceInfo(infoPayload);
  eq('设备信息：固件', info === null ? null : info.firmware, '0.0.2');
  eq('设备信息：型号', info === null ? null : info.model, 'PCM03SMAXP');

  if (failed > 0) {
    console.log('protocol tests: ' + failed + ' failed');
    process.exit(1);
  }
  console.log('protocol tests: all passed');
}

main().catch((error: Error) => {
  console.log('protocol tests crashed: ' + error.message);
  process.exit(1);
});
