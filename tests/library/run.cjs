// Node 20+，TSC 可指定本地 tsc 路径。直接执行 node tests/library/run.cjs。
// 豆仓 / 记录库用例：真实编解码、LibraryVM / BeanVM / CoffeeLogVM 与图片草稿，
// 仅替换 AppStorage、services/library-store 和 sticker-image 边界。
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
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-library-vm-'));
const load = createRequire(path.join(dir, 'run.cjs'));
const models = ['LibraryVM', 'BeanVM', 'CoffeeLogVM'];

function prepare() {
  const files = [];
  function copy(source) {
    const target = source.replace(/\.ets$/, '.ts');
    const full = path.join(dir, target);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    // 仅跳过临时副本的 ArkTS 平台类型检查，兼容 DevEco 自带的 TS 4.9。
    fs.writeFileSync(full, '// @ts-nocheck\n' + fs.readFileSync(path.join(root, source), 'utf8'));
    files.push(target);
  }
  for (const name of fs.readdirSync(path.join(root, 'domain'))) {
    if (name.endsWith('.ts')) copy(`domain/${name}`);
  }
  for (const name of ['library-store', 'sticker-image', 'image-draft', 'storage']) {
    copy(`services/${name}.ts`);
  }
  for (const name of models) copy(`viewmodels/${name}.ets`);

  const compiler = process.env.TSC || 'tsc';
  const args = compiler === 'npx' ? ['--yes', '--package=typescript@5', 'tsc'] : [];
  execFileSync(compiler, [...args, '--target', 'es2020', '--module', 'commonjs',
    '--skipLibCheck', ...files], { cwd: dir, stdio: 'inherit' });

  for (const kit of ['ArkData', 'AbilityKit', 'ArkTS', 'CoreFileKit', 'MediaLibraryKit',
    'ImageKit', 'CoreVisionKit']) {
    const kitDir = path.join(dir, 'node_modules', '@kit.' + kit);
    fs.mkdirSync(kitDir, { recursive: true });
    fs.writeFileSync(path.join(kitDir, 'index.js'), 'module.exports = {};');
  }
  // 模拟存储边界：测试通过替换 LibraryStore.load / save 控制成功、延迟与失败。
  fs.writeFileSync(path.join(dir, 'services/library-store.js'), [
    "'use strict';",
    'class LibrarySnapshot {',
    '  constructor(beans, logs) { this.beans = beans; this.logs = logs; }',
    '}',
    'const LibraryStore = {',
    "  async load() { throw new Error('LibraryStore.load stub not configured'); },",
    "  async save() { throw new Error('LibraryStore.save stub not configured'); }",
    '};',
    'exports.LibrarySnapshot = LibrarySnapshot;',
    'exports.LibraryStore = LibraryStore;',
    ''
  ].join('\n'));
  // 模拟图片边界：记录所有被清理的 URI。
  fs.writeFileSync(path.join(dir, 'services/sticker-image.js'), [
    "'use strict';",
    'const removed = [];',
    'const StickerImageService = {',
    '  remove(uri) { removed.push(uri); },',
    "  isCutout(uri) { return typeof uri === 'string' && uri.indexOf('_cut_') >= 0; },",
    '  async pick() { return null; },',
    '  async cutout() { return null; }',
    '};',
    "exports.STICKER_PREFIX_BEAN = 'bean';",
    "exports.STICKER_PREFIX_COFFEE = 'coffee';",
    'exports.StickerImageService = StickerImageService;',
    'exports.__removed = removed;',
    ''
  ].join('\n'));
}

const cleanup = () => fs.rmSync(dir, { recursive: true, force: true });
try { prepare(); } catch (error) { cleanup(); throw error; }
after(cleanup);

const { Bean, StorageEvent } = load('./domain/bean');
const { CoffeeLog } = load('./domain/coffee-log');
const { BeanCodec, CoffeeLogCodec } = load('./domain/library-codec');
const { BeanCatalog, BeanVersionIndex } = load('./domain/bean-catalog');

function deferred() {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
}

function makeBean(id, patch) {
  const o = patch || {};
  return new Bean(
    id,
    o.name !== undefined ? o.name : `豆${id}`,
    o.grams !== undefined ? o.grams : 100,
    o.remainGrams !== undefined ? o.remainGrams : (o.grams !== undefined ? o.grams : 100),
    o.price !== undefined ? o.price : 88,
    o.origin !== undefined ? o.origin : '产区',
    o.roast !== undefined ? o.roast : 2,
    o.estate !== undefined ? o.estate : '庄园',
    o.processes !== undefined ? o.processes : [1],
    o.variety !== undefined ? o.variety : '品种',
    o.altitude !== undefined ? o.altitude : '1500',
    o.roastDate !== undefined ? o.roastDate : '2026-01-01',
    o.flavors !== undefined ? o.flavors : ['柑橘'],
    o.category !== undefined ? o.category : 0,
    o.composition !== undefined ? o.composition : 0,
    o.restDays !== undefined ? o.restDays : 14,
    o.peakDays !== undefined ? o.peakDays : 30,
    o.imageUri !== undefined ? o.imageUri : '',
    o.roaster !== undefined ? o.roaster : '烘焙商',
    o.blendComponents !== undefined ? o.blendComponents : '',
    o.storageOpened !== undefined ? o.storageOpened : false,
    o.storageRefrigerated !== undefined ? o.storageRefrigerated : false,
    o.storageEvents !== undefined ? o.storageEvents : [],
    o.doseGrams !== undefined ? o.doseGrams : 0,
    o.yieldGrams !== undefined ? o.yieldGrams : 0,
    o.extractionSeconds !== undefined ? o.extractionSeconds : 0,
    o.waterTempC !== undefined ? o.waterTempC : 0,
    o.grinderSetting !== undefined ? o.grinderSetting : 0,
    o.flowRate !== undefined ? o.flowRate : 0
  );
}

function makeLog(id, beanId, doseGrams, patch) {
  const o = patch || {};
  return new CoffeeLog(
    id,
    o.date !== undefined ? o.date : '2026-01-02',
    beanId,
    o.beanName !== undefined ? o.beanName : (beanId ? `豆${beanId}` : ''),
    doseGrams,
    o.caffeineMg !== undefined ? o.caffeineMg : 75,
    o.sugarG !== undefined ? o.sugarG : 0,
    o.caloriesKcal !== undefined ? o.caloriesKcal : 10,
    o.time !== undefined ? o.time : '09:00',
    o.drinkName !== undefined ? o.drinkName : '拿铁',
    o.category !== undefined ? o.category : 1,
    o.volumeMl !== undefined ? o.volumeMl : 300,
    o.volumeUnit !== undefined ? o.volumeUnit : 0,
    o.temperature !== undefined ? o.temperature : 1,
    o.cost !== undefined ? o.cost : 10,
    o.rating !== undefined ? o.rating : 0,
    o.note !== undefined ? o.note : '',
    o.template !== undefined ? o.template : false,
    o.imageUri !== undefined ? o.imageUri : '',
    o.imageScale !== undefined ? o.imageScale : 1
  );
}

function cloneLog(log, patch) {
  const copy = new CoffeeLog(
    log.id, log.date, log.beanId, log.beanName, log.doseGrams, log.caffeineMg, log.sugarG,
    log.caloriesKcal, log.time, log.drinkName, log.category, log.volumeMl, log.volumeUnit,
    log.temperature, log.cost, log.rating, log.note, log.template, log.imageUri, log.imageScale
  );
  return Object.assign(copy, patch || {});
}

// 每例重载 VM，隔离静态队列/加载态、AppStorage 与存储边界。
function fixture(t, options) {
  const o = options || {};
  for (const name of models) delete require.cache[load.resolve(`./viewmodels/${name}`)];
  const ram = new Map();
  global.AppStorage = {
    get(key) { return ram.get(key); },
    setOrCreate(key, value) { ram.set(key, value); },
    has(key) { return ram.has(key); },
    delete(key) { return ram.delete(key); }
  };
  const storeModule = load('./services/library-store');
  const stickerModule = load('./services/sticker-image');
  const removed = stickerModule.__removed;
  removed.length = 0;
  const backing = {
    beans: o.beans === undefined ? '' : o.beans,
    logs: o.logs === undefined ? '' : o.logs
  };
  const saves = [];
  const loads = [];
  let loadError = null;
  let saveError = null;
  let loadGate = null;
  storeModule.LibraryStore.load = async () => {
    loads.push({ beans: backing.beans, logs: backing.logs });
    const gate = loadGate;
    loadGate = null;
    if (gate) await gate.promise;
    if (loadError) throw loadError;
    return new storeModule.LibrarySnapshot(backing.beans, backing.logs);
  };
  storeModule.LibraryStore.save = async snapshot => {
    saves.push({ beans: snapshot.beans, logs: snapshot.logs });
    if (saveError) throw saveError;
    backing.beans = snapshot.beans;
    backing.logs = snapshot.logs;
  };
  const vm = Object.assign({}, ...models.map(name => load(`./viewmodels/${name}`)));
  if (typeof vm.BeanVM.init === 'function') vm.BeanVM.init();
  if (typeof vm.CoffeeLogVM.init === 'function') vm.CoffeeLogVM.init();
  t.after(() => { delete global.AppStorage; });
  return {
    ...vm, ram, backing, saves, loads, removed,
    async ready() {
      const ok = await vm.LibraryVM.load();
      assert.equal(ok, true);
      assert.equal(ram.get('libraryState'), 2);
      return ok;
    },
    deferLoad() {
      const gate = deferred();
      loadGate = gate;
      return gate;
    },
    failLoad(error) { loadError = error; },
    failSave(error) { saveError = error; }
  };
}

