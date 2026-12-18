#!/usr/bin/env bash
# End-to-end update check over a real loopback HTTP server using the app's own
# UpdateService + UpdateInstaller code and the bundle's install.sh.
#
#   tool/test_update_e2e.sh [--key PRIVATE_KEY.pem] [TARBALL]
#
# Steps: install an older version (0.9.0) into a throwaway prefix → serve a
# signed manifest + tarball on 127.0.0.1 → reject tampered artifacts (checksum
# mismatch and signature mismatch) without touching the install → run the real
# update (download, sha256, openssl signature verify, install.sh replace) →
# verify the launcher reports the new version and the app starts with --help →
# verify user data in XDG_DATA_HOME survived. A throwaway EC key is generated
# when --key/UPDATE_SIGNING_KEY is not given.
#
# Needs: bash, openssl, python3, tar, sha256sum; dart (or DART=path); xvfb-run
# when DISPLAY is unset.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
key="${UPDATE_SIGNING_KEY:-}"
tarball=""
while [ $# -gt 0 ]; do
  case "$1" in
    --key)
      key="$2"
      shift 2
      ;;
    --key=*)
      key="${1#*=}"
      shift
      ;;
    -h|--help)
      sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      tarball="$1"
      shift
      ;;
  esac
done

if [ -z "${tarball}" ]; then
  tarball="$(ls -t "${root}"/dist/antigravity-*-linux-*.tar.gz 2>/dev/null | head -1 || true)"
fi
if [ -z "${tarball}" ] || [ ! -f "${tarball}" ]; then
  echo "test_update_e2e.sh: no tarball given and none found in dist/" >&2
  exit 64
fi
dart_bin="${DART:-dart}"
if ! command -v "${dart_bin}" >/dev/null 2>&1; then
  echo "test_update_e2e.sh: dart not found; set DART=/path/to/dart" >&2
  exit 69
fi
if ! command -v openssl >/dev/null 2>&1; then
  echo "test_update_e2e.sh: openssl is required" >&2
  exit 69
fi

sandbox="$(mktemp -d)"
server_pid=""
cleanup() {
  if [ -n "${server_pid}" ]; then kill "${server_pid}" 2>/dev/null || true; fi
  rm -rf "${sandbox}"
}
trap cleanup EXIT

if [ -z "${key}" ] || [ ! -f "${key}" ]; then
  key="${sandbox}/e2e-key.pem"
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "${key}" >/dev/null 2>&1
fi
public="${sandbox}/public.pem"
openssl pkey -in "${key}" -pubout -out "${public}" >/dev/null

export HOME="${sandbox}/home"
export XDG_DATA_HOME="${HOME}/.local/share"
export XDG_CONFIG_HOME="${HOME}/.config"
mkdir -p "${HOME}"
prefix="${HOME}/.local/opt/antigravity"

mkdir -p "${sandbox}/unpack-old" "${sandbox}/unpack-new"
tar -xzf "${tarball}" -C "${sandbox}/unpack-old"
tar -xzf "${tarball}" -C "${sandbox}/unpack-new"
old_dir="$(find "${sandbox}/unpack-old" -maxdepth 1 -mindepth 1 -type d | head -1)"
new_dir="$(find "${sandbox}/unpack-new" -maxdepth 1 -mindepth 1 -type d | head -1)"
new_version="$(cat "${new_dir}/VERSION")"
old_version="0.9.0"

echo "==> installing old version ${old_version}"
printf '%s\n' "${old_version}" > "${old_dir}/VERSION"
(cd "${old_dir}" && ./install.sh --prefix "${prefix}" >/dev/null)
data_dir="${XDG_DATA_HOME}/com.example.antigravity_flutter/antigravity_flutter"
mkdir -p "${data_dir}"
printf '{"workspacePath":"/tmp/project","marker":"keep-me"}\n' > "${data_dir}/settings.json"

sha="$(sha256sum "${tarball}" | awk '{print $1}')"
sig="$(openssl dgst -sha256 -sign "${key}" "${tarball}" | base64 -w0)"

