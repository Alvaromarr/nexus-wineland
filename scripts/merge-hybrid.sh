#!/usr/bin/env bash
# Merge Proton-Wineland (Wayland-capable Wine) with the Xbox components from
# Nexus Runtime into a new directory.
#
# Usage:
#   scripts/merge-hybrid.sh [--copy] <proton-wineland-dir> <nexus-runtime-dir> <output-dir>
#
# By default Proton-Wineland is copied with hardlinks (cp -al) to save space.
# Pass --copy to make a standalone copy. Replaced files are always unlinked
# before writing so the original Proton-Wineland installation is never modified.
set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage: scripts/merge-hybrid.sh [--copy] <proton-wineland-dir> <nexus-runtime-dir> <output-dir>
USAGE
}

MODE="link"
if [ "${1:-}" = "--copy" ]; then
  MODE="copy"
  shift
fi
if [ "$#" -ne 3 ]; then
  usage
  exit 2
fi

PW="$1"
NX="$2"
OUT="$3"

die() {
  echo "merge-hybrid: $*" >&2
  exit 1
}

[ -d "$PW" ] || die "Proton-Wineland directory not found: $PW"
[ -d "$NX" ] || die "Nexus Runtime directory not found: $NX"
[ -f "$PW/proton" ] || die "not a Proton-Wineland runtime (missing proton): $PW"
[ -d "$PW/files" ] || die "not a Proton-Wineland runtime (missing files/): $PW"
[ -f "$NX/XODUS_NEXUS_PATCH.json" ] || die "not a Nexus Runtime (missing XODUS_NEXUS_PATCH.json): $NX"
[ -f "$NX/files/share/xodus-nexus/compat/package-registration.exe" ] || \
  die "Nexus Runtime does not contain files/share/xodus-nexus/compat/package-registration.exe"

case "$OUT" in
  ""|"/") die "invalid output directory: $OUT" ;;
esac
if [ -e "$OUT" ] && [ -n "$(ls -A "$OUT" 2>/dev/null || true)" ]; then
  die "output directory already exists and is not empty: $OUT"
fi
mkdir -p "$OUT"

# Proton-Wineland is the base: Wine 11 with winewayland and the Wineland
# graphics stack. Hardlinks keep CI fast and avoid duplicating ~1.7 GB.
if [ "$MODE" = "link" ]; then
  if ! cp -al "$PW/." "$OUT/" 2>/dev/null; then
    echo "merge-hybrid: hardlink copy failed (different filesystem?); falling back to a full copy" >&2
    find "$OUT" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
    cp -a "$PW/." "$OUT/"
  fi
else
  cp -a "$PW/." "$OUT/"
fi

# Curated Nexus components. Deliberately do NOT copy Nexus's DXVK/VKD3D/D3D
# DLLs: Proton-Wineland's newer graphics stack stays in place.
NEXUS_DLLS=(
  xgameruntime.dll
  kernelbase.dll
  winhttp.dll
  mscoree.dll
  windows.web.dll
  twinapi.appcore.dll
  libnghttp2.dll
  wintypes.dll
  windows.ui.core.textinput.dll
  windows.applicationmodel.dll
)
NEXUS_HELPERS=(
  nexus-text-entry-host.exe
  nexus-text-entry.py
)

# The patch metadata identifies the build as an Xbox runtime and describes
# the available features.
rm -f "$OUT/XODUS_NEXUS_PATCH.json"
cp -p "$NX/XODUS_NEXUS_PATCH.json" "$OUT/XODUS_NEXUS_PATCH.json"

rm -rf "$OUT/files/share/xodus-nexus"
mkdir -p "$OUT/files/share"
cp -a "$NX/files/share/xodus-nexus" "$OUT/files/share/xodus-nexus"

# Wine builtins live in files/lib/wine/<arch>-windows. Unlink before copying
# because the destination may be a hardlink to the original Proton-Wineland.
for arch in x86_64-windows i386-windows; do
  src_dir="$NX/files/lib/wine/$arch"
  dst_dir="$OUT/files/lib/wine/$arch"
  [ -d "$src_dir" ] || continue
  mkdir -p "$dst_dir"
  for f in "${NEXUS_DLLS[@]}"; do
    src="$src_dir/$f"
    dst="$dst_dir/$f"
    if [ -f "$src" ]; then
      rm -f "$dst"
      cp -p "$src" "$dst"
    fi
  done
done

# Also place the components in the runtime's default prefix so newly created
# prefixes get them immediately. In Proton-Wineland these paths are usually
# symlinks into lib/wine; replacing them with regular files is intentional.
PFX_SRC="$NX/files/share/default_pfx/drive_c/windows/system32"
PFX_DST="$OUT/files/share/default_pfx/drive_c/windows/system32"
if [ -d "$PFX_SRC" ]; then
  mkdir -p "$PFX_DST"
  for f in "${NEXUS_DLLS[@]}" "${NEXUS_HELPERS[@]}"; do
    src="$PFX_SRC/$f"
    dst="$PFX_DST/$f"
    if [ -f "$src" ]; then
      rm -f "$dst"
      cp -p "$src" "$dst"
    fi
  done
fi

# Drop stale bytecode caches so no build-machine paths leak into the package.
find "$OUT" -type d -name __pycache__ -prune -exec rm -rf {} + 2>/dev/null || true

echo "merge-hybrid: OK -> $OUT (mode=$MODE)"