function imageDraftFixture(t) {
  const sticker = load('./services/sticker-image');
  const removed = sticker.__removed;
  removed.length = 0;
  const { ImageDraft } = load('./services/image-draft');
  t.after(() => { removed.length = 0; });
  return { ImageDraft, removed };
}

test('延迟恢复期间禁止写入，恢复完成后可正常提交', async t => {
  const beans = BeanCodec.encodeList([makeBean('A', { name: '甲', grams: 200, remainGrams: 182 })]);
  const logs = CoffeeLogCodec.encodeList([makeLog('L1', 'A', 18)]);
  const f = fixture(t, { beans, logs });
  const { BeanVM, CoffeeLogVM, LibraryVM, ram, saves, removed, backing } = f;

  assert.equal(ram.get('libraryState'), 0);
  assert.equal(await BeanVM.upsert(makeBean('N'), false), false);
  assert.equal(saves.length, 0);

  const gate = f.deferLoad();
  const loading = LibraryVM.load();
  await flush();
  assert.equal(ram.get('libraryState'), 1);

  const storeBefore = { beans: backing.beans, logs: backing.logs };
  const memoryBefore = {
    beanData: ram.get('beanData'),
    logData: ram.get('coffeeLogData'),
    beanRev: ram.get('beanRevision'),
    logRev: ram.get('coffeeLogRevision')
  };
  assert.equal(await BeanVM.upsert(makeBean('N', { imageUri: 'file:///n.jpg' }), false), false);
  assert.equal(await BeanVM.upsert(makeBean('A', { name: '改', grams: 200, remainGrams: 182 }), true), false);
  assert.equal(await BeanVM.remove('A'), false);
  assert.equal(await BeanVM.deduct('A', 5), false);
  assert.equal(await CoffeeLogVM.add(makeLog('L2', 'A', 10)), false);
  assert.equal(await CoffeeLogVM.update(makeLog('L1', 'A', 25)), false);
  assert.equal(await CoffeeLogVM.remove('L1'), false);

  assert.equal(ram.get('libraryState'), 1);
  assert.equal(saves.length, 0);
  assert.deepEqual(removed, []);
  assert.deepEqual(backing, storeBefore);
  assert.deepEqual({
    beanData: ram.get('beanData'),
    logData: ram.get('coffeeLogData'),
    beanRev: ram.get('beanRevision'),
    logRev: ram.get('coffeeLogRevision')
  }, memoryBefore);

  gate.resolve();
  assert.equal(await loading, true);
  assert.equal(ram.get('libraryState'), 2);
  assert.equal(BeanVM.find('A').name, '甲');
  assert.equal(CoffeeLogVM.find('L1').doseGrams, 18);
  assert.equal(await BeanVM.deduct('A', 2), true);
  assert.equal(BeanVM.find('A').remainGrams, 180);
  assert.equal(saves.length, 1);
});

test('坏数据不覆盖存储，失败后重试成功', async t => {
  const f = fixture(t, { beans: 'corrupt', logs: '' });
  assert.equal(await f.LibraryVM.load(), false);
  assert.equal(f.ram.get('libraryState'), 3);
  assert.equal(f.saves.length, 0);
  assert.deepEqual(f.backing, { beans: 'corrupt', logs: '' });
  assert.equal(f.loads.length, 1);
  assert.equal(await f.BeanVM.upsert(makeBean('N')), false);
  assert.equal(f.saves.length, 0);

  f.backing.beans = BeanCodec.encodeList([makeBean('A')]);
  f.backing.logs = 'l1|bad';
  assert.equal(await f.LibraryVM.load(), false);
  assert.equal(f.ram.get('libraryState'), 3);
  assert.equal(f.saves.length, 0);
  assert.equal(f.BeanVM.find('A'), null);

  f.backing.beans = BeanCodec.encodeList([makeBean('A', { remainGrams: 90 })]);
  f.backing.logs = CoffeeLogCodec.encodeList([makeLog('L1', 'A', 10)]);
  assert.equal(await f.LibraryVM.load(), true);
  assert.equal(f.ram.get('libraryState'), 2);
  assert.equal(f.BeanVM.find('A').remainGrams, 90);
  assert.equal(f.CoffeeLogVM.find('L1').doseGrams, 10);
  assert.equal(f.saves.length, 0);
});

test('读取失败进入失败态，重试恢复且不覆盖旧快照', async t => {
  const beans = BeanCodec.encodeList([makeBean('A', { remainGrams: 80 })]);
  const logs = CoffeeLogCodec.encodeList([makeLog('L1', 'A', 20)]);
  const f = fixture(t, { beans, logs });
  f.failLoad(new Error('io read'));
  assert.equal(await f.LibraryVM.load(), false);
  assert.equal(f.ram.get('libraryState'), 3);
  assert.equal(f.saves.length, 0);
  assert.deepEqual(f.backing, { beans, logs });
  assert.equal(await f.CoffeeLogVM.remove('L1'), false);

  f.failLoad(null);
  assert.equal(await f.LibraryVM.load(), true);
  assert.equal(f.ram.get('libraryState'), 2);
  assert.equal(f.BeanVM.find('A').remainGrams, 80);
  assert.equal(f.CoffeeLogVM.find('L1').doseGrams, 20);
});

test('BeanCodec 兼容 16/29 字段、分隔符转义并拒绝坏数据', () => {
  const enc = encodeURIComponent;
  const legacy = [
    enc('b1'), enc('耶加'), '250', '120', enc('埃塞'), '2', enc('Gedeb'), '0,4',
    enc('Heirloom'), '1900~2100', '2026-01-01',
    `${enc('柑橘')},${enc('茉莉')}`, '0', '0', '14', '30'
  ].join('|');
  assert.equal(legacy.split('|').length, 16);
  const [old] = BeanCodec.decodeList(legacy);
  assert.equal(old.id, 'b1');
  assert.equal(old.name, '耶加');
  assert.equal(old.grams, 250);
  assert.equal(old.remainGrams, 250);
  assert.equal(old.price, 120);
  assert.equal(old.origin, '埃塞');
  assert.equal(old.roast, 2);
  assert.equal(old.estate, 'Gedeb');
  assert.deepEqual(old.processes, [0, 4]);
  assert.equal(old.variety, 'Heirloom');
  assert.equal(old.altitude, '1900~2100');
  assert.equal(old.roastDate, '2026-01-01');
  assert.deepEqual(old.flavors, ['柑橘', '茉莉']);
  assert.equal(old.category, 0);
  assert.equal(old.composition, 0);
  assert.equal(old.restDays, 14);
  assert.equal(old.peakDays, 30);
  assert.equal(old.imageUri, '');
  assert.equal(old.roaster, '');
  assert.equal(old.blendComponents, '');
  assert.equal(old.storageOpened, false);
  assert.equal(old.storageRefrigerated, false);
  assert.deepEqual(old.storageEvents, []);
  assert.equal(old.doseGrams, 0);
  assert.equal(old.yieldGrams, 0);
  assert.equal(old.extractionSeconds, 0);
  assert.equal(old.waterTempC, 0);
  assert.equal(old.grinderSetting, 0);
  assert.equal(old.flowRate, 0);
  assert.equal(BeanCodec.decodeList(BeanCodec.encodeList([old])).length, 1);

  const current = [
    enc('b2'), enc('豆|名;称,%'), '300', '168.5', enc('Colombia|;'), '2', enc('庄园;A'), '1,3',
    enc('Castillo%),'), enc('1,700~2,000'), enc('2026-02-01'),
    `${enc('莓果|果;香')},${enc('坚果,可可')}`, '1', '1', '10', '25', '180.25',
    enc('file:///files/bean_b2_cut_1.png'), enc('烘焙商|;'), enc('拼配;A|B'), '1', '0',
    enc('2026-02-02 08:00|1|0;2026-02-03 09:30|1|1'),
    '18', '36', '27', '92', '1.5', '2.4'
  ].join('|');
  assert.equal(current.split('|').length, 29);
  const [bean] = BeanCodec.decodeList(current);
  assert.equal(bean.id, 'b2');
  assert.equal(bean.name, '豆|名;称,%');
  assert.equal(bean.grams, 300);
  assert.equal(bean.remainGrams, 180.25);
  assert.equal(bean.price, 168.5);
  assert.equal(bean.origin, 'Colombia|;');
  assert.equal(bean.estate, '庄园;A');
  assert.deepEqual(bean.processes, [1, 3]);
  assert.equal(bean.variety, 'Castillo%),');
  assert.equal(bean.altitude, '1,700~2,000');
  assert.deepEqual(bean.flavors, ['莓果|果;香', '坚果,可可']);
  assert.equal(bean.category, 1);
  assert.equal(bean.composition, 1);
  assert.equal(bean.restDays, 10);
  assert.equal(bean.peakDays, 25);
  assert.equal(bean.imageUri, 'file:///files/bean_b2_cut_1.png');
  assert.equal(bean.roaster, '烘焙商|;');
  assert.equal(bean.blendComponents, '拼配;A|B');
  assert.equal(bean.storageOpened, true);
  assert.equal(bean.storageRefrigerated, false);
  assert.equal(bean.storageEvents.length, 2);
  assert.ok(bean.storageEvents[0] instanceof StorageEvent);
  assert.equal(bean.storageEvents[0].at, '2026-02-02 08:00');
  assert.equal(bean.storageEvents[0].opened, true);
  assert.equal(bean.storageEvents[0].refrigerated, false);
  assert.equal(bean.storageEvents[1].at, '2026-02-03 09:30');
  assert.equal(bean.storageEvents[1].opened, true);
  assert.equal(bean.storageEvents[1].refrigerated, true);
  assert.equal(bean.doseGrams, 18);
  assert.equal(bean.yieldGrams, 36);
  assert.equal(bean.extractionSeconds, 27);
  assert.equal(bean.waterTempC, 92);
  assert.equal(bean.grinderSetting, 1.5);
  assert.equal(bean.flowRate, 2.4);
  assert.equal(BeanCodec.encodeList([bean]), current);
  assert.equal(BeanCodec.decodeList('').length, 0);

  assert.throws(() => BeanCodec.decodeList('bad'));
  assert.throws(() => BeanCodec.decodeList(legacy.replace('|250|', '|zero|')));
  assert.throws(() => BeanCodec.decodeList(legacy.replace('|0,4|', '|9|')));
  assert.throws(() => BeanCodec.decodeList(legacy.replace(enc('耶加'), '%E0%A4%A')));
  assert.throws(() => BeanCodec.decodeList(`${legacy};${legacy}`));
});

