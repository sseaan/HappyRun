// Node 20+，TSC 可指定本地 tsc 路径。直接执行 node tests/ble/scan.cjs。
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
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-ble-scan-'));
const load = createRequire(path.join(dir, 'scan.cjs'));

function prepare() {
  const files = [];
  function copy(source) {
    const target = source.replace(/\.ets$/, '.ts');
    const targetPath = path.join(dir, target);
    fs.mkdirSync(path.dirname(targetPath), { recursive: true });
    // 仅跳过临时副本的 ArkTS 平台类型检查，兼容 DevEco 自带的 TS 4.9。
    fs.writeFileSync(targetPath, '// @ts-nocheck\n' + fs.readFileSync(path.join(root, source), 'utf8'));
    files.push(target);
  }

  for (const name of fs.readdirSync(path.join(root, 'services/ble'))) {
    if (name.endsWith('.ts') && name !== 'harmony-ble-transport.ts') copy(`services/ble/${name}`);
  }
  for (const name of ['app-config.ts', 'device-info.ts', 'device-state.ts', 'device-params.ts']) copy(`domain/${name}`);
  copy('services/device-service.ts');

  const compiler = process.env.TSC || 'tsc';
  const args = compiler === 'npx' ? ['--yes', '--package=typescript@5', 'tsc'] : [];
  execFileSync(compiler,
    [...args, '--target', 'es2020', '--module', 'commonjs', '--skipLibCheck', ...files],
    { cwd: dir, stdio: 'inherit' });

  function stub(name, body) {
    const folder = path.join(dir, 'node_modules', name);
    fs.mkdirSync(folder, { recursive: true });
    fs.writeFileSync(path.join(folder, 'package.json'), JSON.stringify({ name, main: 'index.js' }));
    fs.writeFileSync(path.join(folder, 'index.js'), body);
  }
  stub('@kit.PerformanceAnalysisKit', `
    const record = (...values) => {
      const sink = globalThis.__bleScanLogs;
      if (sink) sink.push(values.map(value => typeof value === 'string' ? value : String(value)).join(' '));
    };
    module.exports = { hilog: { info: record, warn: record, error: record, debug: record } };
  `);
  stub('@kit.AbilityKit', `
    const state = () => globalThis.__bleScanPlatform;
    const manager = {
      checkAccessTokenSync() { return state().permission.granted ? 0 : -1; },
      async requestPermissionsFromUser(context, permissions) {
        const platform = state();
        platform.permission.requests.push(permissions.slice());
        if (platform.permission.onRequest) {
          return await platform.permission.onRequest(context, permissions);
        }
        const auth = platform.permission.granted ? 0 : -1;
        return { authResults: permissions.map(() => auth) };
      }
    };
    module.exports = {
      abilityAccessCtrl: {
        GrantStatus: { PERMISSION_GRANTED: 0, PERMISSION_DENIED: -1 },
        createAtManager() { return manager; }
      },
      bundleManager: {
        BundleFlag: { GET_BUNDLE_INFO_WITH_APPLICATION: 1 },
        getBundleInfoForSelfSync() { return { appInfo: { accessTokenId: 1 } }; }
      }
    };
  `);
  fs.mkdirSync(path.join(dir, 'services/ble'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'services/storage.js'),
    'exports.StorageService = { appContext: () => globalThis.__bleScanPlatform.context };');
  fs.writeFileSync(path.join(dir, 'services/ble/harmony-ble-transport.js'), `
    exports.HarmonyBleTransport = class HarmonyBleTransport {
      constructor() { return globalThis.__bleScanPlatform.transport; }
    };
  `);
}

const cleanup = () => fs.rmSync(dir, { recursive: true, force: true });
try { prepare(); } catch (error) { cleanup(); throw error; }
after(cleanup);

