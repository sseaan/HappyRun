// Node 20+，TSC 可指定本地 tsc 路径。直接执行 node tests/control/run.cjs。
'use strict';
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const { createRequire } = require('node:module');
const os = require('node:os');
const path = require('node:path');
const { test, after } = require('node:test');
const { setImmediate: flush } = require('node:timers/promises');

const root = path.resolve(__dirname, '../../entry/src/main/ets');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-control-'));
const load = createRequire(path.join(dir, 'run.cjs'));
const models = ['DeviceKeys', 'DeviceListVM', 'DeviceParamsVM', 'ControlVM', 'CupStatsVM',
  'AppointmentVM', 'SettingVM', 'ConnectVM'];

function prepare() {
  const files = [];
  function copy(source) {
    const target = source.replace(/\.ets$/, '.ts');
    fs.mkdirSync(path.dirname(path.join(dir, target)), { recursive: true });
    // 仅跳过临时副本的 ArkTS 平台类型检查，兼容 DevEco 自带的 TS 4.9。
    fs.writeFileSync(path.join(dir, target), '// @ts-nocheck\n' + fs.readFileSync(path.join(root, source), 'utf8'));
    files.push(target);
  }
  for (const name of models) copy(`viewmodels/${name}.ets`);
  for (const name of ['app-config', 'device-info', 'device-state', 'device-params', 'run-control']) copy(`domain/${name}.ts`);
  const compiler = process.env.TSC || 'tsc';
  const args = compiler === 'npx' ? ['--yes', '--package=typescript@5', 'tsc'] : [];
  execFileSync(compiler, [...args, '--target', 'es2020', '--module', 'commonjs', '--skipLibCheck', ...files],
    { cwd: dir, stdio: 'inherit' });
  fs.mkdirSync(path.join(dir, 'services/ble'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'services/device-service.js'), 'exports.DeviceService = {};');
  fs.writeFileSync(path.join(dir, 'services/storage.js'), 'exports.StorageService = {};');
  fs.writeFileSync(path.join(dir, 'services/ble/ble-log.js'), 'exports.BleLog = {info() {}, warn() {}};');
}

const cleanup = () => fs.rmSync(dir, { recursive: true, force: true });
try { prepare(); } catch (error) { cleanup(); throw error; }
after(cleanup);
const { WorkMode, PcmDeviceState: State, ConnectFailure, ConnectStage, PendingAction } = load('./domain/device-state');
const { RunCommand } = load('./domain/run-control');
const mode = WorkMode.EXTRACTION;
const running = State.COLD_EXTRACTIONING;

function deferred() {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
}

// 每例重载 VM，隔离静态字段、回调与 AppStorage。只替换平台和服务边界。
function fixture(t) {
  for (const name of models) delete require.cache[load.resolve(`./viewmodels/${name}`)];
  const ram = new Map();
  global.AppStorage = { get: key => ram.get(key), setOrCreate: (key, value) => ram.set(key, value) };
  const commands = [], saved = [], lastDevices = [];
  let snapshot, lost, latest, session = 1, connected = true;
  latest = null;
  const link = {
    tempSetting: null, workParams: null, deviceInfo: () => null,
    hasFreshState: () => connected && !!latest, sessionId: () => session,
    isConnected: () => connected, latestSnapshot: () => latest
  };
  const device = {
    link: () => link, isConnected: link.isConnected, latestSnapshot: link.latestSnapshot,
    onSnapshot(fn) { snapshot = fn; }, onLinkLost(fn) { lost = fn; }, refresh() {},
    async setWorkState(mode, start) { commands.push([mode, start]); return true; },
    async disconnect() { connected = false; session++; latest = null; return true; },
    async connect() { connected = true; session++; latest = null; return null; },
    deviceInfo: () => null,
    async setTemperature(presetF) { device.temp = { minF: 100, maxF: 204, presetF }; return true; },
    async readTempSetting() { return device.temp; },
    temp: { minF: 100, maxF: 204, presetF: 140 },
    async setWorkParams(preSoakSeconds, standstillSeconds, extractionSeconds, flow) {
      device.params = { preSoakSeconds, standstillSeconds, extractionSeconds, flow };
      return true;
    },
    async readWorkParams() { return device.params; },
    async resetDevice() {
      device.temp = { minF: 100, maxF: 204, presetF: 140 };
      device.params = { preSoakSeconds: 0, standstillSeconds: 0, extractionSeconds: 30, flow: 8 };
      return true;
    }
  };
  load('./services/device-service').DeviceService = device;
  load('./services/storage').StorageService = {
    async saveParams(params) { saved.push(params); }, async saveCupStats() {}, async saveDevices() {},
    async saveLastDevice(id) { lastDevices.push(id); }, async clearAll() { saved.length = 0; }
  };
  const vm = Object.assign({}, ...models.map(name => load(`./viewmodels/${name}`)));
  const { DeviceListVM: list, DeviceKeys, ControlVM: control } = vm;
  for (const name of models) if (name !== 'DeviceKeys' && name !== 'SettingVM') vm[name].init();
  list.restoreDevices('A|PCM03_A|-1|0;B|PCM03_B|-1|0');
  function select(id) { list.setTarget(list.devices().find(d => d.id === id)); }
  function report(state) {
    latest = { state, battery: 85, temperatureC: 25, errorCode: 0 };
    snapshot(latest);
  }
  function deliver(value) {
    snapshot(value);
  }
  function drop() {
    connected = false;
    session++;
    latest = null;
    lost(ConnectFailure.DEVICE_DISCONNECTED);
  }
  async function reconnect() {
    await device.connect();
    list.markConnected(list.selectedTarget());
    ram.set(DeviceKeys.CONNECTED, true);
    control.enterStandby();
    control.attachRealDevice();
    report(State.STANDBY);
  }
  t.after(() => {
    control.enterStandby();
    delete global.AppStorage;
  });
  select('A');
  list.markConnected(list.selectedTarget());
  ram.set(DeviceKeys.CONNECTED, true);
  control.enterStandby();
  control.attachRealDevice();
  report(State.STANDBY);
  return { ...vm, device, commands, saved, lastDevices, ram, select, report, deliver, drop, reconnect };
}