test('CoffeeLogCodec 兼容 8/18/20 字段、分隔符转义并拒绝坏数据', () => {
  const enc = encodeURIComponent;
  const legacy8 = [
    enc('l1'), enc('2026-01-05'), enc('b1'), enc('耶加|豆;%'), '18', '75', '5', '10'
  ].join('|');
  assert.equal(legacy8.split('|').length, 8);
  const [old] = CoffeeLogCodec.decodeList(legacy8);
  assert.equal(old.id, 'l1');
  assert.equal(old.date, '2026-01-05');
  assert.equal(old.beanId, 'b1');
  assert.equal(old.beanName, '耶加|豆;%');
  assert.equal(old.doseGrams, 18);
  assert.equal(old.caffeineMg, 75);
  assert.equal(old.sugarG, 5);
  assert.equal(old.caloriesKcal, 10);
  assert.equal(old.time, '');
  assert.equal(old.drinkName, '耶加|豆;%');
  assert.equal(old.category, -1);
  assert.equal(old.volumeMl, 0);
  assert.equal(old.volumeUnit, 0);
  assert.equal(old.temperature, 0);
  assert.equal(old.cost, 0);
  assert.equal(old.rating, 0);
  assert.equal(old.note, '');
  assert.equal(old.template, false);
  assert.equal(old.imageUri, '');
  assert.equal(old.imageScale, 1);
  const migrated = CoffeeLogCodec.encodeList(CoffeeLogCodec.decodeList(legacy8));
  assert.equal(migrated.split('|').length, 20);
  assert.equal(CoffeeLogCodec.decodeList(migrated)[0].drinkName, '耶加|豆;%');

  const full = [
    enc('l2'), enc('2026-01-06'), enc('b2'), enc('豆;A|B'), '22', '95', '6.5', '120',
    enc('08:15'), enc('拿铁|;%'), '1', '300', '0', '1', '19.5', '4', enc('备注|;,%'), '1'
  ].join('|');
  assert.equal(full.split('|').length, 18);
  const [modern] = CoffeeLogCodec.decodeList(full);
  assert.equal(modern.beanName, '豆;A|B');
  assert.equal(modern.doseGrams, 22);
  assert.equal(modern.drinkName, '拿铁|;%');
  assert.equal(modern.time, '08:15');
  assert.equal(modern.category, 1);
  assert.equal(modern.volumeMl, 300);
  assert.equal(modern.volumeUnit, 0);
  assert.equal(modern.temperature, 1);
  assert.equal(modern.cost, 19.5);
  assert.equal(modern.rating, 4);
  assert.equal(modern.note, '备注|;,%');
  assert.equal(modern.template, true);
  assert.equal(modern.imageUri, '');
  assert.equal(modern.imageScale, 1);

  const sticker = [
    enc('l3'), enc('2026-01-07'), enc('b3'), enc('历史豆|;'), '18', '80', '3', '5',
    enc('09:30'), enc('美式'), '0', '355', '0', '0', '12', '0', enc('备注|2;3,4%'), '0',
    enc('file:///files/coffee_l3_cut_1.png|;%'), '1.25'
  ].join('|');
  assert.equal(sticker.split('|').length, 20);
  const [withSticker] = CoffeeLogCodec.decodeList(sticker);
  assert.equal(withSticker.note, '备注|2;3,4%');
  assert.equal(withSticker.imageUri, 'file:///files/coffee_l3_cut_1.png|;%');
  assert.equal(withSticker.imageScale, 1.25);

  const list = [
    makeLog('r1', 'b1', 18, {
      beanName: '豆|;,%', drinkName: '拿|铁;%', note: '备|注;%', time: '10:00',
      imageUri: 'file:///x_cut_1.png', imageScale: 1.1
    }),
    makeLog('r2', '', 0, { drinkName: '美式', note: '次;条|记录', imageUri: '', imageScale: 1 })
  ];
  const encoded = CoffeeLogCodec.encodeList(list);
  assert.equal(encoded.split(';').length, 2);
  const decoded = CoffeeLogCodec.decodeList(encoded);
  assert.equal(decoded.length, 2);
  assert.equal(decoded[0].drinkName, '拿|铁;%');
  assert.equal(decoded[0].note, '备|注;%');
  assert.equal(decoded[0].imageScale, 1.1);
  assert.equal(decoded[1].note, '次;条|记录');
  assert.equal(CoffeeLogCodec.decodeList('').length, 0);

  assert.throws(() => CoffeeLogCodec.decodeList('bad'));
  assert.throws(() => CoffeeLogCodec.decodeList(legacy8.replace('|18|', '|abc|')));
  assert.throws(() => CoffeeLogCodec.decodeList(full.split('|').slice(0, 17).join('|')));
  assert.throws(() => CoffeeLogCodec.decodeList(`${full}|x`));
  assert.throws(() => CoffeeLogCodec.decodeList(sticker.replace('|1.25', '|9')));
  assert.throws(() => CoffeeLogCodec.decodeList(legacy8.replace(enc('耶加'), '%ZZ')));
});

test('BeanVM 并发扣减不能超扣，库存不为负', async t => {
  const beans = BeanCodec.encodeList([makeBean('A', { grams: 50, remainGrams: 30 })]);
  const f = fixture(t, { beans, logs: '' });
  await f.ready();
  const results = await Promise.all([
    f.BeanVM.deduct('A', 20),
    f.BeanVM.deduct('A', 20),
    f.BeanVM.deduct('A', 5)
  ]);
  assert.deepEqual(results, [true, false, true]);
  assert.equal(f.BeanVM.find('A').remainGrams, 5);
  assert.equal(await f.BeanVM.deduct('A', 6), false);
  assert.equal(f.BeanVM.find('A').remainGrams, 5);
  assert.equal(await f.BeanVM.deduct('A', 5), true);
  assert.equal(f.BeanVM.find('A').remainGrams, 0);
  assert.equal(f.saves.length, 3);
});