serve="${sandbox}/serve"
mkdir -p "${serve}/good" "${serve}/tamper-sha" "${serve}/bad-sha"
cp "${tarball}" "${serve}/app.tar.gz"
cp "${tarball}" "${serve}/tamper-sha/app.tar.gz"
cp "${tarball}" "${serve}/bad-sha/app.tar.gz"
python3 - "${serve}/tamper-sha/app.tar.gz" "${serve}/bad-sha/app.tar.gz" <<'PY'
import sys
for path in sys.argv[1:]:
    data = bytearray(open(path, 'rb').read())
    data[len(data)//2] ^= 0xFF
    open(path, 'wb').write(data)
PY
tamper_sha="$(sha256sum "${serve}/tamper-sha/app.tar.gz" | awk '{print $1}')"

port="$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')"
python3 -m http.server "${port}" --bind 127.0.0.1 --directory "${serve}" >/dev/null 2>&1 &
server_pid=$!
for _ in $(seq 1 50); do
  if python3 -c "import socket,sys;s=socket.socket();s.settimeout(0.2);sys.exit(0 if s.connect_ex(('127.0.0.1',${port}))==0 else 1)"; then
    break
  fi
  sleep 0.1
done

write_manifest() {
  local file="$1" url="$2" sum="$3" signature="$4"
  cat > "${file}" <<JSON
{
  "version": "${new_version}",
  "url": "${url}",
  "sha256": "${sum}",
  "signature": "${signature}",
  "notes": "e2e update"
}
JSON
}
base="http://127.0.0.1:${port}"
write_manifest "${serve}/good/manifest.json" "${base}/app.tar.gz" "${sha}" "${sig}"
write_manifest "${serve}/bad-sha/manifest.json" "${base}/bad-sha/app.tar.gz" "${sha}" "${sig}"
write_manifest "${serve}/tamper-sha/manifest.json" "${base}/tamper-sha/app.tar.gz" "${tamper_sha}" "${sig}"

run_update() {
  "${dart_bin}" run "${root}/tool/update_e2e.dart" \
    --manifest "$1" --current "${old_version}" --prefix "${prefix}" \
    --public-key "${public}"
}

echo "==> tampered artifact with mismatched checksum is rejected"
set +e
out="$(run_update "${base}/bad-sha/manifest.json" 2>&1)"
status=$?
set -e
if [ "${status}" != "3" ] || ! printf '%s' "${out}" | grep -qi "Checksum mismatch"; then
  echo "FAIL: checksum mismatch was not rejected (exit ${status}): ${out}" >&2
  exit 1
fi
if [ "$(cat "${prefix}/VERSION")" != "${old_version}" ]; then
  echo "FAIL: rejected checksum still changed the installed version" >&2
  exit 1
fi
echo "PASS: tampered checksum rejected, install unchanged"

echo "==> tampered artifact with valid checksum but wrong signature is rejected"
set +e
out="$(run_update "${base}/tamper-sha/manifest.json" 2>&1)"
status=$?
set -e
if [ "${status}" != "3" ] || ! printf '%s' "${out}" | grep -qi "Signature rejected"; then
  echo "FAIL: signature mismatch was not rejected (exit ${status}): ${out}" >&2
  exit 1
fi
if [ "$(cat "${prefix}/VERSION")" != "${old_version}" ]; then
  echo "FAIL: rejected signature still changed the installed version" >&2
  exit 1
fi
echo "PASS: tampered artifact rejected by signature verification, install unchanged"

echo "==> applying the signed update from the local channel"
run_update "${base}/good/manifest.json"

if [ "$(cat "${prefix}/VERSION")" != "${new_version}" ]; then
  echo "FAIL: VERSION is $(cat "${prefix}/VERSION"), expected ${new_version}" >&2
  exit 1
fi
if [ "$(readlink "${prefix}/current")" != "versions/${new_version}" ]; then
  echo "FAIL: current does not point at versions/${new_version}" >&2
  exit 1
fi
if [ "$("${prefix}/bin/antigravity" --installed-version)" != "${new_version}" ]; then
  echo "FAIL: launcher does not report ${new_version}" >&2
  exit 1
fi
if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null 2>&1; then
  help_out="$(xvfb-run -a "${prefix}/bin/antigravity" --help 2>&1)" || {
    echo "FAIL: updated app --help failed" >&2
    echo "${help_out}" >&2
    exit 1
  }
elif [ -n "${DISPLAY:-}" ]; then
  help_out="$("${prefix}/bin/antigravity" --help 2>&1)" || {
    echo "FAIL: updated app --help failed" >&2
    echo "${help_out}" >&2
    exit 1
  }
else
  echo "NOTE: no display or xvfb-run; skipped the post-update launch check"
  help_out="Usage: (not checked)"
fi
case "${help_out}" in
  *Usage:*) ;;
  *)
    echo "FAIL: updated app did not print usage" >&2
    echo "${help_out}" >&2
    exit 1
    ;;
esac
if ! grep -q '"marker":"keep-me"' "${data_dir}/settings.json"; then
  echo "FAIL: user data was lost during the update" >&2
  exit 1
fi
echo "PASS: signed update downloaded, verified, installed and restarted (${new_version}); user data preserved"
echo "PASS: update end-to-end harness complete"
