#!/usr/bin/env python3
"""Bump the app version in one place and mirror it everywhere.

Usage:
    tool/bump_version.py 0.11.0 [--build 2]

Updates `pubspec.yaml` (`version: x.y.z+build`) and `kAppVersion` in
`lib/core/models/models.dart`, then prints the changelog stub to add. A test
(`release_test.dart`) fails when the two disagree, so running this script is the
only safe way to move the version.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print(__doc__, file=sys.stderr)
        return 64
    version = argv[1].lstrip("v")
    build = None
    rest = argv[2:]
    while rest:
        flag = rest.pop(0)
        if flag == "--build" and rest:
            build = rest.pop(0)
        else:
            print(f"unknown flag: {flag}", file=sys.stderr)
            return 64
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        print("version must look like 1.2.3", file=sys.stderr)
        return 64
    pubspec = ROOT / "pubspec.yaml"
    text = pubspec.read_text()
    match = re.search(r"^version:\s*(\S+)\s*$", text, re.MULTILINE)
    if not match:
        print("pubspec.yaml has no version line", file=sys.stderr)
        return 65
    current = match.group(1)
    current_build = current.split("+", 1)[1] if "+" in current else "1"
    next_build = build if build is not None else str(int(current_build) + 1)
    pubspec.write_text(
        text[: match.start()]
        + f"version: {version}+{next_build}"
        + text[match.end() :]
    )

    models = ROOT / "lib/core/models/models.dart"
    source = models.read_text()
    updated, count = re.subn(
        r"const String kAppVersion = '[^']*';",
        f"const String kAppVersion = '{version}';",
        source,
    )
    if count != 1:
        print("kAppVersion not found exactly once", file=sys.stderr)
        return 65
    models.write_text(updated)
    print(f"version: {current} -> {version}+{next_build}")
    print("Now add a CHANGELOG.md entry and run: flutter test test/release_test.dart")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
