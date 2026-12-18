// Node 20+，独立执行 node tests/library/store.cjs；TSC 可指定本地 tsc 路径。
'use strict';
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const { createRequire } = require('node:module');
const os = require('node:os');
const path = require('node:path');
const { test, after } = require('node:test');
const { TextEncoder: NodeTextEncoder, TextDecoder: NodeTextDecoder } = require('node:util');

const root = path.resolve(__dirname, '../../entry/src/main/ets');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-library-'));
const load = createRequire(path.join(dir, 'run.cjs'));

function prepare() {
  const files = [];
  function copy(source) {
    const target = source.replace(/\.ets$/, '.ts');
    const targetPath = path.join(dir, target);
    fs.mkdirSync(path.dirname(targetPath), { recursive: true });
    // 仅跳过临时副本的 ArkTS 平台类型检查，兼容 DevEco 自带的 TS 4.9。
    fs.writeFileSync(targetPath,
      '// @ts-nocheck\n' + fs.readFileSync(path.join(root, source), 'utf8'));
    files.push(target);
  }

  copy('services/library-store.ts');
  copy('services/storage.ts');
  for (const name of fs.readdirSync(path.join(root, 'domain'))) {
    if (name.endsWith('.ts')) {
      copy(`domain/${name}`);
    }
  }

  function stub(name, body) {
    const folder = path.join(dir, 'node_modules', name);
    fs.mkdirSync(folder, { recursive: true });
    fs.writeFileSync(path.join(folder, 'package.json'),
      JSON.stringify({ name, main: 'index.js' }));
    fs.writeFileSync(path.join(folder, 'index.js'), body);
  }
  stub('@kit.ArkData', 'module.exports = globalThis.__happyrunMocks.arkData;\n');
  stub('@kit.CoreFileKit', 'module.exports = globalThis.__happyrunMocks.coreFileKit;\n');
  stub('@kit.ArkTS', 'module.exports = globalThis.__happyrunMocks.arkTS;\n');
  stub('@kit.AbilityKit', 'module.exports = globalThis.__happyrunMocks.abilityKit;\n');

  const compiler = process.env.TSC || 'tsc';
  const args = compiler === 'npx' ? ['--yes', '--package=typescript@5', 'tsc'] : [];
  execFileSync(compiler,
    [...args, '--target', 'es2020', '--module', 'commonjs', '--skipLibCheck', ...files],
    { cwd: dir, stdio: 'inherit' });
}

function failure(message, code) {
  const error = new Error(message);
  if (code !== undefined) {
    error.code = code;
  }
  return error;
}

let active = null;
function current() {
  if (active === null) {
    throw new Error('mock state is not active');
  }
  return active;
}

function prefsTable(state, name) {
  if (!state.prefs.has(name)) {
    state.prefs.set(name, new Map());
  }
  return state.prefs.get(name);
}

function preferencesFor(state, name) {
  function readFault(operation) {
    if (state.faults.prefs === 'read' || state.faults.prefs === operation) {
      throw failure(`injected preferences ${operation} failure`, 15500000);
    }
  }
  return {
    async has(key) {
      state.ops.prefsRead.push([name, 'has', key]);
      readFault('has');
      return prefsTable(state, name).has(key);
    },
    async get(key, defValue) {
      state.ops.prefsRead.push([name, 'get', key]);
      readFault('get');
      const table = prefsTable(state, name);
      return table.has(key) ? table.get(key) : defValue;
    },
    async put(key, value) {
      state.ops.prefsWrite.push([name, 'put', key]);
      prefsTable(state, name).set(key, value);
    },
    async delete(key) {
      state.ops.prefsWrite.push([name, 'delete', key]);
      prefsTable(state, name).delete(key);
    },
    async clear() {
      state.ops.prefsWrite.push([name, 'clear']);
      prefsTable(state, name).clear();
    },
    async flush() {
      if (state.faults.prefsFlush) {
        throw failure('injected preferences flush failure', 15500000);
      }
    },
    hasSync(key) {
      state.ops.prefsRead.push([name, 'has', key]);
      readFault('has');
      return prefsTable(state, name).has(key);
    },
    getSync(key, defValue) {
      state.ops.prefsRead.push([name, 'get', key]);
      readFault('get');
      const table = prefsTable(state, name);
      return table.has(key) ? table.get(key) : defValue;
    },
    putSync(key, value) {
      state.ops.prefsWrite.push([name, 'put', key]);
      prefsTable(state, name).set(key, value);
    },
    deleteSync(key) {
      state.ops.prefsWrite.push([name, 'delete', key]);
      prefsTable(state, name).delete(key);
    },
    clearSync() {
      state.ops.prefsWrite.push([name, 'clear']);
      prefsTable(state, name).clear();
    },
    flushSync() {
      if (state.faults.prefsFlush) {
        throw failure('injected preferences flush failure', 15500000);
      }
    }
  };
}

