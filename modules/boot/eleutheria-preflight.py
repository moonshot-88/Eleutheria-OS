#!/usr/bin/env python3
"""EleutheriaOS preflight gate.

Sends Plymouth status events so the boot splash can gate the graphical
session on a handful of fast, opt-in readiness checks:

  PREFLIGHT_START              -> blackout phase begins
  ALL_CLEAR                    -> checks passed, flash the wordmark
  PREFLIGHT_FAIL:<short reason>-> a check failed; overlay shows the reason
  HANDOFF                      -> hand the screen to Hyprland/greetd

Strict mode returns 1 on failure (paired with onFailure=emergency.target in
the NixOS module); non-strict mode shows the overlay and continues.
"""

from __future__ import annotations

import pathlib
import subprocess
import sys
import time

STATUS_START = "PREFLIGHT_START"
STATUS_CLEAR = "ALL_CLEAR"
STATUS_FAIL_PREFIX = "PREFLIGHT_FAIL:"
STATUS_HANDOFF = "HANDOFF"


def send_status(plymouth: str, status: str) -> bool:
    """Deliver a status to Plymouth; delivery failure never fails the boot."""
    try:
        result = subprocess.run(
            [plymouth, "update", f"--status={status}"],
            check=False,
            capture_output=True,
            text=True,
            timeout=10,
        )
        if result.returncode != 0:
            print(
                f"eleutheria-preflight: plymouth rejected {status!r}: "
                f"{result.stderr.strip()}",
                file=sys.stderr,
            )
            return False
        return True
    except (OSError, subprocess.TimeoutExpired) as error:
        print(
            f"eleutheria-preflight: could not reach plymouth for {status!r}: {error}",
            file=sys.stderr,
        )
        return False


def check_gpu(root=pathlib.Path("/dev")) -> str | None:
    """Require at least one DRM card node (KMS has progressed).

    A falsy ``root`` means the check is disabled for this run and skips.
    """
    if not root:
        return None
    cards = sorted(pathlib.Path(root).glob("dri/card*"))
    if not cards:
        return "GPU readiness: no DRM card nodes under /dev/dri"
    return None


def _service_active(systemctl: str, unit: str) -> bool:
    result = subprocess.run(
        [systemctl, "is-active", "--quiet", unit],
        check=False,
        capture_output=True,
        timeout=10,
    )
    return result.returncode == 0


def check_firewall(systemctl: str, nft: str) -> str | None:
    """Require an active nftables/firewall service and a loaded ruleset.

    A falsy ``systemctl`` means the check is disabled for this run.
    """
    if not systemctl:
        return None
    active = _service_active(systemctl, "nftables.service") or _service_active(
        systemctl, "firewall.service"
    )
    if not active:
        return "firewall readiness: no active nftables/firewall service"
    ruleset = subprocess.run(
        [nft, "list", "ruleset"],
        check=False,
        capture_output=True,
        text=True,
        timeout=10,
    )
    if ruleset.returncode != 0 or not ruleset.stdout.strip():
        return "firewall readiness: nft ruleset is empty or unreadable"
    return None


def check_encryption(
    devices: list[str],
    mapper: pathlib.Path = pathlib.Path("/dev/mapper"),
) -> str | None:
    """Require every declared LUKS device to have an unlocked mapper node.

    A falsy ``devices`` means the check is disabled for this run.
    """
    if not devices:
        return None
    missing = [
        name for name in devices if not (pathlib.Path(mapper) / name).exists()
    ]
    if missing:
        return "encryption readiness: missing mapper nodes: " + ", ".join(missing)
    return None


def check_units(systemctl: str) -> str | None:
    """Reject any failed systemd units.

    A falsy ``systemctl`` means the check is disabled for this run.
    """
    if not systemctl:
        return None
    result = subprocess.run(
        [systemctl, "--failed", "--no-legend", "--plain"],
        check=False,
        capture_output=True,
        text=True,
        timeout=10,
    )
    failed = [line for line in result.stdout.splitlines() if line.strip()]
    if failed:
        names = ", ".join(line.split()[0] for line in failed)
        return f"unit health: failed units: {names}"
    return None


def _forced_failure_from_cmdline() -> str | None:
    """Support `eleutheria.preflight.force_fail=<check>` on the kernel cmdline.

    Used by the QEMU verification harness to exercise the failure overlay
    deterministically without rebuilding the ISO.
    """
    try:
        cmdline = pathlib.Path("/proc/cmdline").read_text(encoding="utf-8")
    except OSError:
        return None
    for token in cmdline.split():
        if token.startswith("eleutheria.preflight.force_fail="):
            return token.split("=", 1)[1]
    return None


def run(config: dict) -> int:
    """Run the enabled checks and drive the Plymouth status sequence."""
    checks = config.get("checks", {})
    strict = bool(config.get("strictMode", False))
    flash_hold = float(config.get("flashHold", 0))
    fail_hold = float(config.get("failHold", 0))

    checks = config.get("checks", {})
    failures: list[str] = []
    forced = _forced_failure_from_cmdline()
    if forced and forced not in checks:
        failures.append(f"forced check {forced!r} is not a configured check")

    def note(status: str) -> None:
        # stdout is captured by journald: this is the journal evidence.
        print(f"eleutheria-preflight: status={status}", flush=True)
        send_status(config["plymouth"], status)

    note(STATUS_START)
    if forced and forced in checks:
        failures.append(f"forced failure of check {forced!r} (test injection)")
    if "gpu" in checks:
        failure = check_gpu(
            pathlib.Path(checks["gpu"]) if checks["gpu"] else False
        )
        if failure:
            failures.append(failure)
    if "firewall" in checks:
        failure = check_firewall(
            checks["firewall"] or False, config.get("nft", "nft")
        )
        if failure:
            failures.append(failure)
    if "encryption" in checks:
        failure = check_encryption(checks["encryption"] or False)
        if failure:
            failures.append(failure)
    if "units" in checks:
        failure = check_units(checks["units"] or False)
        if failure:
            failures.append(failure)

    if not failures:
        note(STATUS_CLEAR)
        time.sleep(flash_hold)
        note(STATUS_HANDOFF)
        return 0

    reason = failures[0]
    print(
        "eleutheria-preflight: check failed: "
        + "; ".join(failures)
        + (" (strict mode)" if strict else " (continuing)"),
        file=sys.stderr,
    )
    note(STATUS_FAIL_PREFIX + reason)
    time.sleep(fail_hold)
    if strict:
        return 1
    note(STATUS_HANDOFF)
    return 0


if __name__ == "__main__":
    import json

    sys.exit(run(json.load(sys.stdin)))
