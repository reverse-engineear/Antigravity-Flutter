#!/usr/bin/env python3
"""Check line coverage from an lcov file against floors.

Usage:
    tool/check_coverage.py coverage/lcov.info [--total 70] [--core 80]

`--core` applies to lib/core/services, where the security and reliability code
lives; the whole-app floor can be lower because generated UI is expensive to
cover and low-risk to leave untested.
"""
from __future__ import annotations

import sys


def pct(hit: int, found: int) -> float:
    return 100.0 * hit / found if found else 100.0


def parse(path: str) -> list[dict]:
    records: list[dict] = []
    current: dict | None = None
    with open(path, encoding="utf-8", errors="replace") as handle:
        for raw in handle:
            line = raw.strip()
            if line.startswith("SF:"):
                current = {"file": line[3:], "found": 0, "hit": 0}
            elif line.startswith("LF:") and current is not None:
                current["found"] = int(line[3:] or 0)
            elif line.startswith("LH:") and current is not None:
                current["hit"] = int(line[3:] or 0)
            elif line == "end_of_record" and current is not None:
                records.append(current)
                current = None
    return records


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print(__doc__, file=sys.stderr)
        return 64
    path = argv[1]
    total_floor = 70.0
    core_floor = 80.0
    args = argv[2:]
    while args:
        flag = args.pop(0)
        value = float(args.pop(0)) if args else 0.0
        if flag == "--total":
            total_floor = value
        elif flag == "--core":
            core_floor = value
        else:
            print(f"unknown flag: {flag}", file=sys.stderr)
            return 64

    records = parse(path)
    if not records:
        print(f"FAIL: no coverage records in {path}")
        return 1

    found = sum(r["found"] for r in records)
    hit = sum(r["hit"] for r in records)
    total = pct(hit, found)

    core = [
        r
        for r in records
        if r["file"].startswith("lib/core/services/")
        or "/lib/core/services/" in r["file"]
    ]
    core_found = sum(r["found"] for r in core)
    core_hit = sum(r["hit"] for r in core)
    core_total = pct(core_hit, core_found)

    print(f"total line coverage: {total:.1f}% ({hit}/{found}) floor {total_floor:.0f}%")
    print(
        f"core/services coverage: {core_total:.1f}% "
        f"({core_hit}/{core_found}) floor {core_floor:.0f}%"
    )

    failed = False
    if total < total_floor:
        print(f"FAIL: total coverage {total:.1f}% < {total_floor:.0f}%")
        failed = True
    if core and core_total < core_floor:
        print(f"FAIL: core coverage {core_total:.1f}% < {core_floor:.0f}%")
        failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