function prefsName(nameOrOptions) {
  return typeof nameOrOptions === 'string' ? nameOrOptions : nameOrOptions.name;
}

const preferences = {
  async getPreferences(context, nameOrOptions) {
    const state = current();
    const name = prefsName(nameOrOptions);
    state.ops.getPreferences.push(name);
    if (state.faults.prefs === 'open') {
      throw failure('injected preferences open failure', 15500000);
    }
    return preferencesFor(state, name);
  },
  getPreferencesSync(context, nameOrOptions) {
    const state = current();
    const name = prefsName(nameOrOptions);
    state.ops.getPreferences.push(name);
    if (state.faults.prefs === 'open') {
      throw failure('injected preferences open failure', 15500000);
    }
    return preferencesFor(state, name);
  },
  async deletePreferences(context, nameOrOptions) {
    current().prefs.delete(prefsName(nameOrOptions));
  },
  async removePreferencesFromCache() {
  },
  removePreferencesFromCacheSync() {
  }
};

const OpenMode = {
  READ_ONLY: 0,
  WRITE_ONLY: 1,
  READ_WRITE: 2,
  CREATE: 0o100,
  TRUNC: 0o1000,
  APPEND: 0o2000
};

function openFile(pathname, mode) {
  const flags = mode || 0;
  let nativeFlags = fs.constants.O_RDONLY;
  if (flags & OpenMode.READ_WRITE) {
    nativeFlags = fs.constants.O_RDWR;
  } else if (flags & OpenMode.WRITE_ONLY) {
    nativeFlags = fs.constants.O_WRONLY;
  }
  if (flags & OpenMode.CREATE) {
    nativeFlags |= fs.constants.O_CREAT;
  }
  if (flags & OpenMode.TRUNC) {
    nativeFlags |= fs.constants.O_TRUNC;
  }
  if (flags & OpenMode.APPEND) {
    nativeFlags |= fs.constants.O_APPEND;
  }
  const fd = fs.openSync(pathname, nativeFlags, 0o600);
  return {
    fd,
    path: pathname,
    name: path.basename(pathname),
    getParent() {
      return path.dirname(pathname);
    }
  };
}

function asBuffer(buffer) {
  if (typeof buffer === 'string') {
    return Buffer.from(buffer, 'utf8');
  }
  if (buffer instanceof ArrayBuffer) {
    return Buffer.from(new Uint8Array(buffer));
  }
  if (ArrayBuffer.isView(buffer)) {
    return Buffer.from(buffer.buffer, buffer.byteOffset, buffer.byteLength);
  }
  throw failure('unsupported buffer type', 13900020);
}

function readBytes(fd, buffer, options) {
  const state = current();
  state.ops.read += 1;
  if (state.faults.fileRead) {
    throw failure('injected file read failure', 13900005);
  }
  const target = buffer instanceof ArrayBuffer
    ? new Uint8Array(buffer)
    : new Uint8Array(buffer.buffer, buffer.byteOffset, buffer.byteLength);
  const length = options && typeof options.length === 'number'
    ? Math.min(options.length, target.byteLength)
    : target.byteLength;
  return fs.readSync(fd, target, 0, length, null);
}

