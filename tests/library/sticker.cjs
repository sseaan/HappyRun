'use strict';
// Node 20+：转译真实 sticker-image 及新增工具，仅模拟实际用到的 Kit 与任务池接口。
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs'), Module = require('node:module');
const os = require('node:os'), path = require('node:path');
const { test, after } = require('node:test');
const REPO = process.env.REPO || path.resolve(__dirname, '../..');
const ETS = path.join(REPO, 'entry/src/main/ets');
const BUILD = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-sticker-'));
const SRC = path.join(BUILD, 'src'), DIST = path.join(BUILD, 'dist');
function prepare() {
  const q = [path.join(ETS, 'services/sticker-image.ts')], seen = new Set(), files = [];
  while (q.length) {
    const f = q.shift();
    if (seen.has(f)) continue;
    seen.add(f);
    if (!fs.existsSync(f)) throw new Error(`missing ${f}`);
    const rel = path.relative(ETS, f);
    if (rel.startsWith('..')) throw new Error(`outside ${f}`);
    if (/^services\/storage\.(ts|ets)$/.test(rel)) continue;
    const text = fs.readFileSync(f, 'utf8'), out = path.join(SRC, rel.replace(/\.ets$/, '.ts'));
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.writeFileSync(out, '// @ts-nocheck\n' + text
      .replace(/^\s*@(?:Concurrent|Sendable)(?:\s*\([^)]*\))?\s*$/gm, '')
      .replace(/@(?:Concurrent|Sendable)\b\s*/g, '')
      .replace(/(from\s+['"])(\.[^'"]*)\.(?:ets|ts)(['"])/g, '$1$2$3'));
    files.push(out);
    for (const m of text.matchAll(/(?:from\s+|import\s+|require\s*\(\s*)['"]([^'"]+)['"]/g)) {
      const spec = m[1];
      if (!spec.startsWith('.') || /(^|\/)storage(?:\.(?:ts|ets))?$/.test(spec)) continue;
      const base = path.resolve(path.dirname(f), spec.replace(/\.(?:ets|ts)$/, ''));
      const hit = [`${base}.ts`, `${base}.ets`, path.join(base, 'index.ts')].find((c) => fs.existsSync(c));
      if (!hit) throw new Error(`missing import ${spec}`);
      q.push(hit);
    }
  }
  fs.mkdirSync(DIST, { recursive: true });
  const tsc = process.env.TSC || 'tsc', pre = tsc === 'npx' ? ['--yes', '--package=typescript@5', 'tsc'] : [];
  execFileSync(tsc, [...pre, '--target', 'es2020', '--module', 'commonjs', '--skipLibCheck',
    '--rootDir', SRC, '--outDir', DIST, ...files], { cwd: BUILD, stdio: 'inherit' });
}
try { prepare(); } catch (error) { fs.rmSync(BUILD, { recursive: true, force: true }); throw error; }
let state;
function reset() {
  if (state) for (const fd of state.openFiles.keys()) { try { fs.closeSync(fd); } catch (error) { } }
  state = {
    filesDir: '', context: true, canIUse: true, openFiles: new Map(), pickQueue: [],
    failCopy: false, failRename: false, failDecode: false, failPack: false, failTaskpool: false,
    ops: { copyAsync: 0, copySync: 0 }, decodeOptions: [], imageSources: [], pixelMaps: [], packers: [], packCalls: [],
    segInits: 0, segReleases: 0, segActive: 0, segActiveMax: 0, segInputs: [], segDelay: 0, segFailTag: '',
    segAliases: false, segForeground: null, transferLists: [], pmInfoCalls: 0, taskpoolCalls: []
  };
  return state;
}
reset();
const real = (p) => typeof p === 'string' && p.startsWith('file://') ? p.slice(7) : p;
const fdOf = (v) => typeof v === 'number' ? v : (v && typeof v.fd === 'number' ? v.fd : null);
const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const OpenMode = { READ_ONLY: 0, WRITE_ONLY: 1, READ_WRITE: 2, CREATE: 64, TRUNC: 512 };
function openFile(p, mode) {
  const rp = real(p), write = ((mode || 0) & (1 | 2 | 64 | 512)) !== 0;
  const flags = write ? ((mode & 64) && (mode & 512) ? 'w+' : (mode & 64) ? 'a+' : 'r+') : 'r';
  const fd = fs.openSync(rp, flags), file = { fd, path: rp, name: path.basename(rp) };
  state.openFiles.set(fd, file); return file;
}
function closeFile(file) {
  const fd = fdOf(file);
  if (!state.openFiles.has(fd)) throw new Error('injected EBADF');
  state.openFiles.delete(fd);
  fs.closeSync(fd);
}
function writeDst(dest, data) {
  const fd = fdOf(dest);
  if (fd === null) fs.writeFileSync(real(dest), data);
  else { fs.ftruncateSync(fd, 0); fs.writeSync(fd, data, 0, data.length, 0); }
}
function copyImpl(src, dest, isAsync) {
  if (isAsync) state.ops.copyAsync += 1; else state.ops.copySync += 1;
  if (state.failCopy) { writeDst(dest, Buffer.from('PARTIAL')); throw new Error('copy fail'); }
  const sfd = fdOf(src); writeDst(dest, sfd === null ? fs.readFileSync(real(src)) : fs.readFileSync(sfd));
}
const fileIo = {
  OpenMode,
  openSync(p, mode) { return openFile(p, mode); }, async open(p, mode) { return openFile(p, mode); },
  closeSync(file) { closeFile(file); }, async close(file) { closeFile(file); },
  copyFileSync(src, dest) { copyImpl(src, dest, false); }, async copyFile(src, dest) { copyImpl(src, dest, true); },
  renameSync(a, b) { if (state.failRename) throw new Error('rename fail'); fs.renameSync(real(a), real(b)); }, async rename(a, b) { fileIo.renameSync(a, b); },
  unlinkSync(p) { fs.unlinkSync(real(p)); }, async unlink(p) { fs.unlinkSync(real(p)); },
  accessSync(p) { return fs.existsSync(real(p)); }, async access(p) { return fs.existsSync(real(p)); }
};
const photoAccessHelper = {
  PhotoViewMIMETypes: { IMAGE_TYPE: 1 },
  PhotoSelectOptions: class { constructor() { this.MIMEType = null; this.maxSelectNumber = 1; } },
  PhotoViewPicker: class { async select(options) { return { photoUris: state.pickQueue.length ? state.pickQueue.shift() : [] }; } }
};
function parseMeta(file) {
  const text = fs.readFileSync(file, 'utf8');
  if (text.includes('METAERR')) return { error: true };
  const m = /META:([^;\n]+)/.exec(text), num = (s) => s === 'NaN' ? NaN : s === 'Infinity' ? Infinity : s === undefined || s === '' ? undefined : Number(s);
  if (!m) return { width: 2, height: 2, tag: '' };
  const parts = m[1].split('x');
  return { width: num(parts[0]), height: num(parts[1]),
    tag: (/;TAG=([A-Za-z0-9_-]+)/.exec(text) || [])[1] || '', fail: /;FAILSEG\b/.test(text) };
}
function metaInfo(meta) {
  if (meta.error) throw new Error('metadata');
  return { size: { width: meta.width, height: meta.height }, pixelFormat: 3, alphaType: 1,
    stride: Number.isFinite(meta.width) && meta.width > 0 ? meta.width * 4 : 0 };
}
function makePM(label, opts) {
  const o = opts || {}, size = o.size || { width: 2, height: 2 };
  let data = null;
  if (o.data) { const src = o.data instanceof ArrayBuffer ? new Uint8Array(o.data) : new Uint8Array(o.data.buffer, o.data.byteOffset, o.data.byteLength); data = new Uint8Array(src); }
  const pm = {
    label, width: size.width, height: size.height, tag: o.tag || '', meta: o.meta || null,
    pixelFormat: o.format === undefined ? 3 : o.format, alphaType: o.alpha === undefined ? 1 : o.alpha,
    stride: size.width * 4, data, releaseCount: 0,
    async release() { this.releaseCount += 1; },
    async getImageInfo() { state.pmInfoCalls += 1; return { size: { width: this.width, height: this.height }, stride: this.stride,
      pixelFormat: this.pixelFormat, alphaType: this.alphaType }; },
    async scale(x, y) { this.width = Math.max(1, Math.round(this.width * x)); this.height = Math.max(1, Math.round(this.height * y)); this.stride = this.width * 4; },
    getPixelBytesNumber() { return this.stride * this.height; },
    async readPixelsToBuffer(buffer) {
      const target = new Uint8Array(buffer);
      if (this.data) target.set(this.data.subarray(0, Math.min(target.length, this.data.length))); else target.fill(0);
    }
  };
  state.pixelMaps.push(pm);
  return pm;
}
function createImageSource(fd) {
  if (!state.openFiles.has(fd)) throw new Error('createImageSource needs open fd');
  const meta = parseMeta(state.openFiles.get(fd).path);
  const source = {
    releaseCount: 0,
    async getImageInfo() { return metaInfo(meta); },
    async createPixelMap(options) {
      const rec = {};
      if (options && options.desiredSize) rec.desiredSize = { width: options.desiredSize.width, height: options.desiredSize.height };
      if (options && options.desiredPixelFormat !== undefined) rec.desiredPixelFormat = options.desiredPixelFormat;
      state.decodeOptions.push(rec);
      if (state.failDecode) throw new Error('decode fail');
      const info = metaInfo(meta), size = options && options.desiredSize ? options.desiredSize : info.size;
      if (!(Number.isFinite(size.width) && size.width > 0 && Number.isFinite(size.height) && size.height > 0)) throw new Error('invalid size');
      return makePM(`decoded${meta.tag ? '-' + meta.tag : ''}`, { size: { width: size.width, height: size.height }, tag: meta.tag, meta,
        format: options && options.desiredPixelFormat !== undefined ? options.desiredPixelFormat : 3 });
    },
    async release() { this.releaseCount += 1; }
  };
  state.imageSources.push(source);
  return source;
}
const image = {
  PixelMapFormat: { RGBA_8888: 3, BGRA_8888: 4 }, AlphaType: { OPAQUE: 0, UNPREMUL: 1, PREMUL: 2 },
  AntiAliasingLevel: { HIGH: 2 }, createImageSource,
  async createPixelMap(buffer, options) {
    const fmt = options.pixelFormat !== undefined ? options.pixelFormat : (options.srcPixelFormat !== undefined ? options.srcPixelFormat : 3);
    return makePM('outlined', { size: options.size, data: buffer, format: fmt, alpha: options.alphaType !== undefined ? options.alphaType : 1 });
  },
  createImagePacker() {
    const packer = {
      releaseCount: 0,
      async packToFile(pixelMap, fd, options) {
        const actual = fdOf(fd);
        if (!state.openFiles.has(actual)) throw new Error('packToFile needs open fd');
        state.packCalls.push({ pixelMap, fd: actual, options });
        if (state.failPack) { fs.writeSync(actual, Buffer.from('PARTIAL')); throw new Error('pack fail'); }
        fs.writeSync(actual, Buffer.from(`PNG:${pixelMap.label}:${options && options.format}:${pixelMap.width}x${pixelMap.height}`));
      },
      async release() { this.releaseCount += 1; }
    };
    state.packers.push(packer);
    return packer;
  }
};
function defaultForeground(tag) {
  const data = new Uint8Array(64); for (let i = 0; i < 64; i += 4) data.set([40, 180, 90, 255], i);
  return makePM(`foreground${tag ? '-' + tag : ''}`, { size: { width: 4, height: 4 }, data, tag });
}
  const subjectSegmentation = {
    async init() { state.segInits += 1; return true; },
    async doSegmentation(input) {
      const pm = input.pixelMap;
      state.segInputs.push({ width: pm.width, height: pm.height });
      state.segActive += 1;
      state.segActiveMax = Math.max(state.segActiveMax, state.segActive);
      try {
        await delay(state.segDelay);
        const tag = pm.tag || '';
        if ((state.segFailTag && tag === state.segFailTag) || (pm.meta && pm.meta.fail)) throw new Error('segmentation fail');
        const fg = state.segForeground ? state.segForeground(tag) : defaultForeground(tag);
        if (state.segAliases) { const extra = makePM('extra', { size: { width: 2, height: 2 } });
          return { subjectCount: 2, subjectDetails: [{ foregroundImage: fg }, { foregroundImage: fg }, { foregroundImage: extra }], fullSubject: { foregroundImage: fg } }; }
        return { subjectCount: 1, subjectDetails: [{ foregroundImage: fg }], fullSubject: { foregroundImage: fg } };
      } finally { state.segActive -= 1; }
    },
    async release() { state.segReleases += 1; }
  };
