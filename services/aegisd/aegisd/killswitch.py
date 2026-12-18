"""Hardware kill-switches: Wi-Fi / Bluetooth via rfkill, webcam via
uvcvideo driver unbind, microphone via PipeWire source mute.

rfkill and the uvcvideo unbind need elevated privileges. AegisOS grants
them through `security.sudo.extraRules` for exactly these commands
(wired in modules/desktop/aegisd.nix), so the daemon itself stays an
unprivileged user service.
"""

from __future__ import annotations

import asyncio
import glob
import json
import os

from .rpc import COMMAND_FAILED, RpcError

# The Nix store's sudo is deliberately not setuid; the NixOS wrapper is.
SUDO = "/run/wrappers/bin/sudo"

VALID_TARGETS = ("wifi", "bluetooth", "webcam", "microphone")


def parse_rfkill_json(text: str) -> list:
    """Parse `rfkill -J` output: {"rfkilldevices": [{"idx":0,"type":"wlan",
    "soft":"blocked","hard":"unblocked"}, ...]}"""
    try:
        doc = json.loads(text)
    except json.JSONDecodeError as exc:
        raise ValueError(f"rfkill returned invalid JSON: {exc}") from exc
    devices = []
    for dev in doc.get("rfkilldevices", []):
        devices.append(
            {
                "id": dev.get("idx"),
                "type": dev.get("type"),
                "name": dev.get("name", ""),
                "soft_blocked": dev.get("soft") == "blocked",
                "hard_blocked": dev.get("hard") == "blocked",
            }
        )
    return devices


def aggregate_rfkill(devices: list) -> dict:
    """Fold rfkill device rows into per-target switch states."""
    def state(type_prefix: str) -> dict:
        rows = [d for d in devices if (d["type"] or "").startswith(type_prefix)]
        if not rows:
            return {"present": False, "enabled": None}
        blocked = all(d["soft_blocked"] or d["hard_blocked"] for d in rows)
        hard = any(d["hard_blocked"] for d in rows)
        return {
            "present": True,
            "enabled": not blocked,
            "hard_blocked": hard,
            "devices": len(rows),
        }

    return {"wifi": state("wlan"), "bluetooth": state("bluetooth")}


def find_uvc_devices(sys_root: str = "/sys") -> list:
    """USB video devices bound to uvcvideo, as 'bus:dev' ids."""
    base = os.path.join(sys_root, "bus/usb/drivers/uvcvideo")
    found = []
    for path in sorted(glob.glob(os.path.join(base, "[0-9]*:*"))):
        found.append(os.path.basename(path))
    return found


async def _run(*argv: str, timeout: float = 4.0):
    try:
        proc = await asyncio.create_subprocess_exec(
            *argv,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        out, err = await asyncio.wait_for(proc.communicate(), timeout=timeout)
    except FileNotFoundError as exc:
        raise RpcError(COMMAND_FAILED, f"{argv[0]} not found") from exc
    except asyncio.TimeoutError as exc:
        raise RpcError(COMMAND_FAILED, f"{argv[0]} timed out") from exc
    rc = proc.returncode or 0
    if rc != 0:
        raise RpcError(
            COMMAND_FAILED,
            f"{' '.join(argv)} exited {rc}",
            {"stderr": err.decode(errors="replace").strip()},
        )
    return out.decode(errors="replace")


class KillSwitch:
    """killswitch.* method implementations."""

    def __init__(self, sys_root: str = "/sys",
                 helper: str | None = None) -> None:
        self.sys_root = sys_root
        # sudoers-wrapped bind/unbind helper; absolute path supplied by Nix.
        self.helper = helper or os.environ.get(
            "AEGIS_KILLSWITCH_SYS", "aegis-killswitch-sys"
        )

    async def list(self, audio=None) -> dict:
        rc, out, _err = 0, "", ""
        try:
            out = await _run(os.environ.get("AEGIS_RFKILL", "rfkill"), "-J")
        except RpcError:
            rc = 1
        switches = (
            aggregate_rfkill(parse_rfkill_json(out)) if rc == 0
            else {"wifi": {"present": None, "enabled": None},
                  "bluetooth": {"present": None, "enabled": None}}
        )
        cams = find_uvc_devices(self.sys_root)
        switches["webcam"] = {
            "present": bool(cams) or bool(self._uvc_blacklisted()),
            "enabled": bool(cams),
            "devices": cams,
        }
        switches["microphone"] = await self._mic_state(audio)
        return switches

    def _uvc_blacklisted(self) -> bool:
        try:
            with open("/proc/modules", "r", encoding="ascii") as fh:
                return "uvcvideo" not in fh.read()
        except OSError:
            return False

    async def _mic_state(self, audio) -> dict:
        if audio is None:
            return {"present": None, "enabled": None}
        try:
            state = await audio.state()
        except RpcError:
            return {"present": None, "enabled": None}
        mics = [s for s in state["sources"] if not s["is_monitor"]]
        if not mics:
            return {"present": False, "enabled": None, "sources": []}
        return {
            "present": True,
            "enabled": any(not s["mute"] for s in mics),
            "sources": [
                {"id": s["id"], "name": s["name"], "mute": s["mute"]}
                for s in mics
            ],
        }

    async def set(self, target: str, enable: bool, audio=None) -> dict:
        if target not in VALID_TARGETS:
            raise ValueError(
                f"target must be one of {', '.join(VALID_TARGETS)}"
            )
        if target in ("wifi", "bluetooth"):
            action = "unblock" if enable else "block"
            rfkill_type = "wlan" if target == "wifi" else "bluetooth"
            await _run(SUDO, "-n", os.environ.get("AEGIS_RFKILL", "rfkill"), action, rfkill_type)
            return {"target": target, "enabled": enable}
        if target == "webcam":
            return await self._set_webcam(enable)
        # microphone: mute/unmute every real (non-monitor) source
        if audio is None:
            raise RpcError(COMMAND_FAILED, "audio backend unavailable")
        state = await audio.state()
        mics = [s for s in state["sources"] if not s["is_monitor"]]
        for mic in mics:
            await audio.set_mute(mic["id"], not enable, kind="source")
        return {"target": target, "enabled": enable, "sources": len(mics)}

    async def _set_webcam(self, enable: bool) -> dict:
        if enable:
            # Re-bind: modprobe path is the robust reverse of an unbind.
            await _run(SUDO, "-n", self.helper, "bind")
            cams = find_uvc_devices(self.sys_root)
            return {"target": "webcam", "enabled": True, "devices": cams}
        cams = find_uvc_devices(self.sys_root)
        if not cams:
            return {"target": "webcam", "enabled": False, "devices": [],
                    "note": "no uvcvideo devices bound"}
        await _run(SUDO, "-n", self.helper, "unbind", *cams)
        return {"target": "webcam", "enabled": False, "devices": cams}
