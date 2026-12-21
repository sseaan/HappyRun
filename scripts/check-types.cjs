// 对无 SDK 依赖的生产 TS 做真实 strict 类型检查；依赖 @kit 或平台文件的 .ts 列明并交给 ArkTS 构建。
// 检测到 HarmonyOS SDK 且 tsc >= 5.9 时，额外用真实 SDK 声明对全部生产 TS 执行 strict 全量检查。
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const etsRoot = path.join(root, 'entry/src/main/ets');
const tsc = process.env.TSC || 'tsc';
const MIN_SDK_TS = [5, 9];

function rel(file) {
  return path.relative(root, file).split(path.sep).join('/');
}

function walk(dir, ext, out = []) {
  if (!fs.existsSync(dir)) {
    return out;
  }
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === 'build' || entry.name === 'node_modules' || entry.name === 'oh_modules') {
      continue;
    }
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walk(full, ext, out);
    } else if (entry.name.endsWith(ext)) {
      out.push(full);
    }
  }
  return out;
}

function stripComments(text) {
  let out = '';
  let quote = '';
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    const next = text[i + 1];
    if (quote) {
      out += c;
      if (c === '\\') {
        out += next || '';
        i++;
      } else if (c === quote) {
        quote = '';
      }
      continue;
    }
    if (c === '"' || c === "'" || c === '`') {
      quote = c;
      out += c;
      continue;
    }
    if (c === '/' && next === '/') {
      while (i < text.length && text[i] !== '\n') {
        i++;
      }
      out += '\n';
      continue;
    }
    if (c === '/' && next === '*') {
      i += 2;
      while (i < text.length && !(text[i] === '*' && text[i + 1] === '/')) {
        i++;
      }
      i++;
      out += ' ';
      continue;
    }
    out += c;
  }
  return out;
}

function importsOf(text) {
  const cleaned = stripComments(text);
  const specs = new Set();
  const patterns = [
    /(?:^|\n)[ \t]*import\s+['"]([^'"]+)['"]/g,
    /(?:^|\n)[ \t]*(?:import|export)\b[^;'"]*?\bfrom\s*['"]([^'"]+)['"]/g,
    /\bimport\s*\(\s*['"]([^'"]+)['"]\s*\)/g
  ];
  for (const pattern of patterns) {
    for (const match of cleaned.matchAll(pattern)) {
      specs.add(match[1]);
    }
  }
  return Array.from(specs);
}

const files = walk(etsRoot, '.ts').sort();
if (files.length === 0) {
  console.error(`[types] 未找到生产 TS: ${rel(etsRoot)}`);
  process.exit(1);
}

const fileSet = new Set(files);
const graph = new Map();
const platform = new Map();

for (const file of files) {
  const deps = [];
  const external = [];
  for (const spec of importsOf(fs.readFileSync(file, 'utf8'))) {
    if (!spec.startsWith('.')) {
      external.push(spec);
      continue;
    }
    const raw = path.resolve(path.dirname(file), spec);
    if (raw.endsWith('.ets') || spec.endsWith('.ets')) {
      external.push(spec);
      continue;
    }
    const noExt = raw.replace(/\.(?:ts|js)$/, '');
    const hit = [raw, raw + '.ts', noExt + '.ts'].find(candidate => fileSet.has(candidate));
    if (hit) {
      deps.push(hit);
    } else if (fs.existsSync(noExt + '.ets')) {
      external.push(spec);
    } else {
      console.error(`[types] ${rel(file)}: 无法解析相对导入 ${spec}`);
      process.exit(1);
    }
  }
  graph.set(file, deps);
  if (external.length > 0) {
    platform.set(file, '直接导入 ' + Array.from(new Set(external)).join(', '));
  }
}

let changed = true;
while (changed) {
  changed = false;
  for (const file of files) {
    if (platform.has(file)) {
      continue;
    }
    for (const dep of graph.get(file)) {
      if (platform.has(dep)) {
        platform.set(file, `依赖 ${rel(dep)}`);
        changed = true;
        break;
      }
    }
  }
}

