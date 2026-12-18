"""OpSec state: firewall, VPN kill-switch, DNS encryption, MAC
randomization, active sandbox compartments.

Everything degrades gracefully: if a privileged probe (nft, wg) is not
reachable the corresponding section reports available=false with the
reason — widgets render an "unknown" state instead of crashing.
"""

from __future__ import annotations

import asyncio
import json
import os
import re

from .rpc import COMMAND_FAILED, RpcError

# The Nix store's sudo is deliberately not setuid; the NixOS wrapper is.
SUDO = "/run/wrappers/bin/sudo"

_PRIV_HINT = (
    "grant passwordless probes: security.sudo.extraRules for "
    "'nft -j list ruleset' and 'wg show all dump'"
)


async def _run(*argv: str, timeout: float = 4.0, check: bool = False):
    """Run a probe; returns (rc, stdout, stderr). Never raises for rc!=0
    unless check=True."""
    try:
        proc = await asyncio.create_subprocess_exec(
            *argv,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        out, err = await asyncio.wait_for(proc.communicate(), timeout=timeout)
    except FileNotFoundError as exc:
        if check:
            raise RpcError(COMMAND_FAILED, f"{argv[0]} not found") from exc
        return 127, "", str(exc)
    except asyncio.TimeoutError as exc:
        if check:
            raise RpcError(COMMAND_FAILED, f"{argv[0]} timed out") from exc
        return 124, "", str(exc)
    rc = proc.returncode or 0
    stdout, stderr = out.decode(errors="replace"), err.decode(errors="replace")
    if check and rc != 0:
        raise RpcError(COMMAND_FAILED, f"{argv[0]} exited {rc}",
                       {"stderr": stderr.strip()})
    return rc, stdout, stderr


# ----------------------------------------------------------------------
# Pure parsers (fixture-tested)
# ----------------------------------------------------------------------

def parse_wg_dump(text: str) -> list:
    """Parse `wg show all dump`: one line per interface, then peers.
    Interface line: name private public listen-port fwmark
    Peer line: name public psk endpoint allowed latest-handshake rx tx keepalive"""
    interfaces: dict = {}
    for line in text.splitlines():
        parts = line.split("\t")
        if len(parts) == 5:
            interfaces[parts[0]] = {
                "interface": parts[0],
                "listen_port": int(parts[3]),
                "peers": [],
                "rx_mb": 0.0,
                "tx_mb": 0.0,
                "latest_handshake": 0,
            }
        elif len(parts) >= 9 and parts[0] in interfaces:
            iface = interfaces[parts[0]]
            handshake = int(parts[5])
            iface["peers"].append(
                {
                    "endpoint": parts[3] if parts[3] != "(none)" else None,
                    "allowed_ips": parts[4].split(",") if parts[4] else [],
                    "latest_handshake": handshake,
                }
            )
            iface["latest_handshake"] = max(iface["latest_handshake"], handshake)
            iface["rx_mb"] = round(iface["rx_mb"] + int(parts[6]) / 1048576, 2)
            iface["tx_mb"] = round(iface["tx_mb"] + int(parts[7]) / 1048576, 2)
    return list(interfaces.values())


def parse_nft_ruleset(text: str) -> dict:
    """Summarize `nft -j list ruleset`: tables, chains, rule counts, and
    whether an AegisOS WireGuard kill-switch chain is present."""
    try:
        doc = json.loads(text)
    except json.JSONDecodeError as exc:
        raise ValueError(f"nft returned invalid JSON: {exc}") from exc
    tables, chains, rules = set(), 0, 0
    killswitch = False
    default_deny = False
    for entry in doc.get("nftables", []):
        if "table" in entry:
            tables.add(f'{entry["table"].get("family")}/{entry["table"].get("name")}')
        elif "chain" in entry:
            chains += 1
            chain = entry["chain"]
            if "killswitch" in str(chain.get("name", "")).lower():
                killswitch = True
            if chain.get("policy") == "drop":
                default_deny = True
        elif "rule" in entry:
            rules += 1
    return {
        "tables": sorted(tables),
        "chain_count": chains,
        "rule_count": rules,
        "killswitch_chain": killswitch,
        "has_default_drop": default_deny,
    }


def parse_proc_net_tcp(text: str) -> list:
    """Parse /proc/net/tcp(6): return listening sockets as
    [{"addr": "127.0.0.1", "port": 53}, ...]. State 0A == LISTEN."""
    listeners = []
    for line in text.splitlines()[1:]:
        parts = line.split()
        if len(parts) < 4 or parts[3] != "0A":
            continue
        local = parts[1]
        hex_addr, hex_port = local.rsplit(":", 1)
        port = int(hex_port, 16)
        addr = _decode_addr(hex_addr)
        listeners.append({"addr": addr, "port": port})
    return listeners


def _decode_addr(hex_addr: str) -> str:
    if len(hex_addr) == 8:  # IPv4, little-endian
        b = bytes.fromhex(hex_addr)
        return ".".join(str(x) for x in reversed(b))
    if len(hex_addr) == 32:  # IPv6 — compress to bare groups
        b = bytes.fromhex(hex_addr)
        groups = [f"{b[i]:02x}{b[i + 1]:02x}" for i in range(0, 16, 2)]
        return ":".join(groups)
    return hex_addr


def parse_resolv_conf(text: str) -> list:
    """nameserver entries from resolv.conf."""
    servers = []
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        if line.startswith("nameserver"):
            parts = line.split()
            if len(parts) >= 2:
                servers.append(parts[1])
    return servers


def assess_dns(listeners: list, nameservers: list,
               dnscrypt_running: bool) -> dict:
    """Combine probes into a DNS-encryption verdict."""
    loopbacks = {"127.0.0.1", "127.0.0.53", "::1",
                 "00000000000000000000000001000000"}
    dns_listeners = [l for l in listeners if l["port"] == 53]
    local_dns = any(
        l["addr"] in loopbacks or l["addr"].startswith("127.") for l in dns_listeners
    )
    upstreams_local = all(
        ns in loopbacks or ns.startswith("127.") for ns in nameservers
    ) if nameservers else False
    encrypted = dnscrypt_running and local_dns and upstreams_local
    leak = bool(nameservers) and not upstreams_local
    return {
        "dnscrypt_running": dnscrypt_running,
        "local_resolver_listening": local_dns,
        "nameservers": nameservers,
        "all_queries_local": upstreams_local,
        "encrypted": encrypted,
        "leak_suspected": leak,
    }


def detect_mac_randomized(addr: str, perm_addr: str | None) -> bool | None:
    """A randomized MAC has the locally-administered bit set (0x02 in the
    first octet). If the permanent address is known, inequality wins."""
    if perm_addr and addr.lower() != perm_addr.lower():
        return True
    try:
        first = int(addr.split(":")[0], 16)
    except (ValueError, IndexError):
        return None
    return bool(first & 0x02)


# ----------------------------------------------------------------------
# Live probes
# ----------------------------------------------------------------------

class OpsecProbe:
    """JSON-RPC method implementations for the opsec.* namespace."""

    def __init__(self, proc_root: str = "/proc",
                 compartments_file: str | None = None) -> None:
        self.proc_root = proc_root
        self.compartments_file = (
            compartments_file
            or "/etc/aegis/compartments.json"
        )

    async def firewall(self) -> dict:
        nft = os.environ.get("AEGIS_NFT", "nft")
        rc, out, err = await _run(
            SUDO, "-n", nft, "-j", "list", "ruleset"
        )
        if rc != 0:
            return {"available": False, "reason": err.strip() or _PRIV_HINT}
        summary = parse_nft_ruleset(out)
        summary["available"] = True
        return summary

    async def vpn(self) -> dict:
        wg = os.environ.get("AEGIS_WG", "wg")
        rc, out, err = await _run(SUDO, "-n", wg, "show", "all", "dump")
        if rc != 0:
            return {"available": False, "reason": err.strip() or _PRIV_HINT,
                    "interfaces": []}
        interfaces = parse_wg_dump(out)
        active = [
            i for i in interfaces
            if i["latest_handshake"] and i["latest_handshake"] > 0
        ]
        return {
            "available": True,
            "interfaces": interfaces,
            "active": bool(active),
            "active_names": [i["interface"] for i in active],
        }

    async def dns(self, proc_names: list | None = None) -> dict:
        listeners: list = []
        for fname in ("net/tcp", "net/tcp6"):
            try:
                with open(os.path.join(self.proc_root, fname),
                          "r", encoding="ascii") as fh:
                    listeners.extend(parse_proc_net_tcp(fh.read()))
            except OSError:
                continue
        try:
            with open("/etc/resolv.conf", "r", encoding="ascii") as fh:
                nameservers = parse_resolv_conf(fh.read())
        except OSError:
            nameservers = []
        running = bool(proc_names) and any(
            "dnscrypt" in n for n in (proc_names or [])
        )
        return assess_dns(listeners, nameservers, running)

    async def net_links(self) -> list:
        rc, out, _err = await _run("ip", "-j", "link", "show")
        if rc != 0:
            return []
        try:
            links = json.loads(out)
        except json.JSONDecodeError:
            return []
        result = []
        for link in links:
            name = link.get("ifname", "?")
            if name == "lo":
                continue
            perm = link.get("permaddr") or link.get("permanent_address")
            addr = link.get("address", "")
            result.append(
                {
                    "interface": name,
                    "type": link.get("link_type", link.get("linkinfo", {}).get(
                        "info_kind", "?")),
                    "mac": addr,
                    "mac_randomized": detect_mac_randomized(addr, perm),
                    "state": (link.get("operstate") or "?").lower(),
                }
            )
        return result

    def compartments(self) -> dict:
        """Declarative compartment registry + live bwrap instances."""
        declared = []
        try:
            with open(self.compartments_file, "r", encoding="utf-8") as fh:
                doc = json.load(fh)
            declared = doc.get("compartments", [])
        except (OSError, json.JSONDecodeError):
            pass
        running = []
        for pid in os.listdir(self.proc_root):
            if not pid.isdigit():
                continue
            try:
                with open(os.path.join(self.proc_root, pid, "comm"),
                          "r", encoding="ascii") as fh:
                    if fh.read().strip() != "bwrap":
                        continue
                # bwrap wrappers tag the sandbox via the AEGIS_COMPARTMENT
                # environment variable (visible to same-uid readers).
                with open(os.path.join(self.proc_root, pid, "environ"),
                          "rb") as fh:
                    environ = fh.read().decode(errors="replace")
                m = re.search(r"AEGIS_COMPARTMENT=([a-z0-9-]+)", environ)
                running.append(
                    {"pid": int(pid),
                     "compartment": m.group(1) if m else "unlabeled"}
                )
            except OSError:
                continue
        return {"declared": declared, "running": running}

    async def state(self, proc_names: list | None = None) -> dict:
        fw, vpn, dns, links = await asyncio.gather(
            self.firewall(), self.vpn(), self.dns(proc_names), self.net_links()
        )
        return {
            "firewall": fw,
            "vpn": vpn,
            "dns": dns,
            "links": links,
            "compartments": self.compartments(),
        }
