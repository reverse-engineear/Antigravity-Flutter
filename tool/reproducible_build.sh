#!/usr/bin/env bash
# Reproducible Linux release recipe (SEC-08): clean twice from the locked
# dependency graph with a fixed SOURCE_DATE_EPOCH, package the bundle with
# deterministic tar/gzip, and compare the tarball SHA-256.
#
#   tool/reproducible_build.sh [OUT_DIR]
#
# Uses FLUTTER (default: flutter) and the shared PUB_CACHE. Takes a few minutes
# (two full release builds). Exits 0 only when both tarballs are byte-identical.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out_dir="${1:-/tmp/agy-repro}"
flutter_bin="${FLUTTER:-flutter}"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1760000000}"
export CI=true
mkdir -p "${out_dir}"

cd "${root}"
for run in 1 2; do
  echo "==> clean build ${run}"
  "${flutter_bin}" clean >/dev/null
  if ! "${flutter_bin}" pub get --offline >/dev/null 2>&1; then
    "${flutter_bin}" pub get >/dev/null
  fi
  "${flutter_bin}" build linux --release >/dev/null
  # Deterministic tar/gzip; no signing key so only the bundle contents matter.
  env -u UPDATE_SIGNING_KEY tool/package_linux.sh --skip-build >/dev/null 2>"${out_dir}/package-${run}.log"
  tarball="$(ls -t "${root}"/dist/antigravity-*-linux-*.tar.gz | head -1)"
  cp "${tarball}" "${out_dir}/run-${run}.tar.gz"
  hash="$(sha256sum "${out_dir}/run-${run}.tar.gz" | awk '{print $1}')"
  echo "run ${run}: ${hash}  $(basename "${tarball}")"
  if [ "${run}" = "1" ]; then first="${hash}"; else second="${hash}"; fi
done

if [ "${first}" = "${second}" ]; then
  echo "PASS: reproducible tarball ${first} (SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH})"
  exit 0
fi
echo "FAIL: tarballs differ: ${first} vs ${second}" >&2
exit 1
