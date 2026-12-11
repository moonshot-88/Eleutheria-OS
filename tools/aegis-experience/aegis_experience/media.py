"""MPRIS media status and transport through playerctl (never a shell)."""

from __future__ import annotations

from .cli import run_argv

FORMAT = "{{playerName}}\t{{status}}\t{{title}}\t{{artist}}\t{{album}}\t{{mpris:artUrl}}\t{{mpris:length}}\t{{position}}"
ACTIONS = {"play-pause", "play", "pause", "next", "previous", "stop"}


def empty() -> dict:
    return {
        "available": False, "playing": False, "player": "", "status": "Stopped",
        "title": "", "artist": "", "album": "", "art_url": "",
        "duration_ms": 0, "position_ms": 0,
    }


def _microseconds(value: str) -> int:
    try:
        return max(0, int(value) // 1000)
    except (TypeError, ValueError):
        return 0


def parse_metadata(text: str) -> dict:
    fields = text.rstrip("\n").split("\t")
    fields += [""] * (8 - len(fields))
    result = empty()
    result.update({
        "available": True,
        "player": fields[0],
        "status": fields[1] or "Stopped",
        "playing": fields[1].lower() == "playing",
        "title": fields[2],
        "artist": fields[3],
        "album": fields[4],
        "art_url": fields[5],
        "duration_ms": _microseconds(fields[6]),
        "position_ms": _microseconds(fields[7]),
    })
    return result


def status(runner=run_argv) -> dict:
    result = runner(["playerctl", "metadata", "--format", FORMAT])
    if result["returncode"] != 0 or not result["stdout"].strip():
        return empty()
    return parse_metadata(result["stdout"])


def control(action: str, *, runner=run_argv) -> dict:
    if action not in ACTIONS:
        raise ValueError(f"unsupported media action: {action}")
    result = runner(["playerctl", action], timeout=5)
    if result["returncode"] != 0:
        raise RuntimeError(result["stderr"].strip() or "media player rejected the action")
    return status(runner=runner)
