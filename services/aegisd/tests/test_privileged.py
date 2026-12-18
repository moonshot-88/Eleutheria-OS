"""Privileged probes must use NixOS's setuid sudo wrapper."""
from __future__ import annotations

import pathlib
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegisd import killswitch, opsec


class PrivilegedProbeTests(unittest.IsolatedAsyncioTestCase):
    async def test_vpn_uses_nixos_setuid_wrapper(self):
        calls = []

        async def runner(*argv, **_kwargs):
            calls.append(argv)
            return 0, "", ""

        with patch("aegisd.opsec._run", new=runner):
            await opsec.OpsecProbe().vpn()

        self.assertEqual(calls[0][0], "/run/wrappers/bin/sudo")

    async def test_killswitch_uses_nixos_setuid_wrapper(self):
        calls = []

        async def runner(*_argv, **_kwargs):
            calls.append(_argv)
            return ""

        with patch("aegisd.killswitch._run", new=runner):
            await killswitch.KillSwitch().set("wifi", True)

        self.assertEqual(calls[0][0], "/run/wrappers/bin/sudo")


if __name__ == "__main__":
    unittest.main()
