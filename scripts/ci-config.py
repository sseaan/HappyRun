#!/usr/bin/env python3
"""CI 构建配置校验与适配；不依赖 HarmonyOS SDK。"""
from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")
SDK_VERSION_RE = re.compile(r"^26\.0\.0\.[0-9]+$")
SOURCE_SDK = "26.0.1"
TARGET_SDK = "26.0.0"
COMPATIBLE_SDK = "6.1.0(23)"


def fail(message: str) -> None:
    print(f"ci-config: error: {message}", file=sys.stderr)
    raise SystemExit(1)


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except OSError as exc:
        fail(f"无法读取 {path}: {exc}")
    raise AssertionError("unreachable")


def key_matches(text: str, key: str) -> list[re.Match[str]]:
    pattern = re.compile(r'"' + re.escape(key) + r'"\s*:\s*"([^"]*)"')
    return list(pattern.finditer(text))


def require_single_key(text: str, key: str, path: Path) -> re.Match[str]:
    matches = key_matches(text, key)
    if len(matches) != 1:
        fail(f'{path}: 期望恰好 1 个 "{key}"，实际 {len(matches)} 个')
    return matches[0]


def replace_value(text: str, match: re.Match[str], value: str) -> str:
    return text[: match.start(1)] + value + text[match.end(1) :]


def strip_signing_config(text: str, path: Path) -> tuple[str, int]:
    pattern = re.compile(
        r'(?m)^[ \t]*"signingConfig"\s*:\s*"[^"]*"\s*,?[ \t]*(?://[^\n]*)?(?=\r?$)\r?\n?'
    )
    patched, removed = pattern.subn("", text)
    if re.search(r'"signingConfig"\s*:', patched):
        fail(f"{path}: 无法安全移除 signingConfig（存在非整行写法）")
    return patched, removed


def read_app_version() -> tuple[str, str]:
    path = Path("AppScope/app.json5")
    text = read_text(path)
    versions = re.findall(r'"versionName"\s*:\s*"([^"]*)"', text)
    if len(versions) != 1:
        fail(f'{path}: 期望恰好 1 个 "versionName"，实际 {len(versions)} 个')
    version = versions[0]
    if not VERSION_RE.fullmatch(version):
        fail(f"{path}: versionName 非法: {version!r}（期望 major.minor.patch）")
    codes = re.findall(r'"versionCode"\s*:\s*"?(\d+)"?', text)
    if len(codes) != 1:
        fail(f'{path}: 期望恰好 1 个 "versionCode"，实际 {len(codes)} 个')
    return version, codes[0]


def write_github_outputs(values: dict[str, str]) -> None:
    output = os.environ.get("GITHUB_OUTPUT", "")
    if not output:
        return
    with open(output, "a", encoding="utf-8") as handle:
        for key, value in values.items():
            if "\n" in value or "\r" in value:
                fail(f"输出值包含换行，拒绝写入 {key}")
            handle.write(f"{key}={value}\n")