function createClock(t) {
  const saved = {
    setTimeout: global.setTimeout,
    clearTimeout: global.clearTimeout,
    setInterval: global.setInterval,
    clearInterval: global.clearInterval,
    Date: global.Date
  };
  const timers = new Map();
  let nextId = 0;
  let now = 1700000000000;
  const RealDate = Date;
  class FakeDate extends RealDate {
    constructor(...args) { super(...(args.length ? args : [now])); }
    static now() { return now; }
  }
  global.Date = FakeDate;
  global.setTimeout = (fn, delay = 0, ...args) => {
    const id = ++nextId;
    timers.set(id, { at: now + Math.max(0, Number(delay) || 0), fn, args, interval: null });
    return id;
  };
  global.clearTimeout = id => { timers.delete(id); };
  global.setInterval = (fn, delay = 0, ...args) => {
    const id = ++nextId;
    const period = Math.max(1, Number(delay) || 0);
    timers.set(id, { at: now + period, fn, args, interval: period });
    return id;
  };
  global.clearInterval = id => { timers.delete(id); };
  t.after(() => {
    global.setTimeout = saved.setTimeout;
    global.clearTimeout = saved.clearTimeout;
    global.setInterval = saved.setInterval;
    global.clearInterval = saved.clearInterval;
    global.Date = saved.Date;
  });

  async function advance(ms) {
    const deadline = now + ms;
    for (;;) {
      let chosenId = 0;
      let chosen = null;
      for (const [id, timer] of timers) {
        if (timer.at > deadline) continue;
        if (chosen === null || timer.at < chosen.at || (timer.at === chosen.at && id < chosenId)) {
          chosenId = id;
          chosen = timer;
        }
      }
      if (chosen === null) break;
      now = chosen.at;
      if (chosen.interval === null) timers.delete(chosenId);
      else chosen.at += chosen.interval;
      chosen.fn(...chosen.args);
      await flush();
      await flush();
    }
    now = deadline;
    await flush();
  }

  return {
    advance,
    now: () => now,
    pending: () => Array.from(timers.values()),
    restore: () => {
      global.setTimeout = saved.setTimeout;
      global.clearTimeout = saved.clearTimeout;
      global.setInterval = saved.setInterval;
      global.clearInterval = saved.clearInterval;
      global.Date = saved.Date;
    }
  };
}

function createTransport(platform) {
  const transport = {
    scanCalls: [],
    stopped: 0,
    connectCalls: [],
    disconnectCalls: 0,
    isAvailable() {
      platform.availableChecks++;
      return platform.bluetoothOn;
    },
    async startScan(listener) {
      platform.scanAttempts++;
      platform.events.push('scan:start');
      transport.scanCalls.push(listener);
      if (platform.scanFailure) {
        const error = new Error(platform.scanFailure.message || 'sdk scan failed');
        if (platform.scanFailure.code !== undefined) error.code = platform.scanFailure.code;
        throw error;
      }
      if (platform.scanStart === 'false') return false;
      return true;
    },
    stopScan() {
      transport.stopped++;
      platform.events.push('scan:stop');
    },
    async connect(id) {
      transport.connectCalls.push(id);
      platform.events.push('connect:' + id);
      return platform.connectFailure;
    },
    async disconnect() {
      transport.disconnectCalls++;
      platform.events.push('disconnect');
    },
    async write() { return false; },
    onNotification(listener) { transport.notification = listener; },
    onConnectionChange(listener) { transport.connection = listener; },
    payloadSize() { return 20; }
  };
  return transport;
}

