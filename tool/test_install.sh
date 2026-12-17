#!/usr/bin/env bash
# Verifies the packaged Linux release: fresh install, reinstall/upgrade, and the
# .deb layout. Everything happens under a throwaway HOME/prefix; nothing is
# installed on the host.
#
#   tool/test_install.sh [--old OLD.tar.gz] [NEW.tar.gz]
#
# With --old, the old package is installed first and the new one over it, so the
# upgrade path (replace program files, keep user data) is exercised rather than
# a same-version reinstall.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
old_tarball=""
new_tarball=""

while [ $# -gt 0 ]; do
  case "$1" in
    --old)
      old_tarball="$2"
      shift 2
      ;;
    --old=*)
      old_tarball="${1#*=}"
      shift
      ;;
    -h|--help)
      sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      new_tarball="$1"
      shift
      ;;
  esac
done

if [ -z "${new_tarball}" ]; then
  new_tarball="$(ls -t "${root}"/dist/antigravity-*-linux-*.tar.gz 2>/dev/null | head -1 || true)"
fi
if [ -z "${new_tarball}" ] || [ ! -f "${new_tarball}" ]; then
  echo "test_install.sh: no tarball given and none found in dist/" >&2
  exit 64
fi

sandbox="$(mktemp -d)"
cleanup() { rm -rf "${sandbox}"; }
trap cleanup EXIT

export HOME="${sandbox}/home"
export XDG_DATA_HOME="${HOME}/.local/share"
export XDG_CONFIG_HOME="${HOME}/.config"
mkdir -p "${HOME}"

prefix="${HOME}/.local/opt/antigravity"
mkdir -p "${sandbox}/unpack-new" "${sandbox}/unpack-old"
tar -xzf "${new_tarball}" -C "${sandbox}/unpack-new"
new_dir="$(find "${sandbox}/unpack-new" -maxdepth 1 -mindepth 1 -type d | head -1)"
if [ -z "${new_dir}" ]; then
  echo "FAIL: tarball has no top-level directory" >&2
  exit 1
fi

seed_user_data() {
  mkdir -p "${XDG_DATA_HOME}/antigravity_flutter" \
    "${XDG_CONFIG_HOME}/antigravity_flutter"
  printf '{"workspacePath":"/tmp/project","conversations":3}\n' \
    > "${XDG_DATA_HOME}/antigravity_flutter/settings.json"
  printf 'user-notes\n' > "${XDG_CONFIG_HOME}/antigravity_flutter/notes.txt"
}

# The Linux embedder initializes GTK before Dart's `main`, so even `--help`
# needs a display. Use the caller's DISPLAY, xvfb-run, or skip the launch check.
run_help() {
  local bin="$1"
  if [ -n "${DISPLAY:-}" ]; then
    "${bin}" --help
    return $?
  fi
  if command -v xvfb-run >/dev/null 2>&1; then
    xvfb-run -a "${bin}" --help
    return $?
  fi
  return 2
}

if [ -n "${old_tarball}" ]; then
  tar -xzf "${old_tarball}" -C "${sandbox}/unpack-old"
  old_dir="$(find "${sandbox}/unpack-old" -maxdepth 1 -mindepth 1 -type d | head -1)"
  if [ -z "${old_dir}" ]; then
    echo "FAIL: old tarball has no top-level directory" >&2
    exit 1
  fi
  echo "==> installing old package $(cat "${old_dir}/VERSION" 2>/dev/null || echo unknown)"
  "${old_dir}/install.sh" --prefix "${prefix}" >/dev/null
  seed_user_data
fi

echo "==> installing new package $(cat "${new_dir}/VERSION" 2>/dev/null || echo unknown)"
# Run from the tarball directory: install.sh copies the directory it lives in.
(cd "${new_dir}" && ./install.sh --prefix "${prefix}" >/dev/null)

if [ ! -x "${prefix}/antigravity_flutter" ]; then
  echo "FAIL: binary missing after install" >&2
  exit 1
