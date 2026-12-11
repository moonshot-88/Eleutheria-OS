"""Local wallpaper discovery, activation, and Matugen palette state."""

from __future__ import annotations

import json
import os
import pathlib
import subprocess

from .cli import run_argv

IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp"}
VIDEO_EXTENSIONS = {".mp4", ".webm", ".mkv", ".mov"}


def default_state_path() -> pathlib.Path:
    base = pathlib.Path(os.environ.get("XDG_DATA_HOME", pathlib.Path.home() / ".local" / "share"))
    return base / "aegis" / "theme.json"


def default_roots() -> list[pathlib.Path]:
    home = pathlib.Path.home()
    return [home / "Pictures" / "Wallpapers", home / ".local" / "share" / "aegis" / "wallpaper.png"]


def discover(roots: list[pathlib.Path]) -> list[dict]:
    allowed = IMAGE_EXTENSIONS | VIDEO_EXTENSIONS
    files: set[pathlib.Path] = set()
    for root in roots:
        if root.is_file() and root.suffix.lower() in allowed:
            files.add(root)
        elif root.is_dir():
            files.update(path for path in root.rglob("*") if path.is_file() and path.suffix.lower() in allowed)
    return [
        {"path": str(path), "name": path.name, "kind": "video" if path.suffix.lower() in VIDEO_EXTENSIONS else "image"}
        for path in sorted(files, key=lambda item: item.name.casefold())
    ]


def _detach(argv: list[str]) -> None:
    subprocess.Popen(argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def _write_theme(path: pathlib.Path, theme: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(theme, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    temporary.replace(path)


def apply(path: pathlib.Path, *, runner=run_argv, spawner=_detach,
          use_matugen: bool = True, state_path: pathlib.Path | None = None) -> dict:
    path = path.expanduser()
    if not path.is_file():
        raise ValueError(f"wallpaper is not a file: {path}")
    extension = path.suffix.lower()
    if extension not in IMAGE_EXTENSIONS | VIDEO_EXTENSIONS:
        raise ValueError(f"unsupported wallpaper type: {extension or 'none'}")
    kind = "video" if extension in VIDEO_EXTENSIONS else "image"

    runner(["pkill", "-x", "mpvpaper"], timeout=3)
    if kind == "video":
        spawner(["mpvpaper", "-o", "no-audio loop", "*", str(path)])
    else:
        result = runner(["awww", "img", str(path), "--transition-type", "grow", "--transition-duration", "0.8"], timeout=15)
        if result["returncode"] != 0:
            raise RuntimeError(result["stderr"].strip() or "awww could not apply the wallpaper")

    response = {"path": str(path), "kind": kind, "applied": True}
    if use_matugen and kind == "image":
        palette = runner(["matugen", "image", str(path), "--mode", "dark", "--type", "scheme-tonal-spot", "--json", "hex"], timeout=30)
        if palette["returncode"] == 0:
            try:
                theme = json.loads(palette["stdout"])
                destination = state_path or default_state_path()
                _write_theme(destination, theme)
                response["theme_path"] = str(destination)
            except (json.JSONDecodeError, OSError) as exc:
                response["warning"] = f"wallpaper applied; theme was not: {exc}"
        else:
            response["warning"] = "wallpaper applied; Matugen was unavailable, so the existing theme remains"
    return response
