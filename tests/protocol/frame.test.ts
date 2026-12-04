/**
 * 协议层自测（无 HarmonyOS 依赖）：帧编解码 / 分包重组 / 命令包 / 回环传输。
 *
 * 运行：scripts/run-protocol-tests.sh
 */


declare const process: { exit(code: number): void };

import { PcmFrameCodec, FrameFragmenter, FrameReassembler } from '../../entry/src/main/ets/services/ble/pcm-frame';
import { PcmCommands, PcmMode, toPcmMode } from '../../entry/src/main/ets/services/ble/pcm-commands';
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

  // —— 回包解析（A 级字节布局）——
  eq('设备状态解析',
    PcmCommands.parseDeviceState([0, 78, 1, 158, 3, 0]),
    { battery: 78, chargeState: 1, temperatureF: 158, state: 3, errorCode: 0 });
  eq('温度设置解析',
    PcmCommands.parseTempSetting([100, 208, 140]),
    { minF: 100, maxF: 208, presetF: 140 });
  eq('工作参数不足 12 字节返回 null', PcmCommands.parseWorkParams([1, 2, 3]), null);
  const params = PcmCommands.parseWorkParams([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
  eq('工作参数分组', params === null ? null : params.extraction.value, 3);
  eq('工作参数流速上限', params === null ? null : params.pressureMax, 11);

  // —— WorkMode → PcmMode（两套枚举数值不同，不能直传）——
  eq('hotWater(0) → PcmMode.hotWater(1)', toPcmMode(0), PcmMode.HOT_WATER);
  eq('hotExtraction(1) → PcmMode.hotExtraction(0)', toPcmMode(1), PcmMode.HOT_EXTRACTION);
  eq('extraction(2) → PcmMode.onlyExtraction(2)', toPcmMode(2), PcmMode.ONLY_EXTRACTION);
  eq('0x02 负载：[PcmMode, 开关]', PcmCommands.setWorkState(toPcmMode(0), true).payload, [1, 1]);
  eq('0x02 停止负载', PcmCommands.setWorkState(toPcmMode(2), false).payload, [2, 0]);

  // —— 回环传输：写入后收到合法回包 ——
  const loopback: LoopbackBleTransport = new LoopbackBleTransport();
  const reply: number[] = await new Promise<number[]>((resolve: (bytes: number[]) => void) => {
    loopback.onNotification((bytes: number[]) => {
      resolve(bytes);
    });
    loopback.write(tempFrame).catch(() => {
      resolve([]);
    });
  });
  const replyFrame = PcmFrameCodec.parse(reply);
  eq('回环：回包命令号', replyFrame === null ? null : replyFrame.command, 0x16);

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
