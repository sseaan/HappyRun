#!/usr/bin/env python3
"""严格收集与校验 unsigned CI 产物；不回落 signed 文件。"""
from __future__ import annotations

import hashlib
import os
import re
import shutil
import sys
import zipfile
from pathlib import Path

VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")
CHANNELS = ("ci", "beta", "release")
DIST = Path("dist")
BUILD_ROOTS = (Path("entry/build"), Path("build"))


def fail(message: str) -> None:
    print(f"ci-artifacts: error: {message}", file=sys.stderr)
    raise SystemExit(1)


def read_env(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        fail(f"缺少环境变量 {name}")
    return value


def expected_names(version: str, channel: str) -> list[str]:
    names = [f"happyrun-{version}-unsigned.hap"]
    if channel in ("beta", "release"):
        names.append(f"happyrun-{version}-unsigned-app.zip")
    return names


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def build_files() -> list[Path]:
    found: list[Path] = []
    for root in BUILD_ROOTS:
        if root.exists():
            for path in root.rglob("*"):
                if path.is_file():
                    found.append(path)
    return sorted(found)


def select_output(suffix: str, label: str) -> Path:
    files = build_files()
    candidates = [path for path in files if path.name.endswith(suffix)]
    if not candidates:
        related = [
            str(path)
            for path in files
            if path.name.endswith(".hap") or path.name.endswith(".app")
        ]
        detail = ", ".join(related) if related else "无 .hap/.app 文件"
        fail(
            f"未找到 unsigned {label}（严格匹配 *{suffix}，拒绝 signed/普通产物回落）；"
            f"现有产物: {detail}"
        )
    if len(candidates) != 1:
        fail(
            f"unsigned {label} 候选不唯一（期望 1 个），实际: "
            + ", ".join(str(path) for path in candidates)
        )
    selected = candidates[0]
    if selected.stat().st_size <= 0:
        fail(f"unsigned {label} 为空文件: {selected}")
    return selected


def validate_zip(zip_path: Path, label: str) -> None:
    if zip_path.stat().st_size <= 0:
        fail(f"{label} 压缩包为空: {zip_path}")
    try:
        with zipfile.ZipFile(zip_path) as archive:
            bad = archive.testzip()
            if bad is not None:
                fail(f"{label} 压缩包损坏（{bad}）: {zip_path}")
            entries = [item for item in archive.infolist() if not item.is_dir()]
            if len(entries) != 1:
                fail(f"{label} 压缩包期望仅包含 1 个 APP 文件，实际 {len(entries)} 个")
            entry = entries[0]
            if not entry.filename.endswith("-unsigned.app"):
                fail(f"{label} 压缩包内不是 unsigned APP: {entry.filename}")
            if entry.file_size <= 0:
                fail(f"{label} 压缩包内 APP 为空: {entry.filename}")
    except zipfile.BadZipFile as exc:
        fail(f"{label} 压缩包无效: {zip_path}: {exc}")


def verify_dist(dist: Path, version: str, channel: str) -> None:
    if not dist.is_dir():
        fail(f"产物目录不存在: {dist}")
    expected_artifacts = expected_names(version, channel)
    expected_all = set(expected_artifacts) | {"SHA256SUMS.txt"}
    entries = sorted(dist.iterdir())
    for entry in entries:
        if not entry.is_file():
            fail(f"产物目录包含非文件项: {entry.name}")
    names = {entry.name for entry in entries}
    missing = sorted(expected_all - names)
    extra = sorted(names - expected_all)
    if missing:
        fail(f"缺少产物: {', '.join(missing)}")
    if extra:
        fail(f"发现非预期产物（拒绝 signed/额外文件）: {', '.join(extra)}")

    for name in expected_artifacts:
        path = dist / name
        if path.stat().st_size <= 0:
            fail(f"产物为空文件: {name}")
    zip_name = f"happyrun-{version}-unsigned-app.zip"
    if zip_name in expected_artifacts:
        validate_zip(dist / zip_name, "APP")

    manifest = dist / "SHA256SUMS.txt"
    if manifest.stat().st_size <= 0:
        fail("SHA256SUMS.txt 为空")
    try:
        lines = manifest.read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        fail(f"无法读取 SHA256SUMS.txt: {exc}")
    manifest_hashes: dict[str, str] = {}
    for line in lines:
        if not line:
            fail("SHA256SUMS.txt 含空行")
        match = re.fullmatch(r"([0-9a-f]{64})  (.+)", line)
        if not match:
            fail(f"SHA256SUMS.txt 格式错误: {line!r}")
        digest, name = match.groups()
        if "/" in name or "\\" in name or name in (".", ".."):
            fail(f"SHA256SUMS.txt 含非法路径: {name!r}")
        if name in manifest_hashes:
            fail(f"SHA256SUMS.txt 重复条目: {name}")
        manifest_hashes[name] = digest
    expected_set = set(expected_artifacts)
    if set(manifest_hashes) != expected_set:
        fail(
            "SHA256SUMS.txt 校验和不齐全："
            f"期望 {sorted(expected_set)}，实际 {sorted(manifest_hashes)}"
        )
    for name, expected_digest in manifest_hashes.items():
        actual = sha256(dist / name)
        if actual != expected_digest:
            fail(f"校验和不匹配: {name}")
    print(
        f"ci-artifacts: 校验通过（{channel} {version}）："
        + ", ".join(sorted(expected_all))
    )


def cmd_collect() -> None:
    version = read_env("VERSION")
    channel = read_env("CHANNEL")
    if not VERSION_RE.fullmatch(version):
        fail(f"VERSION 非法: {version!r}")
    if channel not in CHANNELS:
        fail(f"未知 CHANNEL: {channel!r}（允许 ci/beta/release）")

    hap = select_output("-unsigned.hap", "HAP")
    app: Path | None = None
    if channel in ("beta", "release"):
        app = select_output("-unsigned.app", "APP")

    if DIST.exists():
        if DIST.is_dir() and not DIST.is_symlink():
            shutil.rmtree(DIST)
        else:
            DIST.unlink()
    DIST.mkdir(parents=True)

    hap_name = f"happyrun-{version}-unsigned.hap"
    shutil.copyfile(hap, DIST / hap_name)
    if (DIST / hap_name).stat().st_size <= 0:
        fail(f"复制后的 HAP 为空: {hap_name}")

    artifact_names = [hap_name]
    if app is not None:
        zip_name = f"happyrun-{version}-unsigned-app.zip"
        zip_path = DIST / zip_name
        with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            archive.write(app, arcname=app.name)
        validate_zip(zip_path, "APP")
        artifact_names.append(zip_name)

    lines = []
    for name in sorted(artifact_names):
        path = DIST / name
        if not path.is_file() or path.stat().st_size <= 0:
            fail(f"待打包产物为空: {name}")
        lines.append(f"{sha256(path)}  {name}\n")
    (DIST / "SHA256SUMS.txt").write_text("".join(lines), encoding="utf-8")
    verify_dist(DIST, version, channel)
    print(f"ci-artifacts: 已收集 {channel} {version} 产物: {', '.join(sorted(artifact_names))}")


def cmd_verify() -> None:
    version = read_env("VERSION")
    channel = read_env("CHANNEL")
    if not VERSION_RE.fullmatch(version):
        fail(f"VERSION 非法: {version!r}")
    if channel not in CHANNELS:
        fail(f"未知 CHANNEL: {channel!r}（允许 ci/beta/release）")
    verify_dist(DIST, version, channel)


def main() -> None:
    commands = {"collect": cmd_collect, "verify": cmd_verify}
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        fail(f"用法: {Path(sys.argv[0]).name} collect|verify")
    commands[sys.argv[1]]()


if __name__ == "__main__":
    main()
