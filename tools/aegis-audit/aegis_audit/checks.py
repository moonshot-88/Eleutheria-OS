"""The audit checks. Each returns a CheckResult:
(status, detail, fix). status: 'pass' | 'warn' | 'fail' | 'skip'.

`fix` is a concrete shell command the user can run (or --apply can
execute when marked safe=True in FIXABLE).
"""

from __future__ import annotations

import os

from .probe import (SystemProbe, is_loopback, is_private,
                    parse_resolv_conf)

PASS, WARN, FAIL, SKIP = "pass", "warn", "fail", "skip"

# sysctl -> expected value. A mismatch is a hardening regression.
EXPECTED_SYSCTLS = {
    "kernel.kptr_restrict": "2",
    "kernel.dmesg_restrict": "1",
    "kernel.yama.ptrace_scope": "1",
    "kernel.unprivileged_bpf_disabled": "1",
    "kernel.perf_event_paranoid": "3",
    "net.core.bpf_jit_harden": "2",
    "net.ipv4.conf.all.rp_filter": "1",
    "net.ipv4.tcp_syncookies": "1",
    "net.ipv4.conf.all.accept_redirects": "0",
    "net.ipv4.conf.default.accept_redirects": "0",
    "net.ipv4.conf.all.send_redirects": "0",
    "net.ipv6.conf.all.accept_redirects": "0",
    "net.ipv4.conf.all.log_martians": "1",
    "dev.tty.ldisc_autoload": "0",
    "fs.protected_hardlinks": "1",
    "fs.protected_symlinks": "1",
    "fs.protected_fifos": "2",
    "fs.protected_regular": "2",
    "fs.suid_dumpable": "0",
}


class CheckResult:
    __slots__ = ("id", "title", "severity", "status", "detail", "fix")

    def __init__(self, check_id, title, severity, status, detail, fix=None):
        self.id = check_id
        self.title = title
        self.severity = severity  # 'low' | 'medium' | 'high' | 'critical'
        self.status = status
        self.detail = detail
        self.fix = fix

    def as_dict(self) -> dict:
        return {
            "id": self.id, "title": self.title, "severity": self.severity,
            "status": self.status, "detail": self.detail, "fix": self.fix,
        }


# ----------------------------------------------------------------------
# Individual checks — each takes a SystemProbe and returns CheckResult.
# ----------------------------------------------------------------------

def check_listening_sockets(probe: SystemProbe) -> CheckResult:
    rows = [r for r in probe.tcp_sockets() if r["listening"]]
    exposed = [r for r in rows
               if not is_loopback(r["local_addr"])
               and r["local_addr"] not in ("0.0.0.0-any",)
               and not r["local_addr"].startswith("00000000000000000000000000")]
    wildcard = [r for r in exposed
                if r["local_addr"] in ("0.0.0.0", "::")
                or set(r["local_addr"]) <= {"0", ":"}]
    if wildcard:
        ports = sorted({r["local_port"] for r in wildcard})
        return CheckResult(
            "net.listen", "Listening sockets on all interfaces", "high",
            FAIL, f"ports bound to wildcard: {ports}",
            fix="sudo nft list ruleset | grep <port>; "
                "remove the service or bind it to 127.0.0.1",
        )
    lan = [r for r in rows
           if not is_loopback(r["local_addr"])
           and r["local_addr"] not in ("0.0.0.0", "::")
           and set(r["local_addr"]) > {"0", ":"}]
    if lan:
        ports = sorted({r["local_port"] for r in lan})
        return CheckResult(
            "net.listen", "Listening sockets beyond loopback", "medium",
            WARN, f"bound on specific non-loopback addrs, ports {ports}",
            fix="verify each service should be LAN-reachable",
        )
    return CheckResult("net.listen", "No exposed listening sockets",
                       "high", PASS, "all listeners are loopback-only")


def check_established_connections(probe: SystemProbe) -> CheckResult:
    rows = [r for r in probe.tcp_sockets()
            if r["established"] and not is_loopback(r["remote_addr"])]
    public = sorted({r["remote_addr"] for r in rows
                     if not is_private(r["remote_addr"])})
    if not public:
        return CheckResult("net.conns", "No public established connections",
                           "low", PASS, "no outbound sessions to public IPs")
    sample = public[:8]
    return CheckResult(
        "net.conns", "Established connections to public IPs", "low",
        WARN, f"{len(public)} public peers, e.g. {', '.join(sample)}",
        fix="aegis-audit conns -v ; opensnitch-ui to attribute per process",
    )


