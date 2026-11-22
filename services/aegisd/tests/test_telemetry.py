"""Fixture-driven tests for aegisd.telemetry — no live /proc needed."""

import os
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegisd import telemetry  # noqa: E402


PROC_STAT = """cpu  1000 0 500 8000 200 0 50 0 0 0
cpu0 500 0 250 4000 100 0 25 0 0 0
cpu1 500 0 250 4000 100 0 25 0 0 0
intr 12345
"""

PROC_STAT_LATER = """cpu  2000 0 1000 16000 400 0 100 0 0 0
cpu0 1000 0 500 8000 200 0 50 0 0 0
cpu1 1000 0 500 8000 200 0 50 0 0 0
intr 23456
"""

CPUINFO = """processor	: 0
cpu MHz		: 3400.000

processor	: 1
cpu MHz		: 3401.500
"""

MEMINFO = """MemTotal:       32768000 kB
MemFree:         1000000 kB
MemAvailable:   20000000 kB
SwapTotal:       8192000 kB
SwapFree:        4096000 kB
Cached:          5000000 kB
"""

MM_STAT = "1073741824 268435456 301989888 0 301989888 1024 0 0"

DISKSTATS_1 = """   8       0 sda 100 0 204800 50 200 0 409600 80 0 40 130 0 0 0 0
 259       0 nvme0n1 5000 0 10240000 200 8000 0 20480000 400 0 1000 600 0 0 0 0
 259       1 nvme0n1p1 10 0 2048 5 20 0 4096 8 0 4 13 0 0 0 0
   7       0 loop0 5 0 1024 2 0 0 0 0 0 1 2 0 0 0 0
"""
DISKSTATS_2 = """   8       0 sda 150 0 210944 60 250 0 425984 90 0 50 150 0 0 0 0
 259       0 nvme0n1 6000 0 11264000 250 9000 0 22528000 450 0 1100 700 0 0 0 0
 259       1 nvme0n1p1 12 0 2048 5 22 0 4096 9 0 5 14 0 0 0 0
   7       0 loop0 5 0 1024 2 0 0 0 0 0 1 2 0 0 0 0
"""

NVIDIA_CSV = "55, 23, 10, 78.5\n"


class TestProcStat(unittest.TestCase):
    def test_parse(self):
        stat = telemetry.parse_proc_stat(PROC_STAT)
        self.assertIn("cpu", stat)
        self.assertIn("cpu0", stat)
        self.assertEqual(stat["cpu"]["total"], 9750)
        self.assertEqual(stat["cpu"]["busy"], 1550)  # total - idle - iowait

    def test_percent_delta(self):
        prev = telemetry.parse_proc_stat(PROC_STAT)
        cur = telemetry.parse_proc_stat(PROC_STAT_LATER)
        pct = telemetry.cpu_percent(prev, cur)
        self.assertEqual(pct["cpu"], 15.9)
        self.assertIn("cpu1", pct)

    def test_percent_first_call(self):
        self.assertEqual(telemetry.cpu_percent({}, {"cpu": {"total": 1, "busy": 1}}), {})


class TestCpuInfo(unittest.TestCase):
    def test_mhz(self):
        self.assertEqual(telemetry.parse_cpu_mhz(CPUINFO), [3400.0, 3401.5])


class TestMem(unittest.TestCase):
    def test_parse(self):
        mem = telemetry.parse_meminfo(MEMINFO)
        self.assertEqual(mem["MemTotal"], 32768000)
        self.assertEqual(mem["SwapFree"], 4096000)

    def test_summary(self):
        mem = telemetry.parse_meminfo(MEMINFO)
        s = telemetry.summarize_mem(mem, zram_swap_kb=8192000)
        self.assertEqual(s["total_mb"], 32000.0)
        self.assertEqual(s["used_mb"], 12468.8)
        self.assertEqual(s["swap_used_mb"], 4000.0)
        self.assertEqual(s["swap_is_zram_pct"], 100.0)


class TestZram(unittest.TestCase):
    def test_mm_stat(self):
        z = telemetry.parse_mm_stat(MM_STAT)
        self.assertEqual(z["original_mb"], 1024.0)
        self.assertEqual(z["compressed_mb"], 256.0)
        self.assertEqual(z["ratio"], 4.0)


