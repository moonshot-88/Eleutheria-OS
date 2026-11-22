"""Fixture-tree tests for aegis-audit — every check runs off a
fabricated /proc, /sys, /etc, /home so the suite is OS-agnostic."""

import os
import pathlib
import sys
import tempfile
import time
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegis_audit import checks  # noqa: E402
from aegis_audit.probe import (SystemProbe, is_locally_administered,  # noqa: E402
                               is_private, parse_proc_net_tcp,
                               parse_resolv_conf)
from aegis_audit.report import score  # noqa: E402

TCP_FIXTURE = """  sl  local_address rem_address   st tx_queue rx_queue tr tm->when
   0: 0100007F:0035 00000000:0000 0A 00000000:00000000 00:00000000
   1: 00000000:1F90 00000000:0000 0A 00000000:00000000 00:00000000
   2: 0100007F:C000 0E38FB8E:01BB 01 00000000:00000000 00:00000000
"""

TCP_CLEAN = """  sl  local_address rem_address   st tx_queue rx_queue tr tm->when
   0: 0100007F:0035 00000000:0000 0A 00000000:00000000 00:00000000
   2: 0100007F:C000 0A000064:01BB 01 00000000:00000000 00:00000000
"""


class Tree:
    """Fabricated probe roots in a temp dir."""

    def __init__(self, tmp: str):
        self.root = pathlib.Path(tmp)
        self.proc = self.root / "proc"
        self.sysr = self.root / "sys"
        self.etc = self.root / "etc"
        self.home = self.root / "home"
        for d in (self.proc / "net", self.proc / "sys",
                  self.sysr / "class" / "net", self.etc, self.home):
            d.mkdir(parents=True, exist_ok=True)
        (self.proc / "net" / "tcp").write_text(TCP_CLEAN)
        (self.proc / "uptime").write_text("3600.0 7200.0\n")

    def sysctl(self, name: str, value: str):
        path = self.proc / "sys" / pathlib.PurePosixPath(
            name.replace(".", "/"))
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value + "\n")

    def probe(self) -> SystemProbe:
        return SystemProbe(str(self.proc), str(self.sysr),
                           str(self.etc), str(self.home))


class TestParsers(unittest.TestCase):
    def test_tcp_rows(self):
        rows = parse_proc_net_tcp(TCP_FIXTURE)
        self.assertEqual(len(rows), 3)
        listener = rows[0]
        self.assertTrue(listener["listening"])
        self.assertEqual(listener["local_addr"], "127.0.0.1")
        self.assertEqual(listener["local_port"], 53)
        wildcard = rows[1]
        self.assertEqual(wildcard["local_addr"], "0.0.0.0")
        self.assertEqual(wildcard["local_port"], 8080)
        established = rows[2]
        self.assertTrue(established["established"])
        self.assertEqual(established["remote_addr"], "142.251.56.14")

    def test_resolv_conf(self):
        self.assertEqual(
            parse_resolv_conf("nameserver 127.0.0.1\n# nameserver 9.9.9.9\n"
                              "options edns0\n"),
            ["127.0.0.1"])

    def test_is_private(self):
        self.assertTrue(is_private("10.0.0.5"))
        self.assertTrue(is_private("192.168.1.1"))
        self.assertTrue(is_private("172.16.0.1"))
        self.assertFalse(is_private("172.15.0.1"))
        self.assertFalse(is_private("8.8.8.8"))

    def test_mac_bit(self):
        self.assertTrue(is_locally_administered("02:11:22:aa:bb:cc"))
        self.assertTrue(is_locally_administered("da:11:22:aa:bb:cc"))
        self.assertFalse(is_locally_administered("ac:74:b1:aa:bb:cc"))


