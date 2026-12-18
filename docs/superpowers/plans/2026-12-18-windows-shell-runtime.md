# Windows Shell Runtime Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship and independently boot-test an EleutheriaOS candidate with a Windows-10-style Quickshell taskbar, real Start/Task View behavior, honest unfinished surfaces, an antivirus-status destination, and verified terminal utilities.

**Architecture:** Keep Hyprland as the only compositor and Quickshell as the only primary shell. Reuse `aegis-experience` for desktop-entry discovery, `aegisd` for existing telemetry/audio/OpSec data, and fixed-argv Hyprland queries for windows/workspaces. Keep all Nix builds on GitHub and test only the exact downloaded candidate in an isolated QEMU guest.

**Tech Stack:** Python 3 stdlib/unittest, NixOS/Home Manager 26.05, Quickshell/QML, Hyprland 0.55, GitHub Actions, QEMU.

## Global Constraints

- Keep exactly one compositor and one primary shell: Hyprland plus custom Quickshell; do not add KDE or Caelestia as another desktop/shell.
- Replace visible `topBar` and `dock` zones with one full-width, bottom-anchored, non-floating `bottomTaskbar` zone, approximately 40–48 pixels high.
- Taskbar order is Start, Search, Task View, pinned/running apps, spacer, tray, volume, network/OpSec, clock, show desktop.
- Search displays **IN PROGRESS**; local-LLM and system-wide search are not connected and must not pretend to work.
- Antivirus state is exactly **Not installed — no protection active.** Do not add an engine, scanner, definitions, protection toggles, scan history, exclusions, or fake success.
- Launch desktop applications by desktop ID through `gtk-launch`; never treat `foo.desktop` as an executable and never interpolate application names or user input into shell commands.
- Use fixed argv for `hyprctl -j workspaces`, `hyprctl -j activeworkspace`, and `hyprctl -j clients`; preserve the last valid model on malformed/unavailable responses and never overlap polling requests.
- Restart and Shut Down require a second confirmation; Sleep uses `systemctl suspend`; Lock uses `aegis-lock`.
- Install only the 19 approved utility attributes plus the explicit `gtk3` desktop-launch dependency. Add no exploit framework, password cracker, antivirus engine, blanket sudo rule, or hidden network service.
- Preserve the earlier unprivileged daemon, memory cap, exact sudo allowlist, absolute tool paths, rollback ISOs, and the owner's real `eleutheria.qcow2`.
- Heavy builds stay on GitHub. Readiness requires local gates, green CI, a hash-verified exact ISO, and graphical interaction evidence; source checks alone are insufficient.

---

### Task 1: Shared installed-application records and CLI

**Files:**
- Modify: `tools/aegis-experience/aegis_experience/spotlight.py:35-63`
- Modify: `tools/aegis-experience/aegis_experience/cli.py:10-51`
- Modify: `tools/aegis-experience/tests/test_spotlight.py`
- Modify: `tools/aegis-experience/tests/test_cli.py`

**Interfaces:**
- Consumes: existing `spotlight.installed_applications(roots: list[pathlib.Path] | None = None) -> list[dict]`.
- Produces: every application record contains `name: str`, `comment: str`, `command: list[str]`, `action: "exec"`, and `desktop_id: str` (the `.desktop` basename).
- Produces: `cli.dispatch(["apps", "list"]) -> {"applications": [...]}`; `cli.main(["apps", "list"])` wraps that in `{ok,data,error}`.

- [ ] **Step 1: Create the feature branch from the approved design commit**

Run:

```bash
git switch -c candidate/windows-shell-runtime
```

Expected: the new branch contains `1301c92 docs: define approved Windows shell runtime` and the repaired `d2d6a43` baseline; no remote branch is changed yet.

- [ ] **Step 2: Write failing discovery and CLI tests**

Add to `test_spotlight.py`:

```python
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
```

Add to `test_cli.py`:

