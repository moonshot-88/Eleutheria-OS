"""Argv/JSON command surface for the Quickshell experience overlay."""

from __future__ import annotations

import json
import pathlib
import subprocess
import sys

USAGE = "usage: aegis-experience media|lyrics|wallpaper|spotlight|generations|apps <action> [arguments]"


def emit(data=None, error=None) -> dict:
    return {"ok": error is None, "data": data if data is not None else {}, "error": error}


def run_argv(argv: list[str], timeout: int = 15) -> dict:
    try:
        result = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, check=False)
        return {"returncode": result.returncode, "stdout": result.stdout, "stderr": result.stderr}
    except FileNotFoundError as exc:
        return {"returncode": 127, "stdout": "", "stderr": str(exc)}
    except subprocess.TimeoutExpired:
        return {"returncode": 124, "stdout": "", "stderr": f"command timed out after {timeout}s"}


def dispatch(args: list[str]):
    from . import generations, lyrics, media, spotlight, wallpaper

    if not args:
        raise LookupError(USAGE)
    domain, *rest = args
    if domain == "media" and rest == ["status"]:
        return media.status()
    if domain == "media" and len(rest) == 2 and rest[0] == "control":
        return media.control(rest[1])
    if domain == "lyrics" and len(rest) >= 3 and rest[0] == "lookup":
        duration = int(rest[4]) if len(rest) >= 5 else None
        return lyrics.lookup(rest[1], rest[2], rest[3] if len(rest) >= 4 else None,
                             duration, cache_dir=lyrics.default_cache_dir())
    if domain == "wallpaper" and rest == ["list"]:
        return {"items": wallpaper.discover(wallpaper.default_roots())}
    if domain == "wallpaper" and len(rest) == 2 and rest[0] == "set":
        return wallpaper.apply(pathlib.Path(rest[1]))
    if domain == "spotlight" and len(rest) >= 2 and rest[0] == "query":
        return spotlight.query(" ".join(rest[1:]))
    if domain == "generations" and rest == ["list"]:
        return {"generations": generations.discover()}
    if domain == "generations" and len(rest) >= 2 and rest[0] == "rollback":
        return generations.rollback(int(rest[1]), confirm="--confirm" in rest[2:])
    if domain == "apps" and rest == ["list"]:
        return {"applications": spotlight.installed_applications()}
    raise LookupError(USAGE)


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    try:
        result = emit(dispatch(args))
        code = 0
    except LookupError as exc:
        result = emit(error=str(exc))
        code = 2
    except (ValueError, RuntimeError, OSError) as exc:
        result = emit(error=str(exc))
        code = 1
    print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
    return code
