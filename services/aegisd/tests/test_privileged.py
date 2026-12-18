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

    async def test_vpn_uses_absolute_tool_from_service_environment(self):
        calls = []
        wg = "/nix/store/test-wireguard-tools/bin/wg"

        async def runner(*argv, **_kwargs):
            calls.append(argv)
            return 0, "", ""

        with patch.dict(opsec.os.environ, {"AEGIS_WG": wg}):
            with patch("aegisd.opsec._run", new=runner):
                await opsec.OpsecProbe().vpn()

        self.assertEqual(
            calls[0],
            ("/run/wrappers/bin/sudo", "-n", wg, "show", "all", "dump"),
        )

    async def test_firewall_uses_absolute_tool_from_service_environment(self):
        calls = []
        nft = "/nix/store/test-nftables/bin/nft"

        async def runner(*argv, **_kwargs):
            calls.append(argv)
            return 0, '{"nftables": []}', ""

        with patch.dict(opsec.os.environ, {"AEGIS_NFT": nft}):
            with patch("aegisd.opsec._run", new=runner):
                await opsec.OpsecProbe().firewall()

        self.assertEqual(
            calls[0],
            ("/run/wrappers/bin/sudo", "-n", nft, "-j", "list", "ruleset"),
        )

    async def test_killswitch_uses_absolute_tool_from_service_environment(self):
        calls = []
        rfkill = "/nix/store/test-util-linux/bin/rfkill"

        async def runner(*argv, **_kwargs):
            calls.append(argv)
            return ""

        with patch.dict(killswitch.os.environ, {"AEGIS_RFKILL": rfkill}):
            with patch("aegisd.killswitch._run", new=runner):
                await killswitch.KillSwitch().set("wifi", True)

        self.assertEqual(
            calls[0],
            ("/run/wrappers/bin/sudo", "-n", rfkill, "unblock", "wlan"),
        )

    async def test_killswitch_list_uses_absolute_tool_from_service_environment(self):
        calls = []
        rfkill = "/nix/store/test-util-linux/bin/rfkill"

        async def runner(*argv, **_kwargs):
            calls.append(argv)
            return '{"rfkilldevices": []}'

        with patch.dict(killswitch.os.environ, {"AEGIS_RFKILL": rfkill}):
            with patch("aegisd.killswitch._run", new=runner):
                await killswitch.KillSwitch().list()

        self.assertEqual(calls[0], (rfkill, "-J"))

    async def test_webcam_helper_uses_absolute_service_path(self):
        calls = []
        helper = "/nix/store/test-aegis-killswitch-sys"

        async def runner(*argv, **_kwargs):
            calls.append(argv)
            return ""

        with patch.dict(killswitch.os.environ, {"AEGIS_KILLSWITCH_SYS": helper}):
            with patch("aegisd.killswitch._run", new=runner):
                await killswitch.KillSwitch().set("webcam", True)

        self.assertEqual(
            calls[0],
            ("/run/wrappers/bin/sudo", "-n", helper, "bind"),
        )

    def test_user_service_does_not_create_a_mount_namespace(self):
        repo = pathlib.Path(__file__).resolve().parents[3]
        service_module = repo / "modules/desktop/aegisd.nix"
        if not service_module.exists():
            self.skipTest("repository-level module is outside the package source")
        module = service_module.read_text()
        service = module.split("systemd.user.services.aegisd =", 1)[1]

        self.assertNotRegex(
            service,
            r"\b(?:ProtectSystem|ProtectHome|PrivateTmp|ReadWritePaths)\s*=",
            "user mount namespaces break the host setuid sudo transition",
        )


if __name__ == "__main__":
    unittest.main()
