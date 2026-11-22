"""aegisd entry point.

  python -m aegisd serve                  run the daemon
  python -m aegisd call <method> [json]   one-shot client call
  python -m aegisd snapshot               pretty telemetry snapshot
  python -m aegisd methods                list JSON-RPC methods
  python -m aegisd --version
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import sys

from . import __version__
from .server import build_dispatcher, serve, socket_path


async def call(method: str, params: dict | None = None,
               timeout: float = 8.0) -> dict:
    """One-shot JSON-RPC client used by the CLI and shell scripts."""
    path = socket_path()
    reader, writer = await asyncio.wait_for(
        asyncio.open_unix_connection(path), timeout=timeout
    )
    request = {"jsonrpc": "2.0", "id": 1, "method": method,
               "params": params or {}}
    writer.write((json.dumps(request) + "\n").encode())
    await writer.drain()
    try:
        while True:
            line = await asyncio.wait_for(reader.readline(), timeout=timeout)
            if not line:
                raise RuntimeError("daemon closed the connection")
            msg = json.loads(line)
            if msg.get("id") == 1:
                return msg
            # subscription notification for another id — ignore
    finally:
        writer.close()


def main(argv: list | None = None) -> int:
    parser = argparse.ArgumentParser(prog="aegisd",
                                     description="AegisOS control daemon")
    parser.add_argument("--version", action="version",
                        version=f"aegisd {__version__}")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_serve = sub.add_parser("serve", help="run the daemon")
    p_serve.add_argument("--socket", default=None,
                         help="override the socket path")

    p_call = sub.add_parser("call", help="one-shot JSON-RPC call")
    p_call.add_argument("method")
    p_call.add_argument("params", nargs="?", default="{}",
                        help="JSON object of named params")
    p_call.add_argument("--raw", action="store_true",
                        help="print compact JSON")

    sub.add_parser("snapshot", help="pretty telemetry snapshot")
    sub.add_parser("methods", help="list JSON-RPC methods")

    args = parser.parse_args(argv)

    if args.cmd == "serve":
        try:
            asyncio.run(serve(args.socket))
        except KeyboardInterrupt:
            pass
        return 0

    if args.cmd == "methods":
        dp = build_dispatcher()
        for name in dp.method_names:
            print(name)
        return 0

    if args.cmd == "snapshot":
        response = asyncio.run(call("telemetry.snapshot"))
        return _print_response(response, raw=False)

    # call
    try:
        params = json.loads(args.params)
    except json.JSONDecodeError as exc:
        print(f"invalid params JSON: {exc}", file=sys.stderr)
        return 2
    if not isinstance(params, dict):
        print("params must be a JSON object", file=sys.stderr)
        return 2
    try:
        response = asyncio.run(call(args.method, params))
    except (OSError, RuntimeError, asyncio.TimeoutError) as exc:
        print(f"aegisd unreachable: {exc}", file=sys.stderr)
        print(f"(looked for {socket_path()}; is 'aegisd serve' running?)",
              file=sys.stderr)
        return 1
    return _print_response(response, raw=args.raw)


def _print_response(response: dict, raw: bool) -> int:
    if "error" in response:
        err = response["error"]
        print(f"RPC error {err['code']}: {err['message']}", file=sys.stderr)
        if "data" in err:
            print(json.dumps(err["data"], indent=2), file=sys.stderr)
        return 1
    result = response.get("result")
    if raw:
        print(json.dumps(result, separators=(",", ":")))
    else:
        print(json.dumps(result, indent=2, sort_keys=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
