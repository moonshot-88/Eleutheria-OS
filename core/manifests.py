from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

SEMVER = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$")
CATEGORIES = {"os", "app", "ai-agent", "audio", "utility"}
REQUIRED_FIELDS = ("name", "repo", "version", "runtime", "entrypoint", "healthCheck", "category")


def load_manifest(path: Path | str) -> dict[str, Any]:
    manifest_path = Path(path)
    if manifest_path.is_dir():
        manifest_path = manifest_path / ".harmonia.json"
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"{manifest_path} must contain a JSON object")
    return data


def validate_manifest(data: dict[str, Any]) -> list[str]:
    errors: list[str] = []
    for field in REQUIRED_FIELDS:
        if field not in data:
            errors.append(f"missing required field: {field}")
        elif not isinstance(data[field], str) or not data[field].strip():
            errors.append(f"{field} must be a non-empty string")
    version = data.get("version")
    if isinstance(version, str) and not SEMVER.fullmatch(version):
        errors.append("version must be valid SemVer")
    category = data.get("category")
    if category is not None and category not in CATEGORIES:
        errors.append(f"category must be one of {sorted(CATEGORIES)}")
    hooks = data.get("migrationHooks", [])
    if not isinstance(hooks, list) or any(not isinstance(hook, str) for hook in hooks):
        errors.append("migrationHooks must be an array of strings")
    commit_sha = data.get("commitSha")
    if commit_sha is not None and (not isinstance(commit_sha, str) or not re.fullmatch(r"[0-9a-fA-F]{40}", commit_sha)):
        errors.append("commitSha must be null or a 40-character hexadecimal SHA")
    return errors


def write_manifest(path: Path | str, data: dict[str, Any]) -> None:
    errors = validate_manifest(data)
    if errors:
        raise ValueError("Invalid Harmonia manifest: " + "; ".join(errors))
    manifest_path = Path(path)
    if manifest_path.is_dir():
        manifest_path = manifest_path / ".harmonia.json"
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