function clone(v) { try { return structuredClone(v); } catch (error) { return v; } }
class Task { constructor(func, ...args) { this.func = func; this.args = args; } setTransferList(list) { state.transferLists.push(list); return this; } }
const taskpool = {
  Task, Priority: { MEDIUM: 2 },
  async execute(target, ...args) {
    const func = target instanceof Task ? target.func : target;
    const fnArgs = target instanceof Task ? target.args : args;
    state.taskpoolCalls.push(func.name || 'task');
    if (state.failTaskpool) throw new Error('taskpool fail');
    await Promise.resolve();
    return clone(await func(...fnArgs.map(clone)));
  }
};
const kits = {
  '@kit.CoreFileKit': { fileIo }, '@kit.MediaLibraryKit': { photoAccessHelper },
  '@kit.AbilityKit': { common: {} }, '@kit.ImageKit': { image },
  '@kit.CoreVisionKit': { subjectSegmentation }, '@kit.ArkTS': { taskpool }
};
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (kits[request]) return kits[request];
  if (request.startsWith('.') && /(^|\/)storage$/.test(request)) {
    return { StorageService: { appContext: () => state.context ? { filesDir: state.filesDir } : null } };
  }
  return originalLoad.call(this, request, parent, isMain);
};
globalThis.canIUse = (capability) => state.canIUse && capability === 'SystemCapability.AI.Vision.SubjectSegmentation';
const { StickerImageService, STICKER_PREFIX_BEAN, STICKER_PREFIX_COFFEE } =
  require(path.join(DIST, 'services/sticker-image.js'));
