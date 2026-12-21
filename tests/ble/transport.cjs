// Node 20+ 离线回归：真实 HarmonyBleTransport / BleLog / ble-adv，仅替换平台边界。
// 可用 TSC=/path/to/tsc 指定编译器（兼容 TS 4.9/5/7）；默认使用 PATH 中的 tsc。
'use strict';
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const Module = require('node:module');
const os = require('node:os');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '../..');
const BLE_DIR = 'entry/src/main/ets/services/ble';
const DOMAIN_DIR = 'entry/src/main/ets/domain';
const SOURCES = [
  `${BLE_DIR}/harmony-ble-transport.ts`,
  `${BLE_DIR}/ble-adv.ts`,
  `${BLE_DIR}/ble-constants.ts`,
  `${BLE_DIR}/ble-transport.ts`,
  `${BLE_DIR}/ble-log.ts`,
  `${BLE_DIR}/pcm-frame.ts`,
  `${BLE_DIR}/pcm-commands.ts`,
  `${BLE_DIR}/pcm-link.ts`,
  `${DOMAIN_DIR}/device-state.ts`,
  `${DOMAIN_DIR}/device-params.ts`,
  `${DOMAIN_DIR}/app-config.ts`
];

function compileRealSources() {
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-ble-'));
  const sourceRoot = path.join(temp, 'src');
  const outDir = path.join(temp, 'out');
  const cleanup = () => fs.rmSync(temp, { recursive: true, force: true });
  try {
    for (const relative of SOURCES) {
      const sourcePath = path.join(ROOT, relative);
      if (!fs.existsSync(sourcePath)) throw new Error('缺少真实源码: ' + sourcePath);
      const destination = path.join(sourceRoot, relative);
      fs.mkdirSync(path.dirname(destination), { recursive: true });
      // 仅跳过临时副本的平台类型检查，兼容 DevEco 自带 TS 4.9 与 TS 5/7。
      fs.writeFileSync(destination, '// @ts-nocheck\n' + fs.readFileSync(sourcePath, 'utf8'));
    }
    const compiler = process.env.TSC || 'tsc';
    const prefix = compiler === 'npx' ? ['--yes', '--package=typescript@5', 'tsc'] : [];
    execFileSync(compiler, [
      ...prefix,
      '--target', 'es2020',
      '--module', 'commonjs',
      '--skipLibCheck',
      '--rootDir', 'src',
      '--outDir', outDir,
      ...SOURCES.map((relative) => path.join('src', relative))
    ], { cwd: temp, stdio: 'inherit' });
  } catch (error) {
    cleanup();
    throw error;
  }
  return { temp, outDir, cleanup };
}

