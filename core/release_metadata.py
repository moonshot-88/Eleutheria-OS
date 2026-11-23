from __future__ import annotations

import hashlib
import re
from pathlib import Path
from typing import Iterable

from core.manifests import SEMVER


def sha256_file(path: Path | str) -> str:
    hasher = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def build_release_manifest(
    app_id: str, version: str, commit_sha: str, release_notes: str, channel: str,
    artifacts: Iterable[dict], migration_hooks: Iterable[str],
) -> dict:
    if not app_id.strip():
        raise ValueError("appId must be non-empty")
    if not SEMVER.fullmatch(version):
        raise ValueError("version must be valid SemVer")
    if not re.fullmatch(r"[0-9a-fA-F]{40}", commit_sha):
        raise ValueError("commitSha must be a 40-character hexadecimal SHA")
    if channel not in {"stable", "nightly"}:
        raise ValueError("channel must be stable or nightly")
    manifest_artifacts = []
    names = set()
    for artifact in artifacts:
        path = Path(artifact["path"])
        if not path.is_file():
            raise ValueError(f"Artifact does not exist: {path}")
        if path.name in names:
            raise ValueError(f"Duplicate artifact name: {path.name}")
        names.add(path.name)
        manifest_artifacts.append({
            "name": path.name, "url": str(artifact["url"]),
            "sha256": sha256_file(path), "sizeBytes": path.stat().st_size,
        })
    hooks = list(migration_hooks)
    if any(not isinstance(hook, str) or not hook.strip() for hook in hooks):
        raise ValueError("migrationHooks must contain non-empty strings")
    return {
        "appId": app_id, "version": version, "commitSha": commit_sha.lower(),
        "releaseNotes": release_notes, "channel": channel,
        "artifacts": manifest_artifacts, "migrationHooks": hooks,
    }


def write_checksums(artifacts: Iterable[dict], output: Path | str) -> None:
    output = Path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    lines = [f"{artifact['sha256']}  {artifact['name']}" for artifact in artifacts]
    output.write_text("\n".join(lines) + ("\n" if lines else ""), encoding="utf-8")
