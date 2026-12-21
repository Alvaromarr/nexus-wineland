#!/usr/bin/env bash
# Build and package Nexus-Wineland-Wayland from upstream releases.
#
# Usage:
#   scripts/build-release.sh [--plan build-plan.json] \
#       [--dist-dir DIR] [--cache-dir DIR] [--proton-tag TAG] [--nexus-tag TAG] \
#       [--variant x86_64|x86_64_v3] [--keep-work] [--work-dir DIR]
#
# With --plan it uses the URLs and versions resolved by scripts/resolve-release.py.
# Without --plan it resolves the latest releases itself.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PLAN=""
DIST_DIR="$ROOT/dist"
CACHE_DIR="$ROOT/.cache/upstream"
PROTON_TAG=""
NEXUS_TAG=""
VARIANT="x86_64"
KEEP_WORK=0
WORK_DIR=""

die() {
  echo "build-release: $*" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --plan) PLAN="$2"; shift 2 ;;
    --dist-dir) DIST_DIR="$2"; shift 2 ;;
    --cache-dir) CACHE_DIR="$2"; shift 2 ;;
    --proton-tag) PROTON_TAG="$2"; shift 2 ;;
    --nexus-tag) NEXUS_TAG="$2"; shift 2 ;;
    --variant) VARIANT="$2"; shift 2 ;;
    --keep-work) KEEP_WORK=1; shift ;;
    --work-dir) WORK_DIR="$2"; shift 2 ;;
    -h|--help) sed -n '1,10p' "$0"; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

mkdir -p "$DIST_DIR"
DIST_DIR="$(cd "$DIST_DIR" && pwd)"
mkdir -p "$CACHE_DIR"
CACHE_DIR="$(cd "$CACHE_DIR" && pwd)"

if [ -n "$WORK_DIR" ]; then
  mkdir -p "$WORK_DIR"
  WORK_DIR="$(cd "$WORK_DIR" && pwd)"
  KEEP_WORK=1
else
  WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nexus-wineland-build.XXXXXX")"
fi

cleanup() {
  if [ "$KEEP_WORK" -eq 0 ]; then
    rm -rf "$WORK_DIR"
  fi
}
trap cleanup EXIT

if [ -n "$PLAN" ]; then
  [ -f "$PLAN" ] || die "plan file not found: $PLAN"
  PLAN="$(cd "$(dirname "$PLAN")" && pwd)/$(basename "$PLAN")"
else
  PLAN="$WORK_DIR/build-plan.json"
  python3 "$ROOT/scripts/resolve-release.py" \
    --proton-tag "$PROTON_TAG" \
    --nexus-tag "$NEXUS_TAG" \
    --variant "$VARIANT" \
    --output-json "$PLAN" \
    --github-output ""
fi

plan_get() {
  python3 - "$PLAN" "$1" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
value = data
for part in sys.argv[2].split("."):
    value = value[part]
if isinstance(value, bool):
    print("true" if value else "false")
elif value is None:
    print("")
else:
    print(value)
PY
}

PW_VER="$(plan_get proton.version)"
PW_ASSET="$(plan_get proton.asset_name)"
PW_URL="$(plan_get proton.asset_url)"
PW_SHA_URL="$(plan_get proton.checksum_url)"
NX_VER="$(plan_get nexus.version)"
NX_SHORT="$(plan_get nexus.short)"
NX_ASSET="$(plan_get nexus.asset_name)"
NX_URL="$(plan_get nexus.asset_url)"
NX_SHA_URL="$(plan_get nexus.checksum_url)"
REL_TAG="$(plan_get release.tag)"
REL_NAME="$(plan_get release.name)"
PLAN_VARIANT="$(plan_get variant)"
[ -n "$PLAN_VARIANT" ] && VARIANT="$PLAN_VARIANT"

[ -n "$PW_ASSET" ] && [ -n "$PW_URL" ] && [ -n "$PW_SHA_URL" ] || die "invalid plan: missing Proton-Wineland data"
[ -n "$NX_ASSET" ] && [ -n "$NX_URL" ] && [ -n "$NX_SHA_URL" ] || die "invalid plan: missing Nexus Runtime data"

curl_extra=()
if [ -n "${CI:-}" ] || [ "${GITHUB_ACTIONS:-}" = "true" ]; then
  curl_extra+=(--no-progress-meter)
fi

