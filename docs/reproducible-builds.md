# Reproducible release builds

The Linux release bundle is built from the committed lockfile with fixed
inputs and packaged deterministically, so the same source tree and toolchain
produce the same tarball bytes.

## Recipe

Inputs pinned by the repository:

1. **Source tree** — the commit being released (`git rev-parse HEAD`).
2. **Dependencies** — `pubspec.lock` (exact versions + SHA-256); CI restores the
   shared pub cache and runs `flutter pub get`.
3. **Toolchain** — record the exact `flutter --version` and `dart --version`
   in the release notes. The recipe was verified with Flutter 3.41-era stable
   / Dart `3.15.0-253.0.dev` on Linux arm64; a different SDK version can change
   AOT output.
4. **Timestamp** — `SOURCE_DATE_EPOCH` (default `1760000000` in
   `tool/package_linux.sh` and `tool/reproducible_build.sh`). It stamps every
   entry in the tarball.
5. **Packaging** — `tar --sort=name --mtime=@$SOURCE_DATE_EPOCH
   --owner=0 --group=0 --numeric-owner | gzip -n -9` (deterministic order,
   ownership and gzip header). Signing is excluded from the reproducibility
   comparison because signatures are not part of the tarball.
6. **Build command** — `flutter build linux --release` (release AOT, no debug
   info paths vary because the build runs in the same checkout path).

## Verify

```bash
FLUTTER=/path/to/flutter tool/reproducible_build.sh
```

The script runs `flutter clean`, `flutter pub get`, a release build and
`tool/package_linux.sh --skip-build` twice, copies both tarballs to
`/tmp/agy-repro/run-1.tar.gz` and `run-2.tar.gz`, and exits 0 only when the
SHA-256 hashes match.

Recorded verification on this host: see `RELEASE_READINESS.md` (search for
"Reproducible build"). Two clean builds produced identical
`antigravity-0.10.0-linux-arm64.tar.gz` hashes.

## What is not byte-identical yet

- **`.deb`**: `dpkg-deb` embeds its own control archive metadata; compare the
  tarball for reproducibility. If your `dpkg-deb` honours `SOURCE_DATE_EPOCH`
  the .deb can be compared too, but it is not part of the pass/fail check.
- **Update manifest/signature**: RSA/ECDSA signatures may be nondeterministic
  (ECDSA) or depend on the key; the manifest hash is recorded per build in
  `RELEASE_READINESS.md`, not compared across runs.
- **macOS/Windows**: not built here (PLT-01/02); no reproducibility claim.
- **Flutter engine artifacts** are pinned by the installed SDK, not by the
  repository; record the SDK version with the release.