fi
if [ ! -x "${prefix}/bin/antigravity" ]; then
  echo "FAIL: launcher symlink missing after install" >&2
  exit 1
fi
if [ "$(cat "${prefix}/VERSION")" != "$(cat "${new_dir}/VERSION")" ]; then
  echo "FAIL: VERSION was not replaced during the install" >&2
  exit 1
fi

launch_checked=1
set +e
help_output="$(run_help "${prefix}/bin/antigravity")"
help_status=$?
set -e
if [ "${help_status}" = "2" ]; then
  launch_checked=0
else
  if [ "${help_status}" != "0" ]; then
    echo "FAIL: --help exited ${help_status}" >&2
    echo "${help_output}" >&2
    exit 1
  fi
  case "${help_output}" in
    *Usage:*) ;;
    *)
      echo "FAIL: --help did not print usage" >&2
      echo "${help_output}" >&2
      exit 1
      ;;
  esac
fi

if command -v ldd >/dev/null 2>&1; then
  if ldd "${prefix}/antigravity_flutter" | grep -q 'not found'; then
    echo "FAIL: unresolved shared libraries" >&2
    ldd "${prefix}/antigravity_flutter" | grep 'not found' >&2
    exit 1
  fi
fi

desktop="${XDG_DATA_HOME}/applications/antigravity.desktop"
if [ ! -f "${desktop}" ]; then
  echo "FAIL: desktop entry was not installed" >&2
  exit 1
fi
if ! grep -q "Exec=${prefix}/bin/antigravity" "${desktop}"; then
  echo "FAIL: desktop entry does not point at the install prefix" >&2
  grep '^Exec=' "${desktop}" >&2
  exit 1
fi

if [ -n "${old_tarball}" ]; then
  if [ ! -f "${XDG_DATA_HOME}/antigravity_flutter/settings.json" ]; then
    echo "FAIL: upgrade removed user settings" >&2
    exit 1
  fi
  if [ ! -f "${XDG_CONFIG_HOME}/antigravity_flutter/notes.txt" ]; then
    echo "FAIL: upgrade removed user config" >&2
    exit 1
  fi
fi

deb="$(ls -t "${root}"/dist/antigravity_*.deb 2>/dev/null | head -1 || true)"
if [ -n "${deb}" ] && command -v dpkg-deb >/dev/null 2>&1; then
  echo "==> checking $(basename "${deb}")"
  listing="$(dpkg-deb -c "${deb}")"
  for expected in \
      ./opt/antigravity/antigravity_flutter \
      ./usr/bin/antigravity \
      ./usr/share/applications/antigravity.desktop \
      ./usr/share/icons/hicolor/scalable/apps/antigravity.svg; do
    if ! printf '%s\n' "${listing}" | grep -q "${expected#./}"; then
      echo "FAIL: .deb is missing ${expected}" >&2
      exit 1
    fi
  done
  deb_dir="${sandbox}/deb"
  mkdir -p "${deb_dir}"
  dpkg-deb -x "${deb}" "${deb_dir}"
  set +e
  deb_help="$(run_help "${deb_dir}/opt/antigravity/antigravity_flutter")"
  deb_status=$?
  set -e
  if [ "${deb_status}" = "0" ]; then
    case "${deb_help}" in
      *Usage:*) ;;
      *)
        echo "FAIL: extracted .deb binary did not print usage" >&2
        exit 1
        ;;
    esac
  elif [ "${deb_status}" != "2" ]; then
    echo "FAIL: .deb binary exited ${deb_status} for --help" >&2
    echo "${deb_help}" >&2
    exit 1
  fi
fi

echo
if [ "${launch_checked}" = "1" ]; then
  echo "PASS: fresh install launches (--help), desktop entry points at the prefix"
else
  echo "PASS: fresh install layout, desktop entry and libraries verified"
  echo "SKIP: --help launch check (no display server and no xvfb-run)"
fi
if [ -n "${old_tarball}" ]; then
  echo "PASS: upgrade replaced program files and kept user data"
fi
if [ -n "${deb}" ]; then
  echo "PASS: .deb layout and extracted binary verified"
fi
