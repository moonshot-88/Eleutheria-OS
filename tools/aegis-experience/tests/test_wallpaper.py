import json
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegis_experience import wallpaper  # noqa: E402


class WallpaperTests(unittest.TestCase):
    def test_discover_filters_and_sorts(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "b.mp4").touch()
            (root / "a.PNG").touch()
            (root / "notes.txt").touch()
            (root / "sub").mkdir()
            (root / "sub" / "c.webp").touch()
            result = wallpaper.discover([root])
            self.assertEqual([item["name"] for item in result], ["a.PNG", "b.mp4", "c.webp"])
            self.assertEqual(result[1]["kind"], "video")

    def test_missing_file_is_rejected(self):
        with self.assertRaises(ValueError):
            wallpaper.apply(pathlib.Path("/does/not/exist.png"))

    def test_static_apply_uses_awww_and_matugen(self):
        calls = []
        theme = {"colors": {"accent": "#112233"}}

        def runner(argv, **_):
            calls.append(argv)
            if argv[0] == "pkill":
                return {"returncode": 1, "stdout": "", "stderr": ""}
            if argv[0] == "matugen":
                return {"returncode": 0, "stdout": json.dumps(theme), "stderr": ""}
            return {"returncode": 0, "stdout": "", "stderr": ""}

        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "wall.png"
            path.touch()
            state = pathlib.Path(tmp) / "state.json"
            result = wallpaper.apply(path, runner=runner, state_path=state)
            self.assertEqual(result["kind"], "image")
            self.assertTrue(any(call[0] == "awww" for call in calls))
            self.assertTrue(any(call[0] == "matugen" for call in calls))
            self.assertEqual(json.loads(state.read_text())["colors"]["accent"], "#112233")

    def test_missing_matugen_does_not_undo_wallpaper(self):
        def runner(argv, **_):
            if argv[0] == "matugen":
                return {"returncode": 127, "stdout": "", "stderr": "missing"}
            return {"returncode": 0, "stdout": "", "stderr": ""}

        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "wall.png"
            path.touch()
            result = wallpaper.apply(path, runner=runner, state_path=pathlib.Path(tmp) / "state.json")
            self.assertIn("warning", result)

    def test_video_uses_detached_mpvpaper(self):
        spawned = []

        def runner(argv, **_):
            return {"returncode": 0, "stdout": "", "stderr": ""}

        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "wall.mp4"
            path.touch()
            result = wallpaper.apply(path, runner=runner, spawner=lambda argv: spawned.append(argv), state_path=pathlib.Path(tmp) / "state.json")
            self.assertEqual(result["kind"], "video")
            self.assertEqual(spawned[0][0], "mpvpaper")


if __name__ == "__main__":
    unittest.main()