```python
from unittest import mock

def test_apps_list_reuses_spotlight_discovery(self):
    records = [{
        "name": "Files", "comment": "File manager",
        "command": ["thunar"], "action": "exec",
        "desktop_id": "thunar.desktop",
    }]
    with mock.patch("aegis_experience.spotlight.installed_applications", return_value=records):
        self.assertEqual(cli.dispatch(["apps", "list"]), {"applications": records})

def test_apps_list_main_emits_success_envelope(self):
    output = io.StringIO()
    with mock.patch("aegis_experience.spotlight.installed_applications", return_value=[]):
        with contextlib.redirect_stdout(output):
            code = cli.main(["apps", "list"])
    result = json.loads(output.getvalue())
    self.assertEqual(code, 0)
    self.assertEqual(result, {"ok": True, "data": {"applications": []}, "error": None})
```

- [ ] **Step 3: Run the focused tests and verify the new contract fails**

Run:

```bash
python -m unittest discover -s tools/aegis-experience/tests -v
```

Expected: FAIL because `desktop_id` and the `apps` domain do not exist; all pre-existing tests still pass.

- [ ] **Step 4: Implement the minimal backend changes**

In `installed_applications`, add the basename to each emitted record and sort by case-folded name then desktop ID for deterministic UI output:

```python
applications.append({
    "name": values["Name"],
    "comment": values.get("Comment", ""),
    "command": command,
    "action": "exec",
    "desktop_id": entry.name,
})
return sorted(applications, key=lambda app: (app["name"].casefold(), app["desktop_id"]))
```

In `cli.py`, include `apps` in `USAGE` and add this branch before the final `LookupError`:

```python
if domain == "apps" and rest == ["list"]:
    return {"applications": spotlight.installed_applications()}
```

- [ ] **Step 5: Run all experience tests**

Run: `python -m unittest discover -s tools/aegis-experience/tests -v`
Expected: PASS, including the two new CLI tests and desktop-ID test.

- [ ] **Step 6: Commit the backend slice**

```bash
git add tools/aegis-experience/aegis_experience/cli.py tools/aegis-experience/aegis_experience/spotlight.py tools/aegis-experience/tests/test_cli.py tools/aegis-experience/tests/test_spotlight.py
git commit -m "feat: share installed application launch records"
```

### Task 2: Safe application launching and honest static surfaces

**Files:**
- Create: `dotfiles/quickshell/AppLauncher.qml`
- Create: `dotfiles/quickshell/WipPanel.qml`
- Create: `dotfiles/quickshell/SettingsPanel.qml`
- Create: `dotfiles/quickshell/StartMenu.qml`
- Modify: `dotfiles/quickshell/qmldir`
- Modify: `modules/desktop/experience.nix:20-31`
- Modify: `scripts/check_packages.py`
- Create: `scripts/check_windows_shell.py`
- Modify: `scripts/validate.py:377-385`

**Interfaces:**
- Produces singleton `AppLauncher.launchDesktop(desktopId: string) -> void`, `AppLauncher.launch(argv: list[str]) -> void`, and `AppLauncher.lastError: string`; all use argv `Process`, never a shell.
- Produces `WipPanel.title: string`, `WipPanel.explanation: string`, and `closeRequested()`.
- Produces `SettingsPanel.closeRequested()` with a persistent Antivirus category.
- Produces `StartMenu.active: bool`, `closeRequested()`, and `viewRequested(name: string)`; All Apps consumes Task 1 records.
- Produces `check_windows_shell.check_repository(root: pathlib.Path = ROOT) -> list[str]`, called by `validate.py`.

- [ ] **Step 1: Add failing structural tests for launch safety and honest copy**

Create `check_windows_shell.py` with `ROOT = pathlib.Path(__file__).resolve().parent.parent`, `QML_DIR = pathlib.Path("dotfiles/quickshell")`, and checks equivalent to:

