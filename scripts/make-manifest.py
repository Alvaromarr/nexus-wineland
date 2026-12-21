#!/usr/bin/env python3
"""Write build-manifest.json and release-notes.md for a built release."""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path


def digest(path: Path, algorithm: str) -> str:
    h = hashlib.new(algorithm)
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--plan", required=True)
    parser.add_argument("--dist-dir", required=True)
    parser.add_argument("--archive-name", required=True)
    parser.add_argument("--manifest-out", default="")
    parser.add_argument("--notes-out", default="")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", ""))
    parser.add_argument("--commit", default=os.environ.get("GITHUB_SHA", ""))
    args = parser.parse_args()

    plan_path = Path(args.plan)
    dist = Path(args.dist_dir)
    plan = json.loads(plan_path.read_text(encoding="utf-8"))
    archive = dist / args.archive_name
    if not archive.is_file():
        raise SystemExit(f"make-manifest: file not found: {archive}")

    assets: dict[str, dict] = {
        args.archive_name: {
            "sha256": digest(archive, "sha256"),
            "sha512": digest(archive, "sha512"),
            "size": archive.stat().st_size,
        }
    }

    built_at = (
        datetime.datetime.now(datetime.timezone.utc)
        .isoformat()
        .replace("+00:00", "Z")
    )
    manifest = {
        "schema": 1,
        "built_at": built_at,
        "repository": args.repo or None,
        "source_commit": args.commit or None,
        "variant": plan.get("variant"),
        "release": plan.get("release", {}),
        "proton_wineland": plan.get("proton", {}),
        "nexus_runtime": plan.get("nexus", {}),
        "assets": assets,
        "runtime_layout": {
            "top_level_dir": "Nexus-Wineland-Wayland",
            "proton": "proton",
            "winewayland": "files/lib/wine/x86_64-unix/winewayland.so",
            "xodus_patch": "XODUS_NEXUS_PATCH.json",
        },
    }

    manifest_out = Path(args.manifest_out) if args.manifest_out else dist / "build-manifest.json"
    manifest_out.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    proton = plan.get("proton", {})
    nexus = plan.get("nexus", {})
    variant = plan.get("variant", "")
    archive_info = assets[args.archive_name]

    lines: list[str] = []
    lines.append(f"# Nexus-Wineland-Wayland {variant}")
    lines.append("")
    lines.append(
        "Automatically generated hybrid runtime: **Proton-Wineland** (Wine 11 with "
        "`winewayland`) plus the Xbox components from **Nexus Runtime**."
    )
    lines.append("")
    lines.append("## Source versions")
    lines.append("")
    lines.append("| Component | Version | Release |")
    lines.append("|---|---|---|")
    lines.append(
        f"| Proton-Wineland | `{proton.get('tag', '')}` (`{variant}`) | "
        f"{proton.get('release_url', '')} |"
    )
    lines.append(
        f"| Nexus Runtime | `{nexus.get('tag', '')}` | {nexus.get('release_url', '')} |"
    )
    lines.append("")
    lines.append("## Assets")
    lines.append("")
    lines.append(f"- `{args.archive_name}`")
    lines.append(f"  - SHA-256: `{archive_info['sha256']}`")
    lines.append(f"  - SHA-512: `{archive_info['sha512']}`")
    lines.append(f"  - Size: `{archive_info['size']}` bytes")
    lines.append("- `build-manifest.json`")
    lines.append("")
    lines.append("## Installation")
    lines.append("")
    lines.append("Download the archive from this release and extract the runtime:")
    lines.append("")
    lines.append("```bash")
    lines.append("mkdir -p /path/to/runtimes")
    lines.append(f"tar -xJf {args.archive_name} -C /path/to/runtimes")
    lines.append("```")
    lines.append("")
    lines.append(
        "The archive contains a top-level directory named `Nexus-Wineland-Wayland` "
        "with `proton`, `files/` and `XODUS_NEXUS_PATCH.json`."
    )
    lines.append("")
    lines.append("## Local build")
    lines.append("")
    lines.append("To build the latest upstream combination locally:")
    lines.append("")
    lines.append("```bash")
    lines.append("./scripts/build-local.sh")
    lines.append("```")
    lines.append("")
    lines.append("## Notes")
    lines.append("")
    lines.append(
        "- The hybrid runtime is a snapshot of both upstream releases. Rebuild locally "
        "or download a newer release to update."
    )
    lines.append(
        "- Nexus components are overlaid on Proton-Wineland while Proton-Wineland's "
        "DXVK/VKD3D graphics stack is preserved."
    )
    lines.append("- This release is generated automatically by GitHub Actions.")
    lines.append("")

    notes_out = Path(args.notes_out) if args.notes_out else dist / "release-notes.md"
    notes_out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"make-manifest: {manifest_out}")
    print(f"make-manifest: {notes_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
