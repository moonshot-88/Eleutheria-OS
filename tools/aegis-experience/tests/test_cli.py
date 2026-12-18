import contextlib
import io
import json
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegis_experience import cli  # noqa: E402


class CliTests(unittest.TestCase):
    def test_emit_success_shape(self):
        self.assertEqual(cli.emit({"x": 1}), {"ok": True, "data": {"x": 1}, "error": None})

    def test_emit_error_shape(self):
        result = cli.emit(error="bad")
        self.assertFalse(result["ok"])
        self.assertEqual(result["error"], "bad")

    def test_unknown_command_returns_json_and_two(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            code = cli.main(["not-a-command"])
        self.assertEqual(code, 2)
        result = json.loads(output.getvalue())
        self.assertFalse(result["ok"])
        self.assertIn("usage", result["error"])

    def test_run_argv_never_uses_a_shell(self):
        result = cli.run_argv([sys.executable, "-c", "print('hello world')"])
        self.assertEqual(result["returncode"], 0)
        self.assertEqual(result["stdout"].strip(), "hello world")

    def test_missing_binary_is_structured(self):
        result = cli.run_argv(["eleutheria-command-that-does-not-exist"])
        self.assertEqual(result["returncode"], 127)
        self.assertTrue(result["stderr"])

    def test_apps_list_reuses_spotlight_discovery(self):
        from unittest import mock

        records = [{
            "name": "Files", "comment": "File manager",
            "command": ["thunar"], "action": "exec",
            "desktop_id": "thunar.desktop",
        }]
        with mock.patch("aegis_experience.spotlight.installed_applications", return_value=records):
            self.assertEqual(cli.dispatch(["apps", "list"]), {"applications": records})

    def test_apps_list_main_emits_success_envelope(self):
        from unittest import mock

        output = io.StringIO()
        with mock.patch("aegis_experience.spotlight.installed_applications", return_value=[]):
            with contextlib.redirect_stdout(output):
                code = cli.main(["apps", "list"])
        result = json.loads(output.getvalue())
        self.assertEqual(code, 0)
        self.assertEqual(result, {"ok": True, "data": {"applications": []}, "error": None})


if __name__ == "__main__":
    unittest.main()