function writeBytes(fd, buffer, options) {
  const state = current();
  state.ops.write += 1;
  let data = asBuffer(buffer);
  if (options && typeof options.length === 'number') {
    data = data.subarray(0, options.length);
  }
  if (state.faults.shortWrite) {
    if (state.shortWriteDone) {
      throw failure('injected short write', 13900005);
    }
    state.shortWriteDone = true;
    if (data.length <= 1) {
      return 0;
    }
    const partial = Math.max(1, Math.floor(data.length / 2));
    return fs.writeSync(fd, data.subarray(0, partial));
  }
  return fs.writeSync(fd, data);
}

function closeFile(file) {
  const state = current();
  state.ops.close += 1;
  fs.closeSync(typeof file === 'object' && file !== null ? file.fd : file);
}

function statObject(stat) {
  return {
    size: stat.size,
    mtime: Math.floor(stat.mtimeMs / 1000),
    isFile() {
      return stat.isFile();
    },
    isDirectory() {
      return stat.isDirectory();
    }
  };
}

const fileIo = {
  OpenMode,
  async open(pathname, mode) {
    return openFile(pathname, mode);
  },
  openSync(pathname, mode) {
    return openFile(pathname, mode);
  },
  async close(file) {
    closeFile(file);
  },
  closeSync(file) {
    closeFile(file);
  },
  async read(fd, buffer, options) {
    return readBytes(fd, buffer, options);
  },
  readSync(fd, buffer, options) {
    return readBytes(fd, buffer, options);
  },
  async write(fd, buffer, options) {
    return writeBytes(fd, buffer, options);
  },
  writeSync(fd, buffer, options) {
    return writeBytes(fd, buffer, options);
  },
  async fsync(fd) {
    const state = current();
    state.ops.fsync += 1;
    if (state.faults.fsync) {
      throw failure('injected fsync failure', 13900005);
    }
    fs.fsyncSync(fd);
  },
  fsyncSync(fd) {
    const state = current();
    state.ops.fsync += 1;
    if (state.faults.fsync) {
      throw failure('injected fsync failure', 13900005);
    }
    fs.fsyncSync(fd);
  },
  async rename(oldPath, newPath) {
    const state = current();
    state.ops.rename += 1;
    if (state.faults.rename) {
      throw failure('injected rename failure', 13900005);
    }
    fs.renameSync(oldPath, newPath);
  },
  renameSync(oldPath, newPath) {
    const state = current();
    state.ops.rename += 1;
    if (state.faults.rename) {
      throw failure('injected rename failure', 13900005);
    }
    fs.renameSync(oldPath, newPath);
  },
  async unlink(pathname) {
    const state = current();
    state.ops.unlink += 1;
    fs.unlinkSync(pathname);
  },
  unlinkSync(pathname) {
    const state = current();
    state.ops.unlink += 1;
    fs.unlinkSync(pathname);
  },
  async access(pathname) {
    const state = current();
    state.ops.access += 1;
    return fs.existsSync(pathname);
  },
  accessSync(pathname) {
    const state = current();
    state.ops.access += 1;
    return fs.existsSync(pathname);
  },
  async stat(pathname) {
    return statObject(fs.statSync(pathname));
  },
  statSync(pathname) {
    return statObject(fs.statSync(pathname));
  },
  async readText(pathname) {
    return fs.readFileSync(pathname, 'utf8');
  },
  readTextSync(pathname) {
    return fs.readFileSync(pathname, 'utf8');
  }
};