def check_dns_leak(probe: SystemProbe) -> CheckResult:
    text = probe.read_etc("resolv.conf")
    if text is None:
        return CheckResult("dns.leak", "DNS configuration", "high",
                           SKIP, "/etc/resolv.conf unreadable")
    servers = parse_resolv_conf(text)
    if not servers:
        return CheckResult("dns.leak", "DNS resolvers", "high",
                           WARN, "no nameservers configured")
    nonlocal_servers = [s for s in servers if not is_loopback(s)]
    if nonlocal_servers:
        return CheckResult(
            "dns.leak", "Plaintext upstream DNS", "critical", FAIL,
            f"resolv.conf points past localhost: {nonlocal_servers}",
            fix="sudo nixos-rebuild switch --flake /etc/nixos#aegis-desktop "
                "(restores dnscrypt-proxy)",
        )
    listeners = [r for r in probe.tcp_sockets()
                 if r["listening"] and r["local_port"] == 53]
    if listeners and not any(is_loopback(l["local_addr"]) for l in listeners):
        return CheckResult("dns.leak", "DNS resolver binding", "high", FAIL,
                           "port 53 listens on a non-loopback address",
                           fix="restrict the resolver to 127.0.0.1")
    return CheckResult("dns.leak", "DNS routed via local encrypted proxy",
                       "critical", PASS,
                       f"nameservers {servers} are loopback")


def check_dnscrypt(probe: SystemProbe) -> CheckResult:
    names = probe.proc_names()
    if not names:
        return CheckResult("dns.dnscrypt", "dnscrypt-proxy process", "high",
                           SKIP, "process table unreadable")
    if any("dnscrypt" in n for n in names):
        return CheckResult("dns.dnscrypt", "dnscrypt-proxy running", "high",
                           PASS, "dnscrypt-proxy is live")
    return CheckResult("dns.dnscrypt", "dnscrypt-proxy missing", "high",
                       FAIL, "no dnscrypt-proxy process found",
                       fix="sudo systemctl start dnscrypt-proxy")


def check_sysctls(probe: SystemProbe) -> CheckResult:
    missing, mismatched = [], []
    for key, expected in EXPECTED_SYSCTLS.items():
        value = probe.sysctl(key)
        if value is None:
            missing.append(key)
        elif value != expected:
            mismatched.append(f"{key}={value} (want {expected})")
    if mismatched:
        return CheckResult(
            "sysctl.hardening", "Kernel hardening sysctls", "high", FAIL,
            f"{len(mismatched)} deviate: {', '.join(mismatched[:5])}",
            fix="sudo nixos-rebuild switch --flake /etc/nixos#aegis-desktop",
        )
    if missing:
        return CheckResult("sysctl.hardening", "Kernel hardening sysctls",
                           "medium", WARN,
                           f"{len(missing)} keys unreadable (kernel too old?)",
                           fix=None)
    return CheckResult("sysctl.hardening", "Kernel hardening sysctls",
                       "high", PASS,
                       f"all {len(EXPECTED_SYSCTLS)} flags at hardened values")


def check_home_permissions(probe: SystemProbe) -> CheckResult:
    findings = probe.world_exposed_files()
    if not findings:
        return CheckResult("home.perms", "World-readable files in /home",
                           "medium", PASS, "nothing world-readable found")
    world_writable = [f for f in findings if f["issue"] == "world-writable"]
    status = FAIL if world_writable else WARN
    sev = "high" if world_writable else "medium"
    sample = ", ".join(os.path.basename(f["path"]) for f in findings[:5])
    return CheckResult(
        "home.perms", "Exposed files in /home", sev, status,
        f"{len(findings)} findings ({len(world_writable)} writable): {sample}",
        fix=f"chmod o-rwx {' '.join(f['path'] for f in findings[:5])}"
            if len(findings) <= 5 else "chmod -R o-rwx ~/<dir>",
    )


def check_machine_id(probe: SystemProbe) -> CheckResult:
    uptime = probe.uptime_seconds()
    mid_path = os.path.join(probe.etc_root, "machine-id")
    content = probe.read_etc("machine-id")
    if content is None:
        return CheckResult("id.machine", "Machine identifier", "medium",
                           SKIP, "/etc/machine-id missing")
    age = probe.file_mtime_age_s(mid_path)
    if uptime is not None and age is not None and age > uptime + 300:
        return CheckResult(
            "id.machine", "Persistent machine-id", "medium", FAIL,
            f"machine-id predates this boot by {int(age - uptime)}s — "
            "it survives reboots and tracks the install",
            fix="enable aegis.privacy.ephemeralMachineId and rebuild",
        )
    dbus_mid = probe.read_etc("..", "var/lib/dbus/machine-id")
    _ = dbus_mid  # informational only
    return CheckResult("id.machine", "Ephemeral machine-id", "medium",
                       PASS, "machine-id regenerated this boot")


