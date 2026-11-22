"""SystemProbe: every check reads the system through this object.

Default roots are the real /proc, /sys, /etc, /home. Tests point the
probe at a fabricated tree, so check logic runs identically on any OS.
"""

from __future__ import annotations

import os
import re
import stat as stat_mod


def decode_proc_addr(hex_addr: str) -> str:
    """/proc/net/tcp hex address -> dotted/expanded string."""
    if len(hex_addr) == 8:  # IPv4 little-endian
        b = bytes.fromhex(hex_addr)
        return ".".join(str(x) for x in reversed(b))
    if len(hex_addr) == 32:
        b = bytes.fromhex(hex_addr)
        return ":".join(f"{b[i]:02x}{b[i + 1]:02x}" for i in range(0, 16, 2))
    return hex_addr


def parse_proc_net_tcp(text: str) -> list:
    """All rows from /proc/net/tcp|tcp6 as dicts."""
    rows = []
    for line in text.splitlines()[1:]:
        parts = line.split()
        if len(parts) < 4:
            continue
        local_addr, local_port = parts[1].rsplit(":", 1)
        rem_addr, rem_port = parts[2].rsplit(":", 1)
        rows.append(
            {
                "local_addr": decode_proc_addr(local_addr),
                "local_port": int(local_port, 16),
                "remote_addr": decode_proc_addr(rem_addr),
                "remote_port": int(rem_port, 16),
                "state": parts[3],
                "listening": parts[3] == "0A",
                "established": parts[3] == "01",
            }
        )
    return rows


def parse_resolv_conf(text: str) -> list:
    servers = []
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        if line.startswith("nameserver"):
            parts = line.split()
            if len(parts) >= 2:
                servers.append(parts[1])
    return servers


def is_loopback(addr: str) -> bool:
    return addr.startswith("127.") or addr in (
        "::1", "00000000000000000000000001000000",
    )


def is_private(addr: str) -> bool:
    """RFC1918 + link-local + CGNAT — 'expected' LAN peers."""
    return (
        addr.startswith(("10.", "192.168.", "169.254.", "100.64."))
        or re.match(r"^172\.(1[6-9]|2\d|3[01])\.", addr) is not None
        or addr.startswith(("fe80:", "fc", "fd"))
    )


def is_locally_administered(mac: str) -> bool:
    try:
        return bool(int(mac.split(":")[0], 16) & 0x02)
    except (ValueError, IndexError):
        return False


def classify_mode(mode: int) -> str | None:
    """Decide the exposure class of a regular file's st_mode.
    Pure function — unit-tested with raw POSIX mode ints (Windows
    synthesizes mode bits, so the walk itself isn't portable to test)."""
    if mode & stat_mod.S_IWOTH:
        return "world-writable"
    if mode & stat_mod.S_IROTH:
        return "world-readable"
    return None


class SystemProbe:
    """Injectable filesystem view for all checks."""

    def __init__(self, proc_root="/proc", sys_root="/sys", etc_root="/etc",
                 home_root="/home") -> None:
        self.proc_root = proc_root
        self.sys_root = sys_root
        self.etc_root = etc_root
        self.home_root = home_root

    # -- raw reads (never raise) ----------------------------------------
    def read(self, root: str, *parts: str) -> str | None:
        try:
            with open(os.path.join(root, *parts), "r",
                      encoding="ascii", errors="replace") as fh:
                return fh.read()
        except OSError:
            return None

    def read_etc(self, *parts: str) -> str | None:
        return self.read(self.etc_root, *parts)

    def sysctl(self, name: str) -> str | None:
        """kernel.kptr_restrict -> /proc/sys/kernel/kptr_restrict value."""
        return (self.read(self.proc_root, "sys", *name.split(".")) or "").strip() or None

    # -- network ---------------------------------------------------------
    def tcp_sockets(self) -> list:
        rows = []
        for fname in ("net/tcp", "net/tcp6"):
            text = self.read(self.proc_root, fname)
            if text:
                rows.extend(parse_proc_net_tcp(text))
        return rows

    def net_links(self) -> list:
        """/sys/class/net entries with mac + operstate."""
        base = os.path.join(self.sys_root, "class", "net")
        links = []
        try:
            names = sorted(os.listdir(base))
        except OSError:
            return links
        for name in names:
            if name == "lo":
                continue
            addr = self.read(base, name, "address") or ""
            state = (self.read(base, name, "operstate") or "?").strip()
            links.append(
                {
                    "interface": name,
                    "mac": addr.strip(),
                    "mac_randomized": is_locally_administered(addr.strip()),
                    "state": state,
                }
            )
        return links

    # -- processes -------------------------------------------------------
    def proc_names(self) -> list:
        names = []
        try:
            entries = os.listdir(self.proc_root)
        except OSError:
            return names
        for pid in entries:
            if not pid.isdigit():
                continue
            comm = self.read(self.proc_root, pid, "comm")
            if comm:
                names.append(comm.strip())
        return names

    def module_loaded(self, name: str) -> bool | None:
        text = self.read(self.proc_root, "modules")
        if text is None:
            return None
        return any(line.split()[0] == name for line in text.splitlines())

    # -- filesystem scans -------------------------------------------------
    def world_exposed_files(self, max_findings: int = 50,
                            max_dirs: int = 20000) -> list:
        """World-readable/writable regular files under /home that are
        NOT inside a .ssh-style well-known exception list.

        Skips symlinked dirs. Returns at most max_findings entries.
        """
        findings = []
        dirs_seen = 0
        skip_dirs = {".cache", ".npm", ".cargo", ".rustup", "node_modules"}
        for dirpath, dirnames, filenames in os.walk(self.home_root):
            dirs_seen += 1
            if dirs_seen > max_dirs or len(findings) >= max_findings:
                break
            dirnames[:] = [
                d for d in dirnames
                if d not in skip_dirs
                and not os.path.islink(os.path.join(dirpath, d))
            ]
            for fname in filenames:
                path = os.path.join(dirpath, fname)
                try:
                    st = os.lstat(path)
                except OSError:
                    continue
                if not stat_mod.S_ISREG(st.st_mode):
                    continue
                issue = classify_mode(st.st_mode)
                if issue:
                    findings.append({"path": path, "issue": issue})
                if len(findings) >= max_findings:
                    break
        return findings

    def uptime_seconds(self) -> float | None:
        text = self.read(self.proc_root, "uptime")
        if not text:
            return None
        try:
            return float(text.split()[0])
        except (ValueError, IndexError):
            return None

    def file_mtime_age_s(self, path: str) -> float | None:
        """Seconds since path was last modified, relative to system boot
        when possible: age = boot_epoch + uptime - mtime."""
        try:
            mtime = os.path.getmtime(path)
        except OSError:
            return None
        import time
        return time.time() - mtime
