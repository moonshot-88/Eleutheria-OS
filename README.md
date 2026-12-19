# EleutheriaOS

> *"Inspired by Dionysus Eleuthereus — the Greek spirit of liberation, the
> breaker of boundaries. Eleutheria meant rising above tyranny to claim
> self-rule. EleutheriaOS gives you an unchained canvas to shape every
> layer of your system."*

A hardened **NixOS 26.05 ("Yarara")** flake distribution built on one
conviction: **your computer belongs to you.** No backdoors, no spyware,
no telemetry, no tracking — every layer auditable, every subsystem yours
to reshape. It hands you more power than Windows 10/11 or macOS will
ever allow, on the honest terms that real power always carries: you are
equally responsible for your own shortcuts and dangers while wielding it.

> **macOS polish** (global menu bar, floating dock, Spotlight launcher)
> **+ Windows 10 muscle memory** (Win+E, Win+Shift+S, Aero Snap, Alt+Tab)
> **+ deep OpSec** (hardened kernel, default-deny nftables, encrypted DNS,
> VPN kill-switch, USBGuard, Firejail, Secure Boot, LUKS2, ephemeral root)

Everything is declarative: one `flake.nix`, three build targets, every
subsystem isolated in its own module. Nothing is a stub; every config the
system reads lives in this repo as a plain file under `dotfiles/`.

Phase 2 adds the live-control plane: the `aegisd` JSON-RPC daemon
(telemetry / audio / OpSec / kill-switches), a data-driven Quickshell
layout (move any widget by editing one schema), the anti-tracking engine
+ `aegis-audit` privacy scorer, network compartments with disposable
sandboxes, a sched-ext zero-bloat performance layer, and a sandboxed
Wine/Proton runner for Windows apps. See §4.5–§4.8.

> **Naming:** *EleutheriaOS* is the distribution and the public identity.
> `aegis*` (`aegisd`, `aegis-audit`, `aegis-run-*`, `aegis-win`, …) is
> the internal subsystem prefix — the shield inside the liberator — kept
> stable for this release; a full identifier rename is tracked as
> follow-up work.

---

## 1. Repository layout