test('并发新增记录不能合计超扣豆仓', async t => {
  const beans = BeanCodec.encodeList([makeBean('A', { grams: 50, remainGrams: 30 })]);
  const f = fixture(t, { beans, logs: '' });
  await f.ready();
  const [first, second] = await Promise.all([
    f.CoffeeLogVM.add(makeLog('L1', 'A', 20)),
    f.CoffeeLogVM.add(makeLog('L2', 'A', 20))
  ]);
  assert.equal(first, true);
  assert.equal(second, false);
  assert.equal(f.BeanVM.find('A').remainGrams, 10);
  assert.deepEqual(f.CoffeeLogVM.logs().map(log => log.id), ['L1']);
  assert.equal(f.saves.length, 1);
  assert.equal(await f.CoffeeLogVM.add(makeLog('L3', 'A', 11)), false);
  assert.equal(f.BeanVM.find('A').remainGrams, 10);
  assert.equal(f.CoffeeLogVM.logs().length, 1);
  assert.equal(await f.CoffeeLogVM.add(makeLog('L4', 'A', 10)), true);
  assert.equal(f.BeanVM.find('A').remainGrams, 0);
  assert.equal(f.CoffeeLogVM.logs().length, 2);
});

test('同豆差额、换豆与删除按最新库存原子调整', async t => {
  const beans = BeanCodec.encodeList([
    makeBean('A', { grams: 200, remainGrams: 100 }),
    makeBean('B', { grams: 200, remainGrams: 50 })
  ]);
  const f = fixture(t, { beans, logs: '' });
  await f.ready();
  const { BeanVM, CoffeeLogVM, ram, saves } = f;
  const remain = id => BeanVM.find(id).remainGrams;

  assert.equal(await CoffeeLogVM.add(makeLog('L1', 'A', 18)), true);
  assert.equal(remain('A'), 82);
  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L1'), { doseGrams: 22 })), true);
  assert.equal(remain('A'), 78);
  assert.equal(CoffeeLogVM.find('L1').doseGrams, 22);
  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L1'), { doseGrams: 15 })), true);
  assert.equal(remain('A'), 85);
  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L1'), { note: '改备注' })), true);
  assert.equal(remain('A'), 85);

  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L1'), {
    beanId: 'B', beanName: '豆B', doseGrams: 20
  })), true);
  assert.equal(remain('A'), 100);
  assert.equal(remain('B'), 30);
  assert.equal(CoffeeLogVM.find('L1').beanId, 'B');

  const revBefore = ram.get('beanRevision');
  const savesBefore = saves.length;
  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L1'), { doseGrams: 500 })), false);
  assert.equal(remain('B'), 30);
  assert.equal(CoffeeLogVM.find('L1').doseGrams, 20);
  assert.equal(saves.length, savesBefore);
  assert.equal(ram.get('beanRevision'), revBefore);

  assert.equal(await CoffeeLogVM.remove('L1'), true);
  assert.equal(remain('B'), 50);
  assert.equal(CoffeeLogVM.logs().length, 0);
  assert.equal(await CoffeeLogVM.remove('L1'), false);
});

test('保存失败不扣库存、不改内存与版本、不删图，后续仍可提交', async t => {
  const beans = BeanCodec.encodeList([
    makeBean('A', { grams: 200, remainGrams: 82, imageUri: 'file:///bean_a.jpg' })
  ]);
  const logs = CoffeeLogCodec.encodeList([
    makeLog('L1', 'A', 18, { imageUri: 'file:///log_l1.jpg' })
  ]);
  const f = fixture(t, { beans, logs });
  await f.ready();
  const { BeanVM, CoffeeLogVM, ram, saves, removed, backing } = f;
  const storeBefore = { beans: backing.beans, logs: backing.logs };
  const memoryBefore = {
    beanData: ram.get('beanData'),
    logData: ram.get('coffeeLogData'),
    beanRev: ram.get('beanRevision'),
    logRev: ram.get('coffeeLogRevision')
  };
  saves.length = 0;
  f.failSave(new Error('disk full'));

  assert.equal(await CoffeeLogVM.add(makeLog('L2', 'A', 10, { imageUri: 'file:///new_log.jpg' })), false);
  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L1'), {
    doseGrams: 25, imageUri: 'file:///new_l1.jpg'
  })), false);
  assert.equal(await CoffeeLogVM.remove('L1'), false);
  assert.equal(await BeanVM.upsert(makeBean('A', {
    name: '改', grams: 200, remainGrams: 82, imageUri: 'file:///new_bean.jpg'
  }), true), false);
  assert.equal(await BeanVM.upsert(makeBean('C'), false), false);
  assert.equal(await BeanVM.remove('A'), false);
  assert.equal(await BeanVM.deduct('A', 10), false);

  assert.equal(BeanVM.beans().length, 1);
  assert.equal(BeanVM.find('A').name, '豆A');
  assert.equal(BeanVM.find('A').remainGrams, 82);
  assert.equal(BeanVM.find('A').imageUri, 'file:///bean_a.jpg');
  assert.equal(BeanVM.find('C'), null);
  assert.equal(CoffeeLogVM.logs().length, 1);
  assert.equal(CoffeeLogVM.find('L1').doseGrams, 18);
  assert.equal(CoffeeLogVM.find('L1').imageUri, 'file:///log_l1.jpg');
  assert.deepEqual(removed, []);
  assert.deepEqual(backing, storeBefore);
  assert.deepEqual({
    beanData: ram.get('beanData'),
    logData: ram.get('coffeeLogData'),
    beanRev: ram.get('beanRevision'),
    logRev: ram.get('coffeeLogRevision')
  }, memoryBefore);
  assert.equal(saves.length, 7);
  assert.equal(ram.get('libraryState'), 2);

  f.failSave(null);
  assert.equal(await BeanVM.deduct('A', 2), true);
  assert.equal(BeanVM.find('A').remainGrams, 80);
  assert.equal(await CoffeeLogVM.add(makeLog('L2', 'A', 10, { imageUri: 'file:///new_log.jpg' })), true);
  assert.equal(BeanVM.find('A').remainGrams, 70);
  assert.equal(CoffeeLogVM.logs().length, 2);
  assert.ok(ram.get('beanRevision') > memoryBefore.beanRev);
  assert.deepEqual(removed, []);
  assert.equal(saves.length, 9);
});

test('豆子替换/删除成功后仅无引用旧图才删除', async t => {
  const beans = BeanCodec.encodeList([
    makeBean('A', { imageUri: 'file:///old_a.jpg' }),
    makeBean('B', { imageUri: 'file:///old_b.jpg' }),
    makeBean('C', { imageUri: 'file:///old_c.jpg' }),
    makeBean('D', { imageUri: 'file:///old_d.jpg' }),
    makeBean('E', { imageUri: 'file:///old_e.jpg' })
  ]);
  const logs = CoffeeLogCodec.encodeList([
    makeLog('L1', '', 0, { drinkName: '拿铁', imageUri: 'file:///old_b.jpg' }),
    makeLog('L2', '', 0, { drinkName: '美式', imageUri: 'file:///old_d.jpg' })
  ]);
  const f = fixture(t, { beans, logs });
  await f.ready();
  const { BeanVM, CoffeeLogVM, removed } = f;

  assert.equal(await BeanVM.upsert(makeBean('A', { imageUri: 'file:///new_a.jpg' }), true), true);
  assert.deepEqual(removed, ['file:///old_a.jpg']);
  removed.length = 0;

  assert.equal(await BeanVM.upsert(makeBean('B', { imageUri: 'file:///new_b.jpg' }), true), true);
  assert.deepEqual(removed, []);

  assert.equal(await BeanVM.upsert(makeBean('E', { name: 'E2', imageUri: 'file:///old_e.jpg' }), true), true);
  assert.deepEqual(removed, []);

  assert.equal(await BeanVM.remove('C'), true);
  assert.deepEqual(removed, ['file:///old_c.jpg']);
  removed.length = 0;

  assert.equal(await BeanVM.remove('D'), true);
  assert.deepEqual(removed, []);
  assert.equal(BeanVM.find('D'), null);

  assert.equal(await CoffeeLogVM.remove('L2'), true);
  assert.deepEqual(removed, ['file:///old_d.jpg']);
});