const util = {
  TextEncoder: {
    create(encoding) {
      const name = String(encoding || 'utf-8').toLowerCase();
      if (name !== 'utf-8' && name !== 'utf8') {
        throw failure('unsupported text encoding', 401);
      }
      const encoder = new NodeTextEncoder();
      return {
        encodeInto(text) {
          return encoder.encode(String(text));
        }
      };
    }
  },
  TextDecoder: {
    create(encoding, options) {
      const name = String(encoding || 'utf-8').toLowerCase();
      if (name !== 'utf-8' && name !== 'utf8') {
        throw failure('unsupported text encoding', 401);
      }
      const decoder = new NodeTextDecoder('utf-8', {
        fatal: !!(options && options.fatal),
        ignoreBOM: !!(options && options.ignoreBOM)
      });
      return {
        decodeToString(bytes) {
          return decoder.decode(bytes);
        }
      };
    }
  }
};

const mocks = {
  arkData: { preferences },
  coreFileKit: { fileIo },
  arkTS: { util },
  abilityKit: { common: {} }
};
globalThis.__happyrunMocks = mocks;

const cleanup = () => {
  fs.rmSync(dir, { recursive: true, force: true });
  delete globalThis.__happyrunMocks;
};
try {
  prepare();
} catch (error) {
  cleanup();
  throw error;
}
after(cleanup);

function fixture(t) {
  const filesDir = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-library-data-'));
  const state = {
    filesDir,
    prefs: new Map(),
    faults: {
      prefs: null,
      prefsFlush: false,
      fileRead: false,
      shortWrite: false,
      fsync: false,
      rename: false
    },
    shortWriteDone: false,
    ops: {
      getPreferences: [],
      prefsRead: [],
      prefsWrite: [],
      read: 0,
      write: 0,
      fsync: 0,
      rename: 0,
      close: 0,
      unlink: 0,
      access: 0
    }
  };
  active = state;
  t.after(() => {
    fs.rmSync(filesDir, { recursive: true, force: true });
    if (active === state) {
      active = null;
    }
  });

  function restart() {
    const compiledRoot = fs.realpathSync(dir) + path.sep;
    for (const key of Object.keys(require.cache)) {
      if (key.startsWith(compiledRoot)) {
        delete require.cache[key];
      }
    }
    const storage = load('./services/storage').StorageService;
    storage.init({ filesDir });
    const library = load('./services/library-store');
    return {
      LibraryStore: library.LibraryStore,
      LibrarySnapshot: library.LibrarySnapshot,
      StorageService: storage
    };
  }

  function seed(beans, logs) {
    const table = new Map();
    if (beans !== undefined) {
      table.set('beans.list', beans);
    }
    if (logs !== undefined) {
      table.set('logs.list', logs);
    }
    if (table.size > 0) {
      state.prefs.set('happyrun_beans', table);
    }
  }

  return {
    state,
    restart,
    seed,
    setFaults(next) {
      Object.assign(state.faults, next);
    },
    resetShortWrite() {
      state.shortWriteDone = false;
    },
    legacy(key) {
      const table = state.prefs.get('happyrun_beans');
      return table === undefined ? undefined : table.get(key);
    },
    formalPath() {
      return path.join(filesDir, 'library-v1.json');
    },
    tempPath() {
      return path.join(filesDir, 'library-v1.json.tmp');
    }
  };
}

test('首次加载与迁移：无正式文件时读旧库且不删除旧库', async t => {
  const fx = fixture(t);
  fx.seed('["beans","中文"]', '["logs","🙂"]');
  const { LibraryStore, LibrarySnapshot } = fx.restart();
  const snapshot = new LibrarySnapshot('a', 'b');
  assert.deepEqual([snapshot.beans, snapshot.logs], ['a', 'b']);
  const loaded = await LibraryStore.load();
  assert.ok(loaded instanceof LibrarySnapshot);
  assert.deepEqual([loaded.beans, loaded.logs], ['["beans","中文"]', '["logs","🙂"]']);
  assert.equal(fx.legacy('beans.list'), '["beans","中文"]');
  assert.equal(fx.legacy('logs.list'), '["logs","🙂"]');
  assert.equal(fs.existsSync(fx.formalPath()), false);
  assert.deepEqual(fx.state.ops.getPreferences, ['happyrun_beans']);
});

