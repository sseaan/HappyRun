// HappyRun 1.0.4 离线诊断。只打印观测结果，不把已知缺陷写成应当通过的断言。
// node docs/review-1.0.4/reproduce.cjs  （Node 20+，PATH 中有 TypeScript 5.6+）
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { execFileSync } = require('node:child_process');
const { createRequire } = require('node:module');
const { setTimeout: wait, setImmediate: flushTasks } = require('node:timers/promises');
const assert = require('node:assert/strict');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-audit-'));
const root = path.resolve(__dirname, '../../entry/src/main/ets');
const load = createRequire(path.join(dir, 'probe.cjs'));

function prepare() {
  const files = [];
  function copy(name) {
    const target = name.replace(/\.ets$/, '.ts');
    fs.mkdirSync(path.dirname(path.join(dir, target)), { recursive: true });
    fs.copyFileSync(path.join(root, name), path.join(dir, target));
    files.push(target);
  }
  for (const name of fs.readdirSync(path.join(root, 'domain'))) if (name.endsWith('.ts')) copy(`domain/${name}`);
  for (const name of ['BeanVM', 'CoffeeLogVM', 'AppointmentVM', 'DeviceKeys', 'ControlVM', 'CupStatsVM',
    'DeviceListVM', 'DeviceParamsVM', 'SettingVM', 'ConnectVM']) copy(`viewmodels/${name}.ets`);
  for (const name of ['ble-constants', 'ble-transport', 'pcm-frame', 'pcm-commands', 'pcm-link',
    'loopback-ble-transport', 'ble-scan-match']) copy(`services/ble/${name}.ts`);
  copy('services/storage.ts');
  copy('services/device-service.ts');
  // 仅转译无 ArkUI 声明式语法的类，系统能力由内存替身提供。ArkTS 类型检查由 hvigor 完成。
  execFileSync(process.env.TSC || 'tsc', ['--noCheck', '--target', 'es2020', '--module', 'commonjs', ...files],
    { cwd: dir, stdio: 'inherit' });
  for (const kit of ['ArkData', 'AbilityKit']) {
    const kitDir = path.join(dir, 'node_modules', '@kit.' + kit);
    fs.mkdirSync(kitDir, { recursive: true });
    fs.writeFileSync(path.join(kitDir, 'index.js'), 'module.exports = {}');
  }
  fs.writeFileSync(path.join(dir, 'services/sticker-image.js'), 'exports.StickerImageService = {remove() {}}');
  fs.writeFileSync(path.join(dir, 'services/ble/ble-log.js'), 'exports.BleLog = {info() {}, warn() {}}');
  fs.writeFileSync(path.join(dir, 'services/ble/harmony-ble-transport.js'), 'module.exports = {}');
  const ram = new Map();
  global.AppStorage = { get: key => ram.get(key), setOrCreate: (key, value) => ram.set(key, value) };
  return ram;
}

function preferenceStore(rejectKey) {
  const data = new Map();
  return { data, async put(key, value) {
    if (key === rejectKey) throw new Error('模拟写入失败');
    data.set(key, value);
  }, async clear() { data.clear(); }, async flush() {} };
}