function fixture(t) {
  const logs = [];
  const events = [];
  const platform = {
    capability: true,
    bluetoothOn: true,
    scanStart: 'ok',
    scanFailure: null,
    scanAttempts: 0,
    availableChecks: 0,
    connectFailure: 3,
    context: { mock: true },
    permission: { granted: true, requests: [], onRequest: null },
    logs,
    events
  };
  platform.transport = createTransport(platform);
  const clock = createClock(t);
  globalThis.__bleScanPlatform = platform;
  globalThis.__bleScanLogs = logs;
  globalThis.canIUse = name => {
    if (name !== 'SystemCapability.Communication.Bluetooth.Core') return false;
    return typeof platform.capability === 'function' ? platform.capability(name) : platform.capability;
  };
  t.after(() => {
    delete globalThis.__bleScanPlatform;
    delete globalThis.__bleScanLogs;
    delete globalThis.canIUse;
  });

  delete require.cache[load.resolve('./services/device-service')];
  const service = load('./services/device-service');
  const state = load('./domain/device-state');
  const info = load('./domain/device-info');
  const constants = load('./services/ble/ble-constants');
  return {
    ...service,
    ...state,
    DeviceInfo: info.DeviceInfo,
    BleScanDevice: constants.BleScanDevice,
    service: service.DeviceService,
    DeviceService: service.DeviceService,
    transport: platform.transport,
    platform,
    clock,
    logs,
    events
  };
}

function scanDevice(ctx, id, name, extra = {}) {
  return new ctx.BleScanDevice(id, name, extra.rssi === undefined ? -55 : extra.rssi,
    extra.advNames || [], extra.serviceUuids || [], extra.advHex || '',
    extra.manufacturerIds || [], extra.manufacturerPayloads || [], extra.connectable === true);
}

function observe(promise) {
  const state = { done: false, result: null, error: null };
  promise.then(
    value => { state.done = true; state.result = value; },
    error => { state.done = true; state.error = error; }
  );
  return state;
}

function noTimers(clock, label) {
  assert.equal(clock.pending().length, 0, label || '不应残留定时器');
}

test('扫描完整 12 秒窗口，按真实匹配规则列出设备并统计附近数量', async t => {
  const ctx = fixture(t);
  const session = ctx.service.startScan();
  assert.ok(session.result instanceof Promise);
  assert.equal(typeof session.cancel, 'function');
  const state = observe(session.result);
  await flush();
  assert.equal(ctx.transport.scanCalls.length, 1);

  const listener = ctx.transport.scanCalls[0];
  const named = scanDevice(ctx, 'AA:BB:CC:DD:EE:01', 'PCM03_405A');
  const factory = scanDevice(ctx, 'AA:BB:CC:DD:EE:02', 'Hi-t-1292G0_405B', {
    manufacturerIds: [0xffff], manufacturerPayloads: ['5a40b4a56678'], connectable: true
  });
  const unrelated = scanDevice(ctx, 'AA:BB:CC:DD:EE:03', 'Mi Band');
  listener(named);
  listener(factory);
  listener(unrelated);
  listener(named);

  await ctx.clock.advance(11999);
  assert.equal(state.done, false, '窗口未结束不应结算');
  await ctx.clock.advance(1);
  assert.equal(state.error, null);
  const result = await session.result;
  assert.equal(result.status, ctx.ScanStatus.OK);
  assert.deepEqual(result.devices.map(device => device.id),
    ['AA:BB:CC:DD:EE:01', 'AA:BB:CC:DD:EE:02']);
  assert.deepEqual(result.devices.map(device => device.name), ['PCM03_405A', 'PCM03_405B']);
  assert.deepEqual(result.devices.map(device => device.battery), [-1, -1]);
  assert.equal(result.nearby, 3);
  assert.equal(ctx.transport.stopped, 1);
  noTimers(ctx.clock, '扫描完成后应清理窗口定时器');
});