def check_mac_randomization(probe: SystemProbe) -> CheckResult:
    links = [l for l in probe.net_links()
             if l["interface"].startswith(("wl", "ww"))]
    if not links:
        return CheckResult("id.mac", "Wi-Fi MAC randomization", "medium",
                           SKIP, "no wireless interfaces present")
    stable = [l["interface"] for l in links if not l["mac_randomized"]]
    if stable:
        return CheckResult(
            "id.mac", "Factory Wi-Fi MAC in use", "medium", FAIL,
            f"interfaces with burned-in MAC: {stable}",
            fix="nmcli connection modify <ssid> wifi.cloned-mac-address random",
        )
    return CheckResult("id.mac", "Wi-Fi MAC randomized", "medium", PASS,
                       f"{len(links)} wireless iface(s) use random MACs")


def check_camera_mic(probe: SystemProbe) -> CheckResult:
    uvc = probe.module_loaded("uvcvideo")
    if uvc is None:
        return CheckResult("hw.camera", "Webcam driver state", "low",
                           SKIP, "module table unreadable")
    if uvc:
        return CheckResult(
            "hw.camera", "Webcam driver bound", "low", WARN,
            "uvcvideo is loaded — camera is usable right now",
            fix="python3 -m aegisd call killswitch.set "
                "'{\"target\":\"webcam\",\"enable\":false}'",
        )
    return CheckResult("hw.camera", "Webcam driver detached", "low", PASS,
                       "uvcvideo not loaded")


def check_vpn_killswitch(probe: SystemProbe) -> CheckResult:
    text = probe.read_etc("nftables.conf") or ""
    if not text:
        return CheckResult("vpn.killswitch", "VPN kill-switch", "high",
                           SKIP, "/etc/nftables.conf unreadable")
    if "killswitch" in text.lower():
        return CheckResult("vpn.killswitch", "VPN kill-switch rules", "high",
                           PASS, "killswitch chain present in ruleset")
    return CheckResult("vpn.killswitch", "VPN kill-switch absent", "high",
                       WARN, "no killswitch chain in /etc/nftables.conf",
                       fix="enable aegis.network.vpn.killSwitch and rebuild")


def check_coredump(probe: SystemProbe) -> CheckResult:
    pattern = probe.sysctl("kernel.core_pattern")
    suid = probe.sysctl("fs.suid_dumpable")
    if pattern is None:
        return CheckResult("kernel.coredump", "Coredump capture", "low",
                           SKIP, "core_pattern unreadable")
    if pattern.startswith("|"):
        return CheckResult(
            "kernel.coredump", "Coredumps piped to a handler", "low", WARN,
            f"core_pattern={pattern!r} (handler can read process memory)",
            fix="systemctl mask systemd-coredump.socket",
        )
    if suid == "0":
        return CheckResult("kernel.coredump", "Coredumps constrained",
                           "low", PASS,
                           f"core_pattern={pattern!r}, suid_dumpable=0")
    return CheckResult("kernel.coredump", "Coredump settings", "low",
                       WARN, f"core_pattern={pattern!r}")


def check_ntp_leak(probe: SystemProbe) -> CheckResult:
    text = probe.read_etc("systemd", "timesyncd.conf") or ""
    ntp = [l for l in text.splitlines() if l.strip().startswith("NTP=")]
    if not ntp:
        return CheckResult("net.ntp", "Time sync source", "low", SKIP,
                           "timesyncd config unreadable")
    servers = ntp[0].split("=", 1)[1].split()
    public = [s for s in servers if not is_private(s)]
    if public:
        return CheckResult("net.ntp", "NTP reveals network presence",
                           "low", WARN,
                           f"time sync talks to {public} — reveals you exist",
                           fix="route timesyncd over Tor or accept the leak")
    return CheckResult("net.ntp", "Time sync", "low", PASS,
                       "NTP targets are private/local")


# Ordered registry: (function, applies_when)
ALL_CHECKS = [
    check_dns_leak,
    check_dnscrypt,
    check_vpn_killswitch,
    check_listening_sockets,
    check_established_connections,
    check_sysctls,
    check_home_permissions,
    check_machine_id,
    check_mac_randomization,
    check_camera_mic,
    check_coredump,
    check_ntp_leak,
]
