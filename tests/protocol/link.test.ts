/** 离线链路回归。通过真实帧收发，只在传输边界注入时序和故障。 */
declare const process: { exit(code: number): void };
declare function setImmediate(callback: () => void): void;

import { BleConstants } from '../../entry/src/main/ets/services/ble/ble-constants';
import { PcmLink, LinkStage } from '../../entry/src/main/ets/services/ble/pcm-link';
import { LoopbackBleTransport } from '../../entry/src/main/ets/services/ble/loopback-ble-transport';
import { PcmDeviceSnapshot, PcmWorkParams } from '../../entry/src/main/ets/services/ble/pcm-commands';

let failed = 0;
function eq(name: string, actual: unknown, expected: unknown): void {
  if (JSON.stringify(actual) === JSON.stringify(expected)) {
    console.log('PASS ' + name);
  } else {
    failed++;
    console.error('FAIL ' + name, { actual, expected });
  }
}

function params(value: PcmWorkParams | null): number[] | null {
  return value && [value.flow, value.preSoakSeconds, value.standstillSeconds, value.extractionSeconds];
}

const flush = () => new Promise<void>(resolve => setImmediate(resolve));
const timeout = 60;
const waitForRetry = () => new Promise<void>(resolve => setTimeout(resolve, timeout * 2 + 20));

class Wire extends LoopbackBleTransport {
  frames: number[][] = [];
  notify: (bytes: number[]) => void;
  connection: (connected: boolean, reason: number) => void;
  open = false;
  empty = -1;
  drop = -1;
  failHandshake = false;
  start: 'normal' | 'holdAck' | 'earlyAck' | 'holdWrite' = 'normal';
  release: () => void;
  holdTimeAck = false;
  releaseTime: () => void;

  onNotification(listener: (bytes: number[]) => void): void {
    this.notify = listener;
  }

  onConnectionChange(listener: (connected: boolean, reason: number) => void): void {
    super.onConnectionChange(listener);
    this.connection = listener;
  }

  async connect(id: string): Promise<number> {
    this.open = true;
    return super.connect(id);
  }

  async disconnect(): Promise<void> {
    this.open = false;
    await super.disconnect();
  }

  async write(bytes: number[]): Promise<boolean> {
    const cmd = bytes[4];
    this.frames.push(bytes.slice(4));
    if (this.failHandshake && cmd === 4) return false;
    if (cmd === this.drop) {
      this.open = false;
      this.connection(false, 1);
      return true;
    }
    const notify = this.notify;
    const reply = cmd === this.empty ? LoopbackBleTransport.wrap(cmd, []) : this.reply(bytes);
    if (cmd === 4 && this.holdTimeAck) {
      this.releaseTime = () => notify(reply);
      return true;
    }
    if (cmd === 2 && bytes[6] === 1) {
      if (this.start === 'holdAck') {
        this.release = () => notify(reply);
        return true;
      }
      if (this.start === 'earlyAck') {
        notify(reply);
        await flush();
        return true;
      }
      if (this.start === 'holdWrite') {
        await new Promise<void>(resolve => { this.release = resolve; });
        return true;
      }
    }
    setImmediate(() => notify(reply));
    return true;
  }

  workFrames(): number[][] {
    return this.frames.filter(frame => frame[0] === 2);
  }
}

async function roundTrip(link: PcmLink, wire: Wire): Promise<void> {
  const snapshots: PcmDeviceSnapshot[] = [];
  let lost = 0;
  link.setSnapshotListener(value => snapshots.push(value));
  link.setLinkLostListener(() => { lost++; });
  await link.connect('A');
  eq('初始化进入 READY', link.currentStage(), LinkStage.READY);
  eq('连接态为真', link.isConnected(), true);
  eq('初始化已有待机快照', link.latestSnapshot()?.state, 0);
  const count = snapshots.length;
  const state = await link.requestState();
  eq('轮询推送新快照', snapshots.length, count + 1);
  eq('状态电量、水温、工作态和错误码', [state?.battery, state?.temperatureC, state?.state, state?.errorCode], [78, 25, 0, 0]);
  eq('0x08 型号', link.deviceInfo()?.model, 'PCM03SMAXP');
  eq('温度上下限与预设', [link.tempSetting?.minF, link.tempSetting?.maxF, link.tempSetting?.presetF], [100, 208, 140]);
  eq('0x17 工作参数', params(await link.requestWorkParams()), [8, 1, 2, 120]);
  eq('写温度成功', await link.setTemperature(168), true);
  eq('温度回读', (await link.requestTempSetting())?.presetF, 168);
  eq('写工作参数成功', await link.setWorkParams(3, 4, 250, 9), true);
  eq('0x18 后 0x17 回读四项新值', params(await link.requestWorkParams()), [9, 3, 4, 250]);
  wire.frames = [];
  eq('越界写入返回失败', await link.setWorkParams(3, 4, 360, 9), false);
  eq('越界无写帧', wire.frames.filter(frame => frame[0] === 0x18), []);
  wire.empty = 0x15;
  eq('空温度回包拒绝旧预设', await link.requestTempSetting(), null);
  wire.empty = 0x17;
  eq('空工作参数回包拒绝旧参数', await link.requestWorkParams(), null);
  wire.empty = 0;
  eq('空状态回包拒绝旧快照', await link.requestState(), null);
  wire.empty = -1;
  eq('复位应答', await link.resetDevice(), true);
  eq('复位后重读默认值', params(await link.requestWorkParams()), [8, 1, 2, 120]);
  await link.disconnect();
  eq('主动断开回到空闲且不报意外断连', [link.currentStage(), link.isConnected(), lost], [LinkStage.IDLE, false, 0]);
}