after(() => {
  if (state) for (const fd of state.openFiles.keys()) { try { fs.closeSync(fd); } catch (error) { } }
  Module._load = originalLoad;
  delete globalThis.canIUse;
  fs.rmSync(BUILD, { recursive: true, force: true });
});
const tempDir = (t, name) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), `happyrun-sticker-${name}-`));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true })); return dir;
};
const mkdir = (base, name) => { const dir = path.join(base, name); fs.mkdirSync(dir, { recursive: true }); return dir; };
const entries = (dir) => fs.readdirSync(dir).sort();
const makeSource = (base, name, content) => {
  const file = path.join(mkdir(base, 'inputs'), name); fs.writeFileSync(file, content); return file;
};
const pick = (prefix, owner) => StickerImageService.pick(prefix, owner);
const cutout = (uri, prefix, owner) => StickerImageService.cutout(uri, prefix, owner);
const assertClean = (s) => {
  assert.equal(s.openFiles.size, 0);
  for (const item of [...s.imageSources, ...s.pixelMaps, ...s.packers]) assert.equal(item.releaseCount, 1);
  assert.equal(s.segReleases, s.segInits);
};
test('pick：异步复制、同毫秒去重与故障清理', { timeout: 5000 }, async (t) => {
  const base = tempDir(t, 'pick'), files = mkdir(base, 'files');
  const srcs = ['one', 'two', 'three'].map((name, i) => makeSource(base, `${name}.jpg`, `SRC_${i}`));
  const s = reset();
  s.filesDir = files;
  s.pickQueue = [[`file://${srcs[0]}`], [`file://${srcs[1]}`], [srcs[2]]];
  const realNow = Date.now; Date.now = () => 1700000000000; let results;
  try { results = await Promise.all([pick(STICKER_PREFIX_BEAN, 'user/1?'), pick(STICKER_PREFIX_BEAN, 'user/1?'), pick(STICKER_PREFIX_COFFEE, 'user/1?')]); }
  finally { Date.now = realNow; }
  assert.equal(new Set(results).size, 3);
  for (const url of results) assert.ok(fs.existsSync(real(url)));
  assert.equal(entries(files).length, 3);
  assert.deepEqual(new Set(entries(files).map((name) => fs.readFileSync(path.join(files, name), 'utf8'))),
    new Set(['SRC_0', 'SRC_1', 'SRC_2']));
  assert.ok(s.ops.copyAsync >= 3 && s.ops.copySync === 0);
  assertClean(s);
  s.filesDir = mkdir(base, 'copyfail'); s.failCopy = true; s.pickQueue = [[`file://${srcs[0]}`]];
  assert.equal(await pick(STICKER_PREFIX_BEAN, 'copyfail'), null);
  assert.deepEqual([entries(s.filesDir).length, s.openFiles.size], [0, 0]);
  s.failCopy = false; s.failRename = true; s.filesDir = mkdir(base, 'renamefail'); s.pickQueue = [[srcs[1]]];
  assert.equal(await pick(STICKER_PREFIX_BEAN, 'renamefail'), null);
  assert.deepEqual([entries(s.filesDir).length, s.openFiles.size], [0, 0]);
});
test('cutout：12/48MP 横竖 desiredSize、小图不放大与非法元信息', { timeout: 8000 }, async (t) => {
  const base = tempDir(t, 'size');
  const cases = [[4000, 3000, 2048, 1536], [3000, 4000, 1536, 2048], [8000, 6000, 2048, 1536],
    [6000, 8000, 1536, 2048], [640, 480], [480, 640]];
  for (let i = 0; i < cases.length; i++) {
    const [width, height, wantW, wantH] = cases[i], s = reset(), dir = mkdir(base, `f${i}`);
    s.filesDir = dir;
    const src = makeSource(base, `size-${i}.img`, `META:${width}x${height}`);
    const url = await cutout(`file://${src}`, STICKER_PREFIX_BEAN, `o${i}`);
    assert.ok(url && url.startsWith('file://'), `${width}x${height}`);
    const options = s.decodeOptions[0];
    assert.equal(options.desiredPixelFormat, 3);
    if (wantW !== undefined) {
      assert.deepEqual(options.desiredSize, { width: wantW, height: wantH });
      assert.deepEqual(s.segInputs[0], options.desiredSize);
    } else if (options.desiredSize) {
      assert.ok(options.desiredSize.width <= width && options.desiredSize.height <= height && s.segInputs[0].width <= width && s.segInputs[0].height <= height);
    }
    assert.deepEqual([entries(dir).length, s.imageSources.length, s.packers.length, s.segInits, s.pmInfoCalls], [1, 1, 1, 1, 1]);
    assertClean(s);
    StickerImageService.remove(url);
    assert.equal(fs.existsSync(real(url)), false);
  }
  const invalid = ['META:0x100', 'META:-5x100', 'META:NaNx100', 'META:Infinityx100', 'META:100x0', 'META:100x', 'METAERR'];
  for (let i = 0; i < invalid.length; i++) {
    const s = reset(), dir = mkdir(base, `bad${i}`);
    s.filesDir = dir;
    const src = makeSource(base, `bad-${i}.img`, invalid[i]);
    assert.equal(await cutout(`file://${src}`, STICKER_PREFIX_COFFEE, 'bad'), null, invalid[i]);
    assert.deepEqual([entries(dir).length, s.decodeOptions.length, s.segInits, s.imageSources.length], [0, 0, 0, 1]);
    assertClean(s);
  }
});
test('cutout：真实描边像素、TaskPool 回退与异常资源释放', { timeout: 10000 }, async (t) => {
  const base = tempDir(t, 'outline'), width = 40, height = 30;
  const subject = new Uint8Array(width * height * 4);
  for (let y = 8; y <= 21; y++) {
    for (let x = 10; x <= 29; x++) {
      const o = (y * width + x) * 4;
      subject[o] = 30; subject[o + 1] = 160; subject[o + 2] = 220; subject[o + 3] = 255;
    }
  }
  let s = reset(), dir = mkdir(base, 'ok');
  s.filesDir = dir;
  s.segAliases = true;
  s.segForeground = () => makePM('foreground', { size: { width, height }, data: subject });
  let src = makeSource(base, 'ok.img', 'META:120x80');
  const url = await cutout(`file://${src}`, STICKER_PREFIX_COFFEE, 'c1');
  assert.ok(url && url.includes('coffee_c1_cut_') && s.taskpoolCalls.length >= 1);
  assert.ok(s.transferLists.length === 1 && s.transferLists[0][0] instanceof ArrayBuffer && s.transferLists[0][0].byteLength > 0);
  const out = s.packCalls[0].pixelMap;
  assert.deepEqual([out.label, out.width, out.height], ['outlined', 34, 28]);
  const px = (x, y) => { const o = (y * out.width + x) * 4; return [out.data[o], out.data[o + 1], out.data[o + 2], out.data[o + 3]]; };
  assert.deepEqual(px(10, 10), [30, 160, 220, 255]);
  assert.deepEqual(px(6, 10), [255, 255, 255, 255]);
  assert.equal(px(0, 0)[3], 0);
  assert.deepEqual(px(3, 10), [255, 255, 255, 128]);
  assert.ok(s.pixelMaps.some((pm) => pm.label === 'extra'));
  assertClean(s);
  StickerImageService.remove(url);
  s = reset(); dir = mkdir(base, 'fallback'); s.filesDir = dir; s.failTaskpool = true;
  const fbData = new Uint8Array(12 * 10 * 4);
  for (let i = 0; i < fbData.length; i += 4) fbData.set([1, 2, 3, 255], i);
  s.segForeground = () => makePM('foreground', { size: { width: 12, height: 10 }, data: fbData });
  src = makeSource(base, 'fb.img', 'META:120x80');
  const fallback = await cutout(`file://${src}`, STICKER_PREFIX_COFFEE, 'fb');
  assert.ok(fallback && fallback.startsWith('file://') && s.taskpoolCalls.length >= 1 && s.transferLists.length >= 1);
  assert.deepEqual([s.packCalls[0].pixelMap.label, s.packCalls[0].pixelMap.width], ['foreground', 12]);
  assertClean(s);
  for (const [flag, prefix] of [['failPack', STICKER_PREFIX_COFFEE], ['failRename', STICKER_PREFIX_BEAN]]) {
    s = reset(); dir = mkdir(base, flag); s.filesDir = dir; s[flag] = true;
    src = makeSource(base, `${flag}.img`, 'META:120x80');
    assert.equal(await cutout(`file://${src}`, prefix, 'fail'), null, flag);
    assert.deepEqual([entries(dir).length, s.segInits], [0, 1], flag);
    assertClean(s);
  }
  s = reset(); dir = mkdir(base, 'decode'); s.filesDir = dir; s.failDecode = true;
  src = makeSource(base, 'decode.img', 'META:120x80');
  assert.equal(await cutout(`file://${src}`, STICKER_PREFIX_BEAN, 'decode'), null);
  assert.deepEqual([entries(dir).length, s.imageSources.length], [0, 1]);
  assertClean(s);
});
test('cutout：串行分割、并发隔离与失败队列恢复', { timeout: 10000 }, async (t) => {
  const base = tempDir(t, 'serial'), files = mkdir(base, 'files');
  let s = reset();
  s.filesDir = files;
  s.segDelay = 25;
  s.segForeground = (tag) => {
    const isA = tag === 'A', width = isA ? 24 : 36, height = isA ? 18 : 22;
    const data = new Uint8Array(width * height * 4), x0 = isA ? 6 : 10, x1 = isA ? 15 : 23, y0 = isA ? 4 : 6;
    for (let y = y0; y <= 13; y++) for (let x = x0; x <= x1; x++) data.set(isA ? [200, 20, 20, 255] : [20, 40, 200, 255], (y * width + x) * 4);
    return makePM(`foreground-${tag}`, { size: { width, height }, data, tag });
  };
  const srcA = makeSource(base, 'a.img', 'META:120x80;TAG=A'), srcB = makeSource(base, 'b.img', 'META:80x120;TAG=B');
  const realNow = Date.now; Date.now = () => 1700000000123; let urlA, urlB;
  try { [urlA, urlB] = await Promise.all([cutout(`file://${srcA}`, STICKER_PREFIX_COFFEE, 'same'), cutout(`file://${srcB}`, STICKER_PREFIX_COFFEE, 'same')]); }
  finally { Date.now = realNow; }
  assert.deepEqual([s.segActiveMax, s.segActive], [1, 0]);
  assert.ok(urlA && urlB && urlA !== urlB);
  assert.ok(fs.readFileSync(real(urlA), 'utf8').includes('24x24'));
  assert.ok(fs.readFileSync(real(urlB), 'utf8').includes('28x22'));
  const maps = s.packCalls.map((call) => call.pixelMap);
  const mapA = maps.find((pm) => pm.width === 24 && pm.height === 24);
  const mapB = maps.find((pm) => pm.width === 28 && pm.height === 22);
  const has = (pm, r, g, b) => !!pm && !!pm.data && pm.data.some((v, i) => i % 4 === 0 && v === r &&
    pm.data[i + 1] === g && pm.data[i + 2] === b && pm.data[i + 3] === 255);
  assert.ok(mapA && mapB && has(mapA, 200, 20, 20) && !has(mapA, 20, 40, 200));
  assert.ok(has(mapB, 20, 40, 200) && !has(mapB, 200, 20, 20));
  assert.equal(s.taskpoolCalls.length, 2);
  assertClean(s);
  s = reset(); s.filesDir = mkdir(base, 'failq'); s.segDelay = 15; s.segFailTag = 'BOOM';
  const bad = makeSource(base, 'bad.img', 'META:100x100;TAG=BOOM'), good = makeSource(base, 'good.img', 'META:120x80;TAG=GOOD');
  const later = makeSource(base, 'later.img', 'META:90x60;TAG=LATER');
  const [badResult, goodResult] = await Promise.all([
    cutout(`file://${bad}`, STICKER_PREFIX_COFFEE, 'bad'), cutout(`file://${good}`, STICKER_PREFIX_BEAN, 'good')]);
  assert.equal(badResult, null);
  assert.ok(goodResult && goodResult.startsWith('file://'));
  assert.deepEqual([s.segActiveMax, s.segInits], [1, 2]);
  assertClean(s);
  const laterResult = await cutout(`file://${later}`, STICKER_PREFIX_COFFEE, 'later');
  assert.ok(laterResult && laterResult.startsWith('file://'), '失败不得阻塞后续任务');
  assert.deepEqual([s.segInits, s.segActiveMax], [3, 1]);
  assertClean(s);
  assert.ok(entries(s.filesDir).every((name) => !name.endsWith('.tmp')));
});
test('remove：仅删沙箱直接子级合法生成图', { timeout: 5000 }, async (t) => {
  const base = tempDir(t, 'remove'), files = mkdir(base, 'files');
  const nested = mkdir(base, 'files/nested'), sibling = mkdir(base, 'files2'), outside = mkdir(base, 'outside');
  const valid = ['bean_owner_123.jpg', 'bean_owner_123_4.jpg', 'coffee_owner-x_cut_456.png',
    'coffee_owner-x_cut_456_11.png', 'bean_owner_cut_123.png', 'bean_owner_cut_123_10.png'];
  const keep = ['library-v1.json', 'library-v1.json.tmp', 'bean_owner.jpg', 'bean_owner_123.png',
    'bean_owner_cut_123.jpg', 'bean_owner_123_4_5.jpg', 'bean_owner_123.jpg.tmp',
    'foo_owner_123.jpg', 'coffee__123.jpg'];
  for (const name of [...valid, ...keep]) fs.writeFileSync(path.join(files, name), `content:${name}`);
  const nestedFile = path.join(nested, 'bean_owner_999.jpg'), siblingFile = path.join(sibling, 'bean_owner_123.jpg'), outsideFile = path.join(outside, 'coffee_owner_123.jpg');
  fs.writeFileSync(nestedFile, 'nested'); fs.writeFileSync(siblingFile, 'sibling'); fs.writeFileSync(outsideFile, 'outside');
  const s = reset(); s.filesDir = files;
  for (let i = 0; i < valid.length; i++) {
    const file = path.join(files, valid[i]);
    await StickerImageService.remove(i % 2 === 0 ? `file://${file}` : file);
    assert.equal(fs.existsSync(file), false, valid[i]);
  }
  const ctx = path.join(files, 'bean_ctx_555.jpg'); fs.writeFileSync(ctx, 'ctx');
  s.context = false; await StickerImageService.remove(`file://${ctx}`); assert.equal(fs.existsSync(ctx), true);
  s.context = true; await StickerImageService.remove(`file://${ctx}`); assert.equal(fs.existsSync(ctx), false);
  const attempts = [`file://${path.join(files, '../outside/coffee_owner_123.jpg')}`,
    path.join(files, '../outside/coffee_owner_123.jpg'), path.join(nested, 'bean_owner_999.jpg'),
    `file://${nested}/bean_owner_999.jpg`, `file://${siblingFile}`, siblingFile, outsideFile,
    `file://${files}/../files2/bean_owner_123.jpg`, `file://${files}/bean_owner_123.jpg/../library-v1.json`, ''];
  for (const uri of attempts) await StickerImageService.remove(uri);
  for (const name of keep) assert.equal(fs.existsSync(path.join(files, name)), true, name);
  assert.equal(fs.existsSync(nestedFile) && fs.existsSync(siblingFile) && fs.existsSync(outsideFile), true);
  assert.deepEqual(entries(files), [...keep, 'nested'].sort());
});
