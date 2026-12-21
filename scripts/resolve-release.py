#!/usr/bin/env python3
"""Resolve latest (or explicit) Proton-Wineland and Nexus Runtime releases.

Writes a JSON build plan, prints a short summary and, when requested, emits
GitHub Actions outputs (should_build, release_tag, asset URLs, ...).
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import NoReturn

API_BASE = os.environ.get("GITHUB_API_URL", "https://api.github.com").rstrip("/")
TOKEN = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN") or ""


def fail(message: str) -> NoReturn:
    print(f"resolve-release: {message}", file=sys.stderr)
    raise SystemExit(1)


def headers() -> dict[str, str]:
    result = {
        "User-Agent": "nexus-wineland-builder",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    if TOKEN:
        result["Authorization"] = f"Bearer {TOKEN}"
    return result


def get_json(url: str, allow_404: bool = False):
    request = urllib.request.Request(url, headers=headers())
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.load(response)
    except urllib.error.HTTPError as exc:
        if allow_404 and exc.code == 404:
            return None
        body = exc.read().decode("utf-8", "replace")[:500]
        fail(f"HTTP {exc.code} al consultar {url}: {body}")
    except urllib.error.URLError as exc:
        fail(f"could not connect to {url}: {exc.reason}")


def list_releases(repo: str) -> list[dict]:
    releases: list[dict] = []
    for page in range(1, 4):
        url = f"{API_BASE}/repos/{repo}/releases?per_page=100&page={page}"
        batch = get_json(url)
        if not isinstance(batch, list):
            fail(f"unexpected response from {url}")
        releases.extend(batch)
        if len(batch) < 100:
            break
    return releases


def get_release_by_tag(repo: str, tag: str) -> dict | None:
    url = f"{API_BASE}/repos/{repo}/releases/tags/{urllib.parse.quote(tag, safe='')}"
    return get_json(url, allow_404=True)


def version_from_tag(tag: str, prefix: str) -> str:
    return tag[len(prefix):] if tag.startswith(prefix) else tag


def sanitize_tag_part(value: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._-]+", "-", value).strip("-")
    return cleaned or "unknown"


def pick_assets(release: dict, kind: str, variant: str) -> dict | None:
    tag = release.get("tag_name", "")
    assets = [a for a in release.get("assets", []) if a.get("name")]
    by_name = {a["name"]: a for a in assets}

    if kind == "proton":
        if not tag.startswith("wineland-"):
            return None
        version = version_from_tag(tag, "wineland-")
        expected = f"proton-wineland-{version}-{variant}.tar.xz"
        names = [expected]
        pattern = re.compile(
            rf"^proton-wineland-.+-{re.escape(variant)}\.tar\.xz$"
        )
        names.extend(sorted(n for n in by_name if pattern.match(n)))
    elif kind == "nexus":
        if not tag.startswith("runtime-"):
            return None
        version = version_from_tag(tag, "runtime-")
        expected = f"nexus-runtime-{version}-x86_64.tar.xz"
        names = [expected]
        pattern = re.compile(r"^nexus-runtime-.+-x86_64\.tar\.xz$")
        names.extend(sorted(n for n in by_name if pattern.match(n)))
    else:
        fail(f"unknown runtime kind: {kind}")

    asset_name = next((n for n in names if n in by_name), None)
    if not asset_name:
        return None
    asset = by_name[asset_name]
    checksum_name = asset_name[: -len(".tar.xz")] + ".sha512sum"
    checksum = by_name.get(checksum_name)
    if not checksum:
        fail(
            f"{tag}: could not find {checksum_name} among the release assets"
        )
    return {
        "version": version_from_tag(tag, "wineland-" if kind == "proton" else "runtime-"),
        "asset_name": asset_name,
        "asset_url": asset.get("browser_download_url", ""),
        "asset_size": asset.get("size"),
        "checksum_name": checksum_name,
        "checksum_url": checksum.get("browser_download_url", ""),
        "checksum_size": checksum.get("size"),
        "tag": tag,
        "release_url": release.get("html_url", ""),
    }


def resolve_one(
    repo: str,
    kind: str,
    tag: str,
    variant: str,
    keep_prerelease_explicit: bool = True,
) -> tuple[dict, dict]:
    if tag:
        release = get_release_by_tag(repo, tag)
        if release is None:
            # Fall back to the release list in case the tag endpoint disagrees.
            matches = [
                r for r in list_releases(repo)
                if r.get("tag_name") == tag and not r.get("draft")
            ]
            release = matches[0] if matches else None
        if release is None:
            fail(f"{repo}: release tag {tag} not found")
        if release.get("draft"):
            fail(f"{repo}: release {tag} is a draft")
        picked = pick_assets(release, kind, variant)
        if not picked:
            fail(f"{repo}: release {tag} does not contain the expected asset")
        return release, picked

    releases = list_releases(repo)
    candidates = [
        r for r in releases
        if not r.get("draft") and not r.get("prerelease")
    ]
    for release in candidates:
        picked = pick_assets(release, kind, variant)
        if picked:
            return release, picked
    fail(
        f"{repo}: no stable release with matching assets was found for {kind} ({variant})"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--proton-repo", default="nanomatters/proton-salkim")
    parser.add_argument("--nexus-repo", default="domsvoboda/nexus-runtime")
    parser.add_argument("--proton-tag", default="", help="Proton-Wineland tag (empty = latest stable)")
    parser.add_argument("--nexus-tag", default="", help="Nexus Runtime tag (empty = latest stable)")
    parser.add_argument(
        "--variant",
        default="x86_64",
        choices=["x86_64", "x86_64_v3"],
        help="Proton-Wineland variant",
    )
    parser.add_argument(
        "--release-repo",
        default=os.environ.get("GITHUB_REPOSITORY", ""),
        help="Repository where the release will be published (used to check whether it already exists)",
    )
    parser.add_argument("--force", action="store_true", help="Rebuild even if the release already exists")
    parser.add_argument("--output-json", default="", help="Write the JSON plan to this path")
    parser.add_argument("--github-output", default=os.environ.get("GITHUB_OUTPUT", ""), help="GITHUB_OUTPUT path")
    args = parser.parse_args()

    proton_release, proton = resolve_one(
        args.proton_repo, "proton", args.proton_tag, args.variant
    )
    nexus_release, nexus = resolve_one(
        args.nexus_repo, "nexus", args.nexus_tag, "x86_64"
    )

    pw_ver = sanitize_tag_part(proton["version"])
    nx_ver = nexus["version"]
    nx_parts = [p for p in nx_ver.split("-") if p]
    nx_short = nx_parts[-1] if nx_parts else nx_ver
    if len(nx_short) > 24 or not re.fullmatch(r"[A-Za-z0-9._]+", nx_short):
        nx_short = nx_ver
    nx_short = sanitize_tag_part(nx_short)

    release_tag = sanitize_tag_part(f"hybrid-{pw_ver}-{nx_short}-{args.variant}")
    release_name = f"Nexus-Wineland-Wayland {pw_ver} + Nexus {nx_short} ({args.variant})"

    exists = False
    existing_url = ""
    if args.release_repo:
        existing = get_json(
            f"{API_BASE}/repos/{args.release_repo}/releases/tags/{urllib.parse.quote(release_tag, safe='')}",
            allow_404=True,
        )
        if isinstance(existing, dict):
            exists = True
            existing_url = existing.get("html_url", "")
    should_build = (not exists) or args.force

    plan = {
        "schema": 1,
        "generated_at": datetime.datetime.now(datetime.timezone.utc)
        .isoformat()
        .replace("+00:00", "Z"),
        "variant": args.variant,
        "proton": {
            "repo": args.proton_repo,
            "tag": proton["tag"],
            "version": pw_ver,
            "release_url": proton["release_url"],
            "asset_name": proton["asset_name"],
            "asset_url": proton["asset_url"],
            "asset_size": proton["asset_size"],
            "checksum_name": proton["checksum_name"],
            "checksum_url": proton["checksum_url"],
            "checksum_size": proton["checksum_size"],
        },
        "nexus": {
            "repo": args.nexus_repo,
            "tag": nexus["tag"],
            "version": nx_ver,
            "short": nx_short,
            "release_url": nexus["release_url"],
            "asset_name": nexus["asset_name"],
            "asset_url": nexus["asset_url"],
            "asset_size": nexus["asset_size"],
            "checksum_name": nexus["checksum_name"],
            "checksum_url": nexus["checksum_url"],
            "checksum_size": nexus["checksum_size"],
        },
        "release": {
            "tag": release_tag,
            "name": release_name,
            "exists": exists,
            "url": existing_url,
            "should_build": should_build,
        },
    }

    if args.output_json:
        out = Path(args.output_json)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(json.dumps(plan, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    gh_outputs = {
        "should_build": "true" if should_build else "false",
        "release_exists": "true" if exists else "false",
        "proton_tag": proton["tag"],
        "proton_version": pw_ver,
        "proton_asset_name": proton["asset_name"],
        "proton_asset_url": proton["asset_url"],
        "proton_checksum_url": proton["checksum_url"],
        "nexus_tag": nexus["tag"],
        "nexus_version": nx_ver,
        "nexus_short": nx_short,
        "nexus_asset_name": nexus["asset_name"],
        "nexus_asset_url": nexus["asset_url"],
        "nexus_checksum_url": nexus["checksum_url"],
        "variant": args.variant,
        "release_tag": release_tag,
        "release_name": release_name,
    }
    if args.github_output:
        with open(args.github_output, "a", encoding="utf-8") as fh:
            for key, value in gh_outputs.items():
                fh.write(f"{key}={value}\n")

    print(f"Proton-Wineland: {proton['tag']} -> {proton['asset_name']} ({args.variant})")
    print(f"Nexus Runtime:   {nexus['tag']} -> {nexus['asset_name']}")
    print(f"Release:         {release_tag}" + (" (already exists, skipping)" if exists and not args.force else ""))
    print(f"should_build={gh_outputs['should_build']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
