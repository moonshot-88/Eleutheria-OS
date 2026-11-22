"""Hardware telemetry collectors.

Every parser is a pure function of file *contents* so unit tests can feed
fixtures without touching the live system. Collectors read real
/proc + /sys paths and combine parsers into the JSON-RPC payloads.
"""

from __future__ import annotations

import glob
import os
import re
import time

# ----------------------------------------------------------------------
# CPU
# ----------------------------------------------------------------------

_CPU_FIELDS = ("user", "nice", "system", "idle", "iowait", "irq", "softirq")


def parse_proc_stat(text: str) -> dict:
    """Parse /proc/stat cpu lines.

    Returns {"cpu": {...}, "cpu0": {...}, ...} where each value is
    {"total": jiffies, "busy": jiffies}. Busy = everything except idle
    and iowait (matching htop semantics).
    """
    cores: dict = {}
    for line in text.splitlines():
        if not line.startswith("cpu"):
            break
        parts = line.split()
        name = parts[0]
        values = [int(x) for x in parts[1:8]]
        values += [0] * (len(_CPU_FIELDS) - len(values))
        total = sum(values)
        busy = total - values[3] - values[4]  # idle + iowait
        cores[name] = {"total": total, "busy": busy}
    return cores


def cpu_percent(prev: dict, cur: dict) -> dict:
    """Busy percentage per cpu key between two parse_proc_stat snapshots."""
    out: dict = {}
    for name, c in cur.items():
        p = prev.get(name)
        if p is None:
            continue
        d_total = c["total"] - p["total"]
        d_busy = c["busy"] - p["busy"]
        out[name] = round(100.0 * d_busy / d_total, 1) if d_total > 0 else 0.0
    return out


def parse_cpu_mhz(text: str) -> list:
    """Extract per-core 'cpu MHz' values from /proc/cpuinfo (x86)."""
    mhz = []
    for line in text.splitlines():
        if line.lower().startswith("cpu mhz"):
            try:
                mhz.append(round(float(line.split(":", 1)[1].strip()), 1))
            except (ValueError, IndexError):
                continue
    return mhz


def read_cpu_freqs(sys_root: str = "/sys") -> list:
    """Per-core current frequency in MHz from cpufreq sysfs (fallback:
    /proc/cpuinfo handled by the caller)."""
    freqs = []
    paths = glob.glob(
        os.path.join(sys_root, "devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq")
    )
    paths.sort(key=lambda p: int(re.search(r"cpu(\d+)", p).group(1)))
    for path in paths:
        try:
            with open(path, "r", encoding="ascii") as fh:
                freqs.append(round(int(fh.read().strip()) / 1000.0, 1))
        except (OSError, ValueError):
            continue
    return freqs


# ----------------------------------------------------------------------
# Memory / ZRAM
# ----------------------------------------------------------------------

def parse_meminfo(text: str) -> dict:
    """Parse /proc/meminfo into {field_kb: int} (keys without the kB suffix)."""
    out: dict = {}
    for line in text.splitlines():
        m = re.match(r"^(\w+):\s+(\d+)(?:\s+kB)?$", line)
        if m:
            out[m.group(1)] = int(m.group(2))
    return out


def summarize_mem(meminfo: dict, zram_swap_kb: int = 0) -> dict:
    """Human-facing memory summary from parse_meminfo output."""
    total = meminfo.get("MemTotal", 0)
    available = meminfo.get("MemAvailable", 0)
    swap_total = meminfo.get("SwapTotal", 0)
    swap_free = meminfo.get("SwapFree", 0)
    return {
        "total_mb": round(total / 1024, 1),
        "available_mb": round(available / 1024, 1),
        "used_mb": round((total - available) / 1024, 1),
        "used_pct": round(100.0 * (total - available) / total, 1) if total else 0.0,
        "swap_total_mb": round(swap_total / 1024, 1),
        "swap_used_mb": round((swap_total - swap_free) / 1024, 1),
        "swap_is_zram_pct": (
            round(100.0 * zram_swap_kb / swap_total, 1)
            if swap_total and zram_swap_kb
            else (100.0 if swap_total and zram_swap_kb == swap_total else 0.0)
        ),
    }


