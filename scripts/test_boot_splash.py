#!/usr/bin/env python3
"""Unit tests for generated Plymouth assets and preflight decisions."""
from __future__ import annotations

import importlib.util
import pathlib
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEXT = "EleutheriaOS"


def load_module(name: str, path: pathlib.Path):
    if not path.is_file():
        raise AssertionError(f"required implementation is missing: {path}")
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class GeneratedAssetTests(unittest.TestCase):
    def test_generate_assets_writes_expected_pngs(self) -> None:
        from PIL import Image

        generator = load_module(
            "eleutheria_boot_assets",
            ROOT / "pkgs/eleutheria-plymouth-theme/generate_assets.py",
        )
        with tempfile.TemporaryDirectory() as temporary:
            output = pathlib.Path(temporary)
            generator.generate_assets(output)

            for name, size in {
                "background.png": (2560, 1440),
                "background-flash.png": (2560, 1440),
                "black.png": (64, 64),
            }.items():
                path = output / name
                self.assertTrue(path.is_file(), name)
                self.assertEqual(path.read_bytes()[:8], b"\x89PNG\r\n\x1a\n", name)
                with Image.open(path) as image:
                    self.assertEqual(image.size, size, name)

            for character in TEXT:
                path = output / f"glyph-{character}.png"
                self.assertTrue(path.is_file(), path.name)
                self.assertEqual(path.read_bytes()[:8], b"\x89PNG\r\n\x1a\n", path.name)
                with Image.open(path) as image:
                    self.assertEqual(image.mode, "RGBA", path.name)
                    self.assertEqual(image.size[0], image.size[1], path.name)
                    self.assertEqual(image.getpixel((2, 2))[3], 0, path.name)
                    alpha = image.getchannel("A").getextrema()
                    self.assertGreater(alpha[1], 0, path.name)


class PreflightDecisionTests(unittest.TestCase):
    def setUp(self) -> None:
        self.preflight = load_module(
            "eleutheria_preflight",
            ROOT / "modules/boot/eleutheria-preflight.py",
        )
        self.events: list[str] = []
        self.original_send = self.preflight.send_status
        self.original_sleep = self.preflight.time.sleep
        self.original_checks = {
            name: getattr(self.preflight, name)
            for name in ("check_gpu", "check_firewall", "check_encryption", "check_units")
        }
        self.preflight.send_status = lambda plymouth, status: self.events.append(status) or True
        self.preflight.time.sleep = lambda _seconds: None

    def tearDown(self) -> None:
        self.preflight.send_status = self.original_send
        self.preflight.time.sleep = self.original_sleep
        for name, function in self.original_checks.items():
            setattr(self.preflight, name, function)

    def config(self, strict: bool = False) -> dict:
        return {
            "plymouth": "/bin/true",
            "checks": {
                "gpu": False,
                "firewall": False,
                "encryption": False,
                "units": False,
            },
            "strictMode": strict,
            "flashHold": 0,
            "failHold": 0,
        }

    def test_pass_emits_clear_handoff_sequence(self) -> None:
        self.assertEqual(self.preflight.run(self.config()), 0)
        self.assertEqual(self.events, ["PREFLIGHT_START", "ALL_CLEAR", "HANDOFF"])

    def test_non_strict_failure_continues_after_overlay(self) -> None:
        self.preflight.check_gpu = lambda root=None: "GPU readiness"
        self.assertEqual(self.preflight.run(self.config()), 0)
        self.assertEqual(self.events[0], "PREFLIGHT_START")
        self.assertTrue(self.events[1].startswith("PREFLIGHT_FAIL:"), self.events)
        self.assertEqual(self.events[-1], "HANDOFF")

    def test_strict_failure_returns_failure(self) -> None:
        self.preflight.check_units = lambda systemctl="systemctl": "unit health"
        self.assertEqual(self.preflight.run(self.config(strict=True)), 1)
        self.assertEqual(self.events[0], "PREFLIGHT_START")
        self.assertTrue(self.events[1].startswith("PREFLIGHT_FAIL:"), self.events)


if __name__ == "__main__":
    unittest.main()
