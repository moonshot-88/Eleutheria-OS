import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegis_experience import media  # noqa: E402


class MediaTests(unittest.TestCase):
    def test_parse_metadata(self):
        data = media.parse_metadata("mpv\tPlaying\tLiberation\tArtist\tAlbum\tfile:///art.png\t181000000\t23000000\n")
        self.assertEqual(data["title"], "Liberation")
        self.assertEqual(data["duration_ms"], 181000)
        self.assertEqual(data["position_ms"], 23000)
        self.assertTrue(data["playing"])

    def test_no_player_is_a_normal_empty_state(self):
        result = media.status(lambda *_: {"returncode": 1, "stdout": "", "stderr": "No player found"})
        self.assertFalse(result["available"])
        self.assertFalse(result["playing"])
        self.assertEqual(result["title"], "")

    def test_control_uses_fixed_argv_and_refreshes(self):
        calls = []

        def runner(argv, **_):
            calls.append(argv)
            if argv[1] == "play-pause":
                return {"returncode": 0, "stdout": "", "stderr": ""}
            return {"returncode": 1, "stdout": "", "stderr": "No player found"}

        result = media.control("play-pause", runner=runner)
        self.assertEqual(calls[0], ["playerctl", "play-pause"])
        self.assertFalse(result["available"])

    def test_control_rejects_arbitrary_action(self):
        with self.assertRaises(ValueError):
            media.control("metadata; rm -rf /", runner=lambda *_: {})


if __name__ == "__main__":
    unittest.main()