test('启动确认前立即停止，同一模式的停止指令不能丢失且只发一次', async t => {
  const { ControlVM, CupStatsVM, device, commands, report } = fixture(t);
  const start = deferred();
  device.setWorkState = async (m, on) => { commands.push([m, on]); return on ? start.promise : true; };
  ControlVM.startRun(mode);
  await flush();
  assert.deepEqual(commands, [[mode, true]]);
  ControlVM.stopRun();
  await flush();
  // 启动尚未确认：BLE 层由停止抢占在途启动，必须立即下发同一模式的停止帧。
  assert.equal(ControlVM.command(), RunCommand.STOPPING);
  assert.deepEqual(commands, [[mode, true], [mode, false]]);
  start.resolve(true);
  await flush();
  await flush();
  // 启动确认后保持两帧，不重复补发停止。
  assert.deepEqual(commands, [[mode, true], [mode, false]]);
  report(State.STANDBY);
  assert.equal(ControlVM.isWorking(), false);
  assert.equal(CupStatsVM.totalCount(), 0);
});

test('停止待确认及失败时仍可停止，禁止重复启动，手动停止不计杯', async t => {
  const { ControlVM, CupStatsVM, device, commands, report } = fixture(t);
  const stop = deferred();
  report(running);
  device.setWorkState = async (m, on) => { commands.push([m, on]); return stop.promise; };
  ControlVM.stopRun();
  assert.equal(ControlVM.isWorking(), true);
  stop.resolve(false);
  await flush();
  assert.equal(ControlVM.isWorking(), true);
  ControlVM.startRun(WorkMode.HOT_WATER);
  device.setWorkState = async (m, on) => { commands.push([m, on]); return true; };
  ControlVM.stopRun();
  await flush();
  assert.deepEqual(commands, [[mode, false], [mode, false]]);
  report(running);
  report(State.STANDBY);
  assert.equal(ControlVM.isWorking(), false);
  assert.equal(CupStatsVM.totalCount(), 0);
});

test('启动失败后收到待机不计杯，真实萃取完成只记一次', async t => {
  const { ControlVM, CupStatsVM, device, commands, report } = fixture(t);
  device.setWorkState = async (m, on) => { commands.push([m, on]); return false; };
  ControlVM.startRun(mode);
  await flush();
  assert.deepEqual(commands, [[mode, true]]);
  report(State.STANDBY);
  assert.equal(ControlVM.isWorking(), false);
  assert.equal(CupStatsVM.totalCount(), 0);
  report(running);
  report(State.COLD_EXTRACTION_COMPLETE);
  report(State.STANDBY);
  assert.equal(CupStatsVM.totalCount(), 1);
});

