"""Process table: top-by-CPU / top-by-RSS, kill, renice.

CPU percentages need a time delta, so ProcessSampler keeps per-PID
jiffies between calls. Parsing is pure and fixture-tested.
"""

from __future__ import annotations

import os
import signal
import time

CLK_TCK = 100  # Linux USER_HZ; nixpkgs kernels keep 100 for procfs

# POSIX signal numbers as fallback so the module also imports on
# platforms (Windows CI runners) where signal.SIGKILL & friends
# don't exist; the daemon itself always runs on Linux.
_SIGTERM = getattr(signal, "SIGTERM", 15)
_SIGKILL = getattr(signal, "SIGKILL", 9)
_SIGINT = getattr(signal, "SIGINT", 2)
_SIGHUP = getattr(signal, "SIGHUP", 1)
_SIGSTOP = getattr(signal, "SIGSTOP", 19)
_SIGCONT = getattr(signal, "SIGCONT", 18)

_STATE_NAMES = {
    "R": "running", "S": "sleeping", "D": "disk-sleep", "Z": "zombie",
    "T": "stopped", "t": "tracing", "I": "idle", "X": "dead",
}


def parse_pid_stat(text: str) -> dict:
    """Parse /proc/<pid>/stat. The comm field is '(...)' and may itself
    contain spaces or ')' — anchor on the LAST ')' per proc_pid_stat(5)."""
    open_paren = text.index("(")
    close_paren = text.rindex(")")
    comm = text[open_paren + 1 : close_paren]
    rest = text[close_paren + 2 :].split()
    # rest[0] is field 3 (state)
    return {
        "name": comm,
        "state": rest[0],
        "ppid": int(rest[1]),
        "utime": int(rest[11]),
        "stime": int(rest[12]),
        "nice": int(rest[16]),
        "num_threads": int(rest[17]),
        "starttime": int(rest[19]),
    }


def parse_pid_status(text: str) -> dict:
    """Pull VmRSS / Uid from /proc/<pid>/status."""
    out: dict = {}
    for line in text.splitlines():
        if line.startswith("VmRSS:"):
            out["rss_kb"] = int(line.split()[1])
        elif line.startswith("Uid:"):
            out["uid"] = int(line.split()[1])
        if "rss_kb" in out and "uid" in out:
            break
    return out


class ProcessSampler:
    """Reads the live process table; remembers per-PID CPU jiffies."""

    def __init__(self, proc_root: str = "/proc") -> None:
        self.proc_root = proc_root
        self._prev: dict = {}  # pid -> (utime+stime, monotonic_ts)

    def top(self, sort: str = "cpu", limit: int = 12) -> list:
        """Live process list. sort: 'cpu' | 'rss'. limit 1..100."""
        limit = max(1, min(int(limit), 100))
        now = time.monotonic()
        uptime = self._uptime_seconds()
        rows = []
        seen = {}
        for pid in self._iter_pids():
            try:
                with open(
                    os.path.join(self.proc_root, str(pid), "stat"),
                    "r", encoding="ascii", errors="replace",
                ) as fh:
                    st = parse_pid_stat(fh.read())
                with open(
                    os.path.join(self.proc_root, str(pid), "status"),
                    "r", encoding="ascii", errors="replace",
                ) as fh:
                    status = parse_pid_status(fh.read())
            except (OSError, ValueError, IndexError):
                continue  # process exited between listdir and read

            total_jiffies = st["utime"] + st["stime"]
            prev = self._prev.get(pid)
            cpu_pct = 0.0
            if prev is not None:
                dt = now - prev[1]
                if dt > 0:
                    cpu_pct = round(
                        100.0 * ((total_jiffies - prev[0]) / CLK_TCK) / dt, 1
                    )
                    cpu_pct = max(0.0, min(cpu_pct, 100.0))
            seen[pid] = (total_jiffies, now)

            rows.append(
                {
                    "pid": pid,
                    "name": st["name"],
                    "state": _STATE_NAMES.get(st["state"], st["state"]),
                    "cpu_pct": cpu_pct,
                    "rss_mb": round(status.get("rss_kb", 0) / 1024, 1),
                    "nice": st["nice"],
                    "threads": st["num_threads"],
                    "uid": status.get("uid", -1),
                    "age_s": (
                        round(uptime - st["starttime"] / CLK_TCK, 1)
                        if uptime
                        else None
                    ),
                }
            )
        self._prev = seen
        key = (lambda r: r["cpu_pct"]) if sort == "cpu" else (lambda r: r["rss_mb"])
        rows.sort(key=key, reverse=True)
        return rows[:limit]

    def kill(self, pid: int, sig: int = signal.SIGTERM) -> dict:
        """Send a signal. Only SAFE signals are accepted."""
        allowed = {
            int(_SIGTERM), int(_SIGKILL), int(_SIGINT),
            int(_SIGHUP), int(_SIGSTOP), int(_SIGCONT),
        }
        if int(sig) not in allowed:
            raise ValueError(f"signal {sig} not allowed")
        os.kill(int(pid), int(sig))
        return {"pid": int(pid), "signal": int(sig), "sent": True}

    def renice(self, pid: int, nice: int) -> dict:
        """Set nice value. Raising priority (nice < current) needs root;
        lowering always works for own processes."""
        nice = int(nice)
        if not -20 <= nice <= 19:
            raise ValueError("nice must be -20..19")
        os.setpriority(os.PRIO_PROCESS, int(pid), nice)
        return {"pid": int(pid), "nice": nice}

    def _uptime_seconds(self) -> float:
        try:
            with open(
                os.path.join(self.proc_root, "uptime"), "r", encoding="ascii"
            ) as fh:
                return float(fh.read().split()[0])
        except (OSError, ValueError, IndexError):
            return 0.0

    def _iter_pids(self):
        try:
            for entry in os.listdir(self.proc_root):
                if entry.isdigit():
                    yield int(entry)
        except OSError:
            return
