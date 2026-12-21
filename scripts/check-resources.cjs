// 校验 string.json 的缺失、重复与未使用 key。
'use strict';
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const skipDirs = new Set(['.git', 'build', 'node_modules', 'oh_modules', '.preview']);

function rel(file) {
  return path.relative(root, file).split(path.sep).join('/');
}

function walk(dir, out = []) {
  if (!fs.existsSync(dir)) {
    return out;
  }
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (!skipDirs.has(entry.name)) {
        walk(path.join(dir, entry.name), out);
      }
    } else {
      out.push(path.join(dir, entry.name));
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

function main() {
  const all = walk(root);
  const stringFiles = all.filter(file =>
    /(^|\/)resources\/(?:.*\/)?element\/string\.json$/.test(rel(file))).sort();
  if (stringFiles.length === 0) {
    console.error('[resources] 未找到 string.json');
    process.exit(1);
  }
  const stringSet = new Set(stringFiles);
  const sourceFiles = all.filter(file =>
    /(^|\/)src\/main\/ets\/.*\.(?:ets|ts)$/.test(rel(file))).sort();
  const configFiles = all.filter(file => {
    const name = rel(file);
    return !stringSet.has(file) && /\.(?:json5|json)$/.test(name) &&
      (name.startsWith('AppScope/') || /(^|\/)src\/main\//.test(name));
  }).sort();

  const refs = new Map();
  function addRef(name, location) {
    if (!refs.has(name)) {
      refs.set(name, new Set());
    }
    refs.get(name).add(location);
  }

  for (const file of sourceFiles) {
    const text = stripComments(fs.readFileSync(file, 'utf8'));
    for (const match of text.matchAll(/\$r\(\s*(['"])app\.string\.([A-Za-z0-9_]+)\1/g)) {
      addRef(match[2], rel(file));
    }
  }
  for (const file of configFiles) {
    const raw = fs.readFileSync(file, 'utf8');
    const text = file.endsWith('.json5') ? stripComments(raw) : raw;
    for (const match of text.matchAll(/\$string:([A-Za-z0-9_]+)/g)) {
      addRef(match[1], rel(file));
    }
  }

  const defs = new Map();
  const duplicates = [];
  const invalid = [];
  for (const file of stringFiles) {
    let json;
    try {
      json = JSON.parse(fs.readFileSync(file, 'utf8'));
    } catch (error) {
      console.error(`[resources] JSON 解析失败 ${rel(file)}: ${error.message}`);
      process.exit(1);
    }
    if (!json || !Array.isArray(json.string)) {
      console.error(`[resources] 缺少 string 数组: ${rel(file)}`);
      process.exit(1);
    }
    const seen = new Set();
    for (const entry of json.string) {
      if (!entry || typeof entry.name !== 'string' || entry.name.length === 0) {
        invalid.push(rel(file));
        continue;
      }
      const name = entry.name;
      if (seen.has(name)) {
        duplicates.push({ name, file: rel(file) });
      }
      seen.add(name);
      if (!defs.has(name)) {
        defs.set(name, new Set());
      }
      defs.get(name).add(rel(file));
    }
  }

  const missing = Array.from(refs.keys()).filter(name => !defs.has(name)).sort();
  const unused = Array.from(defs.keys()).filter(name => !refs.has(name)).sort();
  duplicates.sort((a, b) => a.name.localeCompare(b.name) || a.file.localeCompare(b.file));

  console.log(`[resources] string.json: ${stringFiles.length} 个，key: ${defs.size}，引用: ${refs.size}`);
  let failed = false;
  if (missing.length > 0) {
    failed = true;
    console.error(`[resources] 缺失 ${missing.length} 个:`);
    for (const name of missing) {
      console.error(`  ${name} <- ${Array.from(refs.get(name)).sort().join(', ')}`);
    }
  }
  if (duplicates.length > 0) {
    failed = true;
    console.error(`[resources] 重复 ${duplicates.length} 个:`);
    for (const item of duplicates) {
      console.error(`  ${item.name} (${item.file})`);
    }
  }
  if (unused.length > 0) {
    failed = true;
    console.error(`[resources] 未使用 ${unused.length} 个:`);
    for (const name of unused) {
      console.error(`  ${name} (${Array.from(defs.get(name)).sort().join(', ')})`);
    }
  }
  if (invalid.length > 0) {
    failed = true;
    console.error(`[resources] 无效条目 ${invalid.length} 个: ${Array.from(new Set(invalid)).sort().join(', ')}`);
  }
  if (failed) {
    process.exit(1);
  }
  console.log('[resources] OK: 无缺失、无重复、无未使用');
}

main();