test('保存时温度空回读不得报成功', async t => {
  const { SettingVM, SaveResult, DeviceParamsVM, device, saved } = fixture(t);
  SettingVM.begin();
  SettingVM.setDraftTempF(180);
  SettingVM.setDraftPreSoak(1);
  SettingVM.setDraftStandstill(2);
  SettingVM.setDraftExtraction(60);
  SettingVM.setDraftFlow(9);
  let paramWrites = 0;
  const setWorkParams = device.setWorkParams.bind(device);
  device.setWorkParams = async (...args) => { paramWrites++; return setWorkParams(...args); };
  device.readTempSetting = async () => null;
  assert.equal(await SettingVM.save(), SaveResult.FAILED);
  assert.equal(paramWrites, 0);
  assert.equal(DeviceParamsVM.presetTemperatureF(), 140);
  assert.equal(DeviceParamsVM.preSoak(), 0);
  assert.equal(DeviceParamsVM.extraction(), 30);
  assert.deepEqual(saved, []);
});

test('保存时工作参数空回读不得报成功', async t => {
  const { SettingVM, SaveResult, DeviceParamsVM, device, saved } = fixture(t);
  SettingVM.begin();
  SettingVM.setDraftTempF(180);
  SettingVM.setDraftPreSoak(1);
  SettingVM.setDraftStandstill(2);
  SettingVM.setDraftExtraction(60);
  SettingVM.setDraftFlow(9);
  device.readWorkParams = async () => null;
  assert.equal(await SettingVM.save(), SaveResult.FAILED);
  assert.equal(DeviceParamsVM.presetTemperatureF(), 140);
  assert.equal(DeviceParamsVM.preSoak(), 0);
  assert.equal(DeviceParamsVM.standstill(), 0);
  assert.equal(DeviceParamsVM.extraction(), 30);
  assert.equal(DeviceParamsVM.flow(), 8);
  assert.deepEqual(saved, []);
});

test('温度回读不一致时保存失败且不改本地参数', async t => {
  const { SettingVM, SaveResult, DeviceParamsVM, device, saved } = fixture(t);
  SettingVM.begin();
  SettingVM.setDraftTempF(180);
  SettingVM.setDraftPreSoak(1);
  SettingVM.setDraftStandstill(2);
  SettingVM.setDraftExtraction(60);
  SettingVM.setDraftFlow(9);
  let paramWrites = 0;
  const setWorkParams = device.setWorkParams.bind(device);
  device.setWorkParams = async (...args) => { paramWrites++; return setWorkParams(...args); };
  device.readTempSetting = async () => ({ minF: 100, maxF: 204, presetF: 150 });
  assert.equal(await SettingVM.save(), SaveResult.FAILED);
  assert.equal(paramWrites, 0);
  assert.equal(DeviceParamsVM.presetTemperatureF(), 140);
  assert.deepEqual(saved, []);
});

test('工作参数回读不一致时保存失败且不改本地参数', async t => {
  const { SettingVM, SaveResult, DeviceParamsVM, device, saved } = fixture(t);
  SettingVM.begin();
  SettingVM.setDraftTempF(180);
  SettingVM.setDraftPreSoak(1);
  SettingVM.setDraftStandstill(2);
  SettingVM.setDraftExtraction(60);
  SettingVM.setDraftFlow(9);
  device.readWorkParams = async () => ({
    preSoakSeconds: 1, standstillSeconds: 2, extractionSeconds: 60, flow: 10
  });
  assert.equal(await SettingVM.save(), SaveResult.FAILED);
  assert.equal(DeviceParamsVM.presetTemperatureF(), 140);
  assert.equal(DeviceParamsVM.preSoak(), 0);
  assert.equal(DeviceParamsVM.standstill(), 0);
  assert.equal(DeviceParamsVM.extraction(), 30);
  assert.equal(DeviceParamsVM.flow(), 8);
  assert.deepEqual(saved, []);
});

test('保存回读期间换会话不得提交参数', async t => {
  const { SettingVM, SaveResult, DeviceParamsVM, device, saved, drop, reconnect } = fixture(t);
  SettingVM.begin();
  SettingVM.setDraftTempF(180);
  SettingVM.setDraftPreSoak(1);
  SettingVM.setDraftStandstill(2);
  SettingVM.setDraftExtraction(60);
  SettingVM.setDraftFlow(9);
  const read = deferred();
  let paramWrites = 0;
  const setWorkParams = device.setWorkParams.bind(device);
  device.setWorkParams = async (...args) => { paramWrites++; return setWorkParams(...args); };
  device.readTempSetting = async () => read.promise;
  const saving = SettingVM.save();
  await flush();
  drop();
  await reconnect();
  read.resolve({ minF: 100, maxF: 204, presetF: 180 });
  assert.equal(await saving, SaveResult.FAILED);
  assert.equal(paramWrites, 0);
  assert.equal(DeviceParamsVM.presetTemperatureF(), 140);
  assert.deepEqual(saved, []);
});