test('咖啡记录换图/删除成功后仅无引用旧图才删除', async t => {
  const beans = BeanCodec.encodeList([
    makeBean('A', { imageUri: 'file:///shared_bean_log.jpg' }),
    makeBean('B', { imageUri: 'file:///other_bean.jpg' })
  ]);
  const logs = CoffeeLogCodec.encodeList([
    makeLog('L1', '', 0, { drinkName: '拿铁', imageUri: 'file:///old_l1.jpg' }),
    makeLog('L2', '', 0, { drinkName: '美式', imageUri: 'file:///old_l2.jpg' }),
    makeLog('L3', '', 0, { drinkName: '澳白', imageUri: 'file:///old_l3.jpg' }),
    makeLog('L4', '', 0, { drinkName: '冷萃', imageUri: 'file:///shared_logs.jpg' }),
    makeLog('L5', '', 0, { drinkName: '摩卡', imageUri: 'file:///shared_logs.jpg' }),
    makeLog('L6', '', 0, { drinkName: '脏咖', imageUri: 'file:///shared_bean_log.jpg' }),
    makeLog('L7', '', 0, { drinkName: '手冲', imageUri: 'file:///old_same.jpg' })
  ]);
  const f = fixture(t, { beans, logs });
  await f.ready();
  const { CoffeeLogVM, removed } = f;

  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L1'), {
    imageUri: 'file:///new_l1.jpg'
  })), true);
  assert.deepEqual(removed, ['file:///old_l1.jpg']);
  removed.length = 0;

  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L6'), {
    imageUri: 'file:///new_l6.jpg'
  })), true);
  assert.deepEqual(removed, []);

  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L7'), {
    note: '仅改备注'
  })), true);
  assert.deepEqual(removed, []);

  assert.equal(await CoffeeLogVM.remove('L3'), true);
  assert.deepEqual(removed, ['file:///old_l3.jpg']);
  removed.length = 0;

  assert.equal(await CoffeeLogVM.remove('L2'), true);
  assert.deepEqual(removed, ['file:///old_l2.jpg']);
  removed.length = 0;

  assert.equal(await CoffeeLogVM.remove('L4'), true);
  assert.deepEqual(removed, []);
  assert.equal(await CoffeeLogVM.remove('L5'), true);
  assert.deepEqual(removed, ['file:///shared_logs.jpg']);
});

test('已删豆子的历史记录保留快照与用量，编辑删除不触碰库存', async t => {
  const beans = BeanCodec.encodeList([
    makeBean('A', { name: '耶加', grams: 200, remainGrams: 82 }),
    makeBean('B', { name: '豆B', grams: 200, remainGrams: 100 })
  ]);
  const logs = CoffeeLogCodec.encodeList([
    makeLog('L1', 'A', 18, { beanName: '耶加', imageUri: 'file:///log_l1.jpg' })
  ]);
  const f = fixture(t, { beans, logs });
  await f.ready();
  const { BeanVM, CoffeeLogVM, removed } = f;

  assert.equal(await BeanVM.remove('A'), true);
  assert.equal(BeanVM.find('A'), null);
  const history = CoffeeLogVM.find('L1');
  assert.ok(history);
  assert.equal(history.beanId, 'A');
  assert.equal(history.beanName, '耶加');
  assert.equal(history.doseGrams, 18);

  const edited = cloneLog(history, { note: '旧豆记录', drinkName: '拿铁2' });
  assert.equal(await CoffeeLogVM.update(edited), true);
  const afterEdit = CoffeeLogVM.find('L1');
  assert.equal(afterEdit.beanId, 'A');
  assert.equal(afterEdit.beanName, '耶加');
  assert.equal(afterEdit.doseGrams, 18);
  assert.equal(afterEdit.note, '旧豆记录');
  assert.equal(afterEdit.drinkName, '拿铁2');
  assert.equal(BeanVM.find('A'), null);
  assert.equal(BeanVM.find('B').remainGrams, 100);

  assert.equal(await CoffeeLogVM.remove('L1'), true);
  assert.equal(CoffeeLogVM.logs().length, 0);
  assert.deepEqual(removed, ['file:///log_l1.jpg']);
  assert.equal(BeanVM.find('B').remainGrams, 100);
});

test('ImageDraft 取消、过期令牌与迟到结果回收草稿文件', async t => {
  const { ImageDraft, removed } = imageDraftFixture(t);
  const draft = new ImageDraft();
  const t1 = draft.begin();
  assert.equal(typeof t1, 'number');
  assert.ok(t1 > 0);
  assert.equal(draft.accept(t1, ''), false);
  assert.deepEqual(removed, []);
  assert.equal(draft.accept(t1, 'draft1.jpg'), true);
  assert.equal(draft.accept(0, 'stale0.jpg'), false);
  assert.deepEqual(removed, ['stale0.jpg']);
  removed.length = 0;

  assert.equal(draft.accept(t1, 'draft2.jpg'), true);
  assert.deepEqual(removed, ['draft1.jpg']);
  removed.length = 0;

  draft.clear();
  assert.deepEqual(removed, ['draft2.jpg']);
  removed.length = 0;
  assert.equal(draft.accept(t1, 'late-clear.jpg'), false);
  assert.deepEqual(removed, ['late-clear.jpg']);
  removed.length = 0;

  const t2 = draft.begin();
  assert.notEqual(t2, t1);
  const t3 = draft.begin();
  assert.notEqual(t3, t2);
  assert.equal(draft.accept(t2, 'late-old-token.jpg'), false);
  assert.deepEqual(removed, ['late-old-token.jpg']);
  removed.length = 0;
  assert.equal(draft.accept(t3, 'fresh.jpg'), true);
  assert.deepEqual(removed, []);

  draft.dispose();
  assert.deepEqual(removed, ['fresh.jpg']);
  removed.length = 0;
  assert.equal(draft.accept(t3, 'late-dispose.jpg'), false);
  assert.deepEqual(removed, ['late-dispose.jpg']);
  removed.length = 0;
  const afterDispose = draft.begin();
  assert.equal(draft.accept(afterDispose, 'after-dispose.jpg'), false);
  assert.deepEqual(removed, ['after-dispose.jpg']);
});

test('ImageDraft 提交中离页：成功不删已入库图，失败按是否离页决定回收', async t => {
  const { ImageDraft, removed } = imageDraftFixture(t);

  const success = new ImageDraft();
  const sTok = success.begin();
  assert.equal(success.accept(sTok, 'committed.jpg'), true);
  success.saving();
  assert.equal(success.accept(sTok, 'late-save.jpg'), false);
  const blocked = success.begin();
  assert.equal(success.accept(blocked, 'late-blocked.jpg'), false);
  success.dispose();
  assert.ok(!removed.includes('committed.jpg'));
  success.settle(true);
  assert.ok(!removed.includes('committed.jpg'));
  assert.ok(removed.includes('late-save.jpg'));
  assert.ok(removed.includes('late-blocked.jpg'));
  success.dispose();
  assert.ok(!removed.includes('committed.jpg'));
  removed.length = 0;

  const failedLeave = new ImageDraft();
  const fTok = failedLeave.begin();
  assert.equal(failedLeave.accept(fTok, 'failed-draft.jpg'), true);
  failedLeave.saving();
  failedLeave.dispose();
  assert.deepEqual(removed, []);
  failedLeave.settle(false);
  assert.deepEqual(removed, ['failed-draft.jpg']);
  removed.length = 0;

  const retry = new ImageDraft();
  const rTok = retry.begin();
  assert.equal(retry.accept(rTok, 'retry-old.jpg'), true);
  retry.saving();
  retry.settle(false);
  assert.deepEqual(removed, []);
  const rTok2 = retry.begin();
  assert.equal(retry.accept(rTok, 'stale-retry.jpg'), false);
  assert.deepEqual(removed, ['stale-retry.jpg']);
  assert.equal(retry.accept(rTok2, 'retry-new.jpg'), true);
  assert.ok(removed.includes('retry-old.jpg'));
  assert.ok(!removed.includes('retry-new.jpg'));
});