test('首次加载：旧库缺键返回空字符串快照', async t => {
  const fx = fixture(t);
  fx.seed('only-beans', undefined);
  const { LibraryStore } = fx.restart();
  const loaded = await LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], ['only-beans', '']);
  assert.equal(fx.legacy('beans.list'), 'only-beans');
  assert.equal(fx.legacy('logs.list'), undefined);
});

test('旧库读错：load 抛错且不写正式文件、不改旧库', async t => {
  for (const mode of ['open', 'has', 'get', 'type']) {
    const fx = fixture(t);
    const legacyBeans = mode === 'type' ? 42 : 'legacy-beans';
    fx.seed(legacyBeans, 'legacy-logs');
    if (mode !== 'type') {
      fx.setFaults({ prefs: mode });
    }
    const mod = fx.restart();
    await assert.rejects(async () => {
      await mod.LibraryStore.load();
    });
    assert.equal(fs.existsSync(fx.formalPath()), false, mode);
    assert.equal(fx.legacy('beans.list'), legacyBeans, mode);
    assert.equal(fx.legacy('logs.list'), 'legacy-logs', mode);
    if (mode !== 'type') {
      fx.setFaults({ prefs: null });
      const recovered = await fx.restart().LibraryStore.load();
      assert.equal(recovered.beans, 'legacy-beans', mode);
      assert.equal(recovered.logs, 'legacy-logs', mode);
    }
  }
});

test('新文件损坏不回退：抛错且不读旧库、不改正式文件', async t => {
  const samples = [
    ['invalid-json', Buffer.from('{"version":1,"beans":"x"', 'utf8')],
    ['missing-logs', Buffer.from(JSON.stringify({ version: 1, beans: 'b' }), 'utf8')],
    ['extra-field', Buffer.from(JSON.stringify({ version: 1, beans: 'b', logs: 'l', extra: true }), 'utf8')],
    ['bad-version', Buffer.from(JSON.stringify({ version: 2, beans: 'b', logs: 'l' }), 'utf8')],
    ['invalid-utf8', Buffer.from([0xff, 0xfe, 0xfd])]
  ];
  for (const [name, bytes] of samples) {
    const fx = fixture(t);
    fx.seed('legacy-beans', 'legacy-logs');
    fs.writeFileSync(fx.formalPath(), bytes);
    const mod = fx.restart();
    await assert.rejects(async () => {
      await mod.LibraryStore.load();
    });
    assert.deepEqual(fs.readFileSync(fx.formalPath()), bytes, name);
    assert.equal(fx.legacy('beans.list'), 'legacy-beans', name);
    assert.equal(fx.legacy('logs.list'), 'legacy-logs', name);
    assert.deepEqual(fx.state.ops.getPreferences, [], name);
    assert.deepEqual(fx.state.ops.prefsRead, [], name);
  }
});

test('新文件读取异常：load 抛错且不回退旧库或破坏文件', async t => {
  const fx = fixture(t);
  fx.seed('legacy-beans', 'legacy-logs');
  let mod = fx.restart();
  await mod.LibraryStore.save(new mod.LibrarySnapshot('file-beans', 'file-logs'));
  const before = fs.readFileSync(fx.formalPath());
  const beforeRead = fx.state.ops.read;
  fx.setFaults({ fileRead: true });
  fx.state.ops.getPreferences.length = 0;
  fx.state.ops.prefsRead.length = 0;
  mod = fx.restart();
  await assert.rejects(async () => {
    await mod.LibraryStore.load();
  });
  assert.ok(fx.state.ops.read > beforeRead);
  assert.deepEqual(fs.readFileSync(fx.formalPath()), before);
  assert.deepEqual(fx.state.ops.getPreferences, []);
  assert.deepEqual(fx.state.ops.prefsRead, []);
  fx.setFaults({ fileRead: false });
  mod = fx.restart();
  const loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], ['file-beans', 'file-logs']);
});