test('复位回读失败不得报成功或改本地参数', async t => {
  const { SettingVM, ResetResult, DeviceParamsVM, device, saved } = fixture(t);
  DeviceParamsVM.apply({
    presetTemperatureF: 180, preSoakSeconds: 1, standstillSeconds: 2,
    extractionSeconds: 60, flow: 9, unit: 0
  });
  SettingVM.begin();
  device.readTempSetting = async () => null;
  assert.equal(await SettingVM.resetToDefaults(), ResetResult.FAILED);
  assert.equal(DeviceParamsVM.presetTemperatureF(), 180);
  assert.equal(DeviceParamsVM.preSoak(), 1);
  assert.equal(DeviceParamsVM.standstill(), 2);
  assert.equal(DeviceParamsVM.extraction(), 60);
  assert.equal(DeviceParamsVM.flow(), 9);
  assert.deepEqual(saved, []);
});

test('跨会话旧启动结果不影响新连接', async t => {
  const { ControlVM, device, commands, drop, reconnect } = fixture(t);
  const oldStart = deferred();
  device.setWorkState = async (m, on) => { commands.push([m, on]); return on ? oldStart.promise : true; };
  ControlVM.startRun(mode);
  await flush();
  assert.deepEqual(commands, [[mode, true]]);
  drop();
  await reconnect();
  const newStart = deferred();
  device.setWorkState = async (m, on) => { commands.push([m, on]); return on ? newStart.promise : true; };
  ControlVM.startRun(WorkMode.HOT_WATER);
  await flush();
  assert.deepEqual(commands, [[mode, true], [WorkMode.HOT_WATER, true]]);
  assert.equal(ControlVM.command(), RunCommand.STARTING);
  oldStart.resolve(true);
  await flush();
  assert.equal(ControlVM.command(), RunCommand.STARTING);
  assert.deepEqual(commands, [[mode, true], [WorkMode.HOT_WATER, true]]);
  newStart.resolve(true);
  await flush();
});

test('跨会话旧停止结果不影响新会话', async t => {
  const { ControlVM, device, commands, report, drop, reconnect } = fixture(t);
  const oldStop = deferred();
  report(running);
  device.setWorkState = async (m, on) => { commands.push([m, on]); return on ? true : oldStop.promise; };
  ControlVM.stopRun();
  await flush();
  assert.deepEqual(commands, [[mode, false]]);
  assert.equal(ControlVM.command(), RunCommand.STOPPING);
  drop();
  await reconnect();
  report(running);
  const newStop = deferred();
  device.setWorkState = async (m, on) => { commands.push([m, on]); return on ? true : newStop.promise; };
  ControlVM.stopRun();
  await flush();
  assert.deepEqual(commands, [[mode, false], [mode, false]]);
  assert.equal(ControlVM.command(), RunCommand.STOPPING);
  oldStop.resolve(true);
  await flush();
  assert.equal(ControlVM.command(), RunCommand.STOPPING);
  assert.equal(ControlVM.isWorking(), true);
  newStop.resolve(true);
  await flush();
  report(State.STANDBY);
  assert.equal(ControlVM.command(), RunCommand.NONE);
  assert.equal(ControlVM.isWorking(), false);
  assert.deepEqual(commands, [[mode, false], [mode, false]]);
});

test('切换设备连接失败后清理旧连接身份且不保存', async t => {
  const { ConnectVM, DeviceListVM, ControlVM, device, commands, lastDevices } = fixture(t);
  const b = DeviceListVM.devices().find(d => d.id === 'B');
  DeviceListVM.setTarget(b);
  device.connect = async () => ConnectFailure.NOTIFY_FAILED;
  assert.equal(await ConnectVM.start(), false);
  assert.equal(ConnectVM.failure(), ConnectFailure.NOTIFY_FAILED);
  assert.equal(ConnectVM.stage(), ConnectStage.IDLE);
  assert.equal(DeviceListVM.isConnected(), false);
  assert.equal(DeviceListVM.connectedId(), '');
  assert.equal(DeviceListVM.deviceName(), '');
  assert.equal(DeviceListVM.selectedTarget().id, 'B');
  assert.equal(DeviceListVM.pending(), PendingAction.NONE);
  assert.equal(ControlVM.isConnected(), false);
  assert.equal(ControlVM.isWorking(), false);
  assert.equal(ControlVM.command(), RunCommand.NONE);
  assert.deepEqual(commands, []);
  assert.deepEqual(lastDevices, []);
});