def cmd_prepare() -> None:
    root = Path.cwd()
    build_path = root / "build-profile.json5"
    oh_path = root / "oh-package.json5"
    hvigor_path = root / "hvigor" / "hvigor-config.json5"

    files = {
        build_path: read_text(build_path),
        oh_path: read_text(oh_path),
        hvigor_path: read_text(hvigor_path),
    }

    build_text = files[build_path]
    compat = require_single_key(build_text, "compatibleSdkVersion", build_path)
    if compat.group(1) != COMPATIBLE_SDK:
        fail(
            f"{build_path}: compatibleSdkVersion 期望保持 {COMPATIBLE_SDK}，"
            f"实际 {compat.group(1)!r}"
        )
    target = require_single_key(build_text, "targetSdkVersion", build_path)
    if target.group(1) != SOURCE_SDK:
        fail(
            f"{build_path}: targetSdkVersion 实际 {target.group(1)!r}，"
            f"期望源配置 {SOURCE_SDK}；请同步更新 CI 预期后再构建"
        )
    patched_build = replace_value(build_text, target, TARGET_SDK)
    patched_build, removed_signing = strip_signing_config(patched_build, build_path)

    post_compat = require_single_key(patched_build, "compatibleSdkVersion", build_path)
    if post_compat.group(1) != COMPATIBLE_SDK:
        fail(f"{build_path}: 适配后 compatibleSdkVersion 被意外修改")
    post_target = require_single_key(patched_build, "targetSdkVersion", build_path)
    if post_target.group(1) != TARGET_SDK:
        fail(f"{build_path}: 适配后 targetSdkVersion 不是 {TARGET_SDK}")
    files[build_path] = patched_build

    for path in (oh_path, hvigor_path):
        text = files[path]
        match = require_single_key(text, "modelVersion", path)
        if match.group(1) != SOURCE_SDK:
            fail(
                f"{path}: modelVersion 实际 {match.group(1)!r}，"
                f"期望源配置 {SOURCE_SDK}；请同步更新 CI 预期后再构建"
            )
        patched = replace_value(text, match, TARGET_SDK)
        post = require_single_key(patched, "modelVersion", path)
        if post.group(1) != TARGET_SDK:
            fail(f"{path}: 适配后 modelVersion 不是 {TARGET_SDK}")
        files[path] = patched

    leftovers = [
        str(path.relative_to(root))
        for path, text in files.items()
        if f'"{SOURCE_SDK}"' in text
    ]
    if leftovers:
        fail(f"仍有未处理的 {SOURCE_SDK} 字面量: {', '.join(leftovers)}")

    originals: dict[Path, str] = {}
    for path, text in files.items():
        originals[path] = read_text(path)
    for path, text in files.items():
        if text != originals[path]:
            try:
                path.write_text(text, encoding="utf-8")
            except OSError as exc:
                fail(f"无法写入 {path}: {exc}")

    print(
        f"ci-config: targetSdkVersion/modelVersion {SOURCE_SDK} -> {TARGET_SDK}；"
        f"compatibleSdkVersion 保持 {COMPATIBLE_SDK}；移除 signingConfig {removed_signing} 处"
    )


def cmd_version() -> None:
    version, _ = read_app_version()
    print(version)


def cmd_meta() -> None:
    version, code = read_app_version()
    outputs = {
        "version": version,
        "versionCode": code,
        "artifact": f"happyrun-{version}-unsigned",
    }
    write_github_outputs(outputs)
    print(f"版本：{version}（{code}）")


def cmd_verify_sdk() -> None:
    sdk_version = os.environ.get("SDK_VERSION", "").strip()
    api_version = os.environ.get("API_VERSION", "").strip()
    hos_sdk_home = os.environ.get("HOS_SDK_HOME", "").strip()

    if not SDK_VERSION_RE.fullmatch(sdk_version):
        fail(f"setup-ohos 输出 sdk-version 不符合 ^26.0.0.[0-9]+$: {sdk_version!r}")
    if api_version != "26":
        fail(f"setup-ohos 输出 api-version 期望 26，实际 {api_version!r}")
    if not hos_sdk_home:
        fail("HOS_SDK_HOME 未设置")

    pkg_path = Path(hos_sdk_home) / "default" / "sdk-pkg.json"
    if not pkg_path.is_file():
        fail(f"未找到 SDK 包描述文件: {pkg_path}")
    try:
        package = json.loads(read_text(pkg_path))
    except json.JSONDecodeError as exc:
        fail(f"{pkg_path} 不是有效 JSON: {exc}")
    if not isinstance(package, dict) or not isinstance(package.get("data"), dict):
        fail(f"{pkg_path} 缺少 data 字段")
    data = package["data"]
    file_version = str(data.get("version", "")).strip()
    file_api = str(data.get("apiVersion", "")).strip()
    if not SDK_VERSION_RE.fullmatch(file_version):
        fail(f"{pkg_path}: SDK version 不符合 ^26.0.0.[0-9]+$: {file_version!r}")
    if file_api != "26":
        fail(f"{pkg_path}: apiVersion 期望 26，实际 {file_api!r}")
    if file_version != sdk_version:
        fail(
            f"setup-ohos 输出 sdk-version {sdk_version!r} 与 "
            f"{pkg_path} 的 {file_version!r} 不一致"
        )
    if file_api != api_version:
        fail(
            f"setup-ohos 输出 api-version {api_version!r} 与 "
            f"{pkg_path} 的 {file_api!r} 不一致"
        )
    print(f"ci-config: HarmonyOS SDK {sdk_version} / API {api_version} 校验通过")


def main() -> None:
    commands = {
        "prepare": cmd_prepare,
        "version": cmd_version,
        "meta": cmd_meta,
        "verify-sdk": cmd_verify_sdk,
    }
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        fail(f"用法: {Path(sys.argv[0]).name} prepare|version|meta|verify-sdk")
    commands[sys.argv[1]]()


if __name__ == "__main__":
    main()