test('不完整临时文件不影响恢复：正式文件旧值可读，缺失时仍迁移旧库', async t => {
  const fx1 = fixture(t);
  fx1.seed('legacy-b', 'legacy-l');
  let mod = fx1.restart();
  await mod.LibraryStore.save(new mod.LibrarySnapshot('base-b', 'base-l'));
  assert.equal(fs.existsSync(fx1.formalPath()), true);
  fs.writeFileSync(fx1.tempPath(), '{"version":1,"beans":"partial');
  mod = fx1.restart();
  let loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], ['base-b', 'base-l']);
  assert.deepEqual(JSON.parse(fs.readFileSync(fx1.formalPath(), 'utf8')),
    { version: 1, beans: 'base-b', logs: 'base-l' });
  mod = fx1.restart();
  await mod.LibraryStore.save(new mod.LibrarySnapshot('next-b', 'next-l'));
  assert.equal(fs.existsSync(fx1.tempPath()), false);
  mod = fx1.restart();
  loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], ['next-b', 'next-l']);
  assert.equal(fx1.legacy('beans.list'), 'legacy-b');

  const fx2 = fixture(t);
  fx2.seed('legacy2-b', 'legacy2-l');
  fs.writeFileSync(fx2.tempPath(), '{"version":1');
  mod = fx2.restart();
  loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], ['legacy2-b', 'legacy2-l']);
  assert.equal(fs.existsSync(fx2.formalPath()), false);
  assert.equal(fx2.legacy('beans.list'), 'legacy2-b');
  assert.equal(fx2.legacy('logs.list'), 'legacy2-l');
  await mod.LibraryStore.save(new mod.LibrarySnapshot('saved2-b', 'saved2-l'));
  mod = fx2.restart();
  loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], ['saved2-b', 'saved2-l']);
  assert.equal(fx2.legacy('logs.list'), 'legacy2-l');
});

test('提交失败旧值可读：短写、fsync、rename 异常均抛错且不改正式文件', async t => {
  const fx = fixture(t);
  fx.seed('legacy-b', 'legacy-l');
  let mod = fx.restart();
  await mod.LibraryStore.save(new mod.LibrarySnapshot('old-b', 'old-l'));
  for (const fault of ['shortWrite', 'fsync', 'rename']) {
    const before = {
      write: fx.state.ops.write,
      fsync: fx.state.ops.fsync,
      rename: fx.state.ops.rename
    };
    fx.resetShortWrite();
    fx.setFaults({ shortWrite: false, fsync: false, rename: false });
    fx.setFaults({ [fault]: true });
    const next = new mod.LibrarySnapshot(`failed-${fault}-b`, `failed-${fault}-l`);
    await assert.rejects(async () => {
      await mod.LibraryStore.save(next);
    });
    if (fault === 'shortWrite') {
      assert.ok(fx.state.ops.write > before.write);
    } else if (fault === 'fsync') {
      assert.ok(fx.state.ops.fsync > before.fsync);
    } else {
      assert.ok(fx.state.ops.rename > before.rename);
    }
    fx.setFaults({ shortWrite: false, fsync: false, rename: false });
    mod = fx.restart();
    const loaded = await mod.LibraryStore.load();
    assert.deepEqual([loaded.beans, loaded.logs], ['old-b', 'old-l'], fault);
    const onDisk = JSON.parse(fs.readFileSync(fx.formalPath(), 'utf8'));
    assert.deepEqual([onDisk.version, onDisk.beans, onDisk.logs],
      [1, 'old-b', 'old-l'], fault);
    assert.equal(fx.legacy('beans.list'), 'legacy-b', fault);
    assert.equal(fx.legacy('logs.list'), 'legacy-l', fault);
  }

  const fresh = fixture(t);
  fresh.seed('legacy-only-b', 'legacy-only-l');
  fresh.setFaults({ rename: true });
  mod = fresh.restart();
  await assert.rejects(async () => {
    await mod.LibraryStore.save(new mod.LibrarySnapshot('first-b', 'first-l'));
  });
  assert.equal(fs.existsSync(fresh.formalPath()), false);
  fresh.setFaults({ rename: false });
  mod = fresh.restart();
  const fallback = await mod.LibraryStore.load();
  assert.deepEqual([fallback.beans, fallback.logs], ['legacy-only-b', 'legacy-only-l']);
});