test('停止请求在途旧待机快照不能解锁', async t => {
  const { ControlVM, device, commands, report, deliver } = fixture(t);
  const oldStandby = { state: State.STANDBY, battery: 85, temperatureC: 25, errorCode: 0 };
  const stop = deferred();
  report(running);
  device.setWorkState = async (m, on) => { commands.push([m, on]); return on ? true : stop.promise; };
  ControlVM.stopRun();
  assert.deepEqual(commands, [[mode, false]]);
  assert.equal(ControlVM.command(), RunCommand.STOPPING);
  deliver(oldStandby);
  assert.equal(ControlVM.command(), RunCommand.STOPPING);
  assert.equal(ControlVM.isWorking(), true);
  stop.resolve(true);
  await flush();
  report(State.STANDBY);
  assert.equal(ControlVM.command(), RunCommand.NONE);
  assert.equal(ControlVM.isWorking(), false);
});

// 固定本地时间，在目标分钟前开启预约，避免跨分钟抖动和真实轮询。
function schedule(t) {
  const RealDate = Date;
  let now = new RealDate(2026, 0, 12, 7, 59).getTime();
  global.Date = class extends RealDate {
    constructor(...args) { super(...(args.length ? args : [now])); }
    static now() { return now; }
  };
  t.after(() => { global.Date = RealDate; });
  const f = fixture(t);
  f.AppointmentVM.setTime('08:00');
  f.AppointmentVM.setMode(mode);
  f.AppointmentVM.setEnabled(true);
  assert.equal(f.AppointmentVM.enabled(), false);
  assert.equal(f.AppointmentVM.confirm(), true);
  assert.equal(f.AppointmentVM.enabled(), true);
  return { ...f, advance(minutes) { now += minutes * 60000; } };
}

test('预约在原设备按时触发一次', async t => {
  const { AppointmentVM, commands, advance } = schedule(t);
  advance(1);
  AppointmentVM.check();
  AppointmentVM.check();
  await flush();
  assert.deepEqual(commands, [[mode, true]]);
  assert.equal(AppointmentVM.enabled(), false);
});

test('预约不能随连接从 A 转移到 B', async t => {
  const { AppointmentVM, commands, select, DeviceListVM, advance } = schedule(t);
  select('B');
  DeviceListVM.markConnected(DeviceListVM.selectedTarget());
  assert.equal(DeviceListVM.connectedId(), 'B');
  advance(1);
  AppointmentVM.check();
  await flush();
  assert.deepEqual(commands, []);
});

test('清除本地设置同时清除预约和杯数', async t => {
  const { AppointmentVM, SettingVM, CupStatsVM, report } = schedule(t);
  report(running);
  report(State.COLD_EXTRACTION_COMPLETE);
  assert.equal(CupStatsVM.totalCount(), 1);
  await SettingVM.clearAll();
  assert.equal(AppointmentVM.enabled(), false);
  assert.equal(CupStatsVM.totalCount(), 0);
});

test('错过预约分钟后过期，次日同一时刻不补启动', async t => {
  const { AppointmentVM, commands, advance } = schedule(t);
  advance(2);
  AppointmentVM.check();
  assert.equal(AppointmentVM.enabled(), false);
  advance(24 * 60 - 1);
  AppointmentVM.check();
  await flush();
  assert.deepEqual(commands, []);
});

test('预约超过过期窗口后标记过期且不补发', async t => {
  const { AppointmentVM, AppointmentStatus, commands, advance } = schedule(t);
  advance(3);
  AppointmentVM.check();
  assert.equal(AppointmentVM.enabled(), false);
  assert.equal(AppointmentVM.status(), AppointmentStatus.EXPIRED);
  advance(24 * 60);
  AppointmentVM.check();
  await flush();
  assert.deepEqual(commands, []);
});