def parse_mm_stat(text: str) -> dict:
    """Parse /sys/block/zram*/mm_stat.

    Fields: orig_data_size compr_data_size mem_used_total mem_limit
    mem_used_max same_pages pages_compacted huge_pages ...
    Sizes are bytes.
    """
    fields = text.split()
    values = [int(x) for x in fields[:7]] + [0] * max(0, 7 - len(fields))
    orig, compr, used, limit, used_max, _same, _compacted = values[:7]
    return {
        "original_mb": round(orig / 1048576, 1),
        "compressed_mb": round(compr / 1048576, 1),
        "used_total_mb": round(used / 1048576, 1),
        "ratio": round(orig / compr, 2) if compr > 0 else 0.0,
        "mem_limit_mb": round(limit / 1048576, 1) if limit else 0,
        "peak_mb": round(used_max / 1048576, 1),
    }


def read_zram(sys_root: str = "/sys", proc_root: str = "/proc") -> dict:
    """Aggregate all zram devices; returns devices + which swap is zram."""
    devices = []
    for dev in sorted(glob.glob(os.path.join(sys_root, "block/zram[0-9]*"))):
        name = os.path.basename(dev)
        entry = {"name": name}
        try:
            with open(os.path.join(dev, "mm_stat"), "r", encoding="ascii") as fh:
                entry.update(parse_mm_stat(fh.read()))
        except OSError:
            continue
        algo = ""
        try:
            with open(os.path.join(dev, "comp_algorithm"), "r", encoding="ascii") as fh:
                # active algorithm is [bracketed]
                m = re.search(r"\[(\w+)\]", fh.read())
                algo = m.group(1) if m else ""
        except OSError:
            pass
        entry["algorithm"] = algo
        devices.append(entry)

    zram_swap_kb = 0
    try:
        with open(os.path.join(proc_root, "swaps"), "r", encoding="ascii") as fh:
            for line in fh.read().splitlines()[1:]:
                parts = line.split()
                if parts and os.path.basename(parts[0]).startswith("zram"):
                    zram_swap_kb += int(parts[2])
    except (OSError, ValueError, IndexError):
        pass
    return {"devices": devices, "zram_swap_kb": zram_swap_kb}


# ----------------------------------------------------------------------
# GPU (hwmon-based: amdgpu / nvidia via nvidia-smi fallback / i915)
# ----------------------------------------------------------------------

def read_gpu(sys_root: str = "/sys") -> dict:
    """Best-effort GPU temp + utilization from hwmon.

    Handles amdgpu (temp1_input + gpu_busy_percent) and Intel i915.
    NVIDIA proprietary is covered via nvidia-smi in the collector layer.
    """
    gpus = []
    for hwmon in sorted(glob.glob(os.path.join(sys_root, "class/hwmon/hwmon*"))):
        try:
            with open(os.path.join(hwmon, "name"), "r", encoding="ascii") as fh:
                chip = fh.read().strip()
        except OSError:
            continue
        if chip not in ("amdgpu", "i915", "nouveau"):
            continue
        entry: dict = {"driver": chip}
        for label, fname in (("temp_c", "temp1_input"), ("power_w", "power1_average")):
            try:
                with open(os.path.join(hwmon, fname), "r", encoding="ascii") as fh:
                    raw = int(fh.read().strip())
                entry[label] = round(raw / 1000.0, 1)
            except OSError:
                pass
        for label, fname in (
            ("util_pct", "gpu_busy_percent"),
            ("mem_util_pct", "mem_busy_percent"),
        ):
            try:
                with open(os.path.join(hwmon, fname), "r", encoding="ascii") as fh:
                    entry[label] = int(fh.read().strip())
            except OSError:
                pass
        gpus.append(entry)
    return {"gpus": gpus}


def parse_nvidia_smi_csv(text: str) -> dict:
    """Parse `nvidia-smi --query-gpu=temperature.gpu,utilization.gpu,
    utilization.memory,power.draw --format=csv,noheader,nounits` output."""
    line = next((l for l in text.splitlines() if l.strip()), "")
    parts = [p.strip() for p in line.split(",")]
    if len(parts) < 4:
        return {}
    try:
        return {
            "driver": "nvidia",
            "temp_c": float(parts[0]),
            "util_pct": int(parts[1]),
            "mem_util_pct": int(parts[2]),
            "power_w": float(parts[3]),
        }
    except ValueError:
        return {}


