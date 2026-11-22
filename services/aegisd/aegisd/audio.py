"""PipeWire control via pactl JSON output (pipewire-pulse).

pactl -f json gives structured sinks/sources/streams without any
Python PipeWire binding — keeping RSS flat and the dependency graph
empty. Parsing is pure; only the one-shot subprocesses touch the system.
"""

from __future__ import annotations

import asyncio
import json

from .rpc import COMMAND_FAILED, RpcError

MAX_VOLUME_PCT = 150  # allow overdrive but cap it


def parse_pactl_list(text: str, kind: str) -> list:
    """Normalize `pactl -f json list sinks|sources` output.

    kind: 'sinks' | 'sources'. Returns one dict per device with the
    fields widgets actually need.
    """
    try:
        raw = json.loads(text)
    except json.JSONDecodeError as exc:
        raise ValueError(f"pactl returned invalid JSON: {exc}") from exc
    if not isinstance(raw, list):
        raise ValueError("pactl list output is not a JSON array")

    devices = []
    for item in raw:
        volume = item.get("volume", {})
        pct = None
        for ch in volume.values():
            if isinstance(ch, dict) and "value_percent" in ch:
                try:
                    val = float(str(ch["value_percent"]).rstrip("%"))
                except ValueError:
                    continue
                pct = val if pct is None else max(pct, val)
        ports = item.get("ports", [])
        active_port = item.get("active_port")
        devices.append(
            {
                "id": item.get("index"),
                "name": item.get("name"),
                "description": item.get("description", item.get("name")),
                "volume_pct": round(pct) if pct is not None else 0,
                "mute": bool(item.get("mute", False)),
                "state": item.get("state", "unknown").lower(),
                "driver": item.get("driver", ""),
                "active_port": active_port,
                "ports": [
                    {"name": p.get("name"), "description": p.get("description")}
                    for p in ports
                    if isinstance(p, dict)
                ],
                "is_monitor": kind == "sources"
                and str(item.get("name", "")).endswith(".monitor"),
            }
        )
    return devices


def parse_pactl_streams(text: str, kind: str) -> list:
    """Normalize `pactl -f json list sink-inputs|source-outputs`."""
    try:
        raw = json.loads(text)
    except json.JSONDecodeError as exc:
        raise ValueError(f"pactl returned invalid JSON: {exc}") from exc
    if not isinstance(raw, list):
        raise ValueError("pactl stream list is not a JSON array")
    streams = []
    for item in raw:
        props = item.get("properties", {}) or {}
        volume = item.get("volume", {})
        pct = None
        for ch in volume.values():
            if isinstance(ch, dict) and "value_percent" in ch:
                try:
                    val = float(str(ch["value_percent"]).rstrip("%"))
                except ValueError:
                    continue
                pct = val if pct is None else max(pct, val)
        streams.append(
            {
                "id": item.get("index"),
                "app": props.get("application.name", props.get("media.name", "?")),
                "media": props.get("media.name", ""),
                "binary": props.get("application.process.binary", ""),
                "pid": _int_or_none(props.get("application.process.id")),
                "target": item.get("sink" if kind == "sink-inputs" else "source"),
                "volume_pct": round(pct) if pct is not None else 0,
                "mute": bool(item.get("mute", False)),
                "corked": bool(item.get("corked", False)),
            }
        )
    return streams


def _int_or_none(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


async def _run(*argv: str, timeout: float = 3.0) -> str:
    """Run a pactl/wpctl one-shot; translate failures into RpcError."""
    try:
        proc = await asyncio.create_subprocess_exec(
            *argv,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        out, err = await asyncio.wait_for(proc.communicate(), timeout=timeout)
    except FileNotFoundError as exc:
        raise RpcError(COMMAND_FAILED, f"{argv[0]} not found", {"argv": argv}) from exc
    except asyncio.TimeoutError as exc:
        raise RpcError(COMMAND_FAILED, f"{argv[0]} timed out", {"argv": argv}) from exc
    if proc.returncode != 0:
        raise RpcError(
            COMMAND_FAILED,
            f"{argv[0]} exited {proc.returncode}",
            {"argv": argv, "stderr": err.decode(errors="replace").strip()},
        )
    return out.decode(errors="replace")


def _device_ref(ref) -> str:
    """Accept a numeric pactl index or a device name; 'default' maps to
    the @DEFAULT_*@ pactl special handled by the caller."""
    if isinstance(ref, bool):
        raise ValueError("device ref must be an index or name")
    if isinstance(ref, int):
        return str(ref)
    if isinstance(ref, str) and ref:
        return ref
    raise ValueError("device ref must be an index or name")


class AudioController:
    """JSON-RPC method implementations for the audio.* namespace."""

    def __init__(self, pactl: str = "pactl") -> None:
        self.pactl = pactl

    async def state(self) -> dict:
        sinks_raw, sources_raw, inputs_raw, outputs_raw, info_raw = (
            await asyncio.gather(
                _run(self.pactl, "-f", "json", "list", "sinks"),
                _run(self.pactl, "-f", "json", "list", "sources"),
                _run(self.pactl, "-f", "json", "list", "sink-inputs"),
                _run(self.pactl, "-f", "json", "list", "source-outputs"),
                _run(self.pactl, "-f", "json", "info"),
            )
        )
        default_sink = default_source = None
        try:
            info = json.loads(info_raw)
            default_sink = info.get("default_sink_name")
            default_source = info.get("default_source_name")
        except json.JSONDecodeError:
            pass
        sinks = parse_pactl_list(sinks_raw, "sinks")
        sources = parse_pactl_list(sources_raw, "sources")
        for dev in sinks:
            dev["is_default"] = dev["name"] == default_sink
        for dev in sources:
            dev["is_default"] = dev["name"] == default_source
        return {
            "sinks": sinks,
            "sources": sources,
            "streams": parse_pactl_streams(inputs_raw, "sink-inputs")
            + parse_pactl_streams(outputs_raw, "source-outputs"),
            "default_sink": default_sink,
            "default_source": default_source,
        }

    async def set_volume(self, ref, percent, kind: str = "sink") -> dict:
        percent = int(percent)
        if not 0 <= percent <= MAX_VOLUME_PCT:
            raise ValueError(f"volume must be 0..{MAX_VOLUME_PCT}")
        target = "@DEFAULT_SINK@" if ref == "default" else _device_ref(ref)
        flag = "--set-sink-volume" if kind == "sink" else "--set-source-volume"
        await _run(self.pactl, flag, target, f"{percent}%")
        return {"device": target, "volume_pct": percent}

    async def set_mute(self, ref, mute: bool, kind: str = "sink") -> dict:
        target = "@DEFAULT_SINK@" if ref == "default" else _device_ref(ref)
        flag = "--set-sink-mute" if kind == "sink" else "--set-source-mute"
        await _run(self.pactl, flag, target, "1" if mute else "0")
        return {"device": target, "mute": bool(mute)}

    async def set_default(self, name: str, kind: str = "sink") -> dict:
        flag = "--set-default-sink" if kind == "sink" else "--set-default-source"
        await _run(self.pactl, flag, str(name))
        return {"default_" + kind: str(name)}

    async def move_stream(self, stream_id: int, target: str, kind: str = "sink") -> dict:
        flag = "--move-sink-input" if kind == "sink" else "--move-source-output"
        await _run(self.pactl, flag, str(int(stream_id)), _device_ref(target))
        return {"stream": int(stream_id), "target": target}