const checked = files.filter(file => !platform.has(file));
const delegated = files.filter(file => platform.has(file));
if (checked.length === 0) {
  console.error('[types] 没有可独立检查的生产 TS');
  process.exit(1);
}

function toPosix(file) {
  return file.split(path.sep).join('/');
}

function isDir(file) {
  try {
    return fs.statSync(file).isDirectory();
  } catch {
    return false;
  }
}

function isFile(file) {
  try {
    return fs.statSync(file).isFile();
  } catch {
    return false;
  }
}

function findGlobalDts(sdkHome) {
  const candidates = [
    'default/openharmony/ets/build-tools/ets-loader/declarations/global.d.ts',
    'default/openharmony/ets/api/@internal/full/global.d.ts',
    'default/openharmony/ets/api/global.d.ts',
    'default/openharmony/ets/global.d.ts',
    'default/hms/ets/api/@internal/full/global.d.ts',
    'default/hms/ets/api/global.d.ts',
    'default/hms/ets/global.d.ts',
    'default/global.d.ts',
    'global.d.ts'
  ];
  for (const candidate of candidates) {
    const full = path.join(sdkHome, candidate);
    if (isFile(full)) {
      return full;
    }
  }
  const defaultRoot = path.join(sdkHome, 'default');
  const skip = new Set(['node_modules', 'oh_modules', '.git']);
  function search(dir, depth) {
    if (!isDir(dir) || depth > 5) {
      return null;
    }
    const entries = fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name));
    for (const entry of entries) {
      if (entry.isFile() && entry.name === 'global.d.ts') {
        return path.join(dir, entry.name);
      }
    }
    for (const entry of entries) {
      if (!entry.isDirectory() || skip.has(entry.name)) {
        continue;
      }
      const hit = search(path.join(dir, entry.name), depth + 1);
      if (hit) {
        return hit;
      }
    }
    return null;
  }
  return search(defaultRoot, 0);
}

function resolveSdk() {
  const tried = [];
  for (const name of ['DEVECO_SDK_HOME', 'HOS_SDK_HOME']) {
    const raw = process.env[name];
    if (!raw || !raw.trim()) {
      continue;
    }
    const home = path.resolve(raw.trim());
    const dirs = [
      ['default/openharmony/ets/kits', path.join(home, 'default/openharmony/ets/kits')],
      ['default/hms/ets/kits', path.join(home, 'default/hms/ets/kits')],
      ['default/openharmony/ets/api', path.join(home, 'default/openharmony/ets/api')],
      ['default/hms/ets/api', path.join(home, 'default/hms/ets/api')]
    ];
    const missing = dirs.filter(([, full]) => !isDir(full)).map(([name]) => name);
    const globalDts = missing.length === 0 ? findGlobalDts(home) : null;
    if (missing.length === 0 && globalDts) {
      return {
        available: true,
        envName: name,
        home,
        ohKits: dirs[0][1],
        hmsKits: dirs[1][1],
        ohApi: dirs[2][1],
        hmsApi: dirs[3][1],
        globalDts
      };
    }
    if (missing.length === 0) {
      missing.push('global.d.ts');
    }
    tried.push(`${name}=${home}（缺少 ${missing.join(', ')}）`);
  }
  return { available: false, tried };
}

function parseVersion(text) {
  const match = /(\d+)\.(\d+)(?:\.(\d+))?/.exec(text || '');
  return match ? [Number(match[1]), Number(match[2]), Number(match[3] || 0)] : null;
}

function versionAtLeast(version, minimum) {
  if (!version) {
    return false;
  }
  for (let i = 0; i < Math.max(version.length, minimum.length); i++) {
    const a = version[i] || 0;
    const b = minimum[i] || 0;
    if (a !== b) {
      return a > b;
    }
  }
  return true;
}