```
aegis-os/
├── flake.nix                          # 3 targets: aegis-desktop / aegis-vm / aegis-iso
├── hosts/
│   ├── aegis-desktop/
│   │   ├── default.nix                # bare-metal dual-boot host
│   │   └── hardware-configuration.nix # partlabel-based LUKS2+Btrfs map
│   ├── aegis-vm/default.nix           # QEMU/KVM test target (autologin)
│   └── aegis-iso/default.nix          # live/installer ISO target
├── services/
│   └── aegisd/                        # asyncio JSON-RPC control daemon (+ tests)
├── tools/
│   ├── aegis-audit/                   # privacy-leak auditor CLI (+ tests)
│   └── aegis-disp/aegis-disp.sh       # disposable cage+bwrap sandbox runner
├── modules/
│   ├── system/
│   │   ├── options.nix                # the aegis.* option tree (all tunables)
│   │   └── storage.nix                # ZRAM, snapper rollback, impermanence
│   ├── security/
│   │   ├── kernel-hardening.nix       # sysctl/lockdown/AppArmor/blacklist
│   │   ├── network-opsec.nix          # nftables, dnscrypt-proxy2, MAC random,
│   │   │                              # WireGuard kill-switch, Tor workspace
│   │   ├── sandboxing.nix             # Firejail, USBGuard, LibreWolf policy,
│   │   │                              # clipboard auto-wipe
│   │   ├── anti-tracking.nix          # ephemeral machine-id, DNS sinkhole +
│   │   │                              # egress lock, mat2 metadata watcher
│   │   ├── compartments.nix           # OpenSnitch, netns profiles, bwrap presets
│   │   └── netns-{up,down}.sh         # veth/netns plumbing (readFile'd)
│   ├── performance/default.nix        # scx, ananicy, oomd, zero-bloat, vm tuning
│   ├── compat/windows-apps.nix        # gamescope+bwrap Wine/Proton-GE runner
│   └── desktop/
│       ├── hyprland.nix               # compositor, portals, PipeWire, fonts
│       ├── menubar-and-dock.nix       # Waybar bar + nwg-dock + Rofi (legacy backend)
│       ├── apps-and-theming.nix       # Firefox, Kitty, btop, GTK/Qt dark theme
│       ├── file-manager.nix           # OpenXplorer default + GVfs/UDisks2/SMB
│       ├── aegisd.nix                 # daemon package, user service, sudoers
│       └── shell-layout.nix           # declarative zones/widgets → Quickshell
├── dotfiles/                          # every user-facing config as plain files
│   ├── hypr/{hyprland,hyprlock,hypridle,hyprpaper}.conf
│   ├── waybar/{config.jsonc,style.css}
│   ├── rofi/{config.rasi,aegis-dark.rasi}
│   ├── nwg-dock-hyprland/style.css
│   ├── kitty/kitty.conf
│   ├── satty/config.toml
│   ├── swappy/config
│   ├── Thunar/uca.xml
│   ├── aegis/shell-layout.json        # shell schema: theme + zones + widgets
│   └── quickshell/                    # QML shell scaffold (Zone, WidgetLoader, …)
├── scripts/
│   ├── build-iso.sh                   # build ISO (+ guided USB flash)
│   ├── run-vm.sh                      # boot the VM target or a built ISO
│   ├── install-dualboot.sh            # SAFE dual-boot installer (see §5)
│   ├── usbguard-rulegen.sh            # trust wizard for USB devices
│   ├── screenshot.sh                  # Win+Shift+S pipeline (grim+slurp+satty)
│   ├── aerosnap.sh                    # Windows 10 Aero Snap for Hyprland
│   ├── show-desktop.sh                # Super+D show-desktop emulation
│   ├── os-menu.sh                     # macOS-style system logo menu
│   ├── aegis-win.sh                   # sandboxed Windows .exe runner (aegis-win)
│   ├── shell-zone-toggle.sh           # show/hide shell zones via Quickshell IPC
│   ├── waybar-vpn.sh                  # VPN/kill-switch status pill
│   ├── waybar-firewall.sh             # firewall status pill
│   ├── cliphist-rofi.sh               # Super+V clipboard history picker
│   └── lock.sh                        # canonical lock path (aegis-lock)
└── README.md
```

---

## 2. Quick start — test in a VM first (recommended)

On any Linux host with Nix + flakes and KVM:

```bash
git clone <your-repo> aegis-os && cd aegis-os
./scripts/run-vm.sh
```

That builds `nixosConfigurations.aegis-vm` and boots it in QEMU with VirtIO
graphics, SPICE clipboard sharing, 8 GB RAM / 4 cores (tune with
`--mem 12G --cpus 6`). The VM autologins straight into Hyprland — password is
`aegis` and sudo is passwordless **in the VM only**.

First boot may rebuild fonts; give it a minute on a cold cache.

---

## 3. Build the live ISO

```bash
./scripts/build-iso.sh            # -> result/iso/aegis-os-26.05-*.iso
./scripts/build-iso.sh --flash    # then guided dd to a USB stick
```

`--flash` only lists removable USB drives, refuses NVMe targets, and makes
you type the device path twice.

Test the ISO before flashing:

```bash
./scripts/run-vm.sh --iso result/iso/aegis-os-26.05-*.iso
```

The live session boots into the full desktop with the complete OpSec
toolkit, the whole `scripts/` directory mounted at `/aegis-scripts/`, and
this README at `/AEGIS-README.md`.

---

## 4. Design tour

### 4.1 Desktop (macOS × Windows 10)

