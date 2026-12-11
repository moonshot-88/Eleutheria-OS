"""NixOS generation discovery and confirmed generation-specific boot rollback."""

from __future__ import annotations

import datetime as dt
import pathlib
import re

from .cli import run_argv

DEFAULT_ROOT = pathlib.Path("/nix/var/nix/profiles")
PATTERN = re.compile(r"^system-(\d+)-link$")


def discover(root: pathlib.Path = DEFAULT_ROOT) -> list[dict]:
    if not root.is_dir():
        return []
    current = root / "system"
    try:
        current_target = current.resolve()
    except OSError:
        current_target = None
    generations = []
    for link in root.glob("system-*-link"):
        match = PATTERN.match(link.name)
        if not match:
            continue
        try:
            target = link.resolve()
            created = dt.datetime.fromtimestamp(target.stat().st_mtime, tz=dt.timezone.utc).isoformat()
        except OSError:
            created = None
            target = link
        generations.append({
            "number": int(match.group(1)), "path": str(link), "created": created,
            "current": current_target is not None and target == current_target,
        })
    return sorted(generations, key=lambda generation: generation["number"], reverse=True)


def rollback(number: int, *, confirm: bool, root: pathlib.Path = DEFAULT_ROOT, runner=run_argv) -> dict:
    available = {item["number"]: item for item in discover(root)}
    if number not in available:
        raise ValueError(f"generation {number} does not exist")
    if not confirm:
        return {"changed": False, "requires_confirmation": True, "generation": number,
                "message": f"Confirm generation {number} explicitly before changing the boot default"}
    link = pathlib.Path(available[number]["path"])
    command = ["pkexec", str(link / "bin" / "switch-to-configuration"), "boot"]
    result = runner(command, timeout=120)
    if result["returncode"] != 0:
        raise RuntimeError(result["stderr"].strip() or "rollback was cancelled or failed")
    return {"changed": True, "requires_confirmation": False, "generation": number,
            "reboot_required": True, "message": f"Generation {number} is now the boot default"}