test('find/beans/logs 返回副本：调用方修改后保存失败不污染已提交数据', async t => {
  const f = fixture(t);
  await f.ready();
  const event = new StorageEvent('2026-01-01 08:00', true, false);
  assert.equal(await f.BeanVM.upsert(makeBean('A', {
    name: '原豆', grams: 200, remainGrams: 200, processes: [1, 2],
    flavors: ['柑橘', '茉莉'], storageEvents: [event]
  }), false), true);
  assert.equal(await f.CoffeeLogVM.add(makeLog('L1', 'A', 50, {
    beanName: '原豆', note: '早先提交'
  })), true);
  assert.equal(f.BeanVM.find('A').remainGrams, 150);
  const committedBacking = { beans: f.backing.beans, logs: f.backing.logs };
  const committedData = {
    beanData: f.ram.get('beanData'),
    logData: f.ram.get('coffeeLogData'),
    beanRev: f.ram.get('beanRevision'),
    logRev: f.ram.get('coffeeLogRevision')
  };

  const foundBean = f.BeanVM.find('A');
  foundBean.name = '改自find';
  foundBean.remainGrams = 140;
  foundBean.processes.push(4);
  foundBean.flavors[0] = '篡改风味';
  foundBean.storageEvents[0].at = '篡改时间';
  foundBean.storageEvents.push(new StorageEvent('2026-01-02 09:00', false, true));
  const listedBeans = f.BeanVM.beans();
  listedBeans[0].name = '改自beans';
  listedBeans[0].grams = 99;
  listedBeans[0].processes.length = 0;
  listedBeans[0].flavors.push('列表篡改');
  listedBeans[0].storageEvents.pop();
  listedBeans.push(makeBean('B'));

  const foundLog = f.CoffeeLogVM.find('L1');
  foundLog.note = '改自find';
  foundLog.doseGrams = 60;
  foundLog.beanName = '假豆';
  const listedLogs = f.CoffeeLogVM.logs();
  listedLogs[0].note = '改自logs';
  listedLogs[0].doseGrams = 1;
  listedLogs.push(makeLog('L2', 'A', 1));

  f.failSave(new Error('disk full'));
  f.saves.length = 0;
  assert.equal(await f.BeanVM.upsert(foundBean, true), false);
  assert.equal(await f.CoffeeLogVM.update(foundLog), false);
  assert.equal(f.saves.length, 2);
  assert.deepEqual({ beans: f.backing.beans, logs: f.backing.logs }, committedBacking);
  assert.deepEqual({
    beanData: f.ram.get('beanData'),
    logData: f.ram.get('coffeeLogData'),
    beanRev: f.ram.get('beanRevision'),
    logRev: f.ram.get('coffeeLogRevision')
  }, committedData);

  const bean = f.BeanVM.find('A');
  assert.equal(bean.name, '原豆');
  assert.equal(bean.remainGrams, 150);
  assert.deepEqual(bean.processes, [1, 2]);
  assert.deepEqual(bean.flavors, ['柑橘', '茉莉']);
  assert.equal(bean.storageEvents.length, 1);
  assert.equal(bean.storageEvents[0].at, '2026-01-01 08:00');
  assert.equal(bean.storageEvents[0].opened, true);
  assert.equal(bean.storageEvents[0].refrigerated, false);
  const allBeans = f.BeanVM.beans();
  assert.equal(allBeans.length, 1);
  assert.equal(allBeans[0].name, '原豆');
  assert.equal(allBeans[0].grams, 200);
  assert.deepEqual(allBeans[0].processes, [1, 2]);
  assert.deepEqual(allBeans[0].flavors, ['柑橘', '茉莉']);
  assert.equal(allBeans[0].storageEvents.length, 1);
  assert.equal(allBeans[0].storageEvents[0].at, '2026-01-01 08:00');

  const log = f.CoffeeLogVM.find('L1');
  assert.equal(log.note, '早先提交');
  assert.equal(log.doseGrams, 50);
  assert.equal(log.beanName, '原豆');
  const allLogs = f.CoffeeLogVM.logs();
  assert.equal(allLogs.length, 1);
  assert.equal(allLogs[0].note, '早先提交');
  assert.equal(allLogs[0].doseGrams, 50);
});

test('记录扣减先于同豆旧对象修改时，旧对象不能覆盖最新库存', async t => {
  const f = fixture(t);
  await f.ready();
  assert.equal(await f.BeanVM.upsert(makeBean('A', {
    name: '原豆', grams: 200, remainGrams: 100
  }), false), true);
  const staleBean = f.BeanVM.find('A');
  staleBean.name = '旧对象修改';
  const addPromise = f.CoffeeLogVM.add(makeLog('L1', 'A', 18));
  const oldPromise = f.BeanVM.upsert(staleBean, true);
  const [addOk, oldOk] = await Promise.all([addPromise, oldPromise]);
  assert.equal(addOk, true);
  const current = f.BeanVM.find('A');
  assert.equal(current.remainGrams, 82);
  assert.equal(current.name, oldOk ? '旧对象修改' : '原豆');
  assert.equal(f.CoffeeLogVM.find('L1').doseGrams, 18);
  assert.equal(f.CoffeeLogVM.logs().length, 1);
  const savedBean = BeanCodec.decodeList(f.backing.beans).find(bean => bean.id === 'A');
  assert.equal(savedBean.remainGrams, 82);
  const savedLogs = CoffeeLogCodec.decodeList(f.backing.logs);
  assert.equal(savedLogs.length, 1);
  assert.equal(savedLogs[0].doseGrams, 18);
});

test('真实关联豆记录用量为 0 或 0.0000001 时新建与更新均失败且不改数据', async t => {
  const f = fixture(t);
  await f.ready();
  assert.equal(await f.BeanVM.upsert(makeBean('A', {
    name: '原豆', grams: 200, remainGrams: 100
  }), false), true);
  assert.equal(await f.CoffeeLogVM.add(makeLog('L1', 'A', 18, {
    beanName: '原豆', note: '原备注'
  })), true);
  assert.equal(f.BeanVM.find('A').remainGrams, 82);
  const baselineLog = f.CoffeeLogVM.find('L1');
  const baselineBacking = { beans: f.backing.beans, logs: f.backing.logs };
  const baselineData = {
    beanData: f.ram.get('beanData'),
    logData: f.ram.get('coffeeLogData'),
    beanRev: f.ram.get('beanRevision'),
    logRev: f.ram.get('coffeeLogRevision')
  };
  f.saves.length = 0;
  for (const dose of [0, 0.0000001]) {
    assert.equal(await f.CoffeeLogVM.add(makeLog(`new-${dose}`, 'A', dose, {
      beanName: '原豆'
    })), false);
    assert.equal(await f.CoffeeLogVM.update(cloneLog(baselineLog, {
      doseGrams: dose, note: `更新-${dose}`
    })), false);
  }
  assert.equal(f.saves.length, 0);
  assert.equal(f.BeanVM.find('A').remainGrams, 82);
  assert.equal(f.CoffeeLogVM.logs().length, 1);
  const log = f.CoffeeLogVM.find('L1');
  assert.equal(log.doseGrams, 18);
  assert.equal(log.note, '原备注');
  assert.equal(log.beanName, '原豆');
  assert.deepEqual({ beans: f.backing.beans, logs: f.backing.logs }, baselineBacking);
  assert.deepEqual({
    beanData: f.ram.get('beanData'),
    logData: f.ram.get('coffeeLogData'),
    beanRev: f.ram.get('beanRevision'),
    logRev: f.ram.get('coffeeLogRevision')
  }, baselineData);
  assert.deepEqual(f.removed, []);
});

test('记录索引：直接 raw 冷/热解码计数与变更失效', async t => {
  const raw1 = CoffeeLogCodec.encodeList([
    makeLog('L1', '', 0, { date: '2026-01-10', time: '08:00', caffeineMg: 75 }),
    makeLog('L2', '', 0, { date: '2026-01-11', time: '09:00', caffeineMg: 90 })
  ]);
  const raw2 = CoffeeLogCodec.encodeList([
    makeLog('L3', '', 0, { date: '2026-02-01', time: '10:00' })
  ]);
  const f = fixture(t);
  f.ram.set('coffeeLogData', raw1);
  const original = CoffeeLogCodec.decodeList;
  let decodes = 0;
  CoffeeLogCodec.decodeList = function (value) {
    decodes++;
    return original.call(this, value);
  };
  try {
    assert.equal(f.CoffeeLogVM.logs().length, 2);
    assert.equal(f.CoffeeLogVM.daySummary('2026-01-10').totals.caffeineMg, 75);
    assert.equal(f.CoffeeLogVM.hasLog('2026-01-11'), true);
    assert.equal(f.CoffeeLogVM.forDate('2026-01-10').length, 1);
    assert.equal(f.CoffeeLogVM.between('2026-01-01', '2026-01-31').length, 2);
    assert.equal(f.CoffeeLogVM.find('L2').id, 'L2');
    assert.equal(decodes, 1);
    f.ram.set('coffeeLogData', raw1);
    assert.equal(f.CoffeeLogVM.logs().length, 2);
    assert.equal(decodes, 1);
    f.ram.set('coffeeLogData', raw2);
    assert.equal(f.CoffeeLogVM.daySummary('2026-02-01').totals.count, 1);
    assert.equal(f.CoffeeLogVM.hasLog('2026-01-10'), false);
    assert.equal(decodes, 2);
    f.ram.set('coffeeLogData', 'corrupt');
    assert.deepEqual(f.CoffeeLogVM.logs(), []);
    assert.ok(decodes > 2);
    f.ram.set('coffeeLogData', raw1);
    assert.equal(f.CoffeeLogVM.logs().length, 2);
  } finally {
    CoffeeLogCodec.decodeList = original;
  }
});

test('LibraryVM 加载复用严格校验解码，首屏不再二次解码', async t => {
  const rawLogs = CoffeeLogCodec.encodeList([
    makeLog('L1', '', 0, { date: '2026-01-31', time: '08:00' }),
    makeLog('L2', '', 0, { date: '2026-02-01', time: '09:00' }),
    makeLog('L3', '', 0, { date: '2026-02-28', time: '10:00' })
  ]);
  const f = fixture(t, { logs: rawLogs });
  const original = CoffeeLogCodec.decodeList;
  let decodes = 0;
  CoffeeLogCodec.decodeList = function (value) {
    decodes++;
    return original.call(this, value);
  };
  try {
    assert.equal(await f.LibraryVM.load(), true);
    assert.equal(decodes, 1);
    assert.equal(f.CoffeeLogVM.logs().length, 3);
    assert.equal(f.CoffeeLogVM.daySummary('2026-02-01').totals.count, 1);
    assert.equal(f.CoffeeLogVM.forDate('2026-02-01').length, 1);
    assert.equal(f.CoffeeLogVM.between('2026-02-01', '2026-02-28').length, 2);
    assert.equal(decodes, 1);
  } finally {
    CoffeeLogCodec.decodeList = original;
  }
});

