#!/usr/bin/env bash
# 质量门禁：平台无关生产 TS 的真实 strict 类型检查 + string.json 资源校验。
set -euo pipefail

ROOT="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

if [ -z "${TSC:-}" ]; then
  if command -v tsc >/dev/null 2>&1; then
    TSC="$(command -v tsc)"
  elif [ -x "/Applications/DevEco-Studio.app/Contents/plugins/codelinter/node_modules/typescript/bin/tsc" ]; then
    TSC="/Applications/DevEco-Studio.app/Contents/plugins/codelinter/node_modules/typescript/bin/tsc"
  else
    echo "[quality] 未找到 tsc，请通过 TSC=... 指定可执行文件" >&2
    exit 1
  fi
fi
export TSC

status=0
node "$ROOT/scripts/check-types.cjs" || status=1
node "$ROOT/scripts/check-resources.cjs" || status=1
exit "$status"