```python
def check_repository(root: pathlib.Path = ROOT) -> list[str]:
    errors = []
    launcher = (root / QML_DIR / "AppLauncher.qml").read_text(encoding="utf-8")
    if '"gtk-launch", desktopId' not in launcher:
        errors.append("AppLauncher.qml: desktop IDs must use gtk-launch argv")
    if '"sh", "-c"' in launcher:
        errors.append("AppLauncher.qml: shell interpolation is forbidden")
    settings = (root / QML_DIR / "SettingsPanel.qml").read_text(encoding="utf-8")
    if "Not installed — no protection active." not in settings:
        errors.append("SettingsPanel.qml: exact antivirus absence state is required")
    for forbidden in ("Scan now", "Real-time protection", "Threat history", "Exclusions"):
        if forbidden in settings:
            errors.append(f"SettingsPanel.qml: unsupported control/copy: {forbidden}")
    start = (root / QML_DIR / "StartMenu.qml").read_text(encoding="utf-8")
    for required in ('["apps", "list"]', '"systemctl", "suspend"', '"systemctl", "reboot"', '"systemctl", "poweroff"'):
        if required not in start:
            errors.append(f"StartMenu.qml: missing {required}")
    return errors
```

Use `main()` to print each error and return 1, or print `PASS — Windows shell static contracts.` and return 0. Wire it into `validate.py` immediately after the Quickshell checks:

```python
from check_windows_shell import check_repository as check_windows_shell_repository
errors.extend(check_windows_shell_repository(ROOT))
checked["windowsShell"] = 1
```

Run: `python scripts/check_windows_shell.py`
Expected: FAIL with missing-file errors because the components do not exist.

- [ ] **Step 2: Implement the desktop/argv launcher**

Make `AppLauncher.qml` a singleton `QtObject`. Validate desktop IDs with `/^[A-Za-z0-9_.-]+\.desktop$/`; create one `Process` per request and destroy it on exit. Core behavior:

```qml
function launchDesktop(desktopId) {
    if (!/^[A-Za-z0-9_.-]+\.desktop$/.test(desktopId)) {
        lastError = "Invalid desktop application ID";
        return;
    }
    launch(["gtk-launch", desktopId]);
}

function launch(argv) {
    if (!argv || argv.length === 0) {
        lastError = "No application command supplied";
        return;
    }
    lastError = "";
    var proc = processComponent.createObject(root, { "command": argv.slice() });
    if (proc === null)
        lastError = "Could not create application process";
    else
        proc.running = true;
}
```

The process component captures nonzero exit status into `lastError`; no `sh -c`, user-derived command string, or fire-and-forget fake success is allowed. Add `pkgs.gtk3` to `experience.nix` and `"gtk3"` to `check_packages.py` so `gtk-launch` is a declared dependency.

- [ ] **Step 3: Implement the reusable WIP and Settings surfaces**

`WipPanel.qml` is a black `Rectangle` with a title, `IN PROGRESS`, wrapped factual explanation, and a Close button emitting `closeRequested`. Its default copy is:

```qml
property string title: "Search"
property string explanation: "Local-LLM and system-wide search integration are not connected yet."
```

`SettingsPanel.qml` exposes Antivirus navigation and these factual paragraphs verbatim:

```text
Not installed — no protection active.
EleutheriaOS currently ships no antivirus engine.
Scanning and real-time protection are planned for a later version.
```

Only Close/navigation controls are enabled. Add no scan/protection/history/exclusion controls.

- [ ] **Step 4: Implement Start Menu behavior**

Build a bottom-left dark panel with Files, Terminal, All Apps, Settings, Lock, Power, and Cancel/Close. Files and Terminal call:

```qml
AppLauncher.launchDesktop("thunar.desktop")
AppLauncher.launchDesktop("kitty.desktop")
```

