#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path
from urllib.parse import quote

SCRIPT = Path(__file__).resolve()
PROJECT_ROOT = SCRIPT.parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

from core.manifests import SEMVER
from core.release_metadata import build_release_manifest, write_checksums


def infer_project() -> tuple[dict, dict]:
    manifest_path = PROJECT_ROOT / ".harmonia.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.is_file() else {}
    package_path = PROJECT_ROOT / "package.json"
    package = json.loads(package_path.read_text(encoding="utf-8")) if package_path.is_file() else {}
    return manifest, package


def collect_artifacts(directories: list[Path], output: Path) -> list[Path]:
    output.mkdir(parents=True, exist_ok=True)
    collected: list[Path] = []
    names: set[str] = set()
    for directory in directories:
        if not directory.is_dir():
            continue
        for source in sorted(directory.rglob("*")):
            if not source.is_file() or source.is_symlink():
                continue
            if output in source.parents or source.name in {"SHA256SUMS.txt", "release-manifest.json"}:
                continue
            if source.name in names:
                raise ValueError(f"Duplicate release artifact name: {source.name}")
            names.add(source.name)
            target = output / source.name
            if source.resolve() != target.resolve():
                shutil.copy2(source, target)
            collected.append(target)
    return sorted(collected)


def publish(repo: str, tag: str, notes: str, files: list[Path], prerelease: bool = False) -> None:
    paths = [str(path) for path in files]
    exists = subprocess.run(["gh", "release", "view", tag, "--repo", repo], capture_output=True, check=False)
    if exists.returncode == 0:
        subprocess.run(["gh", "release", "upload", tag, *paths, "--repo", repo, "--clobber"], check=True)
    else:
        command = ["gh", "release", "create", tag, *paths, "--repo", repo, "--title", tag, "--notes", notes]
        if prerelease:
            command.append("--prerelease")
        subprocess.run(command, check=True)


def main() -> int:
    manifest, package = infer_project()
    parser = argparse.ArgumentParser(description="Generate and optionally publish a verified Harmonia release.")
    parser.add_argument("--app-id", default=package.get("build", {}).get("appId") or f"local.{manifest.get('repo', PROJECT_ROOT.name).lower()}")
    parser.add_argument("--version", default=manifest.get("version") or package.get("version"))
    parser.add_argument("--commit-sha", default=os.environ.get("GITHUB_SHA", ""))
    parser.add_argument("--release-notes", default="Automated Harmonia release")
    parser.add_argument("--channel", choices=["stable", "nightly"], default="stable")
    parser.add_argument("--artifact-dir", action="append", type=Path, default=[])
    parser.add_argument("--release-url", required=True, help="Base release download URL, without artifact name.")
    parser.add_argument("--output", type=Path, default=Path("release-output"))
    parser.add_argument("--allow-empty", action="store_true")
    parser.add_argument("--publish", action="store_true")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", ""))
    parser.add_argument("--tag", default="")
    args = parser.parse_args()
    if not args.version or not SEMVER.fullmatch(args.version):
        raise ValueError("A valid SemVer --version is required")
    files = collect_artifacts(args.artifact_dir, args.output)
    if not files and not args.allow_empty:
        raise ValueError("No release artifacts were found")
    artifacts = [{"path": path, "url": f"{args.release_url.rstrip('/')}/{quote(path.name)}"} for path in files]
    document = build_release_manifest(
        args.app_id, args.version, args.commit_sha, args.release_notes, args.channel,
        artifacts, manifest.get("migrationHooks", []),
    )
    manifest_path = args.output / "release-manifest.json"
    manifest_path.write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    checksums = args.output / "SHA256SUMS.txt"
    write_checksums(document["artifacts"], checksums)
    if args.publish:
        if not args.repo or not args.tag:
            raise ValueError("--publish requires --repo and --tag")
        publish(args.repo, args.tag, args.release_notes, [*files, checksums, manifest_path], prerelease=(args.channel == "nightly"))
    print(json.dumps(document, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
