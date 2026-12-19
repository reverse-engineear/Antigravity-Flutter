#!/usr/bin/env bash
# Builds and packages the Linux release.
#
#   tool/package_linux.sh [--skip-build] [--no-deb]
#
# Artifacts in dist/:
#   antigravity-<version>-linux-<arch>.tar.gz   relocatable bundle + install.sh
#   antigravity_<version>_<debarch>.deb         system package (opt + launcher)
#   SHA256SUMS
#   update-manifest.json                        version, channel, url, sha256, notes
#
# The manifest is signed when UPDATE_SIGNING_KEY points at an RSA/EC private
# key; the signature is the base64 of `openssl dgst -sha256 -sign` over the
# tarball, which is what the in-app updater verifies.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${root}"

flutter_bin="${FLUTTER:-flutter}"
skip_build=0
make_deb=1

while [ $# -gt 0 ]; do
  case "$1" in
    --skip-build) skip_build=1 ;;
    --no-deb) make_deb=0 ;;
    -h|--help)
      sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "package_linux.sh: unknown argument: $1" >&2
      exit 64
      ;;
  esac
  shift
done

version="$(awk -F': *' '/^version:/{print $2; exit}' pubspec.yaml | sed 's/+.*//')"
if [ -z "${version}" ]; then
  echo "package_linux.sh: could not read version from pubspec.yaml" >&2
  exit 65
fi

host_arch="$(uname -m)"
case "${host_arch}" in
  aarch64|arm64) bundle_arch=arm64; deb_arch=arm64 ;;
  x86_64|amd64) bundle_arch=x64; deb_arch=amd64 ;;
  *)
    echo "package_linux.sh: unsupported architecture ${host_arch}" >&2
    exit 65
    ;;
esac

channel="${UPDATE_CHANNEL:-stable}"
case "${channel}" in
  stable|beta) ;;
  *)
    echo "package_linux.sh: UPDATE_CHANNEL must be stable or beta" >&2
    exit 69
    ;;
esac

bundle="${root}/build/linux/${bundle_arch}/release/bundle"
if [ "${skip_build}" = "0" ]; then
  echo "==> flutter build linux --release (${channel})"
  ANTIGRAVITY_CHANNEL="${channel}" "${flutter_bin}" build linux --release \
    --no-pub --dart-define=ANTIGRAVITY_CHANNEL="${channel}"
fi

if [ ! -x "${bundle}/antigravity_flutter" ]; then
  echo "package_linux.sh: missing release bundle at ${bundle}" >&2
  exit 66
fi

# The release binary must resolve every shared library on this host; a missing
# soname here means the .deb would install but not start.
if command -v ldd >/dev/null 2>&1; then
  if ldd "${bundle}/antigravity_flutter" | grep -q 'not found'; then
    echo "package_linux.sh: unresolved shared libraries:" >&2
    ldd "${bundle}/antigravity_flutter" | grep 'not found' >&2
    exit 67
  fi
fi

dist="${root}/dist"
rm -rf "${dist}"
mkdir -p "${dist}"

if [ "${channel}" = "beta" ]; then
  name="antigravity-beta-${version}-linux-${bundle_arch}"
  desktop_name="antigravity-beta.desktop"
  desktop_source="packaging/antigravity-beta.desktop"
  icon_name="antigravity-beta.svg"
  deb_package="antigravity-beta-flutter"
  deb_opt="antigravity-beta"
  deb_bin="antigravity-beta"
else
  name="antigravity-${version}-linux-${bundle_arch}"
  desktop_name="antigravity.desktop"
  desktop_source="packaging/antigravity.desktop"
  icon_name="antigravity.svg"
  deb_package="antigravity-flutter"
  deb_opt="antigravity"
  deb_bin="antigravity"
fi
stage="$(mktemp -d)"
deb_root=""
cleanup() {
  rm -rf "${stage}"
  if [ -n "${deb_root}" ]; then rm -rf "${deb_root}"; fi
}
trap cleanup EXIT

mkdir -p "${stage}/${name}/share/applications" \
  "${stage}/${name}/share/icons/hicolor/scalable/apps"
cp -a "${bundle}/." "${stage}/${name}/"
install -m 755 packaging/install.sh "${stage}/${name}/install.sh"
install -m 755 tool/uninstall.sh "${stage}/${name}/uninstall.sh"
install -m 644 LICENSE "${stage}/${name}/LICENSE"
install -m 644 THIRD_PARTY_NOTICES.md "${stage}/${name}/THIRD_PARTY_NOTICES.md"
install -m 644 "${desktop_source}" \
  "${stage}/${name}/share/applications/${desktop_name}"
install -m 644 packaging/antigravity.svg \
  "${stage}/${name}/share/icons/hicolor/scalable/apps/${icon_name}"
printf '%s\n' "${version}" > "${stage}/${name}/VERSION"
printf '%s\n' "${channel}" > "${stage}/${name}/CHANNEL"

# Deterministic tarball: fixed mtimes, sorted names, owned by root and gzip
# without a name/timestamp header, so rebuilding the same tree yields the same
# bytes. Override SOURCE_DATE_EPOCH to stamp a release date.
epoch="${SOURCE_DATE_EPOCH:-1760000000}"
tar --sort=name --mtime="@${epoch}" --owner=0 --group=0 --numeric-owner \
  -C "${stage}" -cf - "${name}" | gzip -n -9 > "${dist}/${name}.tar.gz"
