"""aegis-audit CLI.

  aegis-audit                 human-readable audit + score
  aegis-audit --json          machine-readable report
  aegis-audit --fix           print remediation commands only
  aegis-audit --quiet         exit code only (0 = score >= threshold)
  aegis-audit --threshold 90  set the --quiet pass bar (default 80)
  aegis-audit conns           verbose live-connection view
"""

from __future__ import annotations

import argparse
import json
import sys

from . import __version__
from .checks import ALL_CHECKS, FAIL, WARN
from .probe import SystemProbe, is_loopback, is_private
from .report import as_json, render_text, score


def run_checks(probe: SystemProbe, only: set | None = None) -> list:
    results = []
    for fn in ALL_CHECKS:
        result = fn(probe)
        if only and result.id not in only:
            continue
        results.append(result)
    return results


def main(argv: list | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="aegis-audit", description="AegisOS privacy leak auditor")
    parser.add_argument("--version", action="version",
                        version=f"aegis-audit {__version__}")
    parser.add_argument("--json", action="store_true",
                        help="emit the report as JSON")
    parser.add_argument("--fix", action="store_true",
                        help="print remediation commands for failing checks")
    parser.add_argument("--quiet", action="store_true",
                        help="no output; exit 0 when score >= threshold")
    parser.add_argument("--threshold", type=int, default=80,
                        help="passing score for --quiet (default 80)")
    parser.add_argument("--no-color", action="store_true")
    parser.add_argument("--verbose", "-v", action="store_true",
                        help="show details for passing checks too")
    parser.add_argument("--only", default=None,
                        help="comma-separated check ids to run")
    sub = parser.add_subparsers(dest="cmd")
    sub.add_parser("conns", help="verbose live-connection view")

    args = parser.parse_args(argv)
    probe = SystemProbe()

    if args.cmd == "conns":
        return _conns(probe)

    only = set(args.only.split(",")) if args.only else None
    results = run_checks(probe, only)
    summary = score(results)

    if args.quiet:
        return 0 if summary["score"] >= args.threshold else 1

    if args.fix:
        fixes = [r for r in results if r.status in (WARN, FAIL) and r.fix]
        if not fixes:
            print("# nothing to fix — audit is clean")
            return 0
        for r in fixes:
            print(f"# [{r.status}] {r.title}")
            print(r.fix)
        return 0 if all(r.status != FAIL for r in results) else 1

    if args.json:
        print(json.dumps(as_json(results, summary), indent=2))
    else:
        print(render_text(results, summary, color=not args.no_color,
                          verbose=args.verbose))
    return 1 if any(r.status == FAIL for r in results) else 0


def _conns(probe: SystemProbe) -> int:
    rows = [r for r in probe.tcp_sockets() if r["established"]]
    if not rows:
        print("no established TCP connections")
        return 0
    print(f"{'LOCAL':<24} {'REMOTE':<24} KIND")
    for r in rows:
        remote = f"{r['remote_addr']}:{r['remote_port']}"
        if is_loopback(r["remote_addr"]):
            kind = "loopback"
        elif is_private(r["remote_addr"]):
            kind = "lan"
        else:
            kind = "PUBLIC"
        print(f"{r['local_addr']}:{r['local_port']:<18} {remote:<24} {kind}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