function runSdkCheck(sdk, versionText) {
  const version = parseVersion(versionText);
  if (!versionAtLeast(version, MIN_SDK_TS)) {
    console.error(`[types] 检测到 HarmonyOS SDK（${sdk.home}），但 SDK 全量检查需要 TypeScript >= 5.9，当前 ${versionText || '未知'}；请安装 TypeScript 5.9+（CI 使用 typescript@5.9.3）`);
    return 1;
  }
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-check-types-'));
  const tsconfigPath = path.join(tmpDir, 'tsconfig.json');
  const tsconfig = {
    compilerOptions: {
      strict: true,
      noEmit: true,
      skipLibCheck: true,
      target: 'es2020',
      module: 'esnext',
      moduleResolution: 'bundler',
      lib: ['es2020', 'dom'],
      types: [],
      paths: {
        '@kit.*': [toPosix(path.join(sdk.ohKits, '@kit.*')), toPosix(path.join(sdk.hmsKits, '@kit.*'))],
        '@ohos.*': [toPosix(path.join(sdk.ohApi, '@ohos.*')), toPosix(path.join(sdk.hmsApi, '@ohos.*'))],
        '@hms.*': [toPosix(path.join(sdk.hmsApi, '@hms.*')), toPosix(path.join(sdk.ohApi, '@hms.*'))],
        '@system.*': [toPosix(path.join(sdk.ohApi, '@system.*')), toPosix(path.join(sdk.hmsApi, '@system.*'))]
      }
    },
    include: [toPosix(path.join(etsRoot, '**/*.ts'))],
    files: [toPosix(sdk.globalDts)]
  };
  let status = 0;
  try {
    fs.writeFileSync(tsconfigPath, JSON.stringify(tsconfig, null, 2) + '\n');
    console.log(`[types] SDK 全量检查（${files.length} 个生产 TS，源自 ${sdk.envName}=${sdk.home}）：`);
    console.log(`  global.d.ts: ${sdk.globalDts}`);
    execFileSync(tsc, [
      '--strict',
      '--noEmit',
      '--skipLibCheck',
      '--project', tsconfigPath
    ], { cwd: root, stdio: 'inherit' });
  } catch (error) {
    if (typeof error.status === 'number') {
      status = error.status || 1;
    } else {
      console.error(`[types] SDK 全量检查执行失败: ${error.message}`);
      status = 1;
    }
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
  if (status === 0) {
    console.log(`[types] OK: ${files.length} 个生产 TS SDK 全量严格检查通过`);
  }
  return status;
}

let version = '';
try {
  version = execFileSync(tsc, ['--version'], { cwd: root, encoding: 'utf8' }).trim();
} catch (error) {
  console.error(`[types] 无法运行 tsc (${tsc}): ${error.message}`);
  process.exit(1);
}

console.log(`[types] tsc: ${tsc}${version ? ` (${version})` : ''}`);
console.log(`[types] 平台无关生产 TS（${checked.length} 个，strict 类型检查）:`);
for (const file of checked) {
  console.log(`  ${rel(file)}`);
}
console.log(`[types] 平台/SDK 相关 TS（${delegated.length} 个，交由 ArkTS/hvigor 构建检查）:`);
for (const file of delegated) {
  console.log(`  ${rel(file)}（${platform.get(file)}）`);
}

try {
  execFileSync(tsc, [
    '--noEmit',
    '--strict',
    '--target', 'es2020',
    '--module', 'commonjs',
    '--lib', 'es2020,dom',
    '--skipLibCheck',
    ...checked.map(rel)
  ], { cwd: root, stdio: 'inherit' });
} catch (error) {
  process.exit(typeof error.status === 'number' ? error.status : 1);
}
console.log(`[types] OK: ${checked.length} 个平台无关生产 TS 类型检查通过`);

const sdk = resolveSdk();
if (!sdk.available) {
  const detail = sdk.tried.length > 0 ? sdk.tried.join('；') : '未设置 DEVECO_SDK_HOME / HOS_SDK_HOME';
  console.log(`[types] SDK 全量检查未运行：未找到完整 HarmonyOS SDK（${detail}）`);
  console.log('[types] 未运行说明：需要 DEVECO_SDK_HOME 或 HOS_SDK_HOME 指向包含 default/openharmony/ets/kits、default/hms/ets/kits、default/openharmony/ets/api、default/hms/ets/api 与 global.d.ts 的 SDK；当前仅完成平台无关 TS 检查');
  process.exit(0);
}

const sdkStatus = runSdkCheck(sdk, version);
process.exit(sdkStatus);