class TestDisk(unittest.TestCase):
    def test_parse_skips_noise(self):
        disks = telemetry.parse_diskstats(DISKSTATS_1)
        self.assertIn("sda", disks)
        self.assertIn("nvme0n1", disks)
        self.assertNotIn("nvme0n1p1", disks)  # partition row skipped
        self.assertNotIn("loop0", disks)

    def test_rates(self):
        prev = telemetry.parse_diskstats(DISKSTATS_1)
        cur = telemetry.parse_diskstats(DISKSTATS_2)
        rows = {r["device"]: r for r in telemetry.disk_rates(prev, cur, 2.0)}
        # nvme: (11264000-10240000) sectors * 512 B / 2 s
        self.assertEqual(rows["nvme0n1"]["read_kbps"], 256000.0)
        self.assertTrue(rows["nvme0n1"]["is_nvme"])
        self.assertFalse(rows["sda"]["is_nvme"])
        self.assertGreater(rows["sda"]["util_pct"], 0)


class TestGpu(unittest.TestCase):
    def test_nvidia_csv(self):
        gpu = telemetry.parse_nvidia_smi_csv(NVIDIA_CSV)
        self.assertEqual(gpu["temp_c"], 55.0)
        self.assertEqual(gpu["util_pct"], 23)
        self.assertEqual(gpu["driver"], "nvidia")

    def test_nvidia_csv_garbage(self):
        self.assertEqual(telemetry.parse_nvidia_smi_csv("\n"), {})
        self.assertEqual(telemetry.parse_nvidia_smi_csv("a,b\n"), {})


class TestSamplerFixtureTree(unittest.TestCase):
    """End-to-end snapshot against a fabricated /proc + /sys."""

    def _build_tree(self, root: pathlib.Path):
        proc = root / "proc"
        sysr = root / "sys"
        (proc / "swaps").parent.mkdir(parents=True)
        (proc / "stat").write_text(PROC_STAT)
        (proc / "meminfo").write_text(MEMINFO)
        (proc / "diskstats").write_text(DISKSTATS_1)
        (proc / "swaps").write_text(
            "Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority\n"
            "/dev/zram0\t\t\t\tpartition\t8192000\t4096000\t100\n"
        )
        freq = sysr / "devices/system/cpu/cpu0/cpufreq"
        freq.mkdir(parents=True)
        (freq / "scaling_cur_freq").write_text("3400000\n")
        freq1 = sysr / "devices/system/cpu/cpu1/cpufreq"
        freq1.mkdir(parents=True)
        (freq1 / "scaling_cur_freq").write_text("3401000\n")
        zram = sysr / "block/zram0"
        zram.mkdir(parents=True)
        (zram / "mm_stat").write_text(MM_STAT)
        (zram / "comp_algorithm").write_text("lzo [zstd] lzo-rle\n")
        hw = sysr / "class/hwmon/hwmon0"
        hw.mkdir(parents=True)
        (hw / "name").write_text("amdgpu\n")
        (hw / "temp1_input").write_text("48000\n")
        (hw / "gpu_busy_percent").write_text("12\n")
        return proc, sysr

    def test_snapshot(self):
        with tempfile.TemporaryDirectory() as tmp:
            proc, sysr = self._build_tree(pathlib.Path(tmp))
            sampler = telemetry.TelemetrySampler(str(proc), str(sysr))
            first = sampler.snapshot()
            self.assertEqual(first["cpu"]["count"], 2)
            self.assertEqual(first["cpu"]["cores"][0]["mhz"], 3400.0)
            self.assertEqual(first["mem"]["total_mb"], 32000.0)
            self.assertEqual(first["mem"]["zram"][0]["algorithm"], "zstd")
            self.assertEqual(first["mem"]["zram"][0]["ratio"], 4.0)
            self.assertEqual(first["mem"]["swap_is_zram_pct"], 100.0)
            self.assertEqual(first["gpu"][0]["temp_c"], 48.0)
            self.assertEqual(first["gpu"][0]["util_pct"], 12)
            # rates are empty on the first sample, populated on the second
            self.assertEqual(first["disks"], [])
            (proc / "stat").write_text(PROC_STAT_LATER)
            (proc / "diskstats").write_text(DISKSTATS_2)
            second = sampler.snapshot()
            self.assertEqual(second["cpu"]["total_pct"], 15.9)
            self.assertTrue(
                any(d["device"] == "nvme0n1" for d in second["disks"])
            )


if __name__ == "__main__":
    unittest.main()