async function stopBeforeAck(link: PcmLink, wire: Wire): Promise<void> {
  await link.connect('A');
  wire.start = 'holdAck';
  const start = link.setWorkState(1, true);
  await flush();
  eq('已写启动，确认仍被扣留', wire.workFrames(), [[2, 1, 1]]);
  const stop = link.setWorkState(1, false);
  await flush();
  eq('启动确认前已写停止', wire.workFrames(), [[2, 1, 1], [2, 1, 0]]);
  wire.release();
  eq('被停止抢占的启动不能成功', await start, false);
  eq('停止成功', await stop, true);
  await waitForRetry();
  eq('迟到确认后不再启动', wire.workFrames(), [[2, 1, 1], [2, 1, 0]]);
  eq('设备已待机', (await link.requestState())?.state, 0);
}

async function earlyAck(link: PcmLink, wire: Wire): Promise<void> {
  await link.connect('A');
  wire.start = 'earlyAck';
  eq('先通知后写完仍确认成功', await link.setWorkState(1, true), true);
  await waitForRetry();
  eq('跨过重试窗口只发送一次启动', wire.workFrames(), [[2, 1, 1]]);
  eq('回环设备进入加热萃取', (await link.requestState())?.state, 1);
}

async function initFailure(link: PcmLink, wire: Wire, fault: string): Promise<void> {
  if (fault === '握手失败') wire.failHandshake = true;
  if (fault === '读配置断开') wire.drop = 0x15;
  if (fault === '初始状态为空') wire.empty = 0;
  let rejected = false;
  try { await link.connect('A'); } catch { rejected = true; }
  eq(fault + '拒绝连接', rejected, true);
  eq(fault + '退出初始化', [LinkStage.IDLE, LinkStage.FAILED].includes(link.currentStage()), true);
  eq(fault + '释放传输和缓存', [wire.open, link.isConnected(), link.latestSnapshot(), link.tempSetting,
    link.workParams, link.deviceInfo()], [false, false, null, null, null, null]);
  wire.drop = wire.empty = -1;
  wire.failHandshake = false;
  await link.connect('B');
  eq(fault + '后可重新连接', [link.currentStage(), link.isConnected(), link.latestSnapshot()?.state], [LinkStage.READY, true, 0]);
}

async function reconnect(link: PcmLink, wire: Wire): Promise<void> {
  await link.connect('A');
  const oldNotify = wire.notify;
  const oldConnection = wire.connection;
  wire.start = 'holdWrite';
  const start = link.setWorkState(1, true);
  await flush();
  await link.disconnect();
  eq('断开清空会话数据', [link.latestSnapshot(), link.tempSetting, link.workParams, link.deviceInfo()], [null, null, null, null]);
  wire.frames = [];
  wire.start = 'normal';
  await link.connect('A');
  eq('重连首帧反映设备仍在工作', link.latestSnapshot()?.state, 1);
  wire.release();
  eq('旧写入不能成功', await start, false);
  oldNotify(LoopbackBleTransport.wrap(0, [1, 11, 0, 22, 0, 0]));
  eq('旧通知不能覆盖重连快照', [link.latestSnapshot()?.battery, link.latestSnapshot()?.state], [78, 1]);
  await waitForRetry();
  eq('旧写入完成后不能在新连接重发', wire.workFrames(), []);
  oldConnection(false, 1);
  eq('旧断连回调不影响新连接', [link.currentStage(), link.isConnected()], [LinkStage.READY, true]);
}

async function invalidFrames(link: PcmLink, wire: Wire): Promise<void> {
  await link.connect('A');
  const before = link.latestSnapshot();
  const corrupted = LoopbackBleTransport.wrap(0, [1, 11, 0, 22, 0, 0]);
  corrupted[3] = (corrupted[3] + 1) & 0xff;
  wire.notify(corrupted);
  await flush();
  eq('坏校验状态帧被忽略', link.latestSnapshot(), before);
  wire.notify(LoopbackBleTransport.wrap(0, [1, 101, 0, 25, 0, 0]));
  await flush();
  eq('越界电量状态帧被忽略', link.latestSnapshot(), before);
  wire.notify(LoopbackBleTransport.wrap(0, [1, 50, 0, 25, 7, 0]));
  await flush();
  eq('越界状态状态帧被忽略', link.latestSnapshot(), before);
  const state = await link.requestState();
  eq('非法帧后仍能读取合法状态', [state?.battery, state?.temperatureC, state?.state, state?.errorCode],
    [78, 25, 0, 0]);
}