| Layer | Piece | Implementation |
| --- | --- | --- |
| Compositor | Hyprland (Wayland) | 12px corners, 3-pass blur, indigo borders, ease-out/spring animations, VRR |
| Global menu bar | Quickshell zones, 28 px | OS logo menu, workspaces, active window title, telemetry, VPN, volume, clock, tray; relocatable through one JSON schema |
| Dock | Quickshell floating zone | Search/media/wallpaper controls, classic launcher, pinned apps; position and widgets remain data-driven |
| Spotlight | Quickshell + `aegis-experience` | `Alt+Space` or `Super+Space`: installed apps, local system actions, explicit DuckDuckGo fallback; Super alone keeps Rofi |
| Media & canvas | Quickshell + playerctl/LRCLIB/awww/Matugen | `Super+N` media/lyrics; `Super+W` image/video wallpaper and live accent palettes |
| Lock | hyprlock + hypridle | blurred wallpaper, indigo pill input, 5 min auto-lock, 15 min suspend |
| Files | OpenXplorer 2.1.5 (native Rust + GTK 4) | Start, first pin, `Super+E`, `xdg-open`, GVfs trash/SMB/SFTP, UDisks2, media discovery; Thunar retained as fallback |

**Keybindings (Windows 10 map):**

| Keys | Action |
| --- | --- |
| `Super` | Classic Rofi application launcher |
| `Alt+Space` / `Super+Space` | EleutheriaOS glass Spotlight |
| `Super+N` | Media transport and LRCLIB lyrics |
| `Super+W` | Local image/video wallpaper and Matugen palette picker |
| `Super+Shift+G` | NixOS generation browser and explicitly confirmed boot rollback |
| `Super+E` | OpenXplorer file manager |
| `Super+Shift+S` | Region screenshot → satty annotation → clipboard + `~/Pictures/Screenshots` |
| `PrtSc` / `Super+PrtSc` | Full-screen / active-window screenshot |
| `Alt+Tab`, `Alt+Shift+Tab` | Cycle windows (focus ring) |
| `Super+Tab` | Rofi visual window switcher |
| `Super+D` | Show desktop (stash/restore toggle) |
| `Super+L` | Lock (also flips USBGuard into block-mode) |
| `Super+V` | Clipboard history (auto-wiped every 10 min) |
| `Ctrl+Shift+Esc` | btop task manager |
| `Super+I` | Control center (privacy score, kill-switches, mixer) |
| `Super+M` | Process drawer (live aegisd process table) |
| `Super+R` | Run dialog |
| `Super+←/→/↑/↓` | Aero Snap left / right / maximize / restore |
| `Super+1…0` | Workspaces; `Super+Shift+1…0` moves windows |
| `Super+Q` | Close window; `Super+F` fullscreen; `Super+T` float |
| `` Super+` `` | Quake-style scratchpad terminal |

> **Hyprland 0.55 note (NixOS 26.05):** upstream now recommends Lua
> configuration and reads `hyprland.conf` in compatibility mode. All
> `windowrule`/`layerrule` blocks in `dotfiles/hypr/hyprland.conf` already
> use the **0.55 key/value + `match:` syntax** — nothing to change today.
> If a future Hyprland drops the compat layer, the file translates 1:1 to
> `hl.window_rule({...})` Lua calls. We deliberately launch a plain
> (non-UWSM) session: `withUWSM = false` keeps `Hyprland` as the session
> binary and avoids the UWSM/greeter churn in 26.05; user services are
> started explicitly via `exec-once` + `systemctl --user` instead.

### 4.2 Theme tokens

| Token | Value |
| --- | --- |
| Base background | `#0d0f14` |
| Elevated panels | `#161922` |
| Borders | `1px rgba(255,255,255,0.08)` |
| Primary text | `#f3f4f6` |
| Secondary text | `#9ca3af` |
| Accents | `#818cf8` / `#a5b4fc` |
| Fonts | Inter (UI), JetBrains Mono (terminal), Symbols Nerd Font (glyphs) |

GTK3/GTK4 (adw-gtk3-dark), Qt (adwaita-dark via qtct), Kitty, satty,
hyprlock, Rofi, Waybar, and the dock all consume this palette.

### 4.3 OpSec posture

Three levels via `aegis.security.profile` in your host file:

| | balanced | strict (default) | paranoid |
| --- | --- | --- | --- |
| kernel hardening (params + sysctl) | ✓ | ✓ | ✓ |
| kconfig-hardened custom kernel¹ | opt-in | opt-in | opt-in |
| AppArmor + auditd | ✓ | ✓ | ✓ |
| `lockdown=` | — | integrity | confidentiality |
| kexec / sysrq off | — | ✓ | ✓ |
| IOMMU forced | — | ✓ | ✓ |
| perf locked down | — | user-only | fully off |