test('第 8 秒取消后重扫，旧超时和旧广播不影响新会话', async t => {
  const ctx = fixture(t);
  const first = ctx.service.startScan();
  const firstState = observe(first.result);
  await flush();
  const oldListener = ctx.transport.scanCalls[0];
  oldListener(scanDevice(ctx, 'AA:BB:CC:DD:EE:11', 'PCM03_OLD1'));
  await ctx.clock.advance(8000);
  first.cancel();
  first.cancel();
  const firstResult = await first.result;
  assert.equal(firstState.error, null);
  assert.equal(firstResult.status, ctx.ScanStatus.CANCELED);
  assert.equal(ctx.transport.stopped, 1);
  noTimers(ctx.clock, '取消后旧 12 秒定时器必须清理');

  const second = ctx.service.startScan();
  const secondState = observe(second.result);
  await flush();
  assert.equal(ctx.transport.scanCalls.length, 2);
  const newListener = ctx.transport.scanCalls[1];

  // 旧扫描原定 12 秒截止点（新扫描第 4 秒）不能停掉新扫描。
  await ctx.clock.advance(4000);
  assert.equal(secondState.done, false);
  assert.equal(ctx.transport.stopped, 1, '旧超时不能停止新扫描');
  oldListener(scanDevice(ctx, 'AA:BB:CC:DD:EE:12', 'PCM03_STALE'));
  newListener(scanDevice(ctx, 'AA:BB:CC:DD:EE:13', 'PCM03_NEW'));
  await ctx.clock.advance(7999);
  assert.equal(secondState.done, false);
  await ctx.clock.advance(1);
  const secondResult = await second.result;
  assert.equal(secondResult.status, ctx.ScanStatus.OK);
  assert.deepEqual(secondResult.devices.map(device => device.id), ['AA:BB:CC:DD:EE:13']);
  assert.equal(secondResult.nearby, 1);
  assert.equal(ctx.transport.stopped, 2);
  noTimers(ctx.clock);
});

test('新扫描替换旧会话，旧会话取消不会误停新扫描', async t => {
  const ctx = fixture(t);
  const first = ctx.service.startScan();
  const firstState = observe(first.result);
  await flush();
  const oldListener = ctx.transport.scanCalls[0];
  oldListener(scanDevice(ctx, 'AA:BB:CC:DD:EE:21', 'PCM03_ONE'));
  await flush();

  const second = ctx.service.startScan();
  const secondState = observe(second.result);
  await flush();
  assert.equal(ctx.transport.scanCalls.length, 2);
  const firstResult = await first.result;
  assert.equal(firstState.error, null);
  assert.equal(firstResult.status, ctx.ScanStatus.CANCELED);
  assert.equal(ctx.transport.stopped, 1);
  first.cancel();
  assert.equal(secondState.done, false);

  oldListener(scanDevice(ctx, 'AA:BB:CC:DD:EE:22', 'PCM03_STALE'));
  ctx.transport.scanCalls[1](scanDevice(ctx, 'AA:BB:CC:DD:EE:23', 'PCM03_TWO'));
  await ctx.clock.advance(12000);
  const secondResult = await second.result;
  assert.equal(secondResult.status, ctx.ScanStatus.OK);
  assert.deepEqual(secondResult.devices.map(device => device.id), ['AA:BB:CC:DD:EE:23']);
  assert.equal(secondResult.nearby, 1);
  assert.equal(ctx.transport.stopped, 2);
  noTimers(ctx.clock);
});

test('授权未返回就取消，之后授权结果不会再启动扫描', async t => {
  const ctx = fixture(t);
  ctx.platform.permission.granted = false;
  let grant;
  const pending = new Promise(resolve => { grant = resolve; });
  ctx.platform.permission.onRequest = () => pending;
  const session = ctx.service.startScan();
  const state = observe(session.result);
  await flush();
  assert.equal(ctx.platform.permission.requests.length, 1);
  assert.equal(ctx.transport.scanCalls.length, 0);

  session.cancel();
  const result = await session.result;
  assert.equal(state.error, null);
  assert.equal(result.status, ctx.ScanStatus.CANCELED);
  assert.deepEqual(result.devices, []);
  assert.equal(result.nearby, 0);
  assert.equal(ctx.platform.scanAttempts, 0);
  noTimers(ctx.clock, '等待授权期间不应有定时器');

  grant({ authResults: [0] });
  await flush();
  await flush();
  assert.equal(ctx.transport.scanCalls.length, 0, '迟到授权不能启动已取消会话');
  assert.equal(ctx.platform.scanAttempts, 0);
  noTimers(ctx.clock);
});

