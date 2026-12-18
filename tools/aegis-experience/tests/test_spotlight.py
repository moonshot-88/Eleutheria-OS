import pathlib
import sys
import tempfile
import unittest
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegis_experience import spotlight  # noqa: E402


class SpotlightTests(unittest.TestCase):
    def test_lock_is_a_local_action(self):
        result = spotlight.query("lock my computer")
        self.assertEqual(result["results"][0]["action"], "lock")
        self.assertEqual(result["results"][0]["command"], ["aegis-lock"])
        self.assertEqual(result["provider"], "System")

    def test_applications_are_ranked(self):
        apps = [{"name": "Firefox", "command": ["firefox"], "comment": "Web"}, {"name": "Files", "command": ["thunar"], "comment": "Files"}]
        result = spotlight.query("fire", applications=apps)
        self.assertEqual(result["results"][0]["name"], "Firefox")
        self.assertEqual(result["results"][0]["action"], "exec")

    def test_desktop_discovery_handles_terminal_and_hidden_entries(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "btop.desktop").write_text(
                "[Desktop Entry]\nName=System Monitor\nExec=btop %U\nTerminal=true\n",
                encoding="utf-8",
            )
            (root / "hidden.desktop").write_text(
                "[Desktop Entry]\nName=Hidden\nExec=hidden\nNoDisplay=true\n",
                encoding="utf-8",
            )
            apps = spotlight.installed_applications([root])
        self.assertEqual(len(apps), 1)
        self.assertEqual(apps[0]["command"], ["kitty", "-e", "btop"])

    def test_desktop_discovery_exposes_stable_launch_id(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "thunar.desktop").write_text(
                "[Desktop Entry]\nName=Files\nExec=thunar %F\n",
                encoding="utf-8",
            )
            apps = spotlight.installed_applications([root])
        self.assertEqual(apps[0]["desktop_id"], "thunar.desktop")
        self.assertEqual(apps[0]["command"], ["thunar"])

    def test_desktop_actions_do_not_replace_the_main_application(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "thunar.desktop").write_text(
                "[Desktop Entry]\n"
                "Name=Thunar File Manager\n"
                "Comment=Browse the filesystem\n"
                "Exec=thunar %F\n"
                "[Desktop Action trash]\n"
                "Name=Trash\n"
                "Exec=thunar trash:///\n",
                encoding="utf-8",
            )
            apps = spotlight.installed_applications([root])
        self.assertEqual(apps[0]["name"], "Thunar File Manager")
        self.assertEqual(apps[0]["command"], ["thunar"])

    def test_parameterized_ipc_actions_use_argument_separator(self):
        for action in spotlight.ACTIONS:
            command = action["command"]
            with self.subTest(action=action["name"]):
                if command[:5] == ["qs", "-c", "aegis", "ipc", "call"] and len(command) > 7:
                    self.assertEqual(command[5], "--")

    def test_web_prefix_is_explicit(self):
        result = spotlight.query("web:weather in london")
        self.assertEqual(result["provider"], "Web")
        query = urllib.parse.parse_qs(urllib.parse.urlparse(result["results"][0]["url"]).query)
        self.assertEqual(query["q"], ["weather in london"])

    def test_unmatched_natural_language_falls_back_honestly(self):
        result = spotlight.query("what is the meaning of eleutheria")
        self.assertEqual(result["results"][0]["action"], "web")
        self.assertNotIn("AI", result["provider"])

    def test_empty_query_returns_shortcuts(self):
        result = spotlight.query("")
        self.assertGreater(len(result["results"]), 0)
        self.assertEqual(result["provider"], "System")


if __name__ == "__main__":
    unittest.main()