¹ **`linuxPackages_hardened` was removed upstream before 26.05**
("lack of maintenance"). EleutheriaOS hardens the stock kernel with strict
boot params + sysctls always; set `aegis.security.hardenedKernel = true`
to additionally compile the kernel with a kconfig hardening overlay
(SLAB_FREELIST_HARDENED, RANDOM_KMALLOC_CACHES, STATIC_USERMODEHELPER, …)
at the cost of a ~1–2 h kernel build on kernel updates.

Always-on, every profile:

- **nftables**: default-deny in/forward, zero open ports, VPN kill-switch
  table (`inet aegis-killswitch`) drops ALL egress except lo / wg0 / DHCP /
  tunnel endpoint when the VPN is armed.
- **dnscrypt-proxy2**: DoH/DNSCrypt with DNSSEC required, no-log/no-filter
  resolvers only; NetworkManager DNS disabled; `fail-closed` (no cleartext
  port-53 fallback).
- **MAC randomization** per Wi-Fi network + random scan MAC.
- **Firejail** SUID wrappers (LibreWolf, mpv) with a global
  `nonewprivs/seccomp/private-tmp/restrict-namespaces` drop-in.
- **LibreWolf**: enterprise `policies.json` (telemetry off, uBlock
  force-installed, all other extensions blocked, sanitize-on-shutdown)
  plus an anti-fingerprinting `user.js` (RFP + letterboxing, HTTPS-only,
  WebRTC LAN hiding, prefetch off).
- **USBGuard**: implicit block; while the screen is locked, newly inserted
  devices are blocked outright (login1 Lock signal watcher).
- **Clipboard hygiene**: history auto-wipes every 10 minutes.
- **sysctl set**: kptr/dmesg restrictions, `yama.ptrace_scope=2`, BPF JIT
  hardening, rp_filter, SYN cookies, no redirects/source-routing, IPv6
  temp addresses, protected symlinks/hardlinks/fifos, core dumps off,
  module blacklist (FireWire, Thunderbolt DMA, DCCP/SCTP/RDS/TIPC, legacy
  filesystems).

### 4.4 Storage & rollback

- Btrfs subvolumes `@ @home @nix @persist @log`, `compress=zstd:3`.
- ZRAM swap (zstd, 50% RAM, priority 100) — no swap partition.
- Snapper timeline: 10 hourly / 7 daily / 4 weekly snapshots; roll back a
  file or the whole root with `snapper -c root undochange N..0`.
- Weekly Btrfs scrub.
- **Impermanence** (§6): tmpfs root, only whitelisted paths survive.

### 4.5 aegisd — the decoupled control backend

`aegisd` is a small asyncio daemon (pure-stdlib Python, designed for
< 15 MB RSS; systemd enforces `MemoryMax=96M`) that owns every piece of
live system state the UI could want, behind one local JSON-RPC socket:

```
/run/user/$UID/aegisd.sock      # newline-delimited JSON-RPC 2.0
```

| Method group | Surface |
| --- | --- |
| `telemetry.snapshot` / `telemetry.subscribe` | per-core CPU usage + freq, RAM/ZRAM breakdown, GPU temp/util, NVMe I/O counters; `subscribe` pushes on an interval |
| `procs.top` / `procs.kill` / `procs.renice` | live process table sorted by CPU or RSS; signal + renice actions with allow-lists |
| `audio.state` / `audio.set_volume` / `audio.set_mute` / `audio.set_default` / `audio.move_stream` | PipeWire sinks, sources, and stream routing |
| `opsec.state` / `opsec.firewall` / `opsec.vpn` / `opsec.dns` | nftables ruleset, WireGuard/kill-switch state, dnscrypt status, MAC randomization, live compartments |
| `killswitch.list` / `killswitch.set` | hardware kill-switches: Wi-Fi/BT/WWAN via rfkill, camera/mic via driver unbind |