function createPlatformMocks() {
  const BluetoothState = Object.freeze({ STATE_OFF: 0, STATE_ON: 2 });
  const ProfileConnectionState = Object.freeze({
    STATE_DISCONNECTED: 0,
    STATE_CONNECTING: 1,
    STATE_CONNECTED: 2,
    STATE_DISCONNECTING: 3
  });
  const GattWriteType = Object.freeze({ WRITE: 1, WRITE_NO_RESPONSE: 2 });
  const uuids = {
    SERVICE_UUID: '0000FFF0-0000-1000-8000-00805F9B34FB',
    NOTIFY_UUID: '0000FFF1-0000-1000-8000-00805F9B34FB',
    WRITE_UUID: '0000FFF2-0000-1000-8000-00805F9B34FB',
    DESCRIPTOR_UUID: '00002902-0000-1000-8000-00805F9B34FB'
  };
  const state = {
    bluetoothOn: true,
    getStateError: null,
    apiAvailable: () => false,
    devices: [],
    nextDeviceOptions: null,
    deviceCreatedHook: null,
    createError: null,
    scanCalls: [],
    scanStartImpl: null,
    stopScanCalls: 0,
    stopScanError: null,
    findCallbacks: new Set(),
    findHistory: [],
    onCalls: [],
    offCalls: [],
    onError: null,
    offError: null
  };

  function makeServices() {
    return [{
      serviceUuid: uuids.SERVICE_UUID,
      characteristics: [
        {
          serviceUuid: uuids.SERVICE_UUID,
          characteristicUuid: uuids.NOTIFY_UUID,
          characteristicValue: new ArrayBuffer(0),
          descriptors: [],
          properties: { notify: true, indicate: false, write: false, writeNoResponse: false, read: false }
        },
        {
          serviceUuid: uuids.SERVICE_UUID,
          characteristicUuid: uuids.WRITE_UUID,
          characteristicValue: new ArrayBuffer(0),
          descriptors: [],
          properties: { notify: false, indicate: false, write: false, writeNoResponse: true, read: false }
        }
      ]
    }];
  }

  class MockGattDevice {
    constructor(id) {
      this.id = id;
      this.autoConnect = false;
      this.autoMtu = true;
      this.connectError = null;
      this.services = makeServices();
      this.connectCalls = 0;
      this.disconnectCalls = 0;
      this.closeCalls = 0;
      this.getServicesCalls = 0;
      this.mtuCalls = [];
      this.notifyCalls = [];
      this.writeCalls = [];
      this.onCalls = [];
      this.offCalls = [];
      this.connected = false;
      this.closed = false;
      this.listeners = new Map();
      this.listenerHistoryMap = new Map();
      this.writeHandler = null;
      this.getServicesHandler = null;
      this.notifyHandler = null;
    }

    on(event, callback) {
      this.onCalls.push(event);
      if (!this.listeners.has(event)) this.listeners.set(event, new Set());
      this.listeners.get(event).add(callback);
      if (!this.listenerHistoryMap.has(event)) this.listenerHistoryMap.set(event, []);
      this.listenerHistoryMap.get(event).push(callback);
    }

    off(event, callback) {
      this.offCalls.push({ event, callback, argc: arguments.length });
      const active = this.listeners.get(event);
      if (active !== undefined) active.delete(callback);
    }

    activeListenerCount(event) {
      const active = this.listeners.get(event);
      return active === undefined ? 0 : active.size;
    }

    listenerHistory(event) {
      const history = this.listenerHistoryMap.get(event);
      return history === undefined ? [] : history.slice();
    }

    emitActive(event, payload) {
      const active = this.listeners.get(event);
      if (active === undefined) return;
      for (const callback of Array.from(active)) callback(payload);
    }

    connect() {
      this.connectCalls += 1;
      if (this.connectError !== null) throw this.connectError;
      if (this.autoConnect) {
        queueMicrotask(() => {
          if (!this.closed && !this.connected) this.emitConnection(ProfileConnectionState.STATE_CONNECTED);
        });
      }
    }

    disconnect() {
      this.disconnectCalls += 1;
      this.connected = false;
    }

    close() {
      this.closeCalls += 1;
      this.closed = true;
    }

    async getServices() {
      this.getServicesCalls += 1;
      if (this.getServicesHandler !== null) return await this.getServicesHandler(this);
      return this.services;
    }

    setBLEMtuSize(mtu) {
      this.mtuCalls.push(mtu);
      if (this.autoMtu) {
        queueMicrotask(() => {
          if (!this.closed) this.emitMtu(247);
        });
      }
    }

    setCharacteristicChangeNotification(target, enable) {
      this.notifyCalls.push({ target, enable });
      if (this.notifyHandler !== null) {
        return Promise.resolve(this.notifyHandler(target, enable, this));
      }
      return Promise.resolve();
    }

    writeCharacteristicValue(characteristic, writeType) {
      const bytes = Array.from(new Uint8Array(characteristic.characteristicValue));
      this.writeCalls.push({
        bytes,
        writeType,
        serviceUuid: characteristic.serviceUuid,
        characteristicUuid: characteristic.characteristicUuid
      });
      if (this.writeHandler !== null) {
        return Promise.resolve(this.writeHandler(characteristic, writeType, bytes, this));
      }
      return Promise.resolve();
    }

    emitConnection(valueOrObject) {
      const payload = (typeof valueOrObject === 'object' && valueOrObject !== null)
        ? valueOrObject : { state: valueOrObject };
      if (payload.state === ProfileConnectionState.STATE_CONNECTED) this.connected = true;
      else if (payload.state === ProfileConnectionState.STATE_DISCONNECTED) this.connected = false;
      this.emitActive('BLEConnectionStateChange', payload);
    }

    emitCharacteristicChange(bytes, uuid) {
      this.emitActive('BLECharacteristicChange', {
        serviceUuid: uuids.SERVICE_UUID,
        characteristicUuid: uuid === undefined ? uuids.NOTIFY_UUID : uuid,
        characteristicValue: new Uint8Array(bytes).buffer,
        descriptors: []
      });
    }

    emitMtu(mtu) {
      this.emitActive('BLEMtuChange', mtu);
    }
  }

  function createGattClientDevice(deviceId) {
    if (state.createError !== null) throw state.createError;
    const device = new MockGattDevice(deviceId);
    if (state.deviceCreatedHook !== null) state.deviceCreatedHook(device, deviceId);
    if (state.nextDeviceOptions !== null) {
      const options = state.nextDeviceOptions;
      state.nextDeviceOptions = null;
      Object.assign(device, options);
    }
    state.devices.push(device);
    return device;
  }

  const ble = {
    createGattClientDevice,
    on(event, callback) {
      state.onCalls.push({ event, callback });
      if (event !== 'BLEDeviceFind') return;
      if (state.onError !== null) throw state.onError;
      state.findCallbacks.add(callback);
      state.findHistory.push(callback);
    },
    off(event, callback) {
      state.offCalls.push({ event, callback, argc: arguments.length });
      if (event !== 'BLEDeviceFind') return;
      if (state.offError !== null) throw state.offError;
      if (callback === undefined) state.findCallbacks.clear();
      else state.findCallbacks.delete(callback);
    },
    startBLEScan(filters, options) {
      const callIndex = state.scanCalls.length;
      state.scanCalls.push({ filters, options });
      if (state.scanStartImpl !== null) state.scanStartImpl(callIndex, filters, options);
    },
    stopBLEScan() {
      state.stopScanCalls += 1;
      if (state.stopScanError !== null) throw state.stopScanError;
    },
    ScanDuty: Object.freeze({ SCAN_MODE_LOW_LATENCY: 2 }),
    MatchMode: Object.freeze({ MATCH_MODE_AGGRESSIVE: 1 }),
    PhyType: Object.freeze({ PHY_LE_ALL_SUPPORTED: 255 }),
    ScanReportMode: Object.freeze({ NORMAL: 0 }),
    GattWriteType
  };

  const access = {
    BluetoothState,
    getState() {
      if (state.getStateError !== null) throw state.getStateError;
      return state.bluetoothOn ? BluetoothState.STATE_ON : BluetoothState.STATE_OFF;
    }
  };

  class BusinessError extends Error {
    constructor(code, message) {
      super(message === undefined ? '' : message);
      this.name = 'BusinessError';
      this.code = code;
    }
  }

  const basic = {
    BusinessError,
    deviceInfo: { apiAvailable(version) { return state.apiAvailable(version); } }
  };

  const logs = [];
  const record = (level) => (...args) => {
    logs.push({ level, args: args.map((arg) => String(arg)) });
  };
  const perf = {
    hilog: {
      debug: record('debug'),
      info: record('info'),
      warn: record('warn'),
      error: record('error')
    },
    __logs: logs
  };

  function reset() {
    state.bluetoothOn = true;
    state.getStateError = null;
    state.apiAvailable = () => false;
    state.devices.length = 0;
    state.nextDeviceOptions = null;
    state.deviceCreatedHook = null;
    state.createError = null;
    state.scanCalls.length = 0;
    state.scanStartImpl = null;
    state.stopScanCalls = 0;
    state.stopScanError = null;
    state.findCallbacks.clear();
    state.findHistory.length = 0;
    state.onCalls.length = 0;
    state.offCalls.length = 0;
    state.onError = null;
    state.offError = null;
    logs.length = 0;
  }

  return {
    connectivity: {
      ble,
      access,
      constant: { ProfileConnectionState },
      __mock: { state, reset, MockGattDevice, uuids }
    },
    basic,
    perf
  };
}