Lock calls `AppLauncher.launch(["aegis-lock"])`. All Apps calls `ExperienceBackend.call(["apps", "list"], callback)` only when opened and not already loading; parse `envelope.ok`, render `envelope.data.applications`, show `envelope.error` on failure, and launch each `desktop_id` with `AppLauncher.launchDesktop(modelData.desktop_id)`. Keep a visible `AppLauncher.lastError` binding.

Power uses `property string pendingPower: ""`. Restart sets `"reboot"`; Shut Down sets `"poweroff"`; Confirm is visible only for a nonempty value and selects an exact fixed argv array:

```qml
var powerCommand = pendingPower === "reboot"
                 ? ["systemctl", "reboot"]
                 : ["systemctl", "poweroff"];
AppLauncher.launch(powerCommand);
```

Sleep directly calls `AppLauncher.launch(["systemctl", "suspend"])`; Cancel resets `pendingPower` to `""`. Settings emits `viewRequested("settings")`; unfinished destinations emit `viewRequested("search")` or another named WIP view rather than simulated functionality.

- [ ] **Step 5: Declare components and run structural checks**

Add `AppLauncher` as a singleton and `WipPanel`, `SettingsPanel`, and `StartMenu` as objects in `qmldir`. Run:

```bash
python scripts/check_windows_shell.py
python scripts/validate.py
python scripts/check_packages.py
```

Expected: all PASS; the new QML files pass delimiter and directory checks.

- [ ] **Step 6: Commit the static surfaces**

```bash
git add dotfiles/quickshell/AppLauncher.qml dotfiles/quickshell/WipPanel.qml dotfiles/quickshell/SettingsPanel.qml dotfiles/quickshell/StartMenu.qml dotfiles/quickshell/qmldir modules/desktop/experience.nix scripts/check_packages.py scripts/check_windows_shell.py scripts/validate.py
git commit -m "feat: add safe Start and honest settings surfaces"
```

### Task 3: Live Hyprland model, Task View, and merged taskbar apps

**Files:**
- Create: `dotfiles/quickshell/HyprClients.qml`
- Create: `dotfiles/quickshell/TaskView.qml`
- Modify: `dotfiles/quickshell/PinnedApps.qml`
- Modify: `dotfiles/quickshell/qmldir`
- Modify: `scripts/check_windows_shell.py`

**Interfaces:**
- Produces singleton `HyprClients.clients: list[dict]`, `workspaces: list[dict]`, `activeWorkspace: int`, `busy: bool`, `status: string`, `refresh() -> void`, `focusClient(address: string) -> void`, and `switchWorkspace(id: int) -> void`.
- Each normalized client contains `address`, `title`, `appClass`, `workspaceId`, and `workspaceName` from validated Hyprland JSON.
- `TaskView.active: bool`, `closeRequested()`; consumes `HyprClients` and never manufactures clients.
- `PinnedApps.spec: object` remains layout-driven; running clients merge after pins, with counts for duplicates.

- [ ] **Step 1: Extend failing structural checks for polling and dispatch safety**

Add assertions that `HyprClients.qml` contains each exact fixed argv sequence, a `busy` guard, JSON validation, and these dispatch forms:

```python
for required in ('["hyprctl", "-j", "workspaces"]', '["hyprctl", "-j", "activeworkspace"]', '["hyprctl", "-j", "clients"]', '"dispatch", "focuswindow", "address:" + address', '"dispatch", "workspace", String(id)'):
    if required not in hypr:
        errors.append(f"HyprClients.qml: missing {required}")
if '"sh", "-c"' in hypr or '"sh", "-c"' in pins:
    errors.append("Hyprland/application actions must not use a shell")
if 'AppLauncher.launchDesktop(desktopId)' not in pins:
    errors.append("PinnedApps.qml: desktop pins must use desktop launching")
```

Run: `python scripts/check_windows_shell.py`
Expected: FAIL for the not-yet-created Hyprland model and old pin behavior.

- [ ] **Step 2: Implement non-overlapping Hyprland queries**

