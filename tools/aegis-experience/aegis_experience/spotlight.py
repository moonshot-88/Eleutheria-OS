"""Local application/action search with an explicitly labeled web fallback."""

from __future__ import annotations

import os
import pathlib
import shlex
import urllib.parse

ACTIONS = [
    {"name": "Lock computer", "keywords": "lock screen secure", "action": "lock", "command": ["aegis-lock"], "comment": "Lock the session and protect new USB devices"},
    {"name": "Wallpaper & colors", "keywords": "wallpaper background theme colors matugen", "action": "wallpaper", "command": ["qs", "-c", "aegis", "ipc", "call", "--", "experience", "show", "wallpaper"], "comment": "Choose a local image or video and regenerate accents"},
    {"name": "Media & lyrics", "keywords": "music media player lyrics song", "action": "media", "command": ["qs", "-c", "aegis", "ipc", "call", "--", "experience", "show", "media"], "comment": "Control the current MPRIS player"},
    {"name": "Updates & rollback", "keywords": "updates history generations rollback undo", "action": "rollback", "command": ["qs", "-c", "aegis", "ipc", "call", "--", "experience", "show", "rollback"], "comment": "Inspect NixOS generations and choose a boot state"},
    {"name": "Privacy audit", "keywords": "privacy security audit tracking opsec", "action": "exec", "command": ["kitty", "-e", "aegis-audit", "--fix"], "comment": "Score privacy leaks and print exact remediations"},
    {"name": "Control center", "keywords": "settings controls wifi audio telemetry", "action": "settings", "command": ["qs", "-c", "aegis", "ipc", "call", "--", "zones", "toggle", "controlCenter"], "comment": "Audio, hardware kill-switches, telemetry and VPN"},
]


def application_roots() -> list[pathlib.Path]:
    home = pathlib.Path.home()
    username = os.environ.get("USER", home.name)
    roots = [
        pathlib.Path("/run/current-system/sw/share/applications"),
        pathlib.Path("/etc/profiles/per-user") / username / "share/applications",
        home / ".local/share/applications",
        pathlib.Path("/usr/share/applications"),
    ]
    for directory in os.environ.get("XDG_DATA_DIRS", "").split(os.pathsep):
        if directory:
            roots.append(pathlib.Path(directory) / "applications")
    return list(dict.fromkeys(roots))


def installed_applications(roots: list[pathlib.Path] | None = None) -> list[dict]:
    applications = []
    seen = set()
    for root in application_roots() if roots is None else roots:
        if not root.is_dir():
            continue
        for entry in root.glob("*.desktop"):
            values = {}
            section = ""
            try:
                for raw_line in entry.read_text(encoding="utf-8", errors="replace").splitlines():
                    line = raw_line.strip()
                    if line.startswith("[") and line.endswith("]"):
                        section = line
                        continue
                    if section != "[Desktop Entry]":
                        continue
                    if "=" in line and not line.startswith("#"):
                        key, value = line.split("=", 1)
                        values[key] = value
            except OSError:
                continue
            hidden = values.get("NoDisplay", "").lower() == "true" or values.get("Hidden", "").lower() == "true"
            if hidden or not values.get("Name") or not values.get("Exec"):
                continue
            try:
                command = [part for part in shlex.split(values["Exec"]) if not part.startswith("%")]
            except ValueError:
                continue
            if values.get("Terminal", "").lower() == "true":
                command = ["kitty", "-e"] + command
            identity = (values["Name"], tuple(command))
            if command and identity not in seen:
                seen.add(identity)
                applications.append({
                    "name": values["Name"],
                    "comment": values.get("Comment", ""),
                    "command": command,
                    "action": "exec",
                    "desktop_id": entry.name,
                })
    return sorted(applications, key=lambda app: (app["name"].casefold(), app["desktop_id"]))


def _web(query: str) -> dict:
    return {"name": f"Search the web for “{query}”", "action": "web", "provider": "DuckDuckGo",
            "url": "https://duckduckgo.com/?" + urllib.parse.urlencode({"q": query}),
            "command": ["xdg-open", "https://duckduckgo.com/?" + urllib.parse.urlencode({"q": query})],
            "comment": "Opens your browser; no local AI answer is being claimed"}


def query(text: str, applications: list[dict] | None = None) -> dict:
    query_text = text.strip()
    if query_text.lower().startswith("web:"):
        return {"provider": "Web", "results": [_web(query_text[4:].strip())]}
    if not query_text:
        return {"provider": "System", "results": ACTIONS[:5]}

    lowered = query_text.casefold()
    results = []
    for action in ACTIONS:
        if lowered in action["name"].casefold() or any(
            keyword in lowered for keyword in action["keywords"].split()
        ):
            results.append(dict(action))

    apps = installed_applications() if applications is None else applications
    for app in apps:
        haystack = f"{app.get('name', '')} {app.get('comment', '')}".casefold()
        if lowered in haystack:
            app_result = dict(app)
            app_result.setdefault("action", "exec")
            results.append(app_result)
    if not results:
        return {"provider": "Web", "results": [_web(query_text)]}
    return {"provider": "System", "results": results[:10]}