test('daySummary 首末杯/贴纸与跨月排序（空时间、同时间稳定）', async t => {
  const logs = [
    makeLog('prev', '', 0, {
      date: '2026-01-31', time: '23:00', caffeineMg: 10, imageUri: 'file:///prev.png'
    }),
    makeLog('empty-first', '', 0, { date: '2026-02-01', time: '', caffeineMg: 1 }),
    makeLog('a0800', '', 0, { date: '2026-02-01', time: '08:00', caffeineMg: 2 }),
    makeLog('late', '', 0, {
      date: '2026-02-01', time: '18:00', caffeineMg: 4,
      imageUri: 'file:///late.png', imageScale: 1.25
    }),
    makeLog('b0800', '', 0, {
      date: '2026-02-01', time: '08:00', caffeineMg: 3, imageUri: 'file:///same.png'
    }),
    makeLog('empty-last', '', 0, { date: '2026-02-01', time: '', caffeineMg: 5 }),
    makeLog('tie1', '', 0, { date: '2026-02-02', time: '10:00', imageUri: 'file:///tie1.png' }),
    makeLog('tie2', '', 0, { date: '2026-02-02', time: '10:00', imageUri: 'file:///tie2.png' }),
    makeLog('only-empty', '', 0, { date: '2026-02-03', time: '', caffeineMg: 8 }),
    makeLog('feb-end', '', 0, { date: '2026-02-28', time: '12:00' }),
    makeLog('next', '', 0, { date: '2026-03-01', time: '07:00' })
  ];
  const f = fixture(t);
  f.ram.set('coffeeLogData', CoffeeLogCodec.encodeList(logs));
  const { CoffeeLogVM } = f;

  assert.deepEqual(CoffeeLogVM.logs().map(log => log.id), logs.map(log => log.id));
  const feb1 = CoffeeLogVM.daySummary('2026-02-01');
  assert.equal(feb1.totals.count, 5);
  assert.equal(feb1.totals.caffeineMg, 15);
  assert.equal(feb1.firstCup, '08:00');
  assert.equal(feb1.lastCup, '18:00');
  assert.equal(feb1.sticker.id, 'late');
  assert.equal(feb1.sticker.imageUri, 'file:///late.png');
  assert.equal(feb1.sticker.imageScale, 1.25);
  const none = CoffeeLogVM.daySummary('2026-02-04');
  assert.equal(none.totals.count, 0);
  assert.equal(none.firstCup, '');
  assert.equal(none.sticker, null);
  const onlyEmpty = CoffeeLogVM.daySummary('2026-02-03');
  assert.equal(onlyEmpty.firstCup, '');
  assert.equal(onlyEmpty.lastCup, '');
  assert.equal(CoffeeLogVM.daySummary('2026-02-02').sticker.id, 'tie1');
  assert.equal(CoffeeLogVM.hasLog('2026-02-01'), true);
  assert.equal(CoffeeLogVM.hasLog('2026-02-29'), false);
  assert.deepEqual(CoffeeLogVM.forDate('2026-02-01').map(log => log.id),
    ['late', 'a0800', 'b0800', 'empty-first', 'empty-last']);
  assert.deepEqual(CoffeeLogVM.between('2026-02-01', '2026-02-28').map(log => log.id),
    ['feb-end', 'only-empty', 'tie1', 'tie2', 'late', 'a0800', 'b0800',
      'empty-first', 'empty-last']);
  assert.deepEqual(CoffeeLogVM.between('2026-02-28', '2026-02-01'), []);
  assert.deepEqual(CoffeeLogVM.between('2025-12-01', '2026-01-31').map(log => log.id), ['prev']);
});

test('记录增改删失效与保存后读取复用校验解码', async t => {
  const raw = CoffeeLogCodec.encodeList([
    makeLog('L1', '', 0, {
      date: '2026-04-15', time: '08:00', caffeineMg: 10,
      imageUri: 'file:///l1.png', imageScale: 1.1
    }),
    makeLog('L2', '', 0, { date: '2026-04-15', time: '12:00', caffeineMg: 20 })
  ]);
  const f = fixture(t, { logs: raw });
  await f.ready();
  const { CoffeeLogVM } = f;
  const original = CoffeeLogCodec.decodeList;
  let decodes = 0;
  CoffeeLogCodec.decodeList = function (value) {
    decodes++;
    return original.call(this, value);
  };
  try {
    const initial = CoffeeLogVM.daySummary('2026-04-15');
    assert.equal(initial.totals.count, 2);
    assert.equal(initial.sticker.id, 'L1');
    assert.equal(decodes, 0);

    assert.equal(await CoffeeLogVM.add(makeLog('L3', '', 0, {
      date: '2026-04-15', time: '09:00', caffeineMg: 30, imageUri: 'file:///l3.png'
    })), true);
    const afterAdd = decodes;
    assert.ok(afterAdd > 0);
    const added = CoffeeLogVM.daySummary('2026-04-15');
    assert.equal(added.totals.count, 3);
    assert.equal(added.totals.caffeineMg, 60);
    assert.equal(added.firstCup, '08:00');
    assert.equal(added.lastCup, '12:00');
    assert.equal(added.sticker.id, 'L3');
    assert.deepEqual(CoffeeLogVM.forDate('2026-04-15').map(log => log.id), ['L2', 'L3', 'L1']);
    assert.equal(decodes, afterAdd);

    const base = CoffeeLogVM.find('L3');
    assert.equal(await CoffeeLogVM.update(cloneLog(base, {
      time: '13:00', caffeineMg: 35, imageUri: 'file:///l3-new.png', imageScale: 1.05
    })), true);
    const updated = CoffeeLogVM.daySummary('2026-04-15');
    assert.equal(updated.totals.caffeineMg, 65);
    assert.equal(updated.lastCup, '13:00');
    assert.equal(updated.sticker.imageUri, 'file:///l3-new.png');
    assert.deepEqual(CoffeeLogVM.forDate('2026-04-15').map(log => log.id), ['L3', 'L2', 'L1']);
    assert.equal(CoffeeLogVM.find('L3').caffeineMg, 35);

    assert.equal(await CoffeeLogVM.remove('L3'), true);
    const removed = CoffeeLogVM.daySummary('2026-04-15');
    assert.equal(removed.totals.count, 2);
    assert.equal(removed.sticker.id, 'L1');
    assert.equal(removed.lastCup, '12:00');
    assert.equal(await CoffeeLogVM.remove('L2'), true);
    assert.equal(await CoffeeLogVM.remove('L1'), true);
    assert.equal(CoffeeLogVM.hasLog('2026-04-15'), false);
    const empty = CoffeeLogVM.daySummary('2026-04-15');
    assert.equal(empty.totals.count, 0);
    assert.equal(empty.sticker, null);
    assert.deepEqual(CoffeeLogVM.logs(), []);
  } finally {
    CoffeeLogCodec.decodeList = original;
  }
});

test('记录索引与汇总公开返回值隔离', async t => {
  const date = '2026-06-10';
  const raw = CoffeeLogCodec.encodeList([
    makeLog('A', '', 0, {
      date, time: '08:00', caffeineMg: 75, imageUri: 'file:///a.png', imageScale: 1.1, note: 'A原'
    }),
    makeLog('B', '', 0, { date, time: '09:30', caffeineMg: 90, note: 'B原' })
  ]);
  const f = fixture(t, { logs: raw });
  await f.ready();
  const { CoffeeLogVM } = f;

  const all = CoffeeLogVM.logs();
  all[0].note = 'bad';
  all.pop();
  const day = CoffeeLogVM.forDate(date);
  day[0].note = 'bad';
  day.length = 0;
  const range = CoffeeLogVM.between('2026-06-01', '2026-06-30');
  range[0].caffeineMg = 999;
  const found = CoffeeLogVM.find('A');
  found.note = 'bad';
  found.imageUri = 'bad.png';
  const summary = CoffeeLogVM.daySummary(date);
  summary.totals.caffeineMg = 9999;
  summary.sticker.note = 'bad';
  summary.sticker.imageUri = 'bad.png';
  summary.sticker.imageScale = 0.6;

  assert.deepEqual(CoffeeLogVM.logs().map(log => log.id), ['A', 'B']);
  assert.equal(CoffeeLogVM.logs()[0].note, 'A原');
  assert.deepEqual(CoffeeLogVM.forDate(date).map(log => log.id), ['B', 'A']);
  assert.equal(CoffeeLogVM.forDate(date)[1].note, 'A原');
  assert.equal(CoffeeLogVM.between('2026-06-01', '2026-06-30')[0].caffeineMg, 90);
  assert.equal(CoffeeLogVM.find('A').note, 'A原');
  assert.equal(CoffeeLogVM.find('A').imageUri, 'file:///a.png');
  const fresh = CoffeeLogVM.daySummary(date);
  assert.notEqual(fresh.sticker, summary.sticker);
  assert.equal(fresh.totals.caffeineMg, 165);
  assert.equal(fresh.sticker.note, 'A原');
  assert.equal(fresh.sticker.imageUri, 'file:///a.png');
  assert.equal(fresh.sticker.imageScale, 1.1);
  const total = CoffeeLogVM.totalForDate(date);
  total.caffeineMg = 1;
  assert.equal(CoffeeLogVM.totalForDate(date).caffeineMg, 165);
});