test('正常切换：保存后重启只读正式文件，旧库不删且不再参与', async t => {
  const fx = fixture(t);
  const legacyBeans = 'legacy-beans';
  const legacyLogs = 'legacy-logs';
  fx.seed(legacyBeans, legacyLogs);
  let mod = fx.restart();
  let loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], [legacyBeans, legacyLogs]);

  const largeBeans = '豆'.repeat(3000) + '🙂';
  const largeLogs = '记录'.repeat(4000) + '☕';
  await mod.LibraryStore.save(new mod.LibrarySnapshot(largeBeans, largeLogs));
  assert.equal(fs.existsSync(fx.formalPath()), true);
  const disk = JSON.parse(fs.readFileSync(fx.formalPath(), 'utf8'));
  assert.deepEqual(disk, { version: 1, beans: largeBeans, logs: largeLogs });
  assert.equal(fx.legacy('beans.list'), legacyBeans);
  assert.equal(fx.legacy('logs.list'), legacyLogs);

  fx.seed('changed-legacy-b', 'changed-legacy-l');
  fx.state.ops.getPreferences.length = 0;
  fx.state.ops.prefsRead.length = 0;
  fx.setFaults({ prefs: 'open' });
  mod = fx.restart();
  loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], [largeBeans, largeLogs]);
  assert.deepEqual(fx.state.ops.getPreferences, []);
  assert.deepEqual(fx.state.ops.prefsRead, []);
  fx.setFaults({ prefs: null });

  await mod.LibraryStore.save(new mod.LibrarySnapshot('switch-b', 'switch-l'));
  mod = fx.restart();
  loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], ['switch-b', 'switch-l']);
  assert.equal(fx.legacy('beans.list'), 'changed-legacy-b');
  assert.equal(fx.legacy('logs.list'), 'changed-legacy-l');
});

test('清除设置只清设置库：旧库与已迁移正式文件逐字节保留，重启后仍可读', async t => {
  const fx = fixture(t);
  fx.seed('legacy-beans', 'legacy-logs');
  fx.state.prefs.set('happyrun_settings', new Map([
    ['params.presetTempF', 180],
    ['device.lastId', 'A']
  ]));
  let mod = fx.restart();
  await mod.LibraryStore.save(new mod.LibrarySnapshot('file-beans', 'file-logs'));
  const formalBefore = fs.readFileSync(fx.formalPath());
  const legacyBefore = Array.from(fx.state.prefs.get('happyrun_beans').entries());

  await mod.StorageService.clearAll();
  assert.equal(fx.state.prefs.get('happyrun_settings').size, 0);
  assert.deepEqual(Array.from(fx.state.prefs.get('happyrun_beans').entries()), legacyBefore);
  assert.deepEqual(fs.readFileSync(fx.formalPath()), formalBefore);

  mod = fx.restart();
  const loaded = await mod.LibraryStore.load();
  assert.deepEqual([loaded.beans, loaded.logs], ['file-beans', 'file-logs']);
  assert.equal(await mod.StorageService.loadBeans(), 'legacy-beans');
  assert.equal(await mod.StorageService.loadCoffeeLogs(), 'legacy-logs');
  assert.equal(await mod.StorageService.loadParams(), null);
});
