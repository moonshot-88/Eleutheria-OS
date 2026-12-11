import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegis_experience import generations  # noqa: E402


class GenerationTests(unittest.TestCase):
    def make_generations(self, root):
        def link_directory(link, target):
            if os.name == "nt":
                subprocess.run(
                    ["cmd", "/c", "mklink", "/J", str(link), str(target)],
                    check=True,
                    capture_output=True,
                )
            else:
                link.symlink_to(target, target_is_directory=True)

        for number in (2, 4, 10):
            target = root / f"store-system-{number}"
            target.mkdir()
            link_directory(root / f"system-{number}-link", target)
        link_directory(root / "system", root / "store-system-4")

    def test_discover_sorts_and_marks_current(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self.make_generations(root)
            result = generations.discover(root)
            self.assertEqual([item["number"] for item in result], [10, 4, 2])
            self.assertTrue(result[1]["current"])

    def test_rollback_requires_confirmation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self.make_generations(root)
            result = generations.rollback(4, confirm=False, root=root)
            self.assertFalse(result["changed"])
            self.assertTrue(result["requires_confirmation"])

    def test_rollback_targets_exact_existing_generation(self):
        calls = []

        def runner(argv, **_):
            calls.append(argv)
            return {"returncode": 0, "stdout": "", "stderr": ""}

        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self.make_generations(root)
            result = generations.rollback(4, confirm=True, root=root, runner=runner)
            self.assertTrue(result["changed"])
            self.assertTrue(result["reboot_required"])
            self.assertEqual(calls[0][0], "pkexec")
            self.assertIn("system-4-link", calls[0][1])
            self.assertEqual(calls[0][-1], "boot")

    def test_missing_generation_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self.make_generations(root)
            with self.assertRaises(ValueError):
                generations.rollback(99, confirm=True, root=root, runner=lambda *_: {})


if __name__ == "__main__":
    unittest.main()
