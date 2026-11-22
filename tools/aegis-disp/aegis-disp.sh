#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# aegis-disp — disposable RAM sandbox.
#
# One command launches an app inside:
#   cage     — nested Wayland compositor: the app never sees the host
#              compositor, its windows, its keystrokes, or its clipboard
#   bwrap    — tmpfs $HOME, random hostname, random machine-id, no session
#              bus, no host IPC, minimal /etc
#   netns    — optional egress profile (clearnet-direct | vpn-strict |
#              tor-anon) via aegis-netns-exec
# When the window closes, the session tmpfs is wiped. Nothing persists.
#
# Usage:
#   aegis-disp [OPTIONS] -- <command> [args...]
#   aegis-disp --net tor-anon -- librewolf
#
# Options:
#   --net PROFILE       clearnet-direct (default) | vpn-strict | tor-anon
#   --name NAME         compartment label for logs/ps (default: untrusted)
#   --share-downloads   bind ~/Downloads read-only inside the sandbox
#   --audio             share PipeWire (WARNING: grants microphone access)
#   --keep              keep the session dir after exit (debugging)
#   --dry-run           print the full command pipeline, execute nothing
#   -h, --help          this text
# ---------------------------------------------------------------------------
set -euo pipefail

profile="clearnet-direct"
name="untrusted"
share_downloads=0
share_audio=0
keep=0
dry_run=0

usage() { sed -n '2,33p' "$0"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --net) profile="${2:?--net needs a profile}"; shift 2 ;;
        --name) name="${2:?--name needs a value}"; shift 2 ;;
        --share-downloads) share_downloads=1; shift ;;
        --audio) share_audio=1; shift ;;
        --keep) keep=1; shift ;;
        --dry-run) dry_run=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; break ;;
        *) echo "aegis-disp: unknown option $1" >&2; usage >&2; exit 2 ;;
    esac
done

if [ $# -eq 0 ]; then
    echo "aegis-disp: no command given (use -- <command> [args...])" >&2
    exit 2
fi

case "$profile" in
    clearnet-direct|vpn-strict|tor-anon) ;;
    *) echo "aegis-disp: invalid --net profile '$profile'" >&2; exit 2 ;;
esac

# ---- session tmpfs ---------------------------------------------------------
runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
session="$(mktemp -d "$runtime/aegis-disp.XXXXXXXX")"
mkdir -p "$session/rt"

cleanup() {
    if [ "$keep" -eq 0 ]; then
        rm -rf "$session"
    else
        echo "aegis-disp: session kept at $session" >&2
    fi
}
trap cleanup EXIT

# ---- fresh identity ---------------------------------------------------------
machine_id="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
printf '%s\n' "$machine_id" > "$session/machine-id"
disp_hostname="disp-$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"

# ---- bwrap layer ------------------------------------------------------------
bwrap_args=(
    --unshare-user --unshare-pid --unshare-uts --unshare-ipc --unshare-cgroup
    --die-with-parent --new-session
    --hostname "$disp_hostname"
    --proc /proc
    --dev /dev
    --dev-bind /dev/dri /dev/dri
    --tmpfs /tmp
    --tmpfs /home
    --tmpfs /run
    --ro-bind /nix/store /nix/store
    --ro-bind /etc/resolv.conf /etc/resolv.conf
    --ro-bind /etc/fonts /etc/fonts
    --ro-bind /etc/ssl /etc/ssl
    --ro-bind /etc/localtime /etc/localtime
    --ro-bind "$session/machine-id" /etc/machine-id
    # The nested compositor's runtime dir is the ONLY IPC visible inside.
    --ro-bind "$session/rt" /run/aegis-rt
    --setenv XDG_RUNTIME_DIR /run/aegis-rt
    --setenv HOME /home/sandbox
    --setenv USER sandbox
    --setenv QT_QPA_PLATFORM wayland
    --setenv MOZ_ENABLE_WAYLAND 1
    --setenv AEGIS_COMPARTMENT "$name"
    --dir /home/sandbox
)

if [ "$share_downloads" -eq 1 ]; then
    bwrap_args+=(--ro-bind "$HOME/Downloads" /home/sandbox/Downloads)
fi

if [ "$share_audio" -eq 1 ]; then
    bwrap_args+=(--ro-bind "$runtime/pipewire-0" /run/aegis-rt/pipewire-0)
fi

bwrap_args+=(--chdir /home/sandbox)

inner=(bwrap "${bwrap_args[@]}" "$@")

# ---- netns layer ------------------------------------------------------------
if command -v aegis-netns-exec >/dev/null 2>&1; then
    inner=(aegis-netns-exec "$profile" "${inner[@]}")
else
    echo "aegis-disp: aegis-netns-exec not found; running on the host network namespace" >&2
fi

# ---- cage layer ---------------------------------------------------------------
full=(env "XDG_RUNTIME_DIR=$session/rt" cage -- "${inner[@]}")

echo "aegis-disp: compartment=$name net=$profile host=$disp_hostname" >&2

if [ "$dry_run" -eq 1 ]; then
    printf 'session: %s\nmachine-id: %s\n' "$session" "$machine_id"
    printf '%q ' "${full[@]}"
    printf '\n'
    exit 0
fi

exec "${full[@]}"