function delay(milliseconds) {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}

function withTimeout(promise, milliseconds, label) {
  let timer = -1;
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error(`等待 ${label} 超时 (${milliseconds}ms)`)), milliseconds);
  });
  return Promise.race([Promise.resolve(promise), timeout]).finally(() => clearTimeout(timer));
}

function hexOfBytes(bytes) {
  return Array.from(bytes, (value) => (value & 0xff).toString(16).padStart(2, '0')).join('');
}

function ascii(text) {
  return Array.from(text, (character) => character.charCodeAt(0));
}

function advBuffer(name, manufacturer) {
  const bytes = [];
  const ad = (type, data) => bytes.push(data.length + 1, type, ...data);
  ad(0x09, ascii(name));
  ad(0x03, [0xf0, 0xff]);
  ad(0xff, manufacturer === undefined
    ? [0xff, 0xff, 0xa1, 0xb2, 0xc3, 0xd4, 0xe5, 0xf6]
    : manufacturer);
  return new Uint8Array(bytes).buffer;
}

function scanResult(deviceId, deviceName, data) {
  return {
    deviceId,
    deviceName,
    rssi: -42,
    connectable: true,
    data: data === undefined ? advBuffer(deviceName) : data
  };
}

function notificationCharacteristic(bytes, uuid, notifyUuid) {
  return {
    serviceUuid: uuid === undefined ? '0000FFF0-0000-1000-8000-00805F9B34FB' : uuid,
    characteristicUuid: notifyUuid === undefined ? '0000FFF1-0000-1000-8000-00805F9B34FB' : notifyUuid,
    characteristicValue: new Uint8Array(bytes).buffer,
    descriptors: []
  };
}