Make `HyprClients.qml` a singleton `QtObject` with a 1200 ms `Timer`. `refresh()` returns immediately when `busy`; otherwise it sequentially requests workspaces, active workspace, then clients using one-shot `Process` objects. Commit all three parsed results together only after successful shape validation:

```qml
function refresh() {
    if (busy)
        return;
    busy = true;
    status = "Refreshing…";
    request(["hyprctl", "-j", "workspaces"], function(workspacesRaw) {
        var nextWorkspaces = parseArray(workspacesRaw);
        if (nextWorkspaces === null) { fail("Workspaces unavailable"); return; }
        request(["hyprctl", "-j", "activeworkspace"], function(activeRaw) {
            var active = parseObject(activeRaw);
            if (active === null) { fail("Active workspace unavailable"); return; }
            request(["hyprctl", "-j", "clients"], function(clientsRaw) {
                var nextClients = normalizeClients(clientsRaw);
                if (nextClients === null) { fail("Windows unavailable"); return; }
                workspaces = nextWorkspaces;
                activeWorkspace = Number(active.id || 0);
                clients = nextClients;
                status = "";
                busy = false;
            });
        });
    });
}
```

`fail(message)` sets `status = message` and `busy = false` without clearing prior arrays. `focusClient` validates a nonempty Hyprland address and runs `hyprctl dispatch focuswindow address:<address>` as separate argv. `switchWorkspace` accepts only an integer and runs `hyprctl dispatch workspace <id>` as separate argv, then refreshes.

- [ ] **Step 3: Implement real Task View**

`TaskView.qml` displays workspace buttons from `HyprClients.workspaces`, marks `activeWorkspace`, and lists each real client under its `workspace.id`. Include empty workspaces with `No open windows`. Selecting a client calls `HyprClients.focusClient(modelData.address)` then `closeRequested()`. Selecting a workspace calls `HyprClients.switchWorkspace(modelData.id)`. Display `HyprClients.status` when nonempty and provide Close; add no fake window previews.

- [ ] **Step 4: Merge pins and running applications**

Replace the old `hyprctl dispatch exec appId` behavior. Read the existing pins file, then construct `mergedApps` in this order:

1. Each pin as `{desktopId, clients: matchingClients}`.
2. Each unpinned client group as `{desktopId: "", clients: group}`.

Normalize comparison keys by lowercasing, removing `.desktop`, and retaining alphanumeric characters; also compare the final dot-separated desktop-ID segment to `appClass`. A pin button with clients calls `HyprClients.focusClient(clients[0].address)`; without clients it calls `AppLauncher.launchDesktop(desktopId)`. An unpinned running group focuses its first client. Show a bottom activation bar for running apps and `×N` for multiple clients. Use the first letter/monogram fallback; do not invent an icon lookup API.

- [ ] **Step 5: Declare components and run checks**

Add singleton `HyprClients` and object `TaskView` to `qmldir`. Run:

```bash
python scripts/check_windows_shell.py
python scripts/validate.py
```

Expected: PASS, with old desktop-ID-as-command behavior removed.

- [ ] **Step 6: Commit live window support**

```bash
git add dotfiles/quickshell/HyprClients.qml dotfiles/quickshell/TaskView.qml dotfiles/quickshell/PinnedApps.qml dotfiles/quickshell/qmldir scripts/check_windows_shell.py
git commit -m "feat: wire taskbar to real Hyprland windows"
```

### Task 4: Bottom taskbar layout and overlay IPC integration

**Files:**
- Create: `dotfiles/quickshell/WindowsButton.qml`
- Create: `dotfiles/quickshell/WindowsShell.qml`
- Modify: `dotfiles/quickshell/WidgetLoader.qml`
- Modify: `dotfiles/quickshell/shell.qml`
- Modify: `dotfiles/quickshell/qmldir`
- Modify: `dotfiles/aegis/shell-layout.json`
- Modify: `scripts/check_windows_shell.py`