async function probe(ram) {
  const { PcmLink, LinkStage } = load('./services/ble/pcm-link');
  const { BleScanDevice, BleConstants } = load('./services/ble/ble-constants');
  const { LoopbackBleTransport } = load('./services/ble/loopback-ble-transport');
  const { PcmCommands } = load('./services/ble/pcm-commands');
  const { DeviceService } = load('./services/device-service');
  const { StorageService } = load('./services/storage');
  const { BeanRules } = load('./domain/bean');
  const { CoffeeLog, CoffeeLogRules } = load('./domain/coffee-log');
  const { ControlVM } = load('./viewmodels/ControlVM');
  const { DeviceListVM } = load('./viewmodels/DeviceListVM');
  const { ConnectVM } = load('./viewmodels/ConnectVM');
  const { ConnectFailure } = load('./domain/device-state');
  const { SettingVM, SaveResult } = load('./viewmodels/SettingVM');
  const { DeviceParamsVM } = load('./viewmodels/DeviceParamsVM');
  const { CupStatsVM } = load('./viewmodels/CupStatsVM');
  const { AppointmentVM } = load('./viewmodels/AppointmentVM');
  const { BeanVM } = load('./viewmodels/BeanVM');
  const { CoffeeLogVM } = load('./viewmodels/CoffeeLogVM');
  const params = [8, 3, 0, 10, 2, 0, 10, 30, 30, 250, 1, 15];
  class Wire extends LoopbackBleTransport {
    frames = [];
    async write(bytes) {
      const cmd = bytes[4];
      this.frames.push(bytes.slice(4));
      if (this.fail) return false;
      if (cmd === 0x15 && this.drop) {
        setImmediate(() => this.connectionListener(false, 1));
        return true;
      }
      const payload = cmd === 0x17 ? params : cmd === 0x15 && !this.short ? [100, 204, 140] :
        cmd === 0 ? [1, 78, 0, 25, 0, 0] : [];
      const reply = LoopbackBleTransport.wrap(cmd, payload);
      if (cmd === 2 && this.early) {
        this.bytesListener(reply);
        await flushTasks();
      } else if (cmd === 2 && this.hold) {
        this.releaseStart = () => this.bytesListener(reply);
      } else setImmediate(() => this.bytesListener(reply));
      return true;
    }
  }
  const settings = preferenceStore();
  const beans = preferenceStore('logs.list');
  StorageService.prefs = settings;
  StorageService.beanPrefs = beans;
  const named = new BleScanDevice('A', 'PCM03_1234', -50);
  const factory = new BleScanDevice('B', 'Hi-t-1292G0_405A', -50, [], [], '', [65535], ['5a40b4a56678'], true);
  console.log('工厂名单独 / 与产品名同时出现', DeviceService.collectMatches([factory]), DeviceService.collectMatches([named, factory]));
  // 只在诊断进程内缩短重试周期，保留原重试次数。模拟通知先于写入 Promise 完成。
  BleConstants.COMMAND_TIMEOUT_MS = 60;
  const wire = new Wire();
  const link = new PcmLink(wire);
  DeviceService.instance = link;
  try {
    await link.connect('A');
    console.log('0x17 解析器 / 链路', PcmCommands.parseWorkParams(params), await link.requestWorkParams());
    wire.short = true;
    console.log('已读过 140°F 后收到空温度包', await link.requestTempSetting());
    wire.short = false;
    DeviceParamsVM.init(); ControlVM.init(); ControlVM.attachRealDevice(); SettingVM.begin();
    ram.set('deviceListConnected', true);
    for (const n of [250, 260, 300, 360]) console.log('时长', n, PcmCommands.setWorkParams(0, 0, n, 8)[0].payload);
    SettingVM.setDraftExtraction(360);
    console.log('保存结果 / 本地秒数 / 发包', SaveResult[await SettingVM.save()], DeviceParamsVM.extraction(), wire.frames.find(b => b[0] === 24));
    wire.frames = []; wire.hold = true;
    ControlVM.startRun(1); await flushTasks(); ControlVM.stopRun(); await flushTasks();
    wire.hold = false; wire.releaseStart(); await wait(10);
    console.log('启动确认前停止，工作指令 / 界面状态', wire.frames.filter(b => b[0] === 2), ControlVM.deviceState());
    wire.frames = []; wire.early = true;
    await link.setWorkState(1, true); await wait(160);
    console.log('确认先于写入完成，工作指令', wire.frames.filter(b => b[0] === 2));
    wire.early = false; wire.fail = true;
    ControlVM.startRun(1); await flushTasks(); wire.fail = false; await link.requestState(); await flushTasks();
    console.log('启动失败后收到待机，计杯', CupStatsVM.totalCount());
    ram.set('deviceConnectedId', 'A'); AppointmentVM.init();
    AppointmentVM.setTime(new Date().toTimeString().slice(0, 5)); AppointmentVM.setEnabled(true);
    await SettingVM.clearAll();
    console.log('清除后杯数内存 / 存储 / 预约', CupStatsVM.totalCount(), settings.data.get('stats.cups'), AppointmentVM.enabled());
    ram.set('deviceConnectedId', 'B'); ram.set('deviceListConnected', true);
    DeviceService.setWorkState = async (mode, running) => console.log('预约触发目标 / 模式 / 启动', ram.get('deviceConnectedId'), mode, running);
    AppointmentVM.check();
  } finally { await link.disconnect(); }
  for (const fault of ['drop', 'fail']) {
    const transport = new Wire(); transport[fault] = true;
    const session = new PcmLink(transport);
    try { await session.connect('A'); } catch (error) { console.log('连接错误码', error.message); }
    finally {
      console.log(fault, LinkStage[session.currentStage()], session.isConnected());
      await session.disconnect();
    }
  }
  DeviceListVM.init(); ConnectVM.init();
  DeviceListVM.restoreDevices('A|PCM03_A|-1|0;B|PCM03_B|-1|0');
  DeviceListVM.setTarget(DeviceListVM.devices()[0]); DeviceListVM.markConnected();
  ram.set('deviceListConnected', true);
  DeviceListVM.setTarget(DeviceListVM.devices()[1]);
  DeviceService.connect = async () => ConnectFailure.NOTIFY_FAILED;
  console.log('B 连接失败，结果 / 已连接标记 / 连接 ID / 显示名', await ConnectVM.start(),
    DeviceListVM.isConnected(), DeviceListVM.connectedId(), DeviceListVM.deviceName());
  DeviceListVM.reset(); DeviceListVM.restoreDevices('A|PCM03_SAME|-1|0;B|PCM03_SAME|-1|0');
  DeviceListVM.setTarget(DeviceListVM.devices()[0]);
  DeviceService.connect = async () => ConnectFailure.LINK_FAILED;
  DeviceService.resolveAddressByName = async () => 'B';
  await ConnectVM.start(); await flushTasks();
  console.log('同名候选重试也失败，已保存设备列表', settings.data.get('device.list'));
  BeanVM.restore('A|Test|100|50||1|||||2025-01-01||0|0|14|30|100');
  CoffeeLogVM.init();
  CoffeeLogVM.add(new CoffeeLog('1', '2025-01-02', 'A', 'Test', 18, 75, 0, 10, '09:00', '拿铁', 1, 300, 0, 1, 10, 0, '', false, '', 1));
  await flushTasks();
  console.log('注入记录写入失败，内存条数 / 已存记录 / 已存余量', CoffeeLogVM.logs().length, beans.data.get('logs.list'), beans.data.get('beans.list')?.split('|')[16]);
  console.log('300 ml 往返', CoffeeLogRules.toMl(CoffeeLogRules.toDisplayVolume(300, 1), 1));
  process.env.TZ = 'America/New_York';
  console.log('非法日期 / 夏令时相邻自然日差', BeanRules.parseDate('2025-02-30'), BeanRules.dayDiff(new Date(2025, 2, 9), new Date(2025, 2, 10)));
  benchmark(CoffeeLogVM, CoffeeLog);
}