test('异常启动返回启动失败或抛错都不留定时器', async t => {
  const ctx = fixture(t);
  ctx.platform.scanStart = 'false';
  const failed = await ctx.service.startScan().result;
  assert.equal(failed.status, ctx.ScanStatus.START_FAILED);
  assert.deepEqual(failed.devices, []);
  assert.equal(failed.nearby, 0);
  noTimers(ctx.clock, '启动失败不应挂窗口定时器');

  ctx.platform.scanStart = 'ok';
  ctx.platform.scanFailure = { message: 'transport exploded' };
  const thrown = await ctx.service.startScan().result;
  assert.equal(thrown.status, ctx.ScanStatus.START_FAILED);
  assert.deepEqual(thrown.devices, []);
  assert.equal(thrown.nearby, 0);
  assert.equal(ctx.platform.scanAttempts, 2);
  noTimers(ctx.clock);
});

test('预检查通过后 SDK 注册/启动抛出数字错误码分别映射拒权、无能力、蓝牙关', async t => {
  const ctx = fixture(t);
  // 预检查全部通过：有能力、已授权、蓝牙可用，因此会真正进入传输层启动扫描。
  assert.equal(ctx.platform.capability, true);
  assert.equal(ctx.platform.permission.granted, true);
  assert.equal(ctx.platform.bluetoothOn, true);
  const cases = [
    [201, ctx.ScanStatus.PERMISSION_DENIED],
    [801, ctx.ScanStatus.NOT_SUPPORTED],
    [2900003, ctx.ScanStatus.BLUETOOTH_OFF]
  ];
  let attempts = 0;
  for (const stage of ['register', 'start']) {
    for (const [code, expected] of cases) {
      ctx.platform.scanFailure = { code, message: `sdk ${stage} failed code=${code}` };
      const result = await ctx.service.startScan().result;
      attempts++;
      assert.equal(ctx.platform.permission.requests.length, 0, '预检查已授权不应再弹权限');
      assert.equal(ctx.platform.scanAttempts, attempts, '预检查通过后应进入传输层启动');
      assert.equal(result.status, expected, `${stage} 阶段错误码 ${code} 应映射为对应扫描状态`);
      assert.deepEqual(result.devices, []);
      assert.equal(result.nearby, 0);
      noTimers(ctx.clock, `错误码 ${code} 不应残留定时器`);
    }
  }
  assert.equal(ctx.platform.availableChecks > 0, true);
});

test('无能力、拒权、蓝牙关闭分别返回扫描状态与连接失败原因', async t => {
  const ctx = fixture(t);
  const id = 'AA:BB:CC:DD:EE:31';

  ctx.platform.capability = false;
  const unsupportedScan = await ctx.service.startScan().result;
  assert.equal(unsupportedScan.status, ctx.ScanStatus.NOT_SUPPORTED);
  assert.deepEqual(unsupportedScan.devices, []);
  assert.equal(await ctx.service.connect(id), ctx.ConnectFailure.NOT_SUPPORTED);

  ctx.platform.capability = true;
  ctx.platform.permission.granted = false;
  const deniedScan = await ctx.service.startScan().result;
  assert.equal(deniedScan.status, ctx.ScanStatus.PERMISSION_DENIED);
  assert.equal(await ctx.service.connect(id), ctx.ConnectFailure.PERMISSION_DENIED);

  ctx.platform.permission.granted = true;
  ctx.platform.bluetoothOn = false;
  const offScan = await ctx.service.startScan().result;
  assert.equal(offScan.status, ctx.ScanStatus.BLUETOOTH_OFF);
  assert.equal(await ctx.service.connect(id), ctx.ConnectFailure.BLUETOOTH_OFF);

  assert.equal(ctx.platform.scanAttempts, 0);
  assert.deepEqual(ctx.transport.connectCalls, []);
  noTimers(ctx.clock);
});