class TestChecks(unittest.TestCase):
    def test_listening_wildcard_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            (tree.proc / "net" / "tcp").write_text(TCP_FIXTURE)
            r = checks.check_listening_sockets(tree.probe())
            self.assertEqual(r.status, "fail")
            self.assertIn("8080", r.detail)

    def test_listening_loopback_passes(self):
        with tempfile.TemporaryDirectory() as tmp:
            r = checks.check_listening_sockets(Tree(tmp).probe())
            self.assertEqual(r.status, "pass")

    def test_dns_leak_detection(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            (tree.etc / "resolv.conf").write_text("nameserver 9.9.9.9\n")
            r = checks.check_dns_leak(tree.probe())
            self.assertEqual(r.status, "fail")
            self.assertEqual(r.severity, "critical")

    def test_dns_encrypted_passes(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            (tree.etc / "resolv.conf").write_text("nameserver 127.0.0.1\n")
            r = checks.check_dns_leak(tree.probe())
            self.assertEqual(r.status, "pass")

    def test_dnscrypt_process(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            p = tree.proc / "4242"
            p.mkdir()
            (p / "comm").write_text("dnscrypt-proxy\n")
            r = checks.check_dnscrypt(tree.probe())
            self.assertEqual(r.status, "pass")

    def test_sysctl_mismatch_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            for key, want in checks.EXPECTED_SYSCTLS.items():
                tree.sysctl(key, want)
            tree.sysctl("kernel.kptr_restrict", "0")
            r = checks.check_sysctls(tree.probe())
            self.assertEqual(r.status, "fail")
            self.assertIn("kptr_restrict", r.detail)

    def test_sysctl_all_good_passes(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            for key, want in checks.EXPECTED_SYSCTLS.items():
                tree.sysctl(key, want)
            r = checks.check_sysctls(tree.probe())
            self.assertEqual(r.status, "pass")

    def test_home_permissions_logic(self):
        from aegis_audit.probe import classify_mode
        self.assertEqual(classify_mode(0o604), "world-readable")
        self.assertEqual(classify_mode(0o606), "world-writable")
        self.assertEqual(classify_mode(0o600), None)
        self.assertEqual(classify_mode(0o640), None)

    def test_home_walk_runs(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            user = tree.home / "aegis"
            user.mkdir()
            (user / "notes.txt").write_text("hi")
            # Windows synthesizes mode bits, so assert the walk completes
            # and returns a list; exact classification is covered by
            # test_home_permissions_logic.
            r = checks.check_home_permissions(tree.probe())
            self.assertIn(r.status, ("pass", "warn", "fail"))
            self.assertEqual(r.id, "home.perms")

    def test_machine_id_persistent_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            mid = tree.etc / "machine-id"
            mid.write_text("abc123\n")
            old = time.time() - 86400  # yesterday, boot was an hour ago
            os.utime(mid, (old, old))
            r = checks.check_machine_id(tree.probe())
            self.assertEqual(r.status, "fail")

    def test_machine_id_ephemeral_passes(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            mid = tree.etc / "machine-id"
            mid.write_text("abc123\n")  # mtime = now < uptime
            r = checks.check_machine_id(tree.probe())
            self.assertEqual(r.status, "pass")

    def test_mac_randomization(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            wlan = tree.sysr / "class" / "net" / "wlan0"
            wlan.mkdir(parents=True)
            (wlan / "address").write_text("ac:74:b1:11:22:33\n")
            (wlan / "operstate").write_text("up\n")
            r = checks.check_mac_randomization(tree.probe())
            self.assertEqual(r.status, "fail")
            (wlan / "address").write_text("da:9e:01:44:55:66\n")
            r = checks.check_mac_randomization(tree.probe())
            self.assertEqual(r.status, "pass")

    def test_vpn_killswitch(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            (tree.etc / "nftables.conf").write_text(
                "table inet aegis-killswitch { }\n")
            r = checks.check_vpn_killswitch(tree.probe())
            self.assertEqual(r.status, "pass")
            (tree.etc / "nftables.conf").write_text("table inet filter { }\n")
            r = checks.check_vpn_killswitch(tree.probe())
            self.assertEqual(r.status, "warn")

    def test_camera(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            (tree.proc / "modules").write_text("uvcvideo 114688 0 - Live 0x0\n")
            r = checks.check_camera_mic(tree.probe())
            self.assertEqual(r.status, "warn")
            (tree.proc / "modules").write_text("snd_hda_intel 1 0 - Live 0x0\n")
            r = checks.check_camera_mic(tree.probe())
            self.assertEqual(r.status, "pass")

    def test_coredump_pipe_warns(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Tree(tmp)
            tree.sysctl("kernel.core_pattern",
                        "|/usr/lib/systemd/systemd-coredump %P")
            r = checks.check_coredump(tree.probe())
            self.assertEqual(r.status, "warn")


class TestScoring(unittest.TestCase):
    def _mk(self, status, severity):
        return checks.CheckResult("t", "t", severity, status, "d")

    def test_perfect(self):
        s = score([self._mk("pass", "high"), self._mk("skip", "low")])
        self.assertEqual(s["score"], 100)
        self.assertEqual(s["grade"], "A")

    def test_critical_fail(self):
        s = score([self._mk("fail", "critical")])
        self.assertEqual(s["score"], 75)
        self.assertEqual(s["grade"], "B")

    def test_accumulation_and_floor(self):
        s = score([self._mk("fail", "critical")] * 10)
        self.assertEqual(s["score"], 0)
        self.assertEqual(s["grade"], "F")

    def test_warn_half_weight(self):
        s = score([self._mk("warn", "high")])
        self.assertEqual(s["score"], 93)


if __name__ == "__main__":
    unittest.main()