**Privilege boundary:** reads are plain `/proc` + `/sys`; the few
privileged reads go through sudoers entries pinned to *exact* argv
(`nft -j list ruleset`, `wg show all dump`, `rfkill block|unblock …`,
`aegis-killswitch-sys bind|unbind …`). The daemon never takes a shell
command from a client.

### 4.6 Layout-agnostic shell (Quickshell)

The shell is **data, not code**. `dotfiles/aegis/shell-layout.json`
declares theme tokens, zones (`topBar`, `dock`, `controlCenter`,
`processDrawer` — each with an `edge`, size, and widget list), and a
widget registry. Quickshell (`aegis-shell` user service) instantiates
whatever the JSON says; widgets that need live data talk to `aegisd`.

Move anything without touching code — in your host file:

```nix
aegis.shell.layoutOverride.zones.topBar.widgets =
  [ "osMenu" "workspaces" "spacer" "clock" "tray" ];   # clock left, tray right
aegis.shell.layoutOverride.zones.dock.edge = "right";  # dock on the right edge
```

`~/.config/aegis/shell-layout.json` is generated as
`layout ⊕ layoutOverride`, so overrides survive upgrades of the shipped
defaults. `Super+I` / `Super+M` toggle the control center and process
drawer through the shell's IPC surface (`aegis-shell-zone-toggle`).
Prefer the classic Waybar stack? `aegis.shell.backend = "waybar";` —
the schema stays the single source of layout truth either way.

### 4.7 Anti-tracking & compartments

`aegis.privacy.*` (all on unless noted):

| Knob | What it does |
| --- | --- |
| `ephemeralMachineId` | fresh random `/etc/machine-id` every boot |
| `randomizeHostname` (opt-in, default off) | random per-boot hostname |
| `macRandomization` | per-network + scan-time MAC randomization |
| `dnsSinkhole` | dnscrypt-proxy NXDOMAINs a curated tracker/telemetry list (~60 domains: metrics, crash reporters, ad beacons) |
| `dnsEgressLock` | nftables drops all port 53/853 egress that isn't dnscrypt-proxy — apps with hard-coded DNS fail closed |
| `metadataWatcher` | `mat2` auto-strips metadata from new files in `~/Downloads` and `~/Pictures/Screenshots`; Thunar gains *Strip Metadata* / *Inspect Metadata* actions |
| `auditTimer` | nightly `aegis-audit` at 03:17; notification when the privacy score drops |

`aegis-audit` (CLI + background scanner) scores the running system 0–100
across 12 checks — DNS leaks, dnscrypt health, VPN kill-switch,
listening sockets, unexpected established connections, 19 sysctl
hardening flags, world-readable `/home`, machine-id persistence, MAC
state, camera bind, coredumps, NTP. `--json` for machines, `--fix`
prints the exact remediation commands, `--quiet --threshold N` for
scripts (exit 1 below the bar).

**Compartments** (`aegis.compartments.*`):

- **OpenSnitch** application firewall (eBPF) prompts on new outbound
  connections; rules persist.
- **netns profiles** — `clearnet-direct`, `vpn-strict` (fwmark → wg0
  table, *fails closed* when the tunnel is down), `tor-anon` (DNS + TCP
  transparently redirected into Tor).
- **bwrap launchers**: `aegis-run-work` (masks `~/.ssh`, `~/.gnupg`,
  keyrings), `aegis-run-browsing` (persistent isolated profile home,
  read-only Downloads), `aegis-run-untrusted` / `aegis-run-tor`
  (disposable: fresh tmpfs home per run, destroyed on exit).
- `aegis-disp` is the generic disposable runner — `cage` gives the app a
  nested Wayland compositor (it never sees host windows, keystrokes, or
  the clipboard) and `bwrap` gives it a tmpfs home with no session bus:

  ```bash
  aegis-disp --net tor-anon -- librewolf
  aegis-disp --net vpn-strict --share-downloads -- some-tool
  ```

  `--audio` shares PipeWire (off by default — it grants the microphone).
  Live compartments carry an `AEGIS_COMPARTMENT=` marker so
  `aegisd opsec.state` and the control center can list them.