# ----------------------------------------------------------------------
# Block devices / NVMe I/O rates
# ----------------------------------------------------------------------

def parse_diskstats(text: str) -> dict:
    """Parse /proc/diskstats -> {dev: {reads, writes, sectors_read,
    sectors_written, io_ms}}. Skips loop/ram/dm partitions noise."""
    out: dict = {}
    for line in text.splitlines():
        parts = line.split()
        if len(parts) < 14:
            continue
        name = parts[2]
        if name.startswith(("loop", "ram", "dm-", "md", "zram")):
            continue
        if re.search(r"(nvme\d+n\d+p|sd[a-z]+|vd[a-z]+|mmcblk\d+p)\d+$", name):
            continue  # partitions — whole-device rows only
        try:
            out[name] = {
                "reads": int(parts[3]),
                "sectors_read": int(parts[5]),
                "writes": int(parts[7]),
                "sectors_written": int(parts[9]),
                "io_ms": int(parts[12]),
            }
        except ValueError:
            continue
    return out


def disk_rates(prev: dict, cur: dict, elapsed_s: float) -> list:
    """Per-device read/write KB/s between two parse_diskstats snapshots."""
    if elapsed_s <= 0:
        elapsed_s = 1.0
    rows = []
    for name, c in cur.items():
        p = prev.get(name)
        if p is None:
            continue
        r_kb = (c["sectors_read"] - p["sectors_read"]) * 512 / 1024
        w_kb = (c["sectors_written"] - p["sectors_written"]) * 512 / 1024
        busy_ms = c["io_ms"] - p["io_ms"]
        rows.append(
            {
                "device": name,
                "is_nvme": name.startswith("nvme"),
                "read_kbps": round(r_kb / elapsed_s, 1),
                "write_kbps": round(w_kb / elapsed_s, 1),
                "util_pct": round(min(100.0, 100.0 * busy_ms / (elapsed_s * 1000)), 1),
            }
        )
    rows.sort(key=lambda r: r["device"])
    return rows


# ----------------------------------------------------------------------
# Live collector (keeps previous snapshots for rate math)
# ----------------------------------------------------------------------

class TelemetrySampler:
    """Stateful sampler: call snapshot() periodically; CPU and disk
    percentages are computed against the previous call."""

    def __init__(self, proc_root: str = "/proc", sys_root: str = "/sys") -> None:
        self.proc_root = proc_root
        self.sys_root = sys_root
        self._prev_cpu: dict | None = None
        self._prev_disk: dict | None = None
        self._prev_t: float | None = None

    def _read(self, *parts: str) -> str:
        with open(os.path.join(self.proc_root, *parts), "r", encoding="ascii") as fh:
            return fh.read()

    def snapshot(self) -> dict:
        now = time.monotonic()

        stat = parse_proc_stat(self._read("stat"))
        freqs = read_cpu_freqs(self.sys_root)
        if not freqs:
            try:
                freqs = parse_cpu_mhz(self._read("cpuinfo"))
            except OSError:
                freqs = []
        per_core = []
        cpu_pct = cpu_percent(self._prev_cpu, stat) if self._prev_cpu else {}
        for name in sorted((k for k in stat if k != "cpu"), key=_core_index):
            idx = int(name[3:])
            per_core.append(
                {
                    "core": idx,
                    "pct": cpu_pct.get(name, 0.0),
                    "mhz": freqs[idx] if idx < len(freqs) else 0.0,
                }
            )

        meminfo = parse_meminfo(self._read("meminfo"))
        zram = read_zram(self.sys_root, self.proc_root)
        mem = summarize_mem(meminfo, zram["zram_swap_kb"])
        mem["zram"] = zram["devices"]

        disk = parse_diskstats(self._read("diskstats"))
        elapsed = now - self._prev_t if self._prev_t else 0.0
        disks = disk_rates(self._prev_disk, disk, elapsed) if self._prev_disk else []

        gpu = read_gpu(self.sys_root)

        self._prev_cpu, self._prev_disk, self._prev_t = stat, disk, now
        return {
            "cpu": {
                "total_pct": cpu_pct.get("cpu", 0.0),
                "cores": per_core,
                "count": len(per_core),
            },
            "mem": mem,
            "gpu": gpu["gpus"],
            "disks": disks,
            "sampled_at": time.time(),
        }


def _core_index(name: str) -> int:
    return int(name[3:])
