#!/usr/bin/env python3
"""CI 标签/版本校验与发布说明生成；不访问网络、不依赖 SDK。"""
from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path

VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")
CHANNELS = ("ci", "beta", "release")


def fail(message: str) -> None:
    print(f"ci-release: error: {message}", file=sys.stderr)
    raise SystemExit(1)


def read_version() -> str:
    path = Path("AppScope/app.json5")
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        fail(f"无法读取 {path}: {exc}")
    versions = re.findall(r'"versionName"\s*:\s*"([^"]*)"', text)
    if len(versions) != 1:
        fail(f'{path}: 期望恰好 1 个 "versionName"，实际 {len(versions)} 个')
    version = versions[0]
    if not VERSION_RE.fullmatch(version):
        fail(f"{path}: versionName 非法: {version!r}（期望 major.minor.patch）")
    return version


def run_git(*args: str, check: bool = True) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(
        ["git", *args],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if check and proc.returncode != 0:
        detail = proc.stderr.strip() or proc.stdout.strip()
        fail(f"git {' '.join(args)} 失败: {detail}")
    return proc


def validate_tag(channel: str, version: str, tag: str) -> None:
    if "\n" in tag or "\r" in tag:
        fail("标签包含换行")
    if channel == "release":
        expected = f"v{version}"
        if tag != expected:
            fail(f"标签 {tag!r} 与 AppScope 版本 {version} 不符（release 要求 {expected}）")
        return
    pattern = re.compile(
        r"^v" + re.escape(version) + r"-beta[A-Za-z0-9._-]*$"
    )
    if not pattern.fullmatch(tag):
        fail(
            f"标签 {tag!r} 与 AppScope 版本 {version} 不符"
            f"（beta 要求 v{version}-beta*）"
        )


def resolve() -> tuple[str, str, str | None, bool, str | None]:
    channel = os.environ.get("CHANNEL", "").strip()
    if channel not in CHANNELS:
        fail(f"未知 CHANNEL: {channel!r}（允许 ci/beta/release）")
    version = read_version()
    if channel == "ci":
        return channel, version, None, False, None

    event = os.environ.get("GITHUB_EVENT_NAME", "").strip()
    ref_type = os.environ.get("GITHUB_REF_TYPE", "").strip()
    ref_name = os.environ.get("GITHUB_REF_NAME", "").strip()

    if event == "pull_request":
        fail("PR 事件不允许执行 Beta/Release 流程")
    if event not in ("push", "workflow_dispatch"):
        fail(f"不支持的触发事件: {event!r}")
    if event == "push" and ref_type != "tag":
        fail("Beta/Release 的 push 触发必须来自标签")
    if ref_type == "tag":
        tag = ref_name
        validate_tag(channel, version, tag)
    elif ref_type == "branch":
        tag = f"v{version}" if channel == "release" else f"v{version}-beta"
    else:
        fail(f"不支持的 ref type: {ref_type!r}")

    head_proc = run_git("rev-parse", "HEAD")
    head = head_proc.stdout.strip()
    event_sha = os.environ.get("GITHUB_SHA", "").strip()
    if event_sha and head != event_sha:
        fail(f"检出提交 {head} 与事件提交 {event_sha} 不一致")

    tag_proc = run_git(
        "rev-parse", "-q", "--verify", f"refs/tags/{tag}^{{commit}}", check=False
    )
    tag_exists = tag_proc.returncode == 0
    if tag_exists:
        tag_commit = tag_proc.stdout.strip()
        if tag_commit != head:
            fail(
                f"标签 {tag} 指向 {tag_commit}，但当前提交为 {head}；"
                "拒绝发布以避免标签与版本不符"
            )
    elif ref_type == "tag" or event == "push":
        fail(f"标签 {tag} 在检出仓库中不存在（需要完整历史/标签）")

    return channel, version, tag, tag_exists, head


def write_github_outputs(values: dict[str, str]) -> None:
    output = os.environ.get("GITHUB_OUTPUT", "")
    if not output:
        return
    with open(output, "a", encoding="utf-8") as handle:
        for key, value in values.items():
            if "\n" in value or "\r" in value:
                fail(f"输出值包含换行，拒绝写入 {key}")
            handle.write(f"{key}={value}\n")


def cmd_validate() -> None:
    channel, version, tag, _, head = resolve()
    outputs = {"version": version}
    if tag is not None:
        outputs["tag"] = tag
    write_github_outputs(outputs)
    if tag is None:
        print(f"ci-release: 通道 ci；版本 {version} 校验通过")
    else:
        print(
            f"ci-release: 通道 {channel}；版本 {version}；标签 {tag}；提交 {head} 校验通过"
        )


def find_previous_tag() -> str | None:
    parent = run_git("rev-parse", "-q", "--verify", "HEAD^", check=False)
    if parent.returncode != 0:
        return None
    described = run_git("describe", "--tags", "--abbrev=0", "HEAD^", check=False)
    if described.returncode != 0:
        return None
    value = described.stdout.strip()
    return value or None


def build_notes(channel: str, version: str, tag: str, head: str) -> str:
    previous = find_previous_tag()
    if previous:
        range_spec = f"{previous}..HEAD"
        summary_head = f"自上一个标签 `{previous}` 以来的提交"
    else:
        range_spec = "HEAD"
        summary_head = "截至当前提交的变更（未找到上一个标签）"

    log = run_git(
        "log",
        "-n",
        "80",
        "--no-merges",
        "--pretty=format:- %s（%h）",
        range_spec,
    )
    changes = log.stdout.strip() or "（无新增提交）"

    if channel == "beta":
        title = f"HappyRun {version} Beta（内部测试包）"
        channel_text = "Beta（预发布）"
        install = (
            "- 本包**未签名**：不能直接 `hdc install`（会返回 `9568332`）。"
            "请用 DevEco Studio 的自动签名对下载的 HAP 重新签名后再安装，"
            "或直接使用本地签名构建。\n"
            "- 真机核验清单见仓库 `docs/release.md` §3"
            "（含 3 项 B 级协议证据待实测）。"
        )
    else:
        title = f"HappyRun {version}（正式包）"
        channel_text = "Release"
        install = (
            "- 本包**未签名**：上架需在 DevEco Studio 用发布证书重新签名；"
            "真机安装请自行签名。\n"
            "- 真机核验清单见仓库 `docs/release.md` §3。"
        )

    return (
        f"{title}\n\n"
        f"**变更摘要**（{summary_head}）\n"
        f"{changes}\n\n"
        f"**构建信息**\n"
        f"- 通道：{channel_text}\n"
        f"- 标签：`{tag}`\n"
        f"- 提交：`{head}`\n"
        f"- 产物：unsigned HAP / APP + `SHA256SUMS.txt`\n\n"
        f"**安装说明**\n"
        f"{install}\n\n"
        f"**变更**\n"
        f"- 详见仓库提交历史与 `AGENT.md`。\n"
    )


def cmd_notes() -> None:
    channel, version, tag, _, head = resolve()
    if channel == "ci" or tag is None or head is None:
        fail("ci 通道不生成发布说明")
    notes_file = os.environ.get("RELEASE_NOTES_FILE", "").strip()
    if not notes_file:
        fail("RELEASE_NOTES_FILE 未设置")
    notes = build_notes(channel, version, tag, head)
    path = Path(notes_file)
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(notes, encoding="utf-8")
    except OSError as exc:
        fail(f"无法写入发布说明 {path}: {exc}")
    print(f"ci-release: 已生成 {channel} 发布说明: {path}")


def main() -> None:
    commands = {"validate": cmd_validate, "notes": cmd_notes}
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        fail(f"用法: {Path(sys.argv[0]).name} validate|notes")
    commands[sys.argv[1]]()


if __name__ == "__main__":
    main()