### 4.8 Performance & Windows apps

`aegis.performance.*`:

- **sched-ext**: `services.scx` with `scx_lavd` by default
  (`aegis.performance.scheduler = "scx_bpfland"` for the
  latency/throughput hybrid), plus **ananicy-cpp** with the CachyOS
  ruleset and **systemd-oomd** on system + user slices.
- **vm tuning**: `swappiness=180` (ZRAM-first), `page-cluster=0`,
  `vfs_cache_pressure=50`, `dirty_ratio=10` / `dirty_background_ratio=5`.
- **zero-bloat**: avahi, cups, ModemManager, TinySPARQL/localsearch
  indexers and plocate are off by default; journald capped at
  128 M system / 64 M runtime.

`aegis.compat.windowsApps = true` adds the sandboxed Windows runner —
Windows software gets a nested Gamescope compositor (no view of host
windows/clipboard/keystrokes) around a bwrap sandbox with a tmpfs home;
only the Wine prefix persists:

```bash
aegis-win -- setup.exe                        # wine-staging prefix
aegis-win --proton --prefix cyberpunk -- game.exe   # Proton-GE + DXVK/vkd3d
```

Prefixes live in `~/.local/share/aegis/wine/<name>`; DXVK/vkd3d-proton
DLLs are auto-installed on first run (best-effort). `.exe` files open
with `aegis-win` from Thunar by association; Bottles is included for
prefix management.

### 4.9 Liberation experience (0.3.0)

The `aegis-experience` package is a pure-stdlib argv/JSON backend beside
`aegisd`. It never interpolates user input into a shell command. Quickshell
calls it for five real services:

- **Media:** playerctl/MPRIS metadata and play/pause/previous/next controls.
  The panel polls only while visible.
- **Lyrics:** an explicit LRCLIB request when the track changes, with local
  XDG caching, plain/synced results, and active-line scrolling. No network
  match means an honest unavailable state, not generated lyrics.
- **Canvas:** files under `~/Pictures/Wallpapers`; images/GIFs use `awww`,
  local videos use silent looping `mpvpaper`. Image selection runs Matugen,
  atomically writes `~/.local/share/aegis/theme.json`, and hot-loads supported
  shell theme tokens. Wallpaper success is preserved if palette generation
  fails, with a visible warning.
- **Spotlight:** local actions plus `.desktop` applications from NixOS and
  XDG profile paths. Terminal applications open in Kitty. `web:...` or an
  unmatched query opens a labelled DuckDuckGo search; no local AI provider
  is claimed.
- **Generations:** exact `system-N-link` discovery, numeric re-entry, and
  `pkexec .../switch-to-configuration boot`. Rollback changes the next boot
  only and reports that reboot is required.

Firefox receives translucent chrome CSS, tracking/telemetry debloating, and
force-installed uBlock Origin (its initial extension download needs network).
LibreWolf remains the higher-hardening browser. Kitty opens Fish with
Starship; fastfetch, btop, cava, unimatrix, easyeffects, and `nvd` are also
installed. Set `aegis.experience.enable = false` to omit this layer or
`aegis.experience.videoWallpapers = false` to omit only mpvpaper.

Not represented as ready: native YouTube Music/Wallpaper Engine clients,
depth-mask segmentation, local-LLM answers, true infinite 2D wallpaper
coordinates, or a verified Zen Internet installation.

For a Windows-first external-SSD test with no partitioning, follow
[docs/EXTERNAL-SSD-TESTING.md](docs/EXTERNAL-SSD-TESTING.md).

---

## 5. Dual-boot install (Windows on drive 1, EleutheriaOS on drive 2)

> Golden rule: **EleutheriaOS gets its own physical drive.** The installer never
> writes to the Windows disk — not its ESP, not its bootloader, nothing.

1. Flash the ISO (§3) and boot it with Secure Boot **off**.
2. Verify the disk map: `lsblk -o NAME,SIZE,MODEL,FSTYPE`.
   Note which NVMe holds Windows (`*Microsoft*` / NTFS partitions).
