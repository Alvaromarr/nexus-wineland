#!/usr/bin/env bash
# Sanity-check a merged Nexus-Wineland-Wayland directory.
#
# Usage: scripts/validate-hybrid.sh <hybrid-dir>
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: scripts/validate-hybrid.sh <hybrid-dir>" >&2
  exit 2
fi

H="$1"

die() {
  echo "validate-hybrid: $*" >&2
  exit 1
}

[ -d "$H" ] || die "directory not found: $H"

for rel in \
  proton \
  files/bin/wine \
  files/lib/wine/x86_64-unix/winewayland.so \
  files/lib/wine/x86_64-windows/winewayland.drv \
  files/lib/wine/x86_64-windows/xgameruntime.dll \
  files/lib/wine/x86_64-windows/libnghttp2.dll \
  files/share/xodus-nexus/compat/package-registration.exe \
  XODUS_NEXUS_PATCH.json \
  files/share/default_pfx/drive_c/windows/system32/xgameruntime.dll; do
  [ -e "$H/$rel" ] || die "missing $rel"
done

[ -x "$H/proton" ] || die "proton is not executable"
[ -x "$H/files/bin/wine" ] || die "files/bin/wine is not executable"

# These compatibility and WinRT overrides are needed when the Nexus Xbox
# components run on top of Proton-Wineland's Wine core.
for f in \
  kernelbase.dll \
  winhttp.dll \
  mscoree.dll \
  windows.web.dll \
  twinapi.appcore.dll \
  wintypes.dll \
  windows.ui.core.textinput.dll \
  windows.applicationmodel.dll; do
  [ -f "$H/files/lib/wine/x86_64-windows/$f" ] || die "missing files/lib/wine/x86_64-windows/$f"
  [ -f "$H/files/share/default_pfx/drive_c/windows/system32/$f" ] || \
    die "missing files/share/default_pfx/drive_c/windows/system32/$f"
done

if [ -f "$H/files/share/xodus-nexus/compat/PlayFabGameSave.dll" ]; then
  :
else
  echo "validate-hybrid: warning: PlayFabGameSave.dll is missing (cloud saves may be affected)" >&2
fi

python3 - "$H" <<'PY'
import hashlib
import json
import pathlib
import sys

h = pathlib.Path(sys.argv[1])
patch_path = h / "XODUS_NEXUS_PATCH.json"
patch = json.loads(patch_path.read_text(encoding="utf-8"))

if patch.get("schema") != 1:
    raise SystemExit("XODUS_NEXUS_PATCH.json: schema is not 1")
pr = patch.get("packageRegistration") or {}
if pr.get("schema") != 1:
    raise SystemExit("XODUS_NEXUS_PATCH.json: packageRegistration.schema is not 1")
features = patch.get("features") or []
if "xodus-tcp-bridge-v1" not in features:
    raise SystemExit("XODUS_NEXUS_PATCH.json: missing xodus-tcp-bridge-v1 feature")

def sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()

components = patch.get("components") or {}
for name in ("libnghttp2.dll", "xgameruntime.dll"):
    path = h / "files/lib/wine/x86_64-windows" / name
    expected = components.get(name)
    if expected and sha256(path) != expected.lower():
        raise SystemExit(f"{name}: SHA-256 does not match XODUS_NEXUS_PATCH.json")

print(
    f"validate-hybrid: OK (features={len(features)}, components={len(components)}, "
    f"winewayland=ok, libnghttp2=ok)"
)
PY