**Interfaces:**
- `WindowsButton.spec: object` reads only fixed `spec.action` values `start`, `search`, `taskview`, and `settings` and sends `qs -c aegis ipc call -- windows toggle <action>`.
- IPC: `qs -c aegis ipc call -- windows show start|search|taskview|settings`, `toggle <name>`, and `hide`.
- `WindowsShell.view: string`, `visible: bool`, `show(name)`, `toggle(name)`, and `hide()` own focus, Escape, outside-click dismissal, and component switching.
- Layout adds `kind: "windows"` and retains all existing schema fields for future relocation.

- [ ] **Step 1: Add failing layout and wiring assertions**

Extend `check_windows_shell.py` to parse `dotfiles/aegis/shell-layout.json` and require:

```python
zones = layout["zones"]
assert zones["topBar"]["visible"] is False
assert zones["dock"]["visible"] is False
bar = zones["bottomTaskbar"]
assert bar["edge"] == "bottom" and bar["visible"] is True
assert bar["floating"] is False and bar["exclusive"] is True
assert 40 <= bar["height"] <= 48
assert bar["widgets"] == [
    "windowsStart", "windowsSearch", "windowsTaskView", "pinnedApps",
    "spacer", "tray", "volume", "vpnShield", "clock", "showDesktop",
]
```

Use collected errors rather than bare assertions in the final checker. Also require `target: "windows"`, `WindowsShell`, `kind === "windows"`, `WipPanel`, `SettingsPanel`, `StartMenu`, and `TaskView` wiring in their respective QML files. Run the checker; expected FAIL before integration.

- [ ] **Step 2: Implement fixed-action taskbar buttons and overlay ownership**

`WindowsButton.qml` renders a compact square/lightly rounded button using existing theme tokens. On click, reject actions outside the fixed allowlist and run:

```qml
launcher.command = ["qs", "-c", "aegis", "ipc", "call", "--", "windows", "toggle", spec.action];
launcher.running = true;
```

`WindowsShell.qml` is a full-screen transparent overlay `PanelWindow` on the Wayland overlay layer. `show(name)` accepts only `start`, `search`, `taskview`, and `settings`; `toggle(name)` hides the current matching view or shows the requested one. `hide()` clears visibility. Escape and backdrop click call `hide()`. Load only the selected surface and connect each `closeRequested` to `hide` and each `viewRequested` to `show`. Search uses `WipPanel` with **IN PROGRESS** and the approved local-LLM/system-wide-search copy.

- [ ] **Step 3: Wire the root shell and widget loader**

Add to `shell.qml`:

```qml
WindowsShell { id: windowsOverlay }
IpcHandler {
    target: "windows"
    function show(name: string) { windowsOverlay.show(name); }
    function toggle(name: string) { windowsOverlay.toggle(name); }
    function hide() { windowsOverlay.hide(); }
}
```

Map `kind === "windows"` in `WidgetLoader.qml` to `WindowsButton { spec: loader.spec }`. Declare both new QML files in `qmldir`.

- [ ] **Step 4: Replace visible layout zones**

Set `topBar.visible` and `dock.visible` to false. Add:

```json
"bottomTaskbar": {
  "edge": "bottom",
  "height": 44,
  "visible": true,
  "floating": false,
  "exclusive": true,
  "widgets": ["windowsStart", "windowsSearch", "windowsTaskView", "pinnedApps", "spacer", "tray", "volume", "vpnShield", "clock", "showDesktop"]
}
```

Define `windowsStart` with label `Eleutheria`, glyph `E`, action `start`; `windowsSearch` with label `Search — IN PROGRESS`, action `search`; and `windowsTaskView` with label `Task View`, action `taskview`. Preserve `showDesktop`, `tray`, `volume`, `vpnShield`, and `clock` as existing backend-owned widgets. Keep old widget definitions available for later relocation but do not show the old bars.

