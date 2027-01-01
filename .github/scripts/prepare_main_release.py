#!/usr/bin/env python3
"""Prepare the next macOS preview version for a push to main.

Prints GitHub Actions outputs:
  release_sha, version, tag, publish, bumped
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

VERSION_RE = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
SHORT_VERSION_RE = re.compile(
    r"(<key>CFBundleShortVersionString</key><string>)([0-9]+\.[0-9]+\.[0-9]+)(</string>)"
)
BUNDLE_VERSION_RE = re.compile(
    r"(<key>CFBundleVersion</key><string>)([0-9]+)(</string>)"
)
UPDATER_FALLBACK_RE = re.compile(
    r'(Bundle\.main\.object\(forInfoDictionaryKey: "CFBundleShortVersionString"\) as\? String \?\? ")([0-9]+\.[0-9]+\.[0-9]+)(")'
)
RELEASE_COMMIT_RE = re.compile(r"^chore: release v([0-9]+\.[0-9]+\.[0-9]+)\b")


def run(args: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(args, check=check, text=True, capture_output=True)


def git(*args: str, check: bool = True) -> str:
    result = run(["git", *args], check=check)
    return result.stdout.strip()


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def parse_version(value: str) -> tuple[int, int, int]:
    if not VERSION_RE.fullmatch(value):
        fail(f"unsupported version: {value}")
    major, minor, patch = value.split(".")
    return int(major), int(minor), int(patch)


def bump_patch(value: str) -> str:
    major, minor, patch = parse_version(value)
    return f"{major}.{minor}.{patch + 1}"


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def write_text(path: Path, text: str) -> None:
    path.write_text(text, encoding="utf-8")


def current_version(root: Path) -> str:
    match = SHORT_VERSION_RE.search(read_text(root / "build-app.sh"))
    if not match:
        fail("CFBundleShortVersionString not found in build-app.sh")
    return match.group(2)


def current_build(root: Path) -> int:
    match = BUNDLE_VERSION_RE.search(read_text(root / "build-app.sh"))
    if not match:
        fail("CFBundleVersion not found in build-app.sh")
    return int(match.group(2))


def tag_commit(tag: str) -> str | None:
    result = run(["git", "rev-parse", "-q", "--verify", f"refs/tags/{tag}^{{commit}}"], check=False)
    if result.returncode != 0:
        return None
    return result.stdout.strip()


def release_exists(tag: str) -> bool:
    result = run(["gh", "release", "view", tag], check=False)
    return result.returncode == 0


def head_commit_message() -> str:
    return git("log", "-1", "--pretty=%s")


def replace_once(text: str, pattern: re.Pattern[str], replacement: str, label: str) -> str:
    updated, count = pattern.subn(replacement, text, count=1)
    if count != 1:
        fail(f"expected one {label} replacement, found {count}")
    return updated


def roll_changelog(text: str, version: str) -> str:
    if re.search(rf"^## {re.escape(version)}\s*$", text, re.M):
        return text
    unreleased = re.search(r"^## Unreleased\s*$", text, re.M)
    if unreleased:
        return text[: unreleased.start()] + f"## {version}" + text[unreleased.end() :]
    heading = re.search(r"^## ", text, re.M)
    insertion = f"## {version}\n\n- Preview release {version}.\n\n"
    if heading:
        return text[: heading.start()] + insertion + text[heading.start() :]
    return text.rstrip() + "\n\n" + insertion


def apply_version(root: Path, old: str, new: str, build: int) -> None:
    build_app = root / "build-app.sh"
    text = read_text(build_app)
    text = replace_once(text, SHORT_VERSION_RE, rf"\g<1>{new}\g<3>", "short version")
    text = replace_once(text, BUNDLE_VERSION_RE, rf"\g<1>{build}\g<3>", "bundle version")
    write_text(build_app, text)

    updater = root / "Sources/CosmicTile/Updater.swift"
    updater_text = read_text(updater)
    match = UPDATER_FALLBACK_RE.search(updater_text)
    if not match:
        fail("Updater.swift fallback version not found")
    if match.group(2) != old and match.group(2) != new:
        fail(f"Updater.swift fallback is {match.group(2)}, expected {old}")
    write_text(
        updater,
        replace_once(updater_text, UPDATER_FALLBACK_RE, rf"\g<1>{new}\g<3>", "updater fallback"),
    )

    changelog = root / "CHANGELOG.md"
    write_text(changelog, roll_changelog(read_text(changelog), new))


def write_outputs(values: dict[str, str]) -> None:
    output = os.environ.get("GITHUB_OUTPUT")
    lines = [f"{key}={value}" for key, value in values.items()]
    if output:
        with open(output, "a", encoding="utf-8") as handle:
            handle.write("\n".join(lines) + "\n")
    for line in lines:
        print(line)


def ensure_tag(tag: str, sha: str) -> None:
    existing = tag_commit(tag)
    if existing:
        if existing != sha:
            fail(f"{tag} already points at {existing}, not {sha}")
        return
    git("tag", tag, sha)
    git("push", "origin", f"refs/tags/{tag}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    root = Path.cwd()
    git("fetch", "origin", "main", "--tags")
    sha = git("rev-parse", "HEAD")
    version = current_version(root)
    tag = f"v{version}"
    head_tag = tag_commit(tag)
    release_commit = bool(RELEASE_COMMIT_RE.match(head_commit_message()))

    if head_tag == sha and release_exists(tag):
        write_outputs(
            {
                "release_sha": sha,
                "version": version,
                "tag": tag,
                "publish": "false",
                "bumped": "false",
            }
        )
        print(f"{tag} is already published for {sha}")
        return

    bumped = False
    if head_tag and head_tag != sha:
        version = bump_patch(version)
        tag = f"v{version}"
        if tag_commit(tag):
            fail(f"{tag} already exists; refusing to reuse it")
        bumped = True
    elif not head_tag and release_commit:
        # The version files were already advanced by the release commit.
        pass
    elif not head_tag:
        # Current files already name an unpublished version, such as a merged
        # version-prep commit. Publish that version without bumping again.
        pass

    if args.dry_run:
        write_outputs(
            {
                "release_sha": sha,
                "version": version,
                "tag": tag,
                "publish": "true",
                "bumped": "true" if bumped else "false",
            }
        )
        return

    if bumped:
        apply_version(root, current_version(root), version, current_build(root) + 1)
        git("config", "user.name", "github-actions[bot]")
        git("config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com")
        git("add", "build-app.sh", "Sources/CosmicTile/Updater.swift", "CHANGELOG.md")
        if git("diff", "--cached", "--name-only"):
            git("commit", "-m", f"chore: release v{version}")
            git("push", "origin", "HEAD:main")
        sha = git("rev-parse", "HEAD")

    ensure_tag(tag, sha)
    write_outputs(
        {
            "release_sha": sha,
            "version": version,
            "tag": tag,
            "publish": "true",
            "bumped": "true" if bumped else "false",
        }
    )


if __name__ == "__main__":
    main()