3. Run the installer as root:

   ```bash
   sudo /aegis-scripts/install-dualboot.sh
   ```

   The script:
   - lists disks and every Windows trace it detected,
   - **refuses** any disk containing NTFS/Microsoft/EFI-system partitions,
   - requires the full device path + `ERASE-MY-DISK` typed twice,
   - creates `AEGIS_ESP` (1 GiB FAT32) + `AEGIS_LUKS` (LUKS2, argon2id),
   - builds the Btrfs subvolumes + the `@blank` impermanence snapshot,
   - copies this repo to `/mnt/etc/nixos` and runs `nixos-install`.
4. Set passwords via `nixos-enter`, then reboot into the firmware boot
   menu and pick **Linux Boot Manager** (the EleutheriaOS drive).
5. systemd-boot auto-lists **Windows Boot Manager** from the other drive's
   ESP. Your firmware's boot key (F12/F11/Esc) also still jumps straight
   into Windows — zero dependence on the Linux disk.
6. Enroll Secure Boot (Lanzaboote):

   ```bash
   sudo sbctl create-keys
   sudo sbctl enroll-keys --microsoft   # keep Windows bootable under SB
   sudo sbctl verify                    # EleutheriaOS UKIs must say "signed"
   ```

   Then re-enable Secure Boot in firmware. `--microsoft` keeps the
   Microsoft KEK/DB so the Windows bootloader still validates.

---

## 6. Ephemeral root (impermanence)

Flip one flag in `hosts/aegis-desktop/default.nix`:

```nix
aegis.storage.impermanence = true;
```

Then `/` is a tmpfs. On every boot the initrd deletes the `@` root
subvolume and re-snapshots the pristine `@blank` image; only these survive
(bind-mounted from `/persist`):

- `/etc/NetworkManager/system-connections` (Wi-Fi profiles)
- `/etc/nixos`, `/var/lib/{bluetooth,nixos,usbguard,sbctl}`, `/var/log`
- SSH host keys, machine-id, root's `.ssh`
- Per-user: `Documents Downloads Pictures ~/.ssh ~/.local/share/keyrings`

Anything else — dropped malware, stray dotfiles, journal spam — is gone at
reboot. Extend the whitelist in `modules/system/storage.nix`.

---

## 7. WireGuard VPN + kill-switch

1. Drop your tunnel config at `/persist/secrets/wg0.conf`
   (mode 600; it survives impermanence).
2. In `hosts/aegis-desktop/default.nix`:

   ```nix
   aegis.security.vpn = {
     enable = true;
     interface = "wg0";
     configFile = null;          # default: /persist/secrets/wg0.conf
     allowLAN = true;            # printers/NAS still reachable
   };
   ```

3. Rebuild. The `inet aegis-killswitch` table now owns OUTPUT with policy
   `drop`: traffic may only exit via `wg0`, loopback, LAN ranges, DHCP, or
   the tunnel endpoint port. If the tunnel dies, **everything** — DNS
   included — fails closed. The Waybar pill turns red `󰒃 KILLED`.

Tor instead of VPN? Set `aegis.security.torWorkspace = true` and launch
anything inside Tor with `tor-workspace librewolf`.

---

## 8. USBGuard workflow

Devices present at boot are allowed; everything new is blocked.

```bash
sudo aegis-usbguard-rulegen          # interactive trust wizard
sudo aegis-usbguard-rulegen --list   # show current rules
sudo aegis-usbguard-rulegen --all    # allow everything currently attached
```

Lock the screen (`Super+L`) and USBGuard switches to `InsertedDevicePolicy
= block`; unlock and it returns to normal policy.

---

## 9. Customization cheat sheet

