#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# aegis-win — sandboxed Windows app runner.
#
#   gamescope   — nested compositor: the Windows app never sees the Linux
#                 windows, clipboard, or global keystrokes
#   bubblewrap  — tmpfs $HOME, no session bus/host IPC, random hostname,
#                 only the Wine prefix is persistent (and rw)
#   wine-staging | proton-ge — the actual Windows runtime
#   dxvk / vkd3d-proton      — DirectX translation, best-effort auto-install
#                              into the prefix on first run
#
# Usage:
#   aegis-win [--prefix NAME] [--proton] [--dry-run] -- <program.exe> [args...]
#
# Prefixes live in ~/.local/share/aegis/wine/<NAME> (default "default").
# ---------------------------------------------------------------------------
set -euo pipefail

prefix_name="default"
use_proton=0
dry_run=0

usage() { sed -n '2,22p' "$0"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --prefix) prefix_name="${2:?--prefix needs a name}"; shift 2 ;;
        --proton) use_proton=1; shift ;;
        --dry-run) dry_run=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; break ;;
        *) echo "aegis-win: unknown option $1" >&2; usage >&2; exit 2 ;;
    esac
done

[ $# -gt 0 ] || { echo "aegis-win: no .exe given (use -- <app.exe>)" >&2; exit 2; }

prefix_root="${AEGIS_WIN_PREFIX_ROOT:-$HOME/.local/share/aegis/wine}"
prefix="$prefix_root/$prefix_name"

# ---- inner mode: we are the gamescope child --------------------------------
if [ "${AEGIS_WIN_INNER:-0}" = "1" ]; then
    runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

    bwrap_args=(
        --unshare-pid --unshare-uts --unshare-ipc --unshare-cgroup
        --die-with-parent --new-session
        --hostname "win-$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
        --proc /proc
        --dev /dev
        --dev-bind /dev/dri /dev/dri
        --dev-bind /dev/snd /dev/snd
        --tmpfs /tmp
        --tmpfs /home
        --ro-bind /nix/store /nix/store
        --ro-bind /etc/resolv.conf /etc/resolv.conf
        --ro-bind /etc/fonts /etc/fonts
        --ro-bind /etc/ssl /etc/ssl
        --ro-bind /etc/localtime /etc/localtime
        --dir /tmp/.X11-unix
        --bind "$prefix" "$prefix"
        --setenv WINEPREFIX "$prefix"
        --setenv HOME "$prefix/home"
        --dir "$prefix/home"
        --setenv AEGIS_COMPARTMENT windows
        --setenv WINEDEBUG "-all"
        --setenv WINE_LARGE_ADDRESS_AWARE 1
        --chdir "$prefix/home"
    )

    # gamescope tells us exactly which nested sockets it created.
    if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -S "$runtime/$WAYLAND_DISPLAY" ]; then
        bwrap_args+=(--ro-bind "$runtime/$WAYLAND_DISPLAY" "$runtime/$WAYLAND_DISPLAY")
    fi
    if [ -n "${DISPLAY:-}" ]; then
        xsock="/tmp/.X11-unix/X${DISPLAY#:}"
        [ -S "$xsock" ] && bwrap_args+=(--ro-bind "$xsock" "$xsock")
    fi

    # Best-effort DXVK / VKD3D install into the fresh prefix.
    if [ ! -d "$prefix/drive_c/windows/system32" ]; then
        mkdir -p "$prefix/drive_c/windows/system32" "$prefix/drive_c/windows/syswow64"
        for layout in "@dxvk@/share/dxvk/x64" "@dxvk@/lib/wine/dxvk/x64"; do
            if [ -d "$layout" ]; then
                cp -n "$layout"/*.dll "$prefix/drive_c/windows/system32/" 2>/dev/null || true
            fi
        done
        for layout in "@dxvk@/share/dxvk/x32" "@dxvk@/lib/wine/dxvk/x32"; do
            if [ -d "$layout" ]; then
                cp -n "$layout"/*.dll "$prefix/drive_c/windows/syswow64/" 2>/dev/null || true
            fi
        done
        for layout in "@vkd3d@/share/vkd3d-proton/x64" "@vkd3d@/lib/wine/vkd3d-proton/x64"; do
            if [ -d "$layout" ]; then
                cp -n "$layout"/*.dll "$prefix/drive_c/windows/system32/" 2>/dev/null || true
            fi
        done
    fi

    if [ "${AEGIS_WIN_PROTON:-0}" = "1" ]; then
        bwrap_args+=(
            --setenv STEAM_COMPAT_DATA_PATH "$prefix"
            --setenv STEAM_COMPAT_CLIENT_INSTALL_PATH "$prefix/steam-client"
            --dir "$prefix/steam-client"
        )
        # GE-Proton's runner script sits at the top of the unpacked
        # steamcompattool tree (proton, files/, protonfixes/, ...).
        runner=(@proton@/proton run "$@")
    else
        runner=(wine64 "$@")
    fi

    if [ "${AEGIS_WIN_DRY:-0}" = "1" ]; then
        printf 'inner: %q ' bwrap "${bwrap_args[@]}" "${runner[@]}"
        printf '\n'
        exit 0
    fi

    exec bwrap "${bwrap_args[@]}" "${runner[@]}"
fi

# ---- outer mode: enter gamescope --------------------------------------------
mkdir -p "$prefix"

cmd=(
    env
    "AEGIS_WIN_INNER=1"
    "AEGIS_WIN_PROTON=$use_proton"
    "AEGIS_WIN_DRY=$dry_run"
    "WINEPREFIX=$prefix"
    gamescope
    -W "${AEGIS_WIN_WIDTH:-2560}"
    -H "${AEGIS_WIN_HEIGHT:-1440}"
    -r "${AEGIS_WIN_FPS:-60}"
    -f
    --
    "$0" "$@"
)

if [ "$dry_run" -eq 1 ]; then
    printf 'outer: %q ' "${cmd[@]}"
    printf '\n'
    # Still show the inner command line without starting a compositor:
    AEGIS_WIN_INNER=1 AEGIS_WIN_PROTON=$use_proton AEGIS_WIN_DRY=1 \
        WAYLAND_DISPLAY="" DISPLAY="" "$0" "$@"
    exit 0
fi

exec "${cmd[@]}"
