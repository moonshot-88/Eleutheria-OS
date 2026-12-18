# Liberation Experience Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a bootable EleutheriaOS release containing real glass-shell experiences, media/lyrics, wallpaper theming, Spotlight actions, Firefox/terminal polish, and confirmed NixOS rollback controls.

**Architecture:** Add a pure-stdlib `aegis-experience` argv/JSON backend beside `aegisd`, then drive one Quickshell overlay through IPC. Wire packages and user configuration in a focused Nix module and vendored dotfiles.

**Tech Stack:** Python 3.11+ stdlib, unittest, NixOS/Home Manager 26.05, Quickshell/QML, Hyprland, playerctl, awww/mpvpaper, Matugen.

## Global Constraints

- No runtime/build-time downloads except an explicit LRCLIB lyric request or explicit web search.
- No fake AI/provider states, dead controls, arbitrary shell strings, or unconfirmed rollback.
- Preserve `aegisd` and the relocatable layout schema; keep `aegis*` internal identifiers stable.
- Validate all new package attributes and Home Manager option paths before pushing.
- A version is ready only after local tests and a completely green CI VM + ISO run.

---

### Task 1: Experience package and command contract

**Files:**
- Create: `tools/aegis-experience/pyproject.toml`
- Create: `tools/aegis-experience/aegis_experience/{__init__,__main__,cli}.py`
- Test: `tools/aegis-experience/tests/test_cli.py`

**Interfaces:**
- Produces: `main(argv: list[str] | None = None) -> int`; every invocation prints exactly one JSON object with `ok`, `data`, and `error` keys.
- Produces: `emit(data=None, error=None) -> dict` and `run_argv(argv: list[str], timeout: int = 15) -> dict`.

- [ ] **Step 1: Write failing CLI tests**

```python
def test_missing_player_is_structured_not_a_traceback():
    result = dispatch(["media", "status"], runner=lambda *_: {"returncode": 1, "stdout": "", "stderr": "No player found"})
    assert result["ok"] is True
    assert result["data"]["playing"] is False
    assert result["error"] is None

def test_unknown_command_returns_two():
    assert main(["not-a-command"]) == 2
```

- [ ] **Step 2: Run tests and confirm import failure**

Run: `python -m unittest discover -s tools/aegis-experience/tests -v`
Expected: FAIL because `aegis_experience` does not exist.

- [ ] **Step 3: Implement the minimal CLI envelope**

```python
def emit(data=None, error=None):
    return {"ok": error is None, "data": data if data is not None else {}, "error": error}
```

Argparse subcommands are `media`, `lyrics`, `wallpaper`, `spotlight`, and `generations`. Catch expected OS/process/network errors into `emit(error={...})`; programming errors must not be silently mislabeled.

- [ ] **Step 4: Re-run Task 1 tests**
Expected: all Task 1 tests PASS.

### Task 2: Media, lyrics, wallpaper, Spotlight, and generations

**Files:**
- Create: `tools/aegis-experience/aegis_experience/{media,lyrics,wallpaper,spotlight,generations}.py`
- Test: `tools/aegis-experience/tests/test_{media,lyrics,wallpaper,spotlight,generations}.py`

**Interfaces:**
- `media.status(runner=run_argv) -> dict`; `media.control(action, runner=run_argv) -> dict`
- `lyrics.parse_lrc(text: str) -> list[dict]`; `lyrics.lookup(title, artist, album=None, duration=None, fetch=...) -> dict`
- `wallpaper.discover(roots: list[Path]) -> list[dict]`; `wallpaper.apply(path: Path, runner=run_argv, matugen=True) -> dict`
- `spotlight.query(text: str, applications: list[dict] | None = None) -> dict`
- `generations.discover(root: Path) -> list[dict]`; `generations.rollback(number: int, confirm: bool, runner=run_argv) -> dict`

- [ ] **Step 1: Add behavior tests before implementation**

```python
def test_lrc_milliseconds_and_active_line():
    lines = parse_lrc("[00:01.50]Free\n[00:03.00]Yourself")
    assert lines == [{"ms": 1500, "text": "Free"}, {"ms": 3000, "text": "Yourself"}]

def test_wallpaper_rejects_directory(tmp_path):
    with pytest.raises(ValueError):
        apply(tmp_path)

def test_generation_requires_exact_confirmation():
    result = rollback(4, confirm=False)
    assert result["ok"] is False

def test_spotlight_lock_is_local_not_web():
    result = query("lock my computer")
    assert result["data"]["results"][0]["action"] == "lock"
```

Use `unittest`, not pytest, for the final tests; the examples above state required behavior only. Fixtures never call real players, network, or `pkexec`.

- [ ] **Step 2: Run tests and confirm missing-module failures**
Run: `python -m unittest discover -s tools/aegis-experience/tests -v`

- [ ] **Step 3: Implement each focused module**

