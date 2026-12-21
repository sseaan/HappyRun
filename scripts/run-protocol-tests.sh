#!/usr/bin/env bash
# 协议层自测：把 tests/protocol 与 services/ble 编译成 JS 后用 node 跑。
#
# 优先使用 DevEco Studio 自带的 TypeScript（离线可用）；
# 找不到时回退到 npx（需要网络）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLE="$ROOT/entry/src/main/ets/services/ble"
DOMAIN="$ROOT/entry/src/main/ets/domain"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

TSC="${TSC:-}"
if [ -z "$TSC" ]; then
  if command -v tsc >/dev/null 2>&1; then
    TSC="$(command -v tsc)"
  elif [ -x "/Applications/DevEco-Studio.app/Contents/plugins/codelinter/node_modules/typescript/bin/tsc" ]; then
    TSC="/Applications/DevEco-Studio.app/Contents/plugins/codelinter/node_modules/typescript/bin/tsc"
  else
    TSC="npx"
  fi
fi

echo "tsc: $TSC"
compiler=("$TSC")
if [ "$TSC" = npx ]; then
  compiler+=(--yes --package=typescript@5 tsc)
fi
"${compiler[@]}" --target es2020 --module commonjs --strict false --skipLibCheck --outDir "$OUT" \
  "$ROOT/tests/protocol/frame.test.ts" \
  "$ROOT/tests/protocol/link.test.ts" \
  "$ROOT/tests/protocol/adv.test.ts" \
  "$BLE/pcm-frame.ts" \
  "$BLE/pcm-commands.ts" \
  "$BLE/pcm-link.ts" \
  "$BLE/ble-constants.ts" \
  "$BLE/ble-adv.ts" \
  "$BLE/ble-scan-match.ts" \
  "$BLE/ble-transport.ts" \
  "$BLE/loopback-ble-transport.ts" \
  "$DOMAIN/device-state.ts"

node "$OUT/tests/protocol/frame.test.js"
node "$OUT/tests/protocol/link.test.js"
node "$OUT/tests/protocol/adv.test.js"
# 控制/设置/预约 VM 用例：真实 VM，仅替换平台与服务边界。
TSC="$TSC" node "$ROOT/tests/control/run.cjs"
# 豆仓/记录库用例：真实编解码、VM 与图片草稿，仅替换平台与服务边界。
TSC="$TSC" node "$ROOT/tests/library/run.cjs"
TSC="$TSC" node "$ROOT/tests/library/store.cjs"
# 表单精度与容量保真用例。
TSC="$TSC" node "$ROOT/tests/library/form.cjs"
# 贴纸、大图解码/分割串行与咖啡描边用例。
TSC="$TSC" node "$ROOT/tests/library/sticker.cjs"
# BLE 扫描会话与平台边界用例（真实 DeviceService / PcmLink / 扫描匹配）。
TSC="$TSC" node "$ROOT/tests/ble/scan.cjs"
TSC="$TSC" node "$ROOT/tests/ble/transport.cjs"