- [ ] **Step 5: Run all structural gates**

Run:

```bash
python scripts/check_windows_shell.py
python scripts/check_quickshell_config.py
python scripts/validate.py
```

Expected: PASS, including one `windowsShell` validation category and all QML declarations.

- [ ] **Step 6: Commit the integrated shell**

```bash
git add dotfiles/quickshell/WindowsButton.qml dotfiles/quickshell/WindowsShell.qml dotfiles/quickshell/WidgetLoader.qml dotfiles/quickshell/shell.qml dotfiles/quickshell/qmldir dotfiles/aegis/shell-layout.json scripts/check_windows_shell.py
git commit -m "feat: replace dock with Windows taskbar"
```

### Task 5: Verified utilities and operator documentation

**Files:**
- Create: `modules/desktop/utilities.nix`
- Modify: `flake.nix:40-56`
- Modify: `scripts/check_packages.py`
- Create: `docs/WINDOWS-SHELL.md`
- Modify: `scripts/check_windows_shell.py`

**Interfaces:**
- Produces one focused NixOS module adding exactly the approved utilities to `environment.systemPackages`.
- Documentation states actual controls and honest limitations; it does not claim local-AI search or antivirus protection.

- [ ] **Step 1: Add failing package and forbidden-engine checks**

Extend `check_windows_shell.py` to read `modules/desktop/utilities.nix`, require all 19 names below, and reject `clamav`, `clamtk`, `metasploit`, `john`, and `hashcat` in this feature module. Run the checker before creating the module; expected FAIL.

Required package list:

```python
required = {
    "ffmpeg", "fd", "ripgrep", "sqlite", "p7zip", "unzip", "rsync",
    "usbutils", "pciutils", "smartmontools", "nmap", "tcpdump",
    "wireshark", "socat", "mtr", "dig", "whois", "lynis", "openssl",
}
```

- [ ] **Step 2: Implement and import the module**

Create `modules/desktop/utilities.nix`:

```nix
{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    ffmpeg fd ripgrep sqlite p7zip unzip rsync
    usbutils pciutils smartmontools
    nmap tcpdump wireshark socat mtr dig whois lynis openssl
  ];
}
```

Import `./modules/desktop/utilities.nix` in `commonModules`. Add every attribute to `USED` in `check_packages.py`; `gtk3` remains declared in the experience module from Task 2.

- [ ] **Step 3: Document real operation and limitations**

Create `docs/WINDOWS-SHELL.md` with exact instructions for Start, All Apps, Files, Terminal, Settings → Antivirus, Lock, Power confirmation, Task View, running-window focus, and Search **IN PROGRESS**. State **Not installed — no protection active.** exactly. List the utilities and explain that capture/device operations still require normal OS authorization. Include the keyboard/mouse basics for the installed Hyprland configuration only after reading those bindings; do not invent shortcuts.

- [ ] **Step 4: Run package and complete local test gates**

Run from the repository root:

```bash
bash scripts/validate.sh
python -m unittest discover -s tools/aegis-experience/tests -v
```

Expected: structural checks, NixOS/Home Manager indexes, all package indexes, 41 `aegisd` tests, 23 `aegis-audit` tests, and the expanded experience suite PASS. Test totals may increase; no pre-existing test may be lost. Nix evaluation may be skipped locally only when `nix` is unavailable; GitHub must still perform it.

- [ ] **Step 5: Review the diff and commit**

Run `git diff --check` and `git status --short`; expected no whitespace errors and only intended feature files. Then:

```bash
git add modules/desktop/utilities.nix flake.nix scripts/check_packages.py docs/WINDOWS-SHELL.md scripts/check_windows_shell.py
git commit -m "feat: add desktop diagnostic utilities"
```

### Task 6: Push, cloud-build, and exact-artifact graphical verification

