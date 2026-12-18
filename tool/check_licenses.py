#!/usr/bin/env python3
"""Dependency licence audit for the locked dependency graph.

Usage:
    tool/check_licenses.py [--json PATH] [--skip-notices-check]

Reads `pubspec.lock` the same way `tool/third_party_notices.py` does and
checks, for every locked package:

* hosted packages carry a sha256 in the lockfile (the build is pinned),
* the license text from the local pub cache classifies into the permissive
  allow list (MIT, BSD-2/3-Clause, Apache-2.0, MPL-2.0, Unlicense, or the
  Flutter SDK's BSD-3-Clause),
* shipped packages (reachable from direct main dependencies) are reported
  separately from dev-only tooling.

It also re-runs `third_party_notices.py --check` so the notices file cannot
drift from the lockfile. Exit 0 when every check passes, 1 otherwise.
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

import yaml

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from third_party_notices import (  # noqa: E402
    ROOT,
    classify,
    find_package_dir,
    read_license,
)

ALLOWED = {
    "MIT",
    "BSD-2-Clause",
    "BSD-3-Clause",
    "Apache-2.0",
    "MPL-2.0",
    "Unlicense",
}


def runtime_packages(packages: dict) -> set[str]:
    direct = {n for n, e in packages.items() if e.get("dependency") == "direct main"}
    seen: set[str] = set()
    pending = list(direct)
    while pending:
        name = pending.pop()
        if name in seen or name not in packages:
            continue
        seen.add(name)
        for dep in packages[name].get("dependencies") or []:
            if isinstance(dep, str):
                pending.append(dep)
    return seen


def license_for(name: str, entry: dict) -> tuple[str, str]:
    version = str(entry.get("version", ""))
    source = str(entry.get("source", ""))
    if source == "sdk":
        return "BSD-3-Clause", "Flutter SDK"
    package_dir = find_package_dir(name, version)
    if not package_dir:
        return "UNKNOWN", "not in pub cache"
    license_name, text = read_license(package_dir)
    if not text:
        return "UNKNOWN", "no LICENSE file"
    return classify(text), license_name or "LICENSE"


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--json", default="", help="write the audit report as JSON")
    parser.add_argument(
        "--skip-notices-check",
        action="store_true",
        help="do not run third_party_notices.py --check",
    )
    args = parser.parse_args(argv[1:])

    lock = yaml.safe_load((ROOT / "pubspec.lock").read_text())
    packages = lock.get("packages") or {}
    shipped = runtime_packages(packages)
    errors: list[str] = []
    components: list[dict] = []
    counts: dict[str, int] = {}

    for name in sorted(packages):
        entry = packages[name]
        version = str(entry.get("version", ""))
        source = str(entry.get("source", ""))
        if source == "hosted":
            desc = entry.get("description") or {}
            sha = desc.get("sha256") if isinstance(desc, dict) else None
            if not sha:
                errors.append(f"{name} {version}: hosted package has no sha256 in pubspec.lock")
        label, license_file = license_for(name, entry)
        counts[label] = counts.get(label, 0) + 1
        is_shipped = name in shipped
        if label not in ALLOWED:
            scope = "shipped" if is_shipped else "dev"
            errors.append(
                f"{name} {version}: licence {label} ({license_file}) is not in the "
                f"allow list ({scope})"
            )
        components.append(
            {
                "name": name,
                "version": version,
                "source": source,
                "shipped": is_shipped,
                "license": label,
                "license_file": license_file,
            }
        )

    notices_ok = True
    if not args.skip_notices_check:
        proc = subprocess.run(
            [sys.executable, str(HERE / "third_party_notices.py"), "--check"],
            capture_output=True,
            text=True,
        )
        notices_ok = proc.returncode == 0
        if proc.returncode != 0:
            detail = (proc.stdout + proc.stderr).strip()
            errors.append(f"THIRD_PARTY_NOTICES.md is stale: {detail}")

    report = {
        "generatedBy": "tool/check_licenses.py",
        "allowedLicenses": sorted(ALLOWED),
        "packages": len(components),
        "shipped": len(shipped),
        "licenseCounts": dict(sorted(counts.items())),
        "noticesFresh": notices_ok,
        "errors": errors,
        "components": components,
    }
    if args.json:
        Path(args.json).write_text(json.dumps(report, indent=2) + "\n")

    print(
        f"licences: {len(components)} packages ({len(shipped)} shipped), "
        f"counts={dict(sorted(counts.items()))}"
    )
    sha_errors = [e for e in errors if "sha256" in e]
    print(
        "lockfile sha256: "
        + ("ok" if not sha_errors else f"{len(sha_errors)} missing")
        + " · notices: "
        + ("ok" if notices_ok else "stale")
    )
    if errors:
        print("\nFAILURES:")
        for error in errors:
            print(f"  - {error}")
        print(f"\nFAIL: {len(errors)} licence/supply-chain problem(s).")
        return 1
    print("PASS: all locked licences are allowed, hosted packages are pinned by sha256, notices are fresh.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
