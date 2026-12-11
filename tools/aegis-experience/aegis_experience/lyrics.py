"""LRCLIB lyric lookup, LRC parsing, and an optional local JSON cache."""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import re
import urllib.parse
import urllib.request

TIMESTAMP = re.compile(r"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]")


def default_cache_dir() -> pathlib.Path:
    base = pathlib.Path(os.environ.get("XDG_CACHE_HOME", pathlib.Path.home() / ".cache"))
    return base / "aegis" / "lyrics"


def parse_lrc(text: str) -> list[dict]:
    lines: list[dict] = []
    for raw in (text or "").splitlines():
        stamps = list(TIMESTAMP.finditer(raw))
        if not stamps:
            continue
        content = TIMESTAMP.sub("", raw).strip()
        for stamp in stamps:
            minutes, seconds, fraction = stamp.groups()
            milliseconds = int((fraction or "0").ljust(3, "0")[:3])
            ms = (int(minutes) * 60 + int(seconds)) * 1000 + milliseconds
            lines.append({"ms": ms, "text": content})
    return sorted(lines, key=lambda line: line["ms"])


def active_line(lines: list[dict], position_ms: int) -> int:
    active = -1
    for index, line in enumerate(lines):
        if line["ms"] > position_ms:
            break
        active = index
    return active


def _fetch_lrclib(params: dict) -> dict:
    url = "https://lrclib.net/api/get?" + urllib.parse.urlencode(params)
    request = urllib.request.Request(url, headers={"User-Agent": "EleutheriaOS/0.3"})
    with urllib.request.urlopen(request, timeout=5) as response:
        return json.load(response)


def _cache_path(cache_dir: pathlib.Path, parts: tuple) -> pathlib.Path:
    normalized = "|".join(str(part or "").strip().casefold() for part in parts)
    digest = hashlib.sha256(normalized.encode("utf-8")).hexdigest()
    return cache_dir / f"{digest}.json"


def lookup(title: str, artist: str, album: str | None = None,
           duration: int | None = None, *, fetch=None, cache_dir: pathlib.Path | None = None) -> dict:
    if not title.strip() or not artist.strip():
        return {"found": False, "synced": False, "lines": [], "text": "", "cached": False,
                "error": "artist and title are required"}
    parts = (title, artist, album, duration)
    cache_file = _cache_path(cache_dir, parts) if cache_dir is not None else None
    if cache_file and cache_file.is_file():
        try:
            cached = json.loads(cache_file.read_text(encoding="utf-8"))
            cached["cached"] = True
            return cached
        except (OSError, json.JSONDecodeError):
            pass

    params = {"track_name": title.strip(), "artist_name": artist.strip()}
    if album:
        params["album_name"] = album.strip()
    if duration:
        params["duration"] = max(1, round(duration / 1000))
    try:
        document = (fetch or _fetch_lrclib)(params)
    except Exception as exc:  # network/parsing failures are a normal unavailable state
        return {"found": False, "synced": False, "lines": [], "text": "", "cached": False,
                "error": f"lyrics unavailable: {exc}"}

    synced_text = document.get("syncedLyrics") or ""
    plain_text = document.get("plainLyrics") or ""
    lines = parse_lrc(synced_text)
    found = bool(lines or plain_text.strip())
    result = {
        "found": found,
        "synced": bool(lines),
        "lines": lines,
        "text": synced_text if lines else plain_text,
        "cached": False,
        "error": None if found else "no lyrics found for this track",
    }
    if cache_file is not None:
        cache_file.parent.mkdir(parents=True, exist_ok=True)
        temporary = cache_file.with_suffix(".tmp")
        temporary.write_text(json.dumps(result, ensure_ascii=False), encoding="utf-8")
        temporary.replace(cache_file)
    return result