test('启动 ACK 后旧待机快照仍可停止且禁止再次启动', async t => {
  const { ControlVM, device, commands, deliver } = fixture(t);
  const oldStandby = { state: State.STANDBY, battery: 85, temperatureC: 25, errorCode: 0 };
  device.setWorkState = async (m, on) => { commands.push([m, on]); return true; };
  ControlVM.startRun(mode);
  await flush();
  assert.equal(ControlVM.command(), RunCommand.START_UNCONFIRMED);
  deliver(oldStandby);
  assert.equal(ControlVM.command(), RunCommand.START_UNCONFIRMED);
  assert.equal(ControlVM.isWorking(), true);
  ControlVM.startRun(WorkMode.HOT_WATER);
  assert.deepEqual(commands, [[mode, true]]);
  ControlVM.stopRun();
  await flush();
  assert.deepEqual(commands, [[mode, true], [mode, false]]);
});

test('预约仅编辑未确认不执行', async t => {
  const { AppointmentVM, AppointmentStatus, commands } = fixture(t);
  AppointmentVM.setTime('08:00');
  AppointmentVM.setMode(mode);
  AppointmentVM.setEnabled(true);
  assert.equal(AppointmentVM.enabled(), false);
  assert.equal(AppointmentVM.editing(), true);
  AppointmentVM.check();
  await flush();
  assert.deepEqual(commands, []);
  assert.equal(AppointmentVM.status(), AppointmentStatus.EDITING);
});

test('预约到点忙碌不补发', async t => {
  const { AppointmentVM, AppointmentStatus, commands, report, advance } = schedule(t);
  report(running);
  advance(1);
  AppointmentVM.check();
  assert.equal(AppointmentVM.enabled(), false);
  assert.equal(AppointmentVM.status(), AppointmentStatus.EXPIRED);
  report(State.STANDBY);
  advance(24 * 60);
  AppointmentVM.check();
  await flush();
  assert.deepEqual(commands, []);
});

test('预约到点快照失效不补发', async t => {
  const { AppointmentVM, AppointmentStatus, device, commands, report, advance } = schedule(t);
  const link = device.link();
  const fresh = link.hasFreshState;
  link.hasFreshState = () => false;
  advance(1);
  AppointmentVM.check();
  assert.equal(AppointmentVM.enabled(), false);
  assert.equal(AppointmentVM.status(), AppointmentStatus.EXPIRED);
  link.hasFreshState = fresh;
  report(State.STANDBY);
  advance(24 * 60);
  AppointmentVM.check();
  await flush();
  assert.deepEqual(commands, []);
});

test('断连后重连仅按原设备 ID，不用同名候选', async t => {
  const { DeviceListVM, select } = fixture(t);
  DeviceListVM.restoreDevices('A|PCM03_SAME|-1|0;B|PCM03_SAME|-1|0');
  select('B');
  DeviceListVM.markConnected(DeviceListVM.selectedTarget());
  DeviceListVM.clearConnection();
  assert.equal(DeviceListVM.connectedId(), '');
  DeviceListVM.prepareReconnect();
  assert.equal(DeviceListVM.selectedTarget().id, 'B');
  DeviceListVM.restoreDevices('A|PCM03_SAME|-1|0;D|PCM03_SAME|-1|0');
  DeviceListVM.prepareReconnect();
  assert.equal(DeviceListVM.selectedTarget(), null);
});

test('重复完成帧、仅加热、报错、手动停止和断连后完成均不误计杯', async t => {
  const { ControlVM, CupStatsVM, report, deliver, drop, reconnect } = fixture(t);
  report(State.HOT_WATERING);
  report(State.HOT_WATER_COMPLETE);
  report(State.HOT_WATER_COMPLETE);
  assert.equal(CupStatsVM.totalCount(), 0);
  deliver({ state: running, battery: 85, temperatureC: 25, errorCode: 1 });
  report(State.COLD_EXTRACTION_COMPLETE);
  assert.equal(CupStatsVM.totalCount(), 0);
  report(running);
  report(State.COLD_EXTRACTION_COMPLETE);
  report(State.COLD_EXTRACTION_COMPLETE);
  assert.equal(CupStatsVM.totalCount(), 1);
  report(running);
  ControlVM.stopRun();
  await flush();
  report(State.STANDBY);
  report(State.COLD_EXTRACTION_COMPLETE);
  assert.equal(CupStatsVM.totalCount(), 1);
  report(running);
  drop();
  deliver({ state: State.COLD_EXTRACTION_COMPLETE, battery: 85, temperatureC: 25, errorCode: 0 });
  await reconnect();
  assert.equal(CupStatsVM.totalCount(), 1);
});
