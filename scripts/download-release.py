#!/usr/bin/env python3
"""Download the hybrid runtime and checksums from a GitHub release."""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

API_BASE = os.environ.get("GITHUB_API_URL", "https://api.github.com").rstrip("/")
TOKEN = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN") or ""


def fail(message: str):
    print(f"download-release: {message}", file=sys.stderr)
    raise SystemExit(1)


def headers(accept: str = "application/vnd.github+json") -> dict[str, str]:
    result = {
        "User-Agent": "nexus-wineland-updater",
        "Accept": accept,
        "X-GitHub-Api-Version": "2022-11-28",
    }
    if TOKEN:
        result["Authorization"] = f"Bearer {TOKEN}"
    return result


def get_json(url: str):
    req = urllib.request.Request(url, headers=headers())
    try:
        with urllib.request.urlopen(req, timeout=60) as response:
            return json.load(response)
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            fail(f"not found: {url}")
        body = exc.read().decode("utf-8", "replace")[:500]
        fail(f"HTTP {exc.code} while querying {url}: {body}")
    except urllib.error.URLError as exc:
        fail(f"could not connect to {url}: {exc.reason}")


def download(url: str, dest: Path, size: int | None = None):
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_name(dest.name + ".part")
    print(f"downloading {dest.name}" + (f" ({size} bytes)" if size else ""), flush=True)
    req = urllib.request.Request(url, headers=headers("application/octet-stream"))
    try:
        with urllib.request.urlopen(req, timeout=120) as response, part.open("wb") as out:
            while True:
                chunk = response.read(1 << 20)
                if not chunk:
                    break
                out.write(chunk)
    except urllib.error.HTTPError as exc:
        part.unlink(missing_ok=True)
        fail(f"HTTP {exc.code} while downloading {url}")
    except urllib.error.URLError as exc:
        part.unlink(missing_ok=True)
        fail(f"error downloading {url}: {exc.reason}")
    part.replace(dest)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, help="GitHub repository (owner/repo)")
    parser.add_argument("--tag", default="latest", help="release tag or 'latest'")
    parser.add_argument("--out-dir", required=True)
    parser.add_argument("--variant", default=None, choices=["x86_64", "x86_64_v3"], help="archive variant to select when a release contains several archives")
    args = parser.parse_args()

    if args.tag in ("", "latest"):
        url = f"{API_BASE}/repos/{args.repo}/releases/latest"
    else:
        url = f"{API_BASE}/repos/{args.repo}/releases/tags/{urllib.parse.quote(args.tag, safe='')}"
    release = get_json(url)
    assets = [a for a in release.get("assets", []) if a.get("name")]
    by_name = {a["name"]: a for a in assets}

    archives = [
        a for a in assets
        if re.match(r"^Nexus-Wineland-Wayland-.*\.tar\.xz$", a["name"])
    ]
    if args.variant:
        filtered = [a for a in archives if a["name"].endswith(f"-{args.variant}.tar.xz")]
        if filtered:
            archives = filtered
    if not archives:
        fail(
            f"release {release.get('tag_name')} has no "
            "Nexus-Wineland-Wayland-*.tar.xz"
        )
    if len(archives) > 1 and not args.variant:
        fail(
            "release contains multiple archives; pass --variant: "
            + ", ".join(a["name"] for a in archives)
        )
    archive = sorted(archives, key=lambda a: a["name"])[-1]
    archive_name = archive["name"]

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    wanted: list[dict] = [archive]
    for suffix in (".sha256", ".sha512"):
        name = archive_name + suffix
        if name in by_name:
            wanted.append(by_name[name])
    for asset in wanted:
        dest = out_dir / asset["name"]
        if dest.is_file() and asset.get("size") and dest.stat().st_size == asset["size"]:
            print(f"already downloaded: {asset['name']}", flush=True)
            continue
        download(
            asset["browser_download_url"],
            dest,
            asset.get("size"),
        )

    info = {
        "schema": 1,
        "repo": args.repo,
        "tag": release.get("tag_name"),
        "name": release.get("name"),
        "url": release.get("html_url"),
        "archive": archive_name,
        "checksums": {
            n: n for n in (archive_name + ".sha256", archive_name + ".sha512")
            if n in by_name
        },
    }
    (out_dir / "downloaded.json").write_text(
        json.dumps(info, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(f"release: {info['tag']} ({info['url']})")
    print(f"archive: {archive_name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
