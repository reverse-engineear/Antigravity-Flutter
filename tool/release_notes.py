#!/usr/bin/env python3
"""Build release notes from conventional commits since the last tag.

Usage:
    tool/release_notes.py [--from TAG] [--to REF] [--version X.Y.Z]

Commits are grouped by `feat:`, `fix:`, `perf:`, `refactor:`, `docs:`, `test:`,
`build:`/`ci:`, and anything else under "Other". Breaking changes (`!` or a
`BREAKING CHANGE:` footer) are listed first. Output is Markdown on stdout so it
can be pasted into a GitHub release or appended to CHANGELOG.md.
"""
from __future__ import annotations

import re
import subprocess
import sys

GROUPS = [
    ("feat", "Features"),
    ("fix", "Fixes"),
    ("perf", "Performance"),
    ("refactor", "Refactoring"),
    ("docs", "Documentation"),
    ("test", "Tests"),
    ("build", "Build"),
    ("ci", "CI"),
]


def git(*args: str) -> str:
    return subprocess.run(
        ["git", *args], check=True, capture_output=True, text=True
    ).stdout


def last_tag() -> str:
    try:
        return git("describe", "--tags", "--abbrev=0").strip()
    except subprocess.CalledProcessError:
        # No tags yet: use the root commit's parent range.
        return ""


def main(argv: list[str]) -> int:
    start = ""
    end = "HEAD"
    version = ""
    rest = argv[1:]
    while rest:
        flag = rest.pop(0)
        if flag == "--from" and rest:
            start = rest.pop(0)
        elif flag == "--to" and rest:
            end = rest.pop(0)
        elif flag == "--version" and rest:
            version = rest.pop(0)
        else:
            print(f"unknown flag: {flag}", file=sys.stderr)
            return 64
    if not start:
        start = last_tag()
    revision = f"{start}..{end}" if start else end
    log = git("log", "--no-merges", "--format=%H%x1f%s%x1f%b%x1e", revision)
    entries: list[tuple[str, str, str]] = []
    for record in log.split("\x1e"):
        record = record.strip()
        if not record:
            continue
        parts = record.split("\x1f")
        if len(parts) < 2:
            continue
        sha, subject = parts[0], parts[1]
        body = parts[2] if len(parts) > 2 else ""
        match = re.match(r"^(\w+)(\([^)]*\))?(!)?:\s*(.+)$", subject)
        kind = match.group(1).lower() if match else ""
        breaking = bool(match and match.group(3)) or "BREAKING CHANGE:" in body
        entries.append((kind, subject, sha, breaking))

    print(f"## {version or 'Unreleased'}\n")
    breaking = [e for e in entries if e[3]]
    if breaking:
        print("### Breaking changes\n")
        for _, subject, sha, _ in breaking:
            print(f"- {subject} ({sha[:7]})")
        print()
    for kind, title in GROUPS:
        group = [e for e in entries if e[0] == kind and not e[3]]
        if not group:
            continue
        print(f"### {title}\n")
        for _, subject, sha, _ in group:
            print(f"- {subject} ({sha[:7]})")
        print()
    other = [e for e in entries if e[0] not in dict(GROUPS) and not e[3]]
    if other:
        print("### Other\n")
        for _, subject, sha, _ in other:
            print(f"- {subject} ({sha[:7]})")
        print()
    if not entries:
        print("_No changes._")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