async function emptyAcks(link: PcmLink, wire: Wire): Promise<void> {
  await link.connect('A');
  wire.empty = 0x02;
  eq('0x02 空 ACK 失败', await link.setWorkState(1, true), false);
  wire.empty = 0x18;
  eq('0x18 空 ACK 失败', await link.setWorkParams(3, 4, 250, 9), false);
  wire.empty = -1;
}

async function emptyHandshakeAck(link: PcmLink, wire: Wire): Promise<void> {
  wire.empty = 0x04;
  let rejected = false;
  try { await link.connect('A'); } catch { rejected = true; }
  eq('0x04 空 ACK 拒绝连接', rejected, true);
  eq('0x04 空 ACK 后不在 READY', link.currentStage() === LinkStage.READY, false);
  eq('0x04 空 ACK 后未保持连接', link.isConnected(), false);
  wire.empty = -1;
}

async function stateFailuresExitReady(link: PcmLink, wire: Wire): Promise<void> {
  await link.connect('A');
  let lost = 0;
  link.setLinkLostListener(() => { lost++; });
  wire.empty = 0;
  eq('状态失败 1', await link.requestState(), null);
  eq('第一次后仍在 READY', link.currentStage(), LinkStage.READY);
  eq('状态失败 2', await link.requestState(), null);
  eq('第二次后仍在 READY', link.currentStage(), LinkStage.READY);
  eq('状态失败 3', await link.requestState(), null);
  eq('连续三次状态失败退出 READY', link.currentStage() === LinkStage.READY, false);
  eq('状态失败退出后释放连接与快照',
    [wire.open, link.isConnected(), link.latestSnapshot(), lost], [false, false, null, 1]);
  wire.empty = -1;
}

async function pendingStartNoRetry(link: PcmLink, wire: Wire): Promise<void> {
  await link.connect('A');
  wire.start = 'holdAck';
  const start = link.setWorkState(1, true);
  await flush();
  eq('挂起启动已写一次', wire.workFrames(), [[2, 1, 1]]);
  await waitForRetry();
  eq('挂起启动超时不自动重发', wire.workFrames(), [[2, 1, 1]]);
  wire.release();
  eq('挂起启动最终失败', await start, false);
  await waitForRetry();
  eq('迟到 ACK 后仍不重发启动', wire.workFrames(), [[2, 1, 1]]);
}

async function scanKeepsConnection(link: PcmLink, wire: Wire): Promise<void> {
  await link.connect('A');
  const session = link.sessionId();
  await link.scan(() => {});
  eq('已连接时扫描不改变阶段', link.currentStage(), LinkStage.READY);
  eq('已连接时扫描不改变连接态', link.isConnected(), true);
  eq('已连接时扫描不切换会话', link.sessionId(), session);
  eq('扫描后连接仍可读取状态', (await link.requestState())?.state, 0);
}

async function sessionFreshness(link: PcmLink, wire: Wire): Promise<void> {
  eq('未连接状态不新鲜', link.hasFreshState(), false);
  await link.connect('A');
  const firstSession = link.sessionId();
  eq('就绪后当前会话状态新鲜', link.hasFreshState(), true);
  await link.disconnect();
  eq('断开后旧状态不新鲜', link.hasFreshState(), false);
  wire.holdTimeAck = true;
  const reconnecting = link.connect('A');
  await flush();
  eq('新会话建立中旧状态不新鲜', link.hasFreshState(), false);
  eq('新会话代次已变化', link.sessionId() === firstSession, false);
  wire.holdTimeAck = false;
  wire.releaseTime();
  await reconnecting;
  eq('新会话就绪后仅当前状态新鲜', link.hasFreshState(), true);
}

async function main(): Promise<void> {
  // 只缩短本进程的超时，保留真实重试次数。挂起的 Promise 也必须使 CI 失败。
  Object.assign(BleConstants, { COMMAND_TIMEOUT_MS: timeout });
  const watchdog = setTimeout(() => { console.error('链路测试未结算'); process.exit(1); }, 10000);
  const tests = [roundTrip, stopBeforeAck, earlyAck, reconnect, invalidFrames, emptyAcks,
    emptyHandshakeAck, stateFailuresExitReady, pendingStartNoRetry, scanKeepsConnection,
    sessionFreshness];
  for (const fault of ['握手失败', '读配置断开', '初始状态为空']) {
    tests.push((link, wire) => initFailure(link, wire, fault));
  }
  for (const test of tests) {
    const wire = new Wire();
    const link = new PcmLink(wire);
    try { await test(link, wire); }
    catch (error) { failed++; console.error('FAIL', test.name, error); }
    finally { await link.disconnect(); }
  }
  clearTimeout(watchdog);
  if (failed > 0) {
    console.error(`link tests: ${failed} failed`);
    process.exit(1);
  }
  console.log('link tests: all passed');
}

main().catch(error => { console.error(error); process.exit(1); });
