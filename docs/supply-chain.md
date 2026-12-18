# Supply chain

This page describes how the dependency tree is pinned, audited, and shipped.

## Pinned dependency versions

* `pubspec.lock` is committed and is the source of truth for every build. It
  records the exact version and a SHA-256 content hash for each hosted package.
* `pubspec.yaml` keeps caret constraints for Flutter-ecosystem compatibility;
  the actual build uses the locked resolution. `flutter pub get` in CI reads the
  lockfile and does not upgrade within the caret range.
* `tool/check_licenses.py` fails if any hosted package in the lockfile has no
  `sha256` (an unpinned or edited lock entry cannot slip through review).
* Do not hand-edit `pubspec.lock`. Change the constraint in `pubspec.yaml`, run
  `flutter pub get`, and commit the lockfile together with refreshed notices.

## Dependency audit

* `flutter pub deps` (or `dart pub deps --style=compact`) is the quick view of
  the runtime graph; shipped packages are exactly the direct-main closure
  computed by `tool/third_party_notices.py` and `tool/check_licenses.py`.
* `tool/check_licenses.py` walks the lockfile, classifies every package's
  `LICENSE` file from the local pub cache, and fails when a licence is outside
  the allow list: MIT, BSD-2-Clause, BSD-3-Clause, Apache-2.0, MPL-2.0,
  Unlicense, and the Flutter SDK's BSD-3-Clause. Unknown or missing licence
  files fail too.
* The audit reports shipped versus dev-only packages; a dev-only tool still has
  to pass the same allow list because it executes in CI and on developer
  machines.
* Current result on this tree: **92 packages (10 shipped)** — 81 BSD-3-Clause,
  7 MIT, 4 Apache-2.0; no GPL/LGPL/AGPL/unknown packages.

### Updating a dependency

1. Review the change (`flutter pub outdated` shows available versions and
   advisories visible to pub).
2. Update the constraint, run `flutter pub get`.
3. Regenerate notices: `python3 tool/third_party_notices.py`.
4. Run `python3 tool/check_licenses.py` and `python3 tool/sbom.py`.
5. Run `flutter test`, `flutter build linux --release`, packaging and
   `tool/test_install.sh`.
6. Commit `pubspec.yaml`, `pubspec.lock`, `THIRD_PARTY_NOTICES.md` together.

Security or licence-sensitive updates should be done ahead of the schedule;
otherwise review direct dependencies at least once a month before a release.

## SBOM

`tool/sbom.py --out dist/sbom.json` writes a CycloneDX 1.5 JSON SBOM listing
every locked package, version, source URL, SHA-256 and the shipped/dev scope.
`tool/package_linux.sh` generates it next to the `.deb`/tarball, includes it in
`SHA256SUMS`, and the release workflow attaches it to the release.

## CI enforcement

The `analyze` job in `.github/workflows/ci.yml` runs:

```
python3 tool/third_party_notices.py --check
python3 tool/sbom.py --out /tmp/sbom.json
python3 tool/check_licenses.py
```

A stale `THIRD_PARTY_NOTICES.md`, missing lockfile hash, or disallowed licence
turns the job red.

## Limitations

* There is no automated CVE/OSV advisory feed wired into CI; advisory checks
  are part of the manual update review above.
* The licence audit depends on the pub cache after `flutter pub get`; a package
  whose LICENSE file is missing from the cache is reported as `UNKNOWN` and
  fails rather than being guessed.
* The SBOM covers Dart/Flutter packages in `pubspec.lock`, not system libraries
  bundled by the OS package or the Flutter engine binary.