function benchmark(vm, CoffeeLog) {
  const days = Array.from({ length: 31 }, (_, i) => `2026-01-${String(i + 1).padStart(2, '0')}`);
  const earliest = days[0];
  let decodes = 0;
  const decode = vm.decodeList;
  vm.decodeList = value => { decodes++; return decode.call(vm, value); };
  // 按 StatsPage 的单日作用域重放数据调用。只比较汇总、条数、贴纸日期数、首末杯和日历圆点。
  function summarize(rows, times, all, totals, indexed) {
    const stickers = new Map(), dates = new Set();
    for (const log of all) {
      if (indexed) dates.add(log.date);
      if (log.imageUri && (!stickers.has(log.date) || log.time > stickers.get(log.date).time)) stickers.set(log.date, log);
    }
    let first = '', last = '';
    for (const { time } of times) {
      if (time && (!first || time < first)) first = time;
      if (time > last) last = time;
    }
    return [totals, rows.length, stickers.size, first, last, days.map(d => indexed ? dates.has(d) : vm.hasLog(d))];
  }
  function current() {
    return summarize(vm.forDate(earliest), vm.forDate(earliest), vm.logs(), vm.totalForDate(earliest), false);
  }
  function once() {
    const all = vm.logs(), rows = vm.sortDesc(all.filter(l => l.date === earliest));
    return summarize(rows, rows, all, vm.totalOf(rows), true);
  }
  const median = values => values.sort((a, b) => a - b)[Math.floor(values.length / 2)].toFixed(2);
  for (const n of [100, 1000, 5000]) {
    vm.restore(vm.encodeList(Array.from({ length: n }, (_, i) => new CoffeeLog(String(1700000000000 + i),
      new Date(Date.UTC(2026, 0, 31 - Math.floor(i / 2))).toISOString().slice(0, 10), 'b1', '耶加雪菲', 18,
      75, 5, 190, i % 2 ? '08:30' : '12:50', '拿铁', 1, 300, 0, 1, 19.5, 4, '测试用记录', false,
      i % 3 ? '' : `file:///data/storage/el2/base/files/coffee_${i}_cut_1.png`, 1))));
    decodes = 0;
    const expected = current(), calls = decodes;
    decodes = 0;
    assert.deepEqual(expected, once());
    console.log('解码次数', calls, decodes);
    const a = [], b = [];
    for (let i = 0; i < 14; i++) {
      const start = performance.now(); current(); const middle = performance.now(); once(); const end = performance.now();
      if (i >= 3) { a.push(middle - start); b.push(end - middle); }
    }
    console.log(`${n} 条，当前调用 / 单次解码中位数（ms）`, median(a), median(b));
  }
}

(async () => {
  try { await probe(prepare()); }
  finally { fs.rmSync(dir, { recursive: true, force: true }); }
})().catch(error => { console.error(error); process.exitCode = 1; });
