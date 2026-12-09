/**
 * 链路自测（回环传输）：连接 → 时间戳握手 → 读配置 → 轮询快照 → 下发命令 → 断开。
 *
 * 运行：scripts/run-protocol-tests.sh
 */


declare const process: { exit(code: number): void };

import { PcmLink, LinkStage } from '../../entry/src/main/ets/services/ble/pcm-link';
import { LoopbackBleTransport } from '../../entry/src/main/ets/services/ble/loopback-ble-transport';
import { PcmDeviceSnapshot } from '../../entry/src/main/ets/services/ble/pcm-commands';

let failed: number = 0;

function check(name: string, condition: boolean, detail?: string): void {
  if (condition) {
    console.log('PASS ' + name);
    return;
  }
  failed += 1;
  console.log('FAIL ' + name + (detail === undefined ? '' : '  (' + detail + ')'));
}

async function main(): Promise<void> {
  const link: PcmLink = new PcmLink(new LoopbackBleTransport());
  let snapshot: PcmDeviceSnapshot | null = null;
  let lost: boolean = false;
  link.setSnapshotListener((value: PcmDeviceSnapshot) => {
    snapshot = value;
  });
  link.setLinkLostListener(() => {
    lost = true;
  });

  await link.connect('loopback-pcm03s-max');
  check('连接后进入 READY', link.currentStage() === LinkStage.READY, String(link.currentStage()));
  check('连接态为真', link.isConnected());

  const state = await link.requestState();
  check('轮询拿到设备状态', state !== null);
  check('状态快照已写入', snapshot !== null);
  const value: PcmDeviceSnapshot | null = snapshot;
  check('电量为 A 级字节布局', value !== null && value.battery === 78);
  check('水温按摄氏度解析', value !== null && value.temperatureC === 25);

  check('温度设置已读到', link.tempSetting !== null);
  check('温度下限 100℉', link.tempSetting !== null && link.tempSetting.minF === 100);
  check('温度上限 208℉', link.tempSetting !== null && link.tempSetting.maxF === 208);

  // WorkMode 入参（1 = 加热萃取），链路内部转换为 BrewMode 后下发。
  check('下发工作状态', await link.setWorkState(1, true));
  check('下标 0x17 读工作参数可返回', (await link.requestWorkParams()) === null ||
    link.workParams !== null);
  check('恢复默认序列', await link.resetDevice());

  await link.disconnect();
  check('断开后不再连接', !link.isConnected());
  check('主动断开不触发“意外断连”', !lost);
  check('断开后状态回到可重连', link.currentStage() === LinkStage.IDLE);

  if (failed > 0) {
    console.log('link tests: ' + failed + ' failed');
    process.exit(1);
  }
  console.log('link tests: all passed');
}

main().catch((error: Error) => {
  console.log('link tests crashed: ' + error.message);
  process.exit(1);
});