fetch_verified() {
  local url="$1"
  local checksum_url="$2"
  local dest_dir="$3"
  local name="$4"
  local dest="$dest_dir/$name"
  local hashfile="$dest_dir/$name.sha512"
  local expected actual

  mkdir -p "$dest_dir"
  if [ -f "$dest" ] && [ -f "$hashfile" ]; then
    expected="$(awk 'NR==1 {print $1}' "$hashfile")"
    actual="$(sha512sum "$dest" | awk '{print $1}')"
    if [ -n "$expected" ] && [ "$expected" = "$actual" ]; then
      echo "cache hit: $name"
      return 0
    fi
  fi

  echo "downloading $name ..."
  rm -f "$dest.part" "$hashfile.part"
  curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 --max-time 1800 \
    "${curl_extra[@]}" -o "$dest.part" "$url"
  curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 --max-time 120 \
    "${curl_extra[@]}" -o "$hashfile.part" "$checksum_url"

  expected="$(awk 'NR==1 {print $1}' "$hashfile.part")"
  actual="$(sha512sum "$dest.part" | awk '{print $1}')"
  if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
    rm -f "$dest.part" "$hashfile.part"
    die "SHA-512 mismatch for $name"
  fi
  mv "$hashfile.part" "$hashfile"
  mv "$dest.part" "$dest"
  echo "sha512 OK: $name"
}

detect_root() {
  local dir="$1"
  local label="$2"
  local candidate=""
  while IFS= read -r candidate; do
    local parent
    parent="$(dirname "$candidate")"
    if [ -d "$parent/files" ] && [ -f "$parent/proton" ]; then
      printf '%s\n' "$parent"
      return 0
    fi
  done < <(find "$dir" -maxdepth 4 -type f -name proton -print 2>/dev/null || true)
  die "could not locate the $label runtime root inside $dir"
}

# Start from a clean set of outputs for the filenames we generate.
rm -f "$DIST_DIR"/Nexus-Wineland-Wayland-*.tar.xz* \
      "$DIST_DIR"/build-manifest.json "$DIST_DIR"/release-notes.md

PW_TARBALL="$CACHE_DIR/$PW_ASSET"
NX_TARBALL="$CACHE_DIR/$NX_ASSET"
fetch_verified "$PW_URL" "$PW_SHA_URL" "$CACHE_DIR" "$PW_ASSET"
fetch_verified "$NX_URL" "$NX_SHA_URL" "$CACHE_DIR" "$NX_ASSET"

mkdir -p "$WORK_DIR/extract-pw" "$WORK_DIR/extract-nx"
echo "extracting Proton-Wineland ..."
tar -xJf "$PW_TARBALL" -C "$WORK_DIR/extract-pw"
echo "extracting Nexus Runtime ..."
tar -xJf "$NX_TARBALL" -C "$WORK_DIR/extract-nx"

PW_ROOT="$(detect_root "$WORK_DIR/extract-pw" "Proton-Wineland")"
NX_ROOT="$(detect_root "$WORK_DIR/extract-nx" "Nexus Runtime")"

HYBRID="$WORK_DIR/Nexus-Wineland-Wayland"
rm -rf "$HYBRID"
bash "$ROOT/scripts/merge-hybrid.sh" "$PW_ROOT" "$NX_ROOT" "$HYBRID"
bash "$ROOT/scripts/validate-hybrid.sh" "$HYBRID"

ARCHIVE_NAME="Nexus-Wineland-Wayland-${PW_VER}-${NX_SHORT}-${VARIANT}.tar.xz"
echo "packaging $ARCHIVE_NAME ..."
tar -C "$WORK_DIR" --sort=name --owner=0 --group=0 --numeric-owner \
  -cf - Nexus-Wineland-Wayland | xz -T0 -6 > "$DIST_DIR/$ARCHIVE_NAME"
(cd "$DIST_DIR" && sha256sum "$ARCHIVE_NAME" > "$ARCHIVE_NAME.sha256" && sha512sum "$ARCHIVE_NAME" > "$ARCHIVE_NAME.sha512")

python3 "$ROOT/scripts/make-manifest.py" \
  --plan "$PLAN" \
  --dist-dir "$DIST_DIR" \
  --archive-name "$ARCHIVE_NAME" \
  --repo "${GITHUB_REPOSITORY:-}" \
  --commit "${GITHUB_SHA:-}"

echo "build-release: OK"
echo "  release:  $REL_TAG ($REL_NAME)"
echo "  archive:  $DIST_DIR/$ARCHIVE_NAME"
if [ "$KEEP_WORK" -eq 1 ]; then
  echo "  work dir: $WORK_DIR"
fi
ls -lh "$DIST_DIR"
