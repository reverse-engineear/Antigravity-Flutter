#!/usr/bin/env bash
# Removes an Antigravity installation, and with --purge, its user data.
#
#   ./uninstall.sh [--prefix DIR] [--purge] [--yes]
#
# Program files are removed from DIR (default ~/.local/opt/antigravity). User
# data lives in the platform support directory and is only removed with
# --purge, because it contains conversations, checkpoints and credentials.
set -euo pipefail

prefix="${HOME}/.local/opt/antigravity"
purge=0
assume_yes=0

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
    --purge)
      purge=1
      shift
      ;;
    --yes|-y)
      assume_yes=1
      shift
      ;;
    -h|--help)
      sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "uninstall.sh: unknown argument: $1" >&2
      exit 64
      ;;
  esac
done

case "$prefix" in
  /*) ;;
  *)
    echo "uninstall.sh: --prefix must be an absolute path" >&2
    exit 64
    ;;
esac

# Refuse to delete a home directory, root or a shallow system path.
depth=$(printf '%s' "$prefix" | tr -cd '/' | wc -c)
if [ "$prefix" = "/" ] || [ "$prefix" = "${HOME}" ] || [ "$depth" -lt 3 ]; then
  echo "uninstall.sh: refusing to remove '$prefix'" >&2
  exit 64
fi

data_home="${XDG_DATA_HOME:-${HOME}/.local/share}"
config_home="${XDG_CONFIG_HOME:-${HOME}/.config}"
support="${data_home}/antigravity_flutter"
cache="${XDG_CACHE_HOME:-${HOME}/.cache}/antigravity_flutter"

echo "Program files: $prefix"
echo "Desktop entry: ${data_home}/applications/antigravity.desktop"
echo "Icon:          ${data_home}/icons/hicolor/scalable/apps/antigravity.svg"
if [ "$purge" = "1" ]; then
  echo "User data:     $support"
  echo "Cache:         $cache"
fi

if [ "$assume_yes" != "1" ]; then
  printf 'Continue? [y/N] '
  read -r answer
  case "$answer" in
    y|Y|yes|YES) ;;
    *) echo "Cancelled."; exit 0 ;;
  esac
fi

rm -rf -- "$prefix"
rm -f -- "${data_home}/applications/antigravity.desktop"
rm -f -- "${data_home}/icons/hicolor/scalable/apps/antigravity.svg"
# The install used a per-user bin symlink in some layouts.
rm -f -- "${HOME}/.local/bin/antigravity"

if [ "$purge" = "1" ]; then
  rm -rf -- "$support" "$cache"
  # Older builds wrote here before the support directory was used.
  rm -rf -- "${config_home}/antigravity_flutter"
  echo "Purged conversations, journals, artifacts and credentials."
else
  echo "Kept user data in $support (use --purge to remove it)."
fi

echo "Uninstalled."
