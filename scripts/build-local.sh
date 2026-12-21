#!/usr/bin/env bash
# Build Nexus-Wineland-Wayland locally.
#
# Default mode resolves and downloads the latest stable Proton-Wineland and
# Nexus Runtime releases, verifies their SHA-512 checksums, builds the hybrid
# runtime, and unpacks the runtime into the output directory.
#
# Local-directory mode merges already extracted runtimes without network access:
#   scripts/build-local.sh --proton-dir DIR --nexus-dir DIR
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT="$ROOT/build"
VARIANT="x86_64"
PROTON_TAG=""
NEXUS_TAG=""
PROTON_DIR=""
NEXUS_DIR=""
CACHE_DIR="$ROOT/.cache/upstream"
LINK=0
KEEP_WORK=0

usage() {
  cat <<'USAGE'
Usage: scripts/build-local.sh [options]

Options:
  --output DIR          Output directory (default: ./build)
  --variant VARIANT     Proton-Wineland variant: x86_64 or x86_64_v3
  --proton-tag TAG      Proton-Wineland tag (default: latest stable)
  --nexus-tag TAG       Nexus Runtime tag (default: latest stable)
  --proton-dir DIR      Use an extracted Proton-Wineland directory (no download)
  --nexus-dir DIR       Use an extracted Nexus Runtime directory (no download)
  --cache-dir DIR       Upstream download cache (default: ./.cache/upstream)
  --link                With --proton-dir/--nexus-dir, hardlink instead of copying
  --keep-work           Keep the temporary work directory
  -h, --help            Show this help

Default mode downloads and verifies the latest upstream releases, builds the
hybrid runtime, archive and manifest, and leaves the runtime unpacked in
<output>/Nexus-Wineland-Wayland.

Local-directory mode uses runtimes you already extracted and requires no
network access. The result is <output>/Nexus-Wineland-Wayland.
USAGE
}

die() {
  echo "build-local: $*" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --output) OUTPUT="$2"; shift 2 ;;
    --variant) VARIANT="$2"; shift 2 ;;
    --proton-tag) PROTON_TAG="$2"; shift 2 ;;
    --nexus-tag) NEXUS_TAG="$2"; shift 2 ;;
    --proton-dir) PROTON_DIR="$2"; shift 2 ;;
    --nexus-dir) NEXUS_DIR="$2"; shift 2 ;;
    --cache-dir) CACHE_DIR="$2"; shift 2 ;;
    --link) LINK=1; shift ;;
    --keep-work) KEEP_WORK=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (use --help)" ;;
  esac
done

case "$VARIANT" in
  x86_64|x86_64_v3) ;;
  *) die "unsupported variant: $VARIANT (use x86_64 or x86_64_v3)" ;;
esac

if { [ -n "$PROTON_DIR" ] && [ -z "$NEXUS_DIR" ]; } || { [ -z "$PROTON_DIR" ] && [ -n "$NEXUS_DIR" ]; }; then
  die "pass both --proton-dir and --nexus-dir, or neither"
fi

mkdir -p "$OUTPUT"
OUTPUT="$(cd "$OUTPUT" && pwd)"

if [ -n "$PROTON_DIR" ]; then
  # Local-directory mode: no network access.
  [ -d "$PROTON_DIR" ] || die "Proton-Wineland directory not found: $PROTON_DIR"
  [ -d "$NEXUS_DIR" ] || die "Nexus Runtime directory not found: $NEXUS_DIR"
  TMP="$(mktemp -d "$OUTPUT/.nexus-wineland-local.XXXXXX")"
  if [ "$KEEP_WORK" -eq 0 ]; then
    trap 'rm -rf "$TMP"' EXIT
  fi
  STAGE="$TMP/Nexus-Wineland-Wayland"
  merge_args=()
  if [ "$LINK" -eq 0 ]; then
    merge_args+=(--copy)
  fi
  bash "$ROOT/scripts/merge-hybrid.sh" "${merge_args[@]}" "$PROTON_DIR" "$NEXUS_DIR" "$STAGE"
  bash "$ROOT/scripts/validate-hybrid.sh" "$STAGE"
  rm -rf "$OUTPUT/Nexus-Wineland-Wayland"
  mv "$STAGE" "$OUTPUT/Nexus-Wineland-Wayland"
  echo "build-local: OK (local directories)"
  echo "  runtime: $OUTPUT/Nexus-Wineland-Wayland"
  if [ "$KEEP_WORK" -eq 1 ]; then
    echo "  work dir: $TMP"
  fi
  exit 0
fi

# Upstream mode: download, verify, merge, validate, package and unpack.
cmd=(bash "$ROOT/scripts/build-release.sh" --dist-dir "$OUTPUT" --cache-dir "$CACHE_DIR" --variant "$VARIANT")
if [ -n "$PROTON_TAG" ]; then
  cmd+=(--proton-tag "$PROTON_TAG")
fi
if [ -n "$NEXUS_TAG" ]; then
  cmd+=(--nexus-tag "$NEXUS_TAG")
fi
if [ "$KEEP_WORK" -eq 1 ]; then
  cmd+=(--keep-work)
fi
"${cmd[@]}"

archive=""
while IFS= read -r candidate; do
  archive="$candidate"
done < <(find "$OUTPUT" -maxdepth 1 -type f -name 'Nexus-Wineland-Wayland-*.tar.xz' -print | sort)
[ -n "$archive" ] || die "build finished without producing a runtime archive in $OUTPUT"

rm -rf "$OUTPUT/Nexus-Wineland-Wayland"
tar -xJf "$archive" -C "$OUTPUT"
bash "$ROOT/scripts/validate-hybrid.sh" "$OUTPUT/Nexus-Wineland-Wayland"

echo "build-local: OK"
echo "  runtime: $OUTPUT/Nexus-Wineland-Wayland"
echo "  archive: $archive"
if [ -f "$OUTPUT/build-manifest.json" ]; then
  echo "  manifest: $OUTPUT/build-manifest.json"
fi
