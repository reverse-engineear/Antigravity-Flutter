#!/usr/bin/env python3
"""Write a CycloneDX 1.5 SBOM for the locked Dart dependencies.

Usage:
    tool/sbom.py [--out dist/sbom.json]

The SBOM is generated from `pubspec.lock`, so it describes exactly the
versions that were built, including transitive packages and their SHA-256
hashes. It contains no secrets and is safe to attach to a release.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

try:
    import yaml
except ImportError:  # pragma: no cover - the CI image installs PyYAML
    print("sbom.py: PyYAML is required (pip install pyyaml)", file=sys.stderr)
    raise SystemExit(69)

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=str(ROOT / "dist/sbom.json"))
    args = parser.parse_args()

    lock_path = ROOT / "pubspec.lock"
    lock = yaml.safe_load(lock_path.read_text())
    pubspec = yaml.safe_load((ROOT / "pubspec.yaml").read_text())
    version = str(pubspec.get("version", "0.0.0")).split("+", 1)[0]

    components = []
    for name, entry in sorted((lock.get("packages") or {}).items()):
        description = entry.get("description") or {}
        component = {
            "type": "library",
            "name": name,
            "version": str(entry.get("version", "")),
            "scope": "required",
            "purl": f"pkg:pub/{name}@{entry.get('version', '')}",
        }
        sha = description.get("sha256") if isinstance(description, dict) else None
        if sha:
            component["hashes"] = [{"alg": "SHA-256", "content": sha}]
        if entry.get("dependency") == "direct main":
            component["scope"] = "required"
        elif entry.get("dependency") == "direct dev":
            component["scope"] = "excluded"
        components.append(component)

    lock_hash = hashlib.sha256(lock_path.read_bytes()).hexdigest()
    sbom = {
        "bomFormat": "CycloneDX",
        "specVersion": "1.5",
        "version": 1,
        "metadata": {
            "component": {
                "type": "application",
                "name": "antigravity_flutter",
                "version": version,
            },
            "properties": [
                {"name": "pubspec.lock.sha256", "value": lock_hash},
            ],
        },
        "components": components,
    }

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(sbom, indent=2) + "\n")
    print(f"==> {out} ({len(components)} components)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