**Files:**
- Modify within workspace only: `boot_runtime_candidate.py`
- Create at verification time: `runtime/windows-shell-*.png`, `runtime/windows-shell-*.log`, and hash/metadata evidence for the exact candidate.
- No rollback ISO or physical/writable owner disk is modified.

**Interfaces:**
- Consumes: completed feature commits and GitHub workflow `.github/workflows/candidate.yml`.
- Produces: one candidate run ID, artifact ID, exact ISO filename, byte count, SHA-256, and graphical interaction evidence tied to that hash.

- [ ] **Step 1: Review and push the complete feature candidate**

Run:

```bash
git status --short
git log --oneline --decorate -8
git diff --check origin/candidate/session-startup-fix...HEAD
git push -u origin candidate/windows-shell-runtime
```

Expected: clean tree, all Task 1–5 commits present, no unrelated daemon privilege changes, and a new remote candidate branch. Do not claim `main` was updated.

- [ ] **Step 2: Wait for the exact GitHub run and inspect failures**

Use `gh run list --branch candidate/windows-shell-runtime --workflow candidate.yml --limit 1 --json databaseId,headSha,status,conclusion,url` and `gh run watch <run-id> --exit-status`. Expected: every validation, VM/config check, and ISO build step succeeds. If it fails, read the failing log, fix the specific source issue with a regression test where applicable, rerun local gates, commit, and push the correction.

- [ ] **Step 3: Download and verify the exact artifact**

List the run artifacts with `gh api repos/moonshot-88/Eleutheria-OS/actions/runs/<run-id>/artifacts`. Download only that run's `eleutheriaos-0.3.0-hyprland-candidate` using the parameterized `AEGIS_ARTIFACT_ID` mechanism. Record artifact ID, ISO filename, byte count, and SHA-256; independently run `sha256sum` or Python `hashlib.sha256` and compare with the included `.sha256` and `build-metadata.json`. Expected: exact match and a new source commit; never substitute the baseline artifact.

- [ ] **Step 4: Extend isolated QEMU checks for feature interactions**

Keep `AEGIS_ISO` and `AEGIS_ISO_SHA256` mandatory. Use 4 GB RAM, software `virtio-vga`, no physical disk, and no writable `eleutheria.qcow2`. In the guest, assert:

```text
hyprctl -j configerrors       -> []
systemctl --user is-active aegis-shell -> active
systemctl is-active aegisd    -> active
command -v gtk-launch ffmpeg rg nmap wireshark lynis -> each present
aegis-experience apps list    -> ok:true and real desktop_id records
```

Exercise `qs -c aegis ipc call -- windows show start|search|taskview|settings` and `hide`; capture each state. Click/launch Files and Terminal, obtain their real Hyprland client addresses, and verify Task View lists them and focus changes to the selected address. Launch a desktop pin and verify a client appears. Open Restart confirmation, cancel it, and verify the guest remains running. Dismiss panels with Close and Escape. Preserve logs and screenshots named with the candidate SHA prefix.

- [ ] **Step 5: Perform the final visual and evidence audit**

Capture the bottom taskbar, working Start/All Apps, real Task View with launched windows, black Search **IN PROGRESS** panel, and Antivirus **Not installed — no protection active.** state. Inspect images at usable resolution; verify there is no old visible top bar/floating dock and no QML error in the log. Recheck real audio/network RPC responses and `hyprctl configerrors`. Report any untested action or defect explicitly instead of claiming readiness.

- [ ] **Step 6: Commit verification-script improvements and deliver evidence**

If `boot_runtime_candidate.py` changes are part of the repository test tooling, commit them separately; otherwise keep them as workspace-only verification tooling. Do not commit multi-gigabyte ISOs or screenshots into GitHub. Final delivery must identify branch/commit, run ID, artifact ID, exact ISO filename, bytes, SHA-256, actual interactions passed, remaining limitations, and simple first-boot instructions. Keep the previous baseline ISO as rollback.
