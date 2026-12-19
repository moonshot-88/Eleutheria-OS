#!/usr/bin/env python3
"""Verify every Home Manager option path used by AegisOS against the
official home-manager release-26.05 option manual.

NixOS module options are covered by check_options.py (options.json.br);
home-manager publishes a separate option index as HTML pages, one per
chapter, at nix-community.github.io/home-manager/options/home-manager/.
Every option carries an anchor  id="opt-<full.option.path>"  — an exact
id match is an existence proof. Pages are cached next to this script as
hm_<page>.html so reruns (and CI) stay offline-friendly.
"""

from __future__ import annotations

import pathlib
import sys
import time
import urllib.request

BASE = "https://nix-community.github.io/home-manager/options/home-manager"
CACHE = pathlib.Path(__file__).resolve().parent

# manual page (relative URL path under BASE) -> cache filename.
# NOTE: upstream reorganized the manual into namespaces — program and
# service chapters now live under programs/ and services/ directories
# (programs/btop.html, not programs.btop.html).
PAGES = {
    "home": "hm_home.html",
    "gtk": "hm_gtk.html",
    "qt": "hm_qt.html",
    "programs/btop": "hm_programs_btop.html",
    "programs/zsh": "hm_programs_zsh.html",
    "programs/librewolf": "hm_programs_librewolf.html",
    "programs/firefox": "hm_programs_firefox.html",
    "programs/fish": "hm_programs_fish.html",
    "programs/starship": "hm_programs_starship.html",
    "systemd": "hm_systemd.html",
    "xdg": "hm_xdg.html",
}

# Every home-manager option path used anywhere in this repository,
# grouped by the manual page that defines it.
USED = {
    "home": [
        "home.file",
        "home.stateVersion",
    ],
    "gtk": [
        "gtk.enable",
        "gtk.theme.name", "gtk.theme.package",
        "gtk.iconTheme.name", "gtk.iconTheme.package",
        "gtk.cursorTheme.name", "gtk.cursorTheme.package", "gtk.cursorTheme.size",
        "gtk.font.name", "gtk.font.size",
        "gtk.gtk3.extraConfig", "gtk.gtk4.extraConfig",
    ],
    "qt": [
        "qt.enable",
        "qt.platformTheme.name",
        "qt.style.name", "qt.style.package",
    ],
    "programs/btop": [
        "programs.btop.enable",
        "programs.btop.settings",
    ],
    "programs/zsh": [
        "programs.zsh.enable",
        "programs.zsh.enableCompletion",
        "programs.zsh.autosuggestion.enable",
        "programs.zsh.syntaxHighlighting.enable",
        "programs.zsh.history.size",
        "programs.zsh.history.ignoreDups",
        "programs.zsh.history.ignoreSpace",
        "programs.zsh.shellAliases",
        "programs.zsh.initContent",
        "programs.zsh.profileExtra",
    ],
    "programs/librewolf": [
        "programs.librewolf.enable",
        "programs.librewolf.profiles",
        "programs.librewolf.policies",
    ],
    "programs/firefox": [
        "programs.firefox.enable",
        "programs.firefox.policies",
        "programs.firefox.profiles",
        "programs.firefox.profiles._name_.userChrome",
        "programs.firefox.profiles._name_.userContent",
        "programs.firefox.profiles._name_.settings",
    ],
    "programs/fish": [
        "programs.fish.enable",
        "programs.fish.interactiveShellInit",
        "programs.fish.shellAliases",
    ],
    "programs/starship": [
        "programs.starship.enable",
        "programs.starship.enableFishIntegration",
        "programs.starship.enableZshIntegration",
    ],
    "systemd": [
        "systemd.user.services",
        "systemd.user.timers",
        "systemd.user.paths",
    ],
    "xdg": [
        "xdg.configFile",
        "xdg.dataFile",
    ],
}


def load(page: str) -> str:
    cache = CACHE / PAGES[page]
    if not cache.exists():
        url = f"{BASE}/{page}.html"
        print(f"  downloading {url}")
        req = urllib.request.Request(
            url, headers={"User-Agent": "aegisos-hm-option-check"}
        )
        with urllib.request.urlopen(req, timeout=60) as resp:
            cache.write_bytes(resp.read())
        time.sleep(0.5)  # be polite to the docs host
    return cache.read_text(encoding="utf-8", errors="replace")


missing = []
checked = 0
for page, opts in USED.items():
    html = load(page)
    for opt in opts:
        checked += 1
        if f'id="opt-{opt}"' not in html:
            missing.append(f"{opt}  (manual page: {page})")

if missing:
    print("\nMISSING from home-manager release-26.05 option manual:")
    for m in missing:
        print(f"  ✗ {m}")
    sys.exit(1)
print(f"PASS — all {checked} home-manager option paths exist in release-26.05.")