size_bytes="$(stat -c %s "${dist}/${name}.tar.gz")"
budget_bytes=$((12 * 1024 * 1024))
echo "==> ${dist}/${name}.tar.gz ($((size_bytes / 1024 / 1024)) MiB)"
if [ "${size_bytes}" -gt "${budget_bytes}" ]; then
  echo "package_linux.sh: tarball is larger than the 12 MiB budget" >&2
  echo "  ${size_bytes} bytes; check new assets before shipping." >&2
  exit 70
fi

if [ "${make_deb}" = "1" ]; then
  if ! command -v dpkg-deb >/dev/null 2>&1; then
    echo "package_linux.sh: dpkg-deb not found, skipping the .deb" >&2
  else
    deb_root="$(mktemp -d)"
    mkdir -p "${deb_root}/DEBIAN" \
      "${deb_root}/opt/${deb_opt}" \
      "${deb_root}/usr/bin" \
      "${deb_root}/usr/share/applications" \
      "${deb_root}/usr/share/icons/hicolor/scalable/apps"
    cp -a "${bundle}/." "${deb_root}/opt/${deb_opt}/"
    ln -s "/opt/${deb_opt}/antigravity_flutter" "${deb_root}/usr/bin/${deb_bin}"
    install -m 644 "${desktop_source}" \
      "${deb_root}/usr/share/applications/${desktop_name}"
    install -m 644 packaging/antigravity.svg \
      "${deb_root}/usr/share/icons/hicolor/scalable/apps/${icon_name}"

    installed_kb="$(du -sk "${deb_root}/opt" | awk '{print $1}')"
    cat > "${deb_root}/DEBIAN/control" <<EOF
Package: ${deb_package}
Version: ${version}
Section: devel
Priority: optional
Architecture: ${deb_arch}
Installed-Size: ${installed_kb}
Maintainer: Antigravity Flutter <noreply@localhost>
Depends: libc6, libstdc++6, libgtk-3-0, libglib2.0-0, libblkid1, liblzma5
Recommends: xdg-utils
Description: Agentic coding workspace
 A Flutter desktop workspace with streaming agent chat, approvals enforced at
 the execution layer, a sandboxed command runner, MCP servers, subagents,
 checkpoints, a code editor, a terminal and git integration.
EOF

    if [ "${channel}" = "beta" ]; then
      deb="${dist}/antigravity-beta_${version}_${deb_arch}.deb"
    else
      deb="${dist}/antigravity_${version}_${deb_arch}.deb"
    fi
    dpkg-deb --build --root-owner-group "${deb_root}" "${deb}" >/dev/null
    echo "==> ${deb}"
    rm -rf "${deb_root}"
    deb_root=""
  fi
fi

tar_gz="${dist}/${name}.tar.gz"
sha="$(sha256sum "${tar_gz}" | awk '{print $1}')"
base="${UPDATE_BASE_URL:-https://downloads.example.invalid/antigravity/}"
case "${base}" in
  */) ;;
  *) base="${base}/" ;;
esac

signature=""
if [ -n "${UPDATE_SIGNING_KEY:-}" ]; then
  if [ ! -f "${UPDATE_SIGNING_KEY}" ]; then
    echo "package_linux.sh: UPDATE_SIGNING_KEY does not exist" >&2
    exit 68
  fi
  sig_file="$(mktemp)"
  openssl dgst -sha256 -sign "${UPDATE_SIGNING_KEY}" \
    -out "${sig_file}" "${tar_gz}"
  signature="$(base64 -w0 "${sig_file}")"
  rm -f "${sig_file}"
  echo "==> manifest signed with ${UPDATE_SIGNING_KEY}"
fi

if command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' 2>/dev/null; then
  python3 tool/sbom.py --out "${dist}/sbom.json"
else
  echo "NOTE: PyYAML is missing; dist/sbom.json was not generated." >&2
fi

cat > "${dist}/update-manifest.json" <<EOF
{
  "version": "${version}",
  "channel": "${channel}",
  "url": "${base}${name}.tar.gz",
  "sha256": "${sha}",
  "signature": "${signature}",
  "notes": "Sandboxed command execution, enforced destructive-command approval, crash recovery journal, gateway retries and encrypted credential storage."
}
EOF

(
  cd "${dist}"
  sha256sum ./*.tar.gz ./*.deb ./sbom.json 2>/dev/null > SHA256SUMS || true
)

echo "==> ${dist}/SHA256SUMS"
echo "==> ${dist}/update-manifest.json"
echo
echo "Version ${version} (${deb_arch}) packaged."
if [ -z "${UPDATE_SIGNING_KEY:-}" ]; then
  echo "NOTE: no UPDATE_SIGNING_KEY set, so the manifest carries an empty signature."
fi
if [ "${base}" = "https://downloads.example.invalid/antigravity/" ]; then
  echo "NOTE: UPDATE_BASE_URL was not set; the manifest URL is a placeholder."
fi