function main() {
  const compiled = compileRealSources();
  const mocks = createPlatformMocks();
  const originalLoad = Module._load;
  Module._load = function (request, parent, isMain) {
    if (request === '@kit.ConnectivityKit') return mocks.connectivity;
    if (request === '@kit.BasicServicesKit') return mocks.basic;
    if (request === '@kit.PerformanceAnalysisKit') return mocks.perf;
    return originalLoad.call(this, request, parent, isMain);
  };

  const requireCompiled = (relative) => require(path.join(compiled.outDir, relative));
  const { HarmonyBleTransport } = requireCompiled(`${BLE_DIR}/harmony-ble-transport.js`);
  const { ConnectFailure } = requireCompiled(`${DOMAIN_DIR}/device-state.js`);
  const { BleConstants } = requireCompiled(`${BLE_DIR}/ble-constants.js`);
  const { PcmLink, LinkStage } = requireCompiled(`${BLE_DIR}/pcm-link.js`);
  const { PcmFrameCodec } = requireCompiled(`${BLE_DIR}/pcm-frame.js`);
  const kit = mocks.connectivity;
  const state = kit.__mock.state;
  const { BusinessError } = mocks.basic;
  const logs = mocks.perf.__logs;
  const uuids = kit.__mock.uuids;
  const ID_A = 'AA:BB:CC:DD:EE:01';
  const ID_B = 'AA:BB:CC:DD:EE:02';
  const STATE_CONNECTED = kit.constant.ProfileConnectionState.STATE_CONNECTED;
  const STATE_DISCONNECTED = kit.constant.ProfileConnectionState.STATE_DISCONNECTED;
  const EVENT_NAMES = ['BLEConnectionStateChange', 'BLECharacteristicChange', 'BLEMtuChange'];

  function resetEnvironment() {
    kit.__mock.reset();
    logs.length = 0;
  }

  function capturedLogText() {
    return logs.map((entry) => entry.args.join(' ')).join('\n');
  }

  function assertLogsExclude(secrets) {
    const text = capturedLogText();
    const lower = text.toLowerCase();
    for (const secret of secrets) {
      assert.equal(
        lower.includes(String(secret).toLowerCase()),
        false,
        `日志泄漏敏感内容 "${secret}"\n日志: ${text}`
      );
    }
  }

  function assertAllListenersRemoved(device, label) {
    for (const event of EVENT_NAMES) {
      assert.equal(device.activeListenerCount(event), 0, `${label}: 应移除 ${event} 监听`);
    }
  }

  async function testPreciseScanUnbindAndRepeatedStop() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    const unrelated = () => {};
    kit.ble.on('BLEDeviceFind', unrelated);
    const received = [];
    assert.equal(await transport.startScan((device) => received.push(device)), true);
    const own = state.findHistory.find((callback) => callback !== unrelated);
    assert.equal(typeof own, 'function', '应注册本轮 BLEDeviceFind 回调');
    assert.equal(state.scanCalls.length, 1, '默认只启动一次普通扫描');
    assert.equal(state.findCallbacks.size, 2, '无关监听应保留');

    transport.stopScan();
    const unbindCalls = state.offCalls.filter((call) => call.event === 'BLEDeviceFind');
    assert.equal(unbindCalls.length, 1, '停止扫描应解绑一次');
    assert.equal(unbindCalls[0].callback, own, '必须按同引用精确解绑');
    assert.ok(unbindCalls[0].argc >= 2, '不得通配取消 BLEDeviceFind');
    assert.equal(state.findCallbacks.has(own), false);
    assert.equal(state.findCallbacks.has(unrelated), true, '不得误删其他监听');
    assert.equal(state.stopScanCalls, 1);

    transport.stopScan();
    transport.stopScan();
    assert.equal(state.offCalls.filter((call) => call.event === 'BLEDeviceFind').length, 1,
      '重复停止不得重复解绑');
    assert.equal(state.stopScanCalls, 1, '重复停止不得重复调用 stopBLEScan');
    assert.equal(state.findCallbacks.has(unrelated), true);

    own([scanResult(ID_A, 'OLD_AFTER_STOP')]);
    assert.deepEqual(received, [], '停止后的旧回调不得再投递');
  }

  async function testStaleScanCallbackCannotCrossRounds() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    const first = [];
    const second = [];
    const third = [];
    assert.equal(await transport.startScan((device) => first.push(device)), true);
    const callback1 = state.findHistory[0];
    transport.stopScan();
    assert.equal(await transport.startScan((device) => second.push(device)), true);
    const callback2 = state.findHistory[1];
    assert.equal(state.findCallbacks.size, 1);

    callback1([scanResult(ID_A, 'OLD_ROUND')]);
    assert.deepEqual(first, []);
    assert.deepEqual(second, [], '旧扫描回调不能进入新扫描');

    callback2([scanResult(ID_B, 'NEW_ROUND')]);
    assert.deepEqual(first, []);
    assert.equal(second.length, 1);
    assert.equal(second[0].id, ID_B);
    assert.equal(second[0].name, 'NEW_ROUND');
    assert.deepEqual(second[0].advNames, ['NEW_ROUND']);
    assert.deepEqual(second[0].serviceUuids, ['fff0']);
    assert.deepEqual(second[0].manufacturerIds, [0xffff]);
    assert.deepEqual(second[0].manufacturerPayloads, ['a1b2c3d4e5f6']);
    assert.equal(second[0].connectable, true);

    assert.equal(await transport.startScan((device) => third.push(device)), true);
    const callback3 = state.findHistory[2];
    const stoppedCallback = state.offCalls
      .filter((call) => call.event === 'BLEDeviceFind')
      .some((call) => call.callback === callback2);
    assert.equal(stoppedCallback, true, '重入新扫描应精确解绑上一轮回调');
    callback2([scanResult(ID_B, 'STALE_SECOND')]);
    assert.equal(third.length, 0, '重入后上一轮回调不得串入新扫描');
    assert.equal(second.length, 1);
    callback3([scanResult(ID_A, 'THIRD_ROUND')]);
    assert.equal(third.length, 1);
    transport.stopScan();
  }

  async function testApi23LegacyAndExtendedFallback() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    state.apiAvailable = () => false;
    assert.equal(await transport.startScan(() => {}), true);
    assert.equal(state.scanCalls.length, 1, 'API23 只能启动普通扫描');
    assert.equal(state.scanCalls[0].filters, null);
    assert.equal(Object.prototype.hasOwnProperty.call(state.scanCalls[0].options, 'isExtended'), false,
      'API23 不得下发 isExtended');
    transport.stopScan();
    assert.equal(state.stopScanCalls, 1);

    for (const code of [401, 801]) {
      resetEnvironment();
      const scanTransport = new HarmonyBleTransport();
      state.apiAvailable = () => true;
      const secrets = [`EXTENDED_${code}_SECRET_TEXT`];
      state.scanStartImpl = (index, filters, options) => {
        assert.equal(filters, null);
        if (index === 0) {
          assert.equal(options.isExtended, true);
          throw new BusinessError(code, secrets[0]);
        }
        assert.equal(index, 1);
        assert.equal(options.isExtended, false);
      };
      const received = [];
      assert.equal(await withTimeout(scanTransport.startScan((device) => received.push(device)), 500,
        `extended ${code} fallback`), true);
      assert.equal(state.scanCalls.length, 2, `扩展失败 (${code}) 应回退普通扫描`);
      assert.equal(state.findCallbacks.size, 1, '回退成功后保留当前 BLEDeviceFind 回调');
      state.findHistory[0]([scanResult(ID_A, `FALLBACK_${code}`)]);
      assert.equal(received.length, 1);
      assertLogsExclude(secrets);
      scanTransport.stopScan();
      assert.equal(state.findCallbacks.size, 0);
    }
  }

  async function testScanNativeErrorsPropagateOrReturnFalse() {
    const propagated = [201, 801, 2900003];
    for (const code of propagated) {
      resetEnvironment();
      const transport = new HarmonyBleTransport();
      state.apiAvailable = () => true;
      const secret = `SUBSCRIBE_${code}_SECRET_TEXT`;
      const failure = new BusinessError(code, secret);
      state.onError = failure;
      await assert.rejects(
        transport.startScan(() => {}),
        (error) => error === failure || error.code === code,
        `BLE on 抛出 ${code} 应向上传播`
      );
      assert.equal(state.findCallbacks.size, 0, `on ${code} 后必须清理注册`);
      assert.equal(state.scanCalls.length, 0);
      assert.ok(state.offCalls.some((call) => call.event === 'BLEDeviceFind'),
        `on ${code} 失败应清理 BLEDeviceFind`);
      assertLogsExclude([secret]);
    }

    for (const code of [401, 999]) {
      resetEnvironment();
      const transport = new HarmonyBleTransport();
      const secret = `SUBSCRIBE_NONFATAL_${code}_SECRET_TEXT`;
      state.onError = new BusinessError(code, secret);
      assert.equal(await transport.startScan(() => {}), false, `非分类错误 ${code} 应返回 false`);
      assert.equal(state.findCallbacks.size, 0);
      assert.equal(state.scanCalls.length, 0);
      assertLogsExclude([secret]);
    }

    for (const code of propagated) {
      resetEnvironment();
      const transport = new HarmonyBleTransport();
      state.apiAvailable = () => true;
      const secret = `START_${code}_SECRET_TEXT`;
      const failure = new BusinessError(code, secret);
      state.scanStartImpl = () => { throw failure; };
      await assert.rejects(
        transport.startScan(() => {}),
        (error) => error === failure || error.code === code,
        `startBLEScan 抛出 ${code} 应向上传播`
      );
      assert.equal(state.findCallbacks.size, 0, `start ${code} 后必须清理注册`);
      assert.equal(state.scanCalls.length, code === 801 ? 2 : 1,
        `code=${code} 的扩展回退规则应保持`);
      assert.ok(state.offCalls.some((call) => call.event === 'BLEDeviceFind'));
      assertLogsExclude([secret]);
    }

    for (const code of [401, 999]) {
      resetEnvironment();
      const transport = new HarmonyBleTransport();
      state.apiAvailable = () => true;
      const secret = `START_NONFATAL_${code}_SECRET_TEXT`;
      state.scanStartImpl = () => { throw new BusinessError(code, secret); };
      assert.equal(await transport.startScan(() => {}), false, `启动非分类错误 ${code} 返回 false`);
      assert.equal(state.scanCalls.length, 2, '扩展与普通扫描均尝试后返回 false');
      assert.equal(state.findCallbacks.size, 0);
      assertLogsExclude([secret]);
    }

    for (const code of propagated) {
      resetEnvironment();
      const transport = new HarmonyBleTransport();
      state.apiAvailable = () => false;
      const failure = new BusinessError(code, `LEGACY_${code}_SECRET_TEXT`);
      state.scanStartImpl = () => { throw failure; };
      await assert.rejects(
        transport.startScan(() => {}),
        (error) => error === failure || error.code === code,
        `API23 普通扫描抛出 ${code} 应向上传播`
      );
      assert.equal(state.scanCalls.length, 1);
      assert.equal(state.findCallbacks.size, 0);
      assertLogsExclude([failure.message]);
    }

    resetEnvironment();
    const transport = new HarmonyBleTransport();
    state.apiAvailable = () => false;
    state.scanStartImpl = () => { throw new Error('GENERIC_START_SECRET_TEXT'); };
    assert.equal(await transport.startScan(() => {}), false, '无分类错误码应返回 false');
    assert.equal(state.findCallbacks.size, 0);
    assertLogsExclude(['GENERIC_START_SECRET_TEXT']);
  }

  async function testWaitingConnectDisconnectSettles() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    const events = [];
    transport.onConnectionChange((connected, reason) => events.push([connected, reason]));
    const startedAt = Date.now();
    const connectPromise = transport.connect(ID_A);
    const device = state.devices[0];
    assert.ok(device, '应创建 GATT client');
    assert.equal(device.connectCalls, 1);
    assert.equal(device.activeListenerCount('BLEConnectionStateChange'), 1);
    const disconnectPromise = transport.disconnect();
    const [failure] = await withTimeout(Promise.all([connectPromise, disconnectPromise]), 500,
      '等待连接时主动断开');
    assert.equal(failure, ConnectFailure.LINK_FAILED);
    assert.ok(Date.now() - startedAt < 300, '主动断开应迅速结算连接等待');
    assert.equal(device.disconnectCalls, 1);
    assert.equal(device.closeCalls, 1);
    assertAllListenersRemoved(device, '主动断开');
    assert.deepEqual(events, []);
  }

  async function testStaleGattCallbacksDoNotAffectNewSession() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    const notifications = [];
    const events = [];
    transport.onNotification((bytes) => notifications.push(bytes.slice()));
    transport.onConnectionChange((connected, reason) => events.push([connected, reason]));
    try {
      state.nextDeviceOptions = { autoConnect: true };
      assert.equal(await withTimeout(transport.connect(ID_A), 1000, '会话 A 连接'), ConnectFailure.NONE);
      const oldDevice = state.devices[0];
      const oldChange = oldDevice.listenerHistory('BLECharacteristicChange')[0];
      const oldConnection = oldDevice.listenerHistory('BLEConnectionStateChange')[0];
      assert.equal(typeof oldChange, 'function');
      assert.equal(typeof oldConnection, 'function');

      state.nextDeviceOptions = { autoConnect: false };
      const pendingB = transport.connect(ID_B);
      const newDevice = state.devices[1];
      assert.ok(newDevice);
      assert.equal(newDevice.connectCalls, 1);
      assert.equal(oldDevice.closeCalls, 1, '切换会话应关闭旧 client');

      oldChange(notificationCharacteristic([0x11]));
      oldConnection({ state: STATE_DISCONNECTED });
      await delay(10);
      assert.deepEqual(notifications, [], 'B 连接中旧通知应忽略');
      assert.equal(newDevice.disconnectCalls, 0);
      assert.equal(newDevice.closeCalls, 0);
      let settled = false;
      pendingB.then(() => { settled = true; }, () => { settled = true; });
      await delay(10);
      assert.equal(settled, false, '旧断开不得结算新连接');

      newDevice.emitConnection(STATE_CONNECTED);
      assert.equal(await withTimeout(pendingB, 1000, '会话 B 连接'), ConnectFailure.NONE);

      oldChange(notificationCharacteristic([0x22]));
      assert.deepEqual(notifications, [], 'B 连接后旧通知仍应忽略');
      newDevice.emitCharacteristicChange([0x44], uuids.WRITE_UUID);
      assert.deepEqual(notifications, [], '非 FFF1 通知应忽略');
      newDevice.emitCharacteristicChange([0x33]);
      assert.deepEqual(notifications, [[0x33]], '当前会话通知应投递');

      const eventCount = events.length;
      oldConnection({ state: STATE_DISCONNECTED });
      await delay(10);
      assert.equal(events.length, eventCount, '旧断开不得产生事件');
      assert.equal(newDevice.disconnectCalls, 0);
      assert.equal(newDevice.closeCalls, 0);

      assert.equal(await withTimeout(transport.write([1, 2, 3]), 200, '会话 B 写入'), true);
      assert.equal(newDevice.writeCalls.length, 1);
      assert.deepEqual(newDevice.writeCalls[0].bytes, [1, 2, 3]);
      assert.equal(newDevice.writeCalls[0].writeType, kit.ble.GattWriteType.WRITE_NO_RESPONSE);
      assert.deepEqual(events, [[true, STATE_CONNECTED], [true, STATE_CONNECTED]]);
    } finally {
      await transport.disconnect();
    }
  }

  async function testUnexpectedDisconnectCleanup() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    const events = [];
    transport.onConnectionChange((connected, reason) => events.push([connected, reason]));
    state.nextDeviceOptions = { autoConnect: true };
    assert.equal(await withTimeout(transport.connect(ID_A), 1000, '连接 A'), ConnectFailure.NONE);
    const device = state.devices[0];
    device.writeHandler = () => new Promise(() => {});
    const pendingWrite = transport.write([9, 8]);
    assert.equal(device.writeCalls.length, 1);
    let settled = false;
    pendingWrite.then(() => { settled = true; }, () => { settled = true; });
    await delay(10);
    assert.equal(settled, false, '意外断开前写应挂起');

    device.emitConnection(STATE_DISCONNECTED);
    assert.equal(await withTimeout(pendingWrite, 200, '意外断开结算写入'), false);
    assert.equal(device.disconnectCalls, 1);
    assert.equal(device.closeCalls, 1);
    assertAllListenersRemoved(device, '意外断开');
    assert.deepEqual(events, [[true, STATE_CONNECTED], [false, STATE_DISCONNECTED]]);

    assert.equal(await transport.write([7]), false);
    assert.equal(device.writeCalls.length, 1, '断开后的写入不得触达原生设备');
  }

  async function testRejectedStartWriteIsNotSentTwice() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    const link = new PcmLink(transport);
    let startWriteAttempts = 0;
    const replyPayloads = {
      0x04: [1],
      0x15: [100, 208, 140],
      0x17: [8, 1, 0, 10, 2, 0, 10, 120, 30, 250, 1, 15],
      0x08: [
        25, 5, 48, 46, 48, 46, 50, 5, 48, 46, 48, 46, 50,
        10, 80, 67, 77, 48, 51, 83, 77, 65, 88, 80,
        9, 0, 0, 0, 0, 0
      ],
      0x19: [],
      0x00: [1, 78, 0xc4, 25, 0, 0]
    };
    state.deviceCreatedHook = (device) => {
      device.autoConnect = true;
      device.writeHandler = (characteristic, writeType, bytes) => {
        const frame = PcmFrameCodec.parse(bytes);
        assert.ok(frame, '原生写入应收到可解析 PCM 帧');
        if (frame.command === 0x02) {
          startWriteAttempts += 1;
          return Promise.reject(new BusinessError(2900099, 'START_WRITE_SECRET_TEXT'));
        }
        const payload = Object.prototype.hasOwnProperty.call(replyPayloads, frame.command)
          ? replyPayloads[frame.command] : [1];
        const reply = PcmFrameCodec.build(frame.command, payload, false);
        queueMicrotask(() => device.emitCharacteristicChange(reply));
        return Promise.resolve();
      };
    };
    const originalTimeout = BleConstants.COMMAND_TIMEOUT_MS;
    try {
      await withTimeout(link.connect(ID_A), 2000, 'PcmLink 初始化');
      assert.equal(link.currentStage(), LinkStage.READY);
      assert.equal(link.isConnected(), true);
      const device = state.devices[0];
      BleConstants.COMMAND_TIMEOUT_MS = 120;
      assert.equal(await withTimeout(link.setWorkState(1, true), 500, '启动写被拒绝'), false);
      assert.equal(startWriteAttempts, 1);
      const startupFrames = device.writeCalls
        .map((entry) => PcmFrameCodec.parse(entry.bytes))
        .filter((frame) => frame !== null && frame.command === 0x02);
      assert.equal(startupFrames.length, 1);
      assert.deepEqual(Array.from(startupFrames[0].payload), [1, 1]);
      await delay(300);
      const laterFrames = device.writeCalls
        .map((entry) => PcmFrameCodec.parse(entry.bytes))
        .filter((frame) => frame !== null && frame.command === 0x02);
      assert.equal(startWriteAttempts, 1, '启动写被拒绝后不得重发');
      assert.equal(laterFrames.length, 1);
      assertLogsExclude(['START_WRITE_SECRET_TEXT']);
    } finally {
      BleConstants.COMMAND_TIMEOUT_MS = originalTimeout;
      await link.disconnect();
    }
  }

  async function testGattStartupAndNotifyErrorsCleanup() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    state.createError = new BusinessError(2900001, 'CREATE_SECRET_TEXT');
    assert.equal(await transport.connect(ID_A), ConnectFailure.LINK_FAILED);
    assert.equal(state.devices.length, 0);
    assertLogsExclude(['CREATE_SECRET_TEXT']);

    resetEnvironment();
    const connectTransport = new HarmonyBleTransport();
    state.nextDeviceOptions = { connectError: new BusinessError(2900002, 'CONNECT_SECRET_TEXT') };
    assert.equal(await withTimeout(connectTransport.connect(ID_A), 500, '连接启动异常'),
      ConnectFailure.LINK_FAILED);
    const connectDevice = state.devices[0];
    assert.equal(connectDevice.connectCalls, 1);
    assert.equal(connectDevice.disconnectCalls, 1);
    assert.equal(connectDevice.closeCalls, 1);
    assertAllListenersRemoved(connectDevice, 'connect 抛错');
    assertLogsExclude(['CONNECT_SECRET_TEXT']);

    resetEnvironment();
    const serviceTransport = new HarmonyBleTransport();
    state.nextDeviceOptions = {
      autoConnect: true,
      getServicesHandler: () => Promise.reject(new BusinessError(2900004, 'SERVICES_SECRET_TEXT'))
    };
    assert.equal(await withTimeout(serviceTransport.connect(ID_A), 500, '服务发现异常'),
      ConnectFailure.SERVICES_UNAVAILABLE);
    const serviceDevice = state.devices[0];
    assert.equal(serviceDevice.disconnectCalls, 1);
    assert.equal(serviceDevice.closeCalls, 1);
    assertAllListenersRemoved(serviceDevice, '服务发现异常');
    assertLogsExclude(['SERVICES_SECRET_TEXT']);

    resetEnvironment();
    const notifyTransport = new HarmonyBleTransport();
    state.nextDeviceOptions = {
      autoConnect: true,
      notifyHandler: () => Promise.reject(new BusinessError(2900099, 'NOTIFY_SECRET_TEXT'))
    };
    assert.equal(await withTimeout(notifyTransport.connect(ID_A), 1200, '通知订阅异常'),
      ConnectFailure.NOTIFY_FAILED);
    const notifyDevice = state.devices[0];
    assert.equal(notifyDevice.notifyCalls.length, 2, '通知订阅失败应重试一次');
    assert.equal(notifyDevice.disconnectCalls, 1);
    assert.equal(notifyDevice.closeCalls, 1);
    assertAllListenersRemoved(notifyDevice, '通知订阅异常');
    assertLogsExclude(['NOTIFY_SECRET_TEXT']);
  }

  async function testLogsNeverLeakIdentifiersPacketsOrErrors() {
    resetEnvironment();
    const transport = new HarmonyBleTransport();
    const privateName = 'PCM03_PRIVATE_NAME';
    const scanData = advBuffer(privateName);
    const secrets = [
      ID_A, ID_B, privateName, 'PRIVATE_NOT_ADDRESS',
      hexOfBytes(new Uint8Array(scanData)), 'a1b2c3d4e5f6',
      uuids.SERVICE_UUID, uuids.NOTIFY_UUID, uuids.WRITE_UUID,
      'STATE_SECRET_TEXT', 'SCAN_START_SECRET_TEXT'
    ];

    state.getStateError = new BusinessError(201, 'STATE_SECRET_TEXT');
    assert.equal(transport.isAvailable(), false);
    state.getStateError = null;

    state.apiAvailable = () => true;
    state.scanStartImpl = (index) => {
      if (index < 2) throw new BusinessError(401, 'SCAN_START_SECRET_TEXT');
    };
    assert.equal(await transport.startScan(() => {}), false, '扫描启动非分类错误返回 false');
    state.scanStartImpl = null;

    const scanned = [];
    assert.equal(await transport.startScan((device) => scanned.push(device)), true);
    const findCallback = state.findHistory[state.findHistory.length - 1];
    findCallback([scanResult(ID_A, privateName, scanData)]);
    assert.equal(scanned.length, 1);
    assert.deepEqual(scanned[0].advNames, [privateName]);
    transport.stopScan();

    const notifications = [];
    transport.onNotification((bytes) => notifications.push(bytes.slice()));
    state.nextDeviceOptions = { autoConnect: true };
    assert.equal(await withTimeout(transport.connect(ID_A), 1000, '隐私用例连接'), ConnectFailure.NONE);
    const device = state.devices[state.devices.length - 1];
    const notifyBytes = [0xde, 0xad, 0xbe, 0xef, 0x01, 0x23, 0x45, 0x67];
    const writeBytes = [0x0b, 0xad, 0xf0, 0x0d, 0xca, 0xfe, 0x12, 0x34];
    const failedWriteBytes = [0xba, 0xad, 0xf0, 0x0d, 0x13, 0x37, 0x42, 0x99];
    secrets.push(
      hexOfBytes(notifyBytes), '222,173,190,239,1,35,69,103',
      hexOfBytes(writeBytes), '11,173,240,13,202,254,18,52',
      hexOfBytes(failedWriteBytes), '186,173,240,13,19,55,66,153',
      'WRITE_SECRET_TEXT'
    );

    device.emitCharacteristicChange(notifyBytes);
    assert.deepEqual(notifications, [notifyBytes], '通知路径应正常投递');
    assert.equal(await withTimeout(transport.write(writeBytes), 200, '写入路径'), true);
    assert.deepEqual(device.writeCalls[0].bytes, writeBytes);
    device.writeHandler = () => Promise.reject(new BusinessError(2900099, 'WRITE_SECRET_TEXT'));
    assert.equal(await withTimeout(transport.write(failedWriteBytes), 200, '写入失败'), false);

    assert.equal(await transport.connect('PRIVATE_NOT_ADDRESS'), ConnectFailure.LINK_FAILED);
    assert.ok(logs.length > 0, '真实 BleLog 应捕获到日志');
    assert.ok(logs.some((entry) => entry.args.includes('HappyRunBle')), '日志应走真实 BleLog 标签');
    assertLogsExclude(secrets);
  }

  const tests = [
    ['BLEDeviceFind 精确解绑与重复停止', testPreciseScanUnbindAndRepeatedStop],
    ['旧扫描回调不能串到新扫描', testStaleScanCallbackCannotCrossRounds],
    ['API23 仅普通扫描与扩展失败回退', testApi23LegacyAndExtendedFallback],
    ['扫描注册/启动异常分类清理与传播', testScanNativeErrorsPropagateOrReturnFalse],
    ['等待连接时主动断开能结算', testWaitingConnectDisconnectSettles],
    ['旧通知/旧断开不影响新会话', testStaleGattCallbacksDoNotAffectNewSession],
    ['意外断开清理', testUnexpectedDisconnectCleanup],
    ['启动写被拒绝不会发第二次', testRejectedStartWriteIsNotSentTwice],
    ['GATT 启动与通知订阅异常清理', testGattStartupAndNotifyErrorsCleanup],
    ['日志不泄漏标识、报文与异常文本', testLogsNeverLeakIdentifiersPacketsOrErrors]
  ];

  let failures = 0;
  let watchdog = null;
  (async () => {
    watchdog = setTimeout(() => {
      console.error('BLE 传输回归未在限定时间内结算');
      compiled.cleanup();
      process.exit(1);
    }, 20000);
    console.log('真实源码根目录:', ROOT);
    for (const [name, test] of tests) {
      const startedAt = Date.now();
      resetEnvironment();
      try {
        await test();
        console.log(`PASS ${name} (${Date.now() - startedAt}ms)`);
      } catch (error) {
        failures += 1;
        console.error(`FAIL ${name} (${Date.now() - startedAt}ms)`);
        console.error(error && error.stack ? error.stack : error);
        if (logs.length > 0) {
          console.error('最后日志:', logs.slice(-8).map((entry) => entry.args.join(' ')));
        }
      }
    }
    clearTimeout(watchdog);
    Module._load = originalLoad;
    compiled.cleanup();
    if (failures > 0) {
      console.error(`${failures} 个用例失败`);
      process.exit(1);
    }
    console.log(`全部 ${tests.length} 个用例通过`);
  })().catch((error) => {
    if (watchdog !== null) clearTimeout(watchdog);
    Module._load = originalLoad;
    compiled.cleanup();
    console.error(error && error.stack ? error.stack : error);
    process.exit(1);
  });
}

main();
