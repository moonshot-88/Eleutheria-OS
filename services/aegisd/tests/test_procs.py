"""Fixture-driven tests for aegisd.procs."""

import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegisd import procs  # noqa: E402

# Real-world /proc/<pid>/stat shape: comm may contain spaces and parens.
STAT_SIMPLE = (
    "1234 (hyprland) S 1 1234 1234 0 -1 4194304 1000 0 0 0 "
    "500 300 0 0 20 0 12 0 9000 100000000 5000 "
    "18446744073709551615 1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0"
)
STAT_NASTY = (
    "5678 (weird) name) S 1 5678 5678 0 -1 4194304 100 0 0 0 "
    "50 25 0 0 20 0 4 0 8000 50000000 1000 "
    "18446744073709551615 1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0"
)
STATUS = """Name:\thyprland
Umask:\t0022
State:\tS (sleeping)
Uid:\t1000\t1000\t1000\t1000
Gid:\t100\t100\t100\t100
VmRSS:\t  245760 kB
"""


class TestPidStat(unittest.TestCase):
    def test_simple(self):
        st = procs.parse_pid_stat(STAT_SIMPLE)
        self.assertEqual(st["name"], "hyprland")
        self.assertEqual(st["state"], "S")
        self.assertEqual(st["ppid"], 1)
        self.assertEqual(st["utime"], 500)
        self.assertEqual(st["stime"], 300)
        self.assertEqual(st["nice"], 0)
        self.assertEqual(st["num_threads"], 12)
        self.assertEqual(st["starttime"], 9000)

    def test_comm_with_parens_and_spaces(self):
        st = procs.parse_pid_stat(STAT_NASTY)
        self.assertEqual(st["name"], "weird) name")
        self.assertEqual(st["utime"], 50)
        self.assertEqual(st["starttime"], 8000)


class TestPidStatus(unittest.TestCase):
    def test_parse(self):
        st = procs.parse_pid_status(STATUS)
        self.assertEqual(st["rss_kb"], 245760)
        self.assertEqual(st["uid"], 1000)


class TestSamplerFixtureTree(unittest.TestCase):
    def _write_pid(self, proc: pathlib.Path, pid: int, stat: str,
                   rss_kb: int, uid: int = 1000):
        d = proc / str(pid)
        d.mkdir(parents=True, exist_ok=True)
        (d / "stat").write_text(stat)
        (d / "status").write_text(
            f"Name:\tx\nUid:\t{uid}\t{uid}\t{uid}\t{uid}\n"
            f"VmRSS:\t    {rss_kb} kB\n"
        )

    def test_top_and_sort(self):
        with tempfile.TemporaryDirectory() as tmp:
            proc = pathlib.Path(tmp)
            (proc / "uptime").write_text("100000.0 200000.0\n")
            self._write_pid(proc, 1234, STAT_SIMPLE, rss_kb=245760)
            self._write_pid(proc, 5678, STAT_NASTY, rss_kb=51200)

            sampler = procs.ProcessSampler(str(proc))
            first = sampler.top(sort="cpu")
            self.assertEqual(len(first), 2)
            self.assertEqual(first[0]["cpu_pct"], 0.0)  # first sample: no delta

            # advance cpu time for pid 1234 only
            self._write_pid(proc, 1234, STAT_SIMPLE.replace("500 300", "700 400"),
                            rss_kb=245760)
            # Simulate 2 s of elapsed wall time. (Windows' monotonic clock is
            # coarse enough that two back-to-back samples can share a tick,
            # which the sampler correctly treats as "no delta".)
            sampler._prev = {
                pid: (j, ts - 2.0) for pid, (j, ts) in sampler._prev.items()
            }
            second = sampler.top(sort="cpu")
            self.assertEqual(second[0]["pid"], 1234)
            self.assertGreater(second[0]["cpu_pct"], 0.0)

            by_rss = sampler.top(sort="rss")
            self.assertEqual(by_rss[0]["pid"], 1234)
            self.assertEqual(by_rss[0]["rss_mb"], 240.0)
            self.assertEqual(by_rss[0]["name"], "hyprland")
            self.assertIsNotNone(by_rss[0]["age_s"])

            limited = sampler.top(sort="rss", limit=1)
            self.assertEqual(len(limited), 1)

    def test_vanished_process_tolerated(self):
        with tempfile.TemporaryDirectory() as tmp:
            proc = pathlib.Path(tmp)
            (proc / "uptime").write_text("100.0 100.0\n")
            (proc / "9999").mkdir()  # no stat/status inside
            sampler = procs.ProcessSampler(str(proc))
            self.assertEqual(sampler.top(), [])


class TestGuards(unittest.TestCase):
    def test_renice_range(self):
        sampler = procs.ProcessSampler()
        with self.assertRaises(ValueError):
            sampler.renice(1, 99)

    def test_kill_signal_allowlist(self):
        sampler = procs.ProcessSampler()
        with self.assertRaises(ValueError):
            sampler.kill(1, 9_999)


if __name__ == "__main__":
    unittest.main()