Media uses fixed playerctl argv and parses `playerctl metadata --format` JSON produced by a controlled format string. Lyrics supports LRCLIB `syncedLyrics` then `plainLyrics`, a 5-second timeout, and an XDG cache keyed by normalized track metadata. Wallpaper accepts only `.png .jpg .jpeg .webp .gif .bmp .mp4 .webm .mkv .mov`, uses awww for stills/GIF and mpvpaper for video, and writes theme state atomically. Spotlight returns ranked installed `.desktop` applications plus fixed local actions; `web:...` or unmatched input returns an explicitly labeled web fallback. Generations parses `system-N-link` names and refuses rollback unless `confirm=True` and the requested generation exists.

- [ ] **Step 4: Run all experience tests**
Expected: all experience tests PASS with zero network access.

### Task 3: Quickshell experience overlay and controls

**Files:**
- Create: `dotfiles/quickshell/{Experience,ExperienceBackend,SpotlightPanel,MediaPanel,WallpaperPanel,RollbackPanel}.qml`
- Modify: `dotfiles/quickshell/shell.qml`
- Modify: `dotfiles/aegis/shell-layout.json`
- Modify: `dotfiles/hypr/hyprland.conf`

**Interfaces:**
- `ExperienceBackend.call(args: list[str], callback: function)` runs `aegis-experience` argv and returns its parsed JSON envelope.
- IPC: `qs -c aegis ipc call -- experience toggle spotlight|media|wallpaper|rollback`.

- [ ] **Step 1: Implement the backend adapter**

Model it on `Aegisd.qml`: dynamic Process objects, StdioCollector, JSON.parse inside try/catch, callback exactly once, then destroy. No `sh -c` and no string-concatenated user commands.

- [ ] **Step 2: Implement four visible states**

A centered overlay defaults hidden. Spotlight has a focused input and keyboard-navigable results. Media shows no-player state, track metadata, transport and lyric text. Wallpaper lists local files and reports backend errors. Rollback lists generations and arms only after the user enters the generation number a second time. Buttons call the exact CLI actions from Task 2.

- [ ] **Step 3: Wire IPC, dock controls, and keybindings**

`Alt+Space`/`Super+Space` opens Spotlight; `Super+W` opens wallpaper; `Super+N` opens media; existing `Super` behavior remains unchanged. Add launcher entries to the layout without changing zone geometry semantics. Strengthen glass blur and keep the existing spring beziers.

- [ ] **Step 4: Structural validation**
Run: `python scripts/validate.py`
Expected: zero structural errors, including every new QML file.

### Task 4: Firefox, terminal suite, and Nix integration

**Files:**
- Create: `modules/desktop/experience.nix`
- Create: `dotfiles/firefox/chrome/{userChrome,userContent}.css`
- Create: `dotfiles/{cava/config,fastfetch/config.jsonc,starship.toml,unimatrix/config}`
- Modify: `flake.nix`, `modules/system/options.nix`, `scripts/check_packages.py`, `scripts/check_hm_options.py`

**Interfaces:**
- `aegis.experience.enable` (default true) controls the new package, QML tools, Firefox, and terminal experience.
- `aegis.experience.videoWallpapers` (default true) controls mpvpaper installation; static wallpaper remains available without it.

- [ ] **Step 1: Add package and HM index entries**

Add only verified 26.05 attributes: `awww`, `matugen`, `mpvpaper`, `easyeffects`, `cava`, `unimatrix`, `starship`, `fish`, `firefox`, `nvd`. Add `programs/firefox`, `programs/fish`, and `programs/starship` manual pages and exact option paths.

- [ ] **Step 2: Implement Nix packaging and dotfiles**

Build `aegis-experience` with `python3Packages.buildPythonPackage`, run its unittest suite in `checkPhase`, and install it only when enabled. Import `experience.nix` into `commonModules`. Firefox uses HM policies plus the required transparency flags and vendored CSS. Fish/Starship, fastfetch, cava, btop, and unimatrix consume the existing palette.

- [ ] **Step 3: Verify indexes and structure**

Run: `python scripts/check_packages.py && python scripts/check_hm_options.py && python scripts/validate.py`
Expected: every new attribute/path exists and structural validation passes.

### Task 5: Release verification and handoff

**Files:**
- Modify: `README.md`, `.harmonia.json`
- Create: `docs/EXTERNAL-SSD-TESTING.md`

- [ ] **Step 1: Document the working surface and deferred items**

Document keybindings, wallpaper directory, lyrics/network behavior, rollback confirmation, live-ISO limits, and the exact external-SSD VirtualBox workflow. Mark no unimplemented feature as ready.

- [ ] **Step 2: Run the complete local gate**

Run: `python scripts/validate.py && python -m unittest discover -s services/aegisd/tests && python -m unittest discover -s tools/aegis-audit/tests && python -m unittest discover -s tools/aegis-experience/tests && python scripts/check_options.py && python scripts/check_packages.py && python scripts/check_hm_options.py`
Expected: all suites PASS.

- [ ] **Step 3: Commit and push once**

Include the design, plan, implementation, tests, and documentation in one release commit to avoid redundant CI builds. Inspect `git diff --check` and scan staged files for secrets before pushing.

- [ ] **Step 4: Confirm CI**

Wait for structural validation, all unit tests, `nix flake check --no-build`, VM closure, live ISO, and Harmonia Release to pass. Deliver only the artifact URLs returned by the successful run; do not claim the ISO is ready before this point.
