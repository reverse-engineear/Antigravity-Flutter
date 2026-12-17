#!/usr/bin/env bash
# Installs an unpacked Antigravity bundle.
#
#   ./install.sh [--prefix DIR] [--no-desktop]
#
# Defaults to ~/.local/opt/antigravity. The program files live under DIR; a
# `DIR/bin/antigravity` symlink is created for convenience. User data (settings,
# conversations, run journal) is never stored here, so replacing DIR during an
# upgrade leaves it untouched.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
prefix="${HOME}/.local/opt/antigravity"
desktop=1

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)
      prefix="$2"
      shift 2
      ;;
    --prefix=*)
      prefix="${1#*=}"
      shift
      ;;
    --no-desktop)
      desktop=0
      shift
      ;;
    -h|--help)
      sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "install.sh: unknown argument: $1" >&2
      exit 64
      ;;
  esac
done

case "$prefix" in
  /*) ;;
  *)
    echo "install.sh: --prefix must be an absolute path" >&2
    exit 64
    ;;
esac

if [ ! -x "${here}/antigravity_flutter" ]; then
  echo "install.sh: antigravity_flutter is missing next to this script" >&2
  exit 66
fi

mkdir -p "${prefix}"
cp -a "${here}/." "${prefix}/"
mkdir -p "${prefix}/bin"
ln -sfn "${prefix}/antigravity_flutter" "${prefix}/bin/antigravity"

if [ "${desktop}" = "1" ]; then
  data_home="${XDG_DATA_HOME:-${HOME}/.local/share}"
  mkdir -p "${data_home}/applications" \
    "${data_home}/icons/hicolor/scalable/apps"
  install -m 644 "${here}/share/applications/antigravity.desktop" \
    "${data_home}/applications/antigravity.desktop"
  install -m 644 "${here}/share/icons/hicolor/scalable/apps/antigravity.svg" \
    "${data_home}/icons/hicolor/scalable/apps/antigravity.svg"
  if [ -d "${data_home}/applications" ]; then
    # Point the launcher at this prefix rather than an assumed /usr/bin entry.
    sed -i "s|^Exec=.*|Exec=${prefix}/bin/antigravity %U|" \
      "${data_home}/applications/antigravity.desktop" 2>/dev/null || true
  fi
  echo "Desktop entry: ${data_home}/applications/antigravity.desktop"
fi

echo "Installed to ${prefix}"
echo "Run: ${prefix}/bin/antigravity --help"
