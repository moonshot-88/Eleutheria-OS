import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegis_experience import lyrics  # noqa: E402


class LyricsTests(unittest.TestCase):
    def test_parse_lrc_milliseconds(self):
        lines = lyrics.parse_lrc("[00:01.50]Free\n[00:03.000]Yourself")
        self.assertEqual(lines, [{"ms": 1500, "text": "Free"}, {"ms": 3000, "text": "Yourself"}])

    def test_parse_lrc_multiple_timestamps_and_metadata(self):
        lines = lyrics.parse_lrc("[ar:Artist]\n[00:01.00][00:02.00]Same line")
        self.assertEqual([line["ms"] for line in lines], [1000, 2000])

    def test_active_line(self):
        lines = lyrics.parse_lrc("[00:01.00]one\n[00:02.00]two")
        self.assertEqual(lyrics.active_line(lines, 500), -1)
        self.assertEqual(lyrics.active_line(lines, 1500), 0)
        self.assertEqual(lyrics.active_line(lines, 2500), 1)

    def test_lookup_prefers_synced_lyrics(self):
        result = lyrics.lookup("Title", "Artist", fetch=lambda params: {"syncedLyrics": "[00:00.00]hello", "plainLyrics": "hello"})
        self.assertTrue(result["found"])
        self.assertTrue(result["synced"])
        self.assertEqual(result["lines"][0]["text"], "hello")

    def test_lookup_uses_cache_without_second_fetch(self):
        with tempfile.TemporaryDirectory() as tmp:
            calls = []

            def fetch(_):
                calls.append(1)
                return {"plainLyrics": "only words"}

            first = lyrics.lookup("Title", "Artist", fetch=fetch, cache_dir=pathlib.Path(tmp))
            second = lyrics.lookup("Title", "Artist", fetch=fetch, cache_dir=pathlib.Path(tmp))
            self.assertEqual(len(calls), 1)
            self.assertFalse(first["synced"])
            self.assertTrue(second["cached"])

    def test_service_failure_is_honest(self):
        def fail(_):
            raise TimeoutError("slow")

        result = lyrics.lookup("Title", "Artist", fetch=fail)
        self.assertFalse(result["found"])
        self.assertIn("unavailable", result["error"])


if __name__ == "__main__":
    unittest.main()