test('LibraryVM 加载双方递增，成功保存仅更新实际变化一侧', async t => {
  const beans = BeanCodec.encodeList([
    makeBean('A', { name: '甲', grams: 200, remainGrams: 100 })
  ]);
  const logs = CoffeeLogCodec.encodeList([
    makeLog('L1', '', 0, { date: '2026-05-01', note: '原' })
  ]);
  const f = fixture(t, { beans, logs });
  await f.ready();
  const { BeanVM, CoffeeLogVM, ram } = f;

  const baseBeanRev = ram.get('beanRevision');
  const baseLogRev = ram.get('coffeeLogRevision');
  assert.equal(baseBeanRev, 1);
  assert.equal(baseLogRev, 1);

  assert.equal(await CoffeeLogVM.update(cloneLog(CoffeeLogVM.find('L1'), {
    note: '改'
  })), true);
  assert.equal(ram.get('beanRevision'), baseBeanRev);
  assert.equal(ram.get('coffeeLogRevision'), baseLogRev + 1);

  const bean = BeanVM.find('A');
  bean.name = '乙';
  assert.equal(await BeanVM.upsert(bean, true), true);
  assert.equal(ram.get('beanRevision'), baseBeanRev + 1);
  assert.equal(ram.get('coffeeLogRevision'), baseLogRev + 1);

  assert.equal(await CoffeeLogVM.add(makeLog('L2', '', 0, { date: '2026-05-01' })), true);
  assert.equal(ram.get('beanRevision'), baseBeanRev + 1);
  assert.equal(ram.get('coffeeLogRevision'), baseLogRev + 2);

  assert.equal(await BeanVM.deduct('A', 5), true);
  assert.equal(ram.get('beanRevision'), baseBeanRev + 2);
  assert.equal(ram.get('coffeeLogRevision'), baseLogRev + 2);

  assert.equal(await CoffeeLogVM.remove('L2'), true);
  assert.equal(ram.get('beanRevision'), baseBeanRev + 2);
  assert.equal(ram.get('coffeeLogRevision'), baseLogRev + 3);

  assert.equal(await CoffeeLogVM.add(makeLog('L3', 'A', 10, { date: '2026-05-02' })), true);
  assert.equal(ram.get('beanRevision'), baseBeanRev + 3);
  assert.equal(ram.get('coffeeLogRevision'), baseLogRev + 4);
});

test('BeanVM 同 raw 重复查询仅解码一次且嵌套结果隔离', async t => {
  const raw = BeanCodec.encodeList([
    makeBean('A', { name: '甲', grams: 200, remainGrams: 180, processes: [1, 2],
      flavors: ['柑橘', '茉莉'],
      storageEvents: [new StorageEvent('2026-02-01 08:00', true, false)] })
  ]);
  const f = fixture(t, { beans: raw });
  await f.ready();
  const original = BeanCodec.decodeList;
  let decodes = 0;
  BeanCodec.decodeList = function (value) {
    decodes++;
    return original.call(this, value);
  };
  try {
    const a = f.BeanVM.find('A');
    const b = f.BeanVM.find('A');
    assert.equal(f.BeanVM.beans().length, 1);
    assert.equal(f.BeanVM.totalCount(), 1);
    assert.equal(decodes, 1);
    assert.notEqual(a.processes, b.processes);
    assert.notEqual(a.flavors, b.flavors);
    assert.notEqual(a.storageEvents, b.storageEvents);
    assert.notEqual(a.storageEvents[0], b.storageEvents[0]);
    a.name = '改'; a.processes.push(4); a.flavors.push('篡改');
    a.storageEvents[0].at = '改时间';
    a.storageEvents.push(new StorageEvent('2026-02-02 08:00', false, true));
    const fresh = f.BeanVM.find('A');
    assert.equal(fresh.name, '甲');
    assert.deepEqual(fresh.processes, [1, 2]);
    assert.deepEqual(fresh.flavors, ['柑橘', '茉莉']);
    assert.equal(fresh.storageEvents.length, 1);
    assert.equal(fresh.storageEvents[0].at, '2026-02-01 08:00');
    assert.equal(decodes, 1);
  } finally {
    BeanCodec.decodeList = original;
  }
});

test('BeanCatalog 筛选排序不修改原始顺序', () => {
  const beans = [
    makeBean('10', { roast: 0, composition: 0, storageOpened: true, roastDate: '2026-03-01', grams: 100, remainGrams: 80 }),
    makeBean('2', { roast: 2, composition: 1, storageOpened: false, roastDate: '2026-01-01', grams: 200, remainGrams: 190 }),
    makeBean('9', { roast: 4, composition: 0, storageOpened: true, roastDate: '2025-12-31', grams: 50, remainGrams: 50 })
  ];
  const ids = beans.map(bean => bean.id);
  const selected = BeanCatalog.select(beans, BeanCatalog.SORT_REMAINING, 1, 1, 0);
  assert.deepEqual(selected.map(bean => bean.id), ['10', '9']);
  assert.notEqual(selected, beans);
  assert.deepEqual(beans.map(bean => bean.id), ids);
  assert.deepEqual(BeanCatalog.select(beans, BeanCatalog.SORT_ROAST_DATE, 0, 0, 3)
    .map(bean => bean.id), ['2']);
});

test('BeanVersionIndex 仅同 ID 修改换版本，删除与跨日换键', () => {
  const index = new BeanVersionIndex();
  const raw1 = BeanCodec.encodeList([
    makeBean('A', { name: '甲', grams: 100, remainGrams: 80 }),
    makeBean('B', { name: '乙', grams: 100, remainGrams: 90 })
  ]);
  index.update(raw1, BeanCodec.decodeList(raw1));
  const keyA = index.cardKey('A', '2026-01-01', 0);
  const keyB = index.cardKey('B', '2026-01-01', 1);
  assert.equal(index.versionOf('A'), 1);
  assert.equal(index.versionOf('B'), 2);

  const raw2 = BeanCodec.encodeList([
    makeBean('A', { name: '甲改', grams: 100, remainGrams: 70 }),
    makeBean('B', { name: '乙', grams: 100, remainGrams: 90 })
  ]);
  index.update(raw2, BeanCodec.decodeList(raw2));
  const keyA2 = index.cardKey('A', '2026-01-01', 0);
  assert.notEqual(keyA2, keyA);
  assert.equal(index.versionOf('B'), 2);
  assert.equal(index.cardKey('B', '2026-01-01', 1), keyB);
  assert.notEqual(index.cardKey('B', '2026-01-02', 1), keyB);
  assert.equal(index.versionOf('B'), 2);

  const raw3 = BeanCodec.encodeList([makeBean('A', { name: '甲改', grams: 100, remainGrams: 70 })]);
  index.update(raw3, BeanCodec.decodeList(raw3));
  assert.equal(index.versionOf('B'), 0);
  assert.equal(index.cardKey('A', '2026-01-01', 0), keyA2);
});

test('豆仓堆叠 160vp 映射与 0.5 吸附阈值', () => {
  assert.equal(BeanCatalog.nextStackProgress(0, 80, 160), 0.5);
  assert.equal(BeanCatalog.nextStackProgress(0, 160, 160), 1);
  assert.equal(BeanCatalog.nextStackProgress(0.5, -80, 160), 0);
  assert.equal(BeanCatalog.nextStackProgress(0.2, 999, 160), 1);
  assert.equal(BeanCatalog.nextStackProgress(0.2, -999, 160), 0);
  assert.equal(BeanCatalog.stackSnapTarget(0.49), 0);
  assert.equal(BeanCatalog.stackSnapTarget(0.5), 1);
  assert.equal(BeanCatalog.stackStepAt(0, 70, 208), 70);
  assert.equal(BeanCatalog.stackStepAt(0.5, 70, 208), 139);
  assert.equal(BeanCatalog.stackStepAt(1, 70, 208), 208);
});