| Want | Where |
| --- | --- |
| Change accent color | `dotfiles/waybar/style.css`, `dotfiles/rofi/aegis-dark.rasi`, `dotfiles/kitty/kitty.conf`, `hyprland.conf` `col.active_border` |
| Different wallpaper | drop a PNG at `~/.local/share/aegis/wallpaper.png` (hyprpaper + hyprlock read it) |
| Keybindings | `dotfiles/hypr/hyprland.conf` |
| Pinned dock apps | launch flags in `modules/desktop/menubar-and-dock.nix` (`nwg-dock.service`) |
| Kconfig-hardened kernel | `aegis.security.hardenedKernel = true` (host file; long compile) |
| Strictness level | `aegis.security.profile = "balanced" \| "strict" \| "paranoid"` |
| GPU | `aegis.gpu.driver = "amd" \| "nvidia" \| "intel" \| "virtio"` |
| Move a bar/dock/widget | `aegis.shell.layoutOverride.zones.<zone>` (host file, §4.6) |
| Shell backend | `aegis.shell.backend = "quickshell" \| "waybar"` |
| Privacy knobs | `aegis.privacy.*` (§4.7) — e.g. `randomizeHostname = true` |
| CPU scheduler | `aegis.performance.scheduler = "scx_lavd" \| "scx_bpfland"` |
| Run a Windows .exe | `aegis-win [--proton] [--prefix NAME] -- app.exe` (§4.8) |

Rebuild: `sudo nixos-rebuild switch --flake /etc/nixos#aegis-desktop`
(or the shell alias `rebuild`).

---

## 10. Validation

`scripts/validate.sh` (run from the repo root, Linux or macOS):

- `bash -n` on every shell script (`scripts/`, `modules/`, `tools/`)
- JSON parse on `waybar/config.jsonc`, `shell-layout.json`, and any `.json`
- brace/paren/bracket + string-delimiter balance on every `.nix` **and**
  every `.qml` (Quickshell sources)
- TOML parse on `satty/config.toml` and every `pyproject.toml`
- `py_compile` gate on all daemon/tool Python (`services/`, `tools/`)
- XML parse on `Thunar/uca.xml`
- cross-check that every file referenced from Nix (`dotfiles/`,
  `scripts/`, `readFile ./…sh`) exists
- **unit tests**: `services/aegisd/tests` (33) + `tools/aegis-audit/tests`
  (23) + `tools/aegis-experience/tests` (30) — fixture-driven parsers,
  scoring, JSON-RPC dispatch, media/lyrics/wallpaper/Spotlight actions, and
  explicitly confirmed rollback; pure stdlib, run anywhere including Windows
- `scripts/check_options.py` — asserts **every NixOS option path used in
  the repo** (156 paths) against the official `nixos-26.05`
  `options.json` index (catches renames like `dnscrypt-proxy2` →
  `dnscrypt-proxy`; downloads the index on first run)
- `scripts/check_packages.py` — same for **every package attribute**
  (117 attrs) against the official `packages.json` (caught
  `rofi-wayland` merging into `rofi`, `pkgs.xfce.*` flattening, the
  `linux_hardened` removal, the 26.05 `wineWowPackages` →
  `wine64Packages` rename, and the `swww` → `awww` successor)
- `scripts/check_hm_options.py` — asserts **every Home Manager option
  path** (49 paths) against the release-26.05 option manual (HM keeps a
  separate index from NixOS; pages are cached as `scripts/hm_*.html`)

On a Nix machine, the deeper gates are:

```bash
nix flake check      # evaluates aegis-desktop + aegis-vm toplevels
nix build .#vm       # full build of the VM closure
```

**CI:** `.github/workflows/build.yml` runs all of it on every push —
`scripts/validate.py`, the three index checks, the `aegisd` +
`aegis-audit` + `aegis-experience` unit tests, then
`nix flake check --no-build`, a full
`.#vm` closure build, and (on `main`) a full ISO build uploaded as an
artifact. Push the repo to GitHub and evaluation is verified without a
local Nix install.

> **NVIDIA note:** the proprietary NVIDIA module builds against the stock
> kernel fine. If you enable `aegis.security.hardenedKernel` (custom kconfig
> kernel), the NVIDIA module compiles along with it — expect longer builds,
> and if the module ever fails against a new kernel, flip the flag off;
> every userspace mitigation and the full sysctl profile stays active.

> **Paranoid profile note:** `lockdown=confidentiality` disables
> hibernation by design (kernel memory can't be trusted after resume).
> EleutheriaOS doesn't hibernate anywhere in this repo, so this is free
> security.