test('连接前取消活动扫描，旧超时不会干扰连接', async t => {
  const ctx = fixture(t);
  const id = 'AA:BB:CC:DD:EE:41';
  const scan = ctx.service.startScan();
  const scanState = observe(scan.result);
  await flush();
  const oldListener = ctx.transport.scanCalls[0];
  oldListener(scanDevice(ctx, id, 'PCM03_405A'));
  await ctx.clock.advance(8000);

  ctx.platform.connectFailure = ctx.ConnectFailure.NOT_FOUND;
  const pending = ctx.service.connect(id);
  const scanResult = await scan.result;
  assert.equal(scanState.error, null);
  assert.equal(scanResult.status, ctx.ScanStatus.CANCELED);
  assert.equal(ctx.transport.stopped, 1);
  assert.deepEqual(ctx.events.slice(0, 3), ['scan:start', 'scan:stop', 'connect:' + id]);
  oldListener(scanDevice(ctx, 'AA:BB:CC:DD:EE:42', 'PCM03_STALE'));
  assert.equal(await pending, ctx.ConnectFailure.NOT_FOUND);
  assert.deepEqual(ctx.transport.connectCalls, [id]);
  await ctx.clock.advance(4000);
  assert.equal(ctx.transport.stopped, 1, '旧扫描超时不能干扰连接');
  assert.equal(ctx.service.latestSnapshot(), null);
  noTimers(ctx.clock);
});

test('断开后旧授权不会启动连接', async t => {
  const ctx = fixture(t);
  ctx.platform.permission.granted = false;
  let grant;
  const permission = new Promise(resolve => { grant = resolve; });
  ctx.platform.permission.onRequest = () => permission;
  const id = 'AA:BB:CC:DD:EE:51';
  const pending = ctx.service.connect(id);
  await flush();
  assert.equal(ctx.platform.permission.requests.length, 1);
  assert.deepEqual(ctx.transport.connectCalls, []);

  assert.equal(await ctx.service.disconnect(), true);
  grant({ authResults: [0] });
  assert.equal(await pending, ctx.ConnectFailure.CANCELED);
  assert.deepEqual(ctx.transport.connectCalls, [], '旧授权不能启动已断开的连接');
  noTimers(ctx.clock);
});

test('扫描与连接日志不含设备 ID、名称和广播内容', async t => {
  const ctx = fixture(t);
  const id = 'AA:BB:CC:DD:EE:99';
  const name = 'PCM03_SECRET';
  const advHex = 'deadbeefcafe0123456789abcdef';
  const payload = '5a40b4a56678';
  const sensitive = [id, 'AA:BB', name, advHex, 'deadbeef', payload, '405A'];
  const scan = ctx.service.startScan();
  await flush();
  ctx.transport.scanCalls[0](scanDevice(ctx, id, name, {
    advNames: [name], advHex, manufacturerIds: [0xffff], manufacturerPayloads: [payload], connectable: true
  }));
  await ctx.clock.advance(12000);
  const result = await scan.result;
  assert.equal(result.status, ctx.ScanStatus.OK);
  assert.equal(result.devices.length, 1);

  ctx.platform.connectFailure = ctx.ConnectFailure.NOT_FOUND;
  assert.equal(await ctx.service.connect(id), ctx.ConnectFailure.NOT_FOUND);

  ctx.platform.scanFailure = { message: `failed ${id} ${name} ${advHex}` };
  const failed = await ctx.service.startScan().result;
  assert.equal(failed.status, ctx.ScanStatus.START_FAILED);

  const logs = ctx.logs.join('\n');
  assert.ok(ctx.logs.length > 0, '应保留固定事件日志');
  for (const text of sensitive) {
    assert.equal(logs.includes(text), false, `日志不得包含敏感内容: ${text}`);
  }
  noTimers(ctx.clock);
});
