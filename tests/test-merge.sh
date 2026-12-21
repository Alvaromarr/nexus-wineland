#!/usr/bin/env bash
# Fast tests for merge-hybrid.sh and validate-hybrid.sh using tiny fixtures.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/nexus-wineland-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PW="$TMP/proton"
NX="$TMP/nexus"
OUT="$TMP/out"

mkdir -p \
  "$PW/files/bin" \
  "$PW/files/lib/wine/x86_64-unix" \
  "$PW/files/lib/wine/x86_64-windows" \
  "$PW/files/share/default_pfx/drive_c/windows/system32" \
  "$PW/protonfixes"

printf '#!/bin/sh\n' >"$PW/proton"
chmod +x "$PW/proton"
printf '#!/bin/sh\n' >"$PW/files/bin/wine"
chmod +x "$PW/files/bin/wine"
printf 'wayland\n' >"$PW/files/lib/wine/x86_64-unix/winewayland.so"
printf 'wayland-drv\n' >"$PW/files/lib/wine/x86_64-windows/winewayland.drv"
printf 'pw-kernelbase\n' >"$PW/files/lib/wine/x86_64-windows/kernelbase.dll"
printf 'pw-default-kernelbase\n' >"$PW/files/share/default_pfx/drive_c/windows/system32/kernelbase.dll"

mkdir -p \
  "$NX/files/lib/wine/x86_64-windows" \
  "$NX/files/lib/wine/i386-windows" \
  "$NX/files/share/xodus-nexus/compat" \
  "$NX/files/share/default_pfx/drive_c/windows/system32"

DL_LIB=(
  xgameruntime.dll kernelbase.dll winhttp.dll mscoree.dll windows.web.dll
  twinapi.appcore.dll libnghttp2.dll wintypes.dll windows.ui.core.textinput.dll
  windows.applicationmodel.dll
)
for f in "${DL_LIB[@]}"; do
  printf 'nx-%s\n' "$f" >"$NX/files/lib/wine/x86_64-windows/$f"
  printf 'nx-default-%s\n' "$f" >"$NX/files/share/default_pfx/drive_c/windows/system32/$f"
done
printf 'nx-xgameruntime-i386\n' >"$NX/files/lib/wine/i386-windows/xgameruntime.dll"
printf 'package-registration\n' >"$NX/files/share/xodus-nexus/compat/package-registration.exe"
printf 'nexus-text-host\n' >"$NX/files/share/default_pfx/drive_c/windows/system32/nexus-text-entry-host.exe"
printf 'nexus-text-py\n' >"$NX/files/share/default_pfx/drive_c/windows/system32/nexus-text-entry.py"

python3 - "$NX/XODUS_NEXUS_PATCH.json" "$NX" <<'PY'
import hashlib
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1])
root = pathlib.Path(sys.argv[2])

def sha256(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()

components = {
    "libnghttp2.dll": sha256(root / "files/lib/wine/x86_64-windows/libnghttp2.dll"),
    "xgameruntime.dll": sha256(root / "files/lib/wine/x86_64-windows/xgameruntime.dll"),
}
out.write_text(json.dumps({
    "schema": 1,
    "packageRegistration": {"schema": 1},
    "features": ["xodus-tcp-bridge-v1", "xuser-windows-account-metadata-v1"],
    "components": components,
}, indent=2), encoding="utf-8")
PY

# Merge and validate.
"$ROOT/scripts/merge-hybrid.sh" "$PW" "$NX" "$OUT" >/dev/null
"$ROOT/scripts/validate-hybrid.sh" "$OUT"

# The Nexus DLL must be in the hybrid, but the original Proton-Wineland file
# must remain untouched (hardlink safety).
[ "$(cat "$OUT/files/lib/wine/x86_64-windows/kernelbase.dll")" = "nx-kernelbase.dll" ]
[ "$(cat "$PW/files/lib/wine/x86_64-windows/kernelbase.dll")" = "pw-kernelbase" ]
[ "$(cat "$OUT/files/share/default_pfx/drive_c/windows/system32/kernelbase.dll")" = "nx-default-kernelbase.dll" ]
[ "$(cat "$OUT/files/lib/wine/x86_64-unix/winewayland.so")" = "wayland" ]
[ -f "$OUT/files/share/xodus-nexus/compat/package-registration.exe" ]
[ -f "$OUT/XODUS_NEXUS_PATCH.json" ]

# Validation must fail if a required component is missing.
rm -f "$OUT/files/lib/wine/x86_64-windows/xgameruntime.dll"
if "$ROOT/scripts/validate-hybrid.sh" "$OUT" >/dev/null 2>&1; then
  echo "error: validate-hybrid accepted an incomplete runtime" >&2
  exit 1
fi

# The merge script must refuse a non-empty output directory.
mkdir -p "$TMP/nonempty"
touch "$TMP/nonempty/file"
if "$ROOT/scripts/merge-hybrid.sh" "$PW" "$NX" "$TMP/nonempty" >/dev/null 2>&1; then
  echo "error: merge-hybrid accepted a non-empty output directory" >&2
  exit 1
fi

echo "test-merge: OK"
