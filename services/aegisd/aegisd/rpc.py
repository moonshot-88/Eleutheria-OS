"""JSON-RPC 2.0 core for aegisd.

Framing: newline-delimited JSON (one message per line) — trivially
speakable from QML, bash (socat), and the aegisd CLI. Supports single
calls, batches, notifications, and the standard error codes.
"""

from __future__ import annotations

import inspect
import json

PARSE_ERROR = -32700
INVALID_REQUEST = -32600
METHOD_NOT_FOUND = -32601
INVALID_PARAMS = -32602
INTERNAL_ERROR = -32603
# Server-local errors (privileged command unavailable, etc.)
COMMAND_FAILED = -32000
PERMISSION_DENIED = -32001


class RpcError(Exception):
    """Raise inside a handler to return a structured JSON-RPC error."""

    def __init__(self, code: int, message: str, data=None) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.data = data


def error_obj(code: int, message: str, data=None) -> dict:
    err = {"code": code, "message": message}
    if data is not None:
        err["data"] = data
    return err


class Dispatcher:
    """Method registry + message handling.

    Handlers are registered with @dispatcher.method("domain.action") and
    may be sync or async:  def handler(params: dict, ctx: dict) -> result
    """

    def __init__(self) -> None:
        self._methods: dict = {}

    def method(self, name: str):
        def deco(fn):
            self._methods[name] = fn
            return fn

        return deco

    @property
    def method_names(self) -> list:
        return sorted(self._methods)

    async def handle_line(self, line: str, ctx: dict) -> list:
        """Handle one framed line; returns a list of response dicts
        (empty when every message was a notification)."""
        try:
            msg = json.loads(line)
        except json.JSONDecodeError as exc:
            return [self._err(None, PARSE_ERROR, f"parse error: {exc.msg}")]

        if isinstance(msg, list):
            if not msg:
                return [self._err(None, INVALID_REQUEST, "empty batch")]
            out = []
            for item in msg:
                resp = await self._handle_one(item, ctx)
                if resp is not None:
                    out.append(resp)
            return out
        resp = await self._handle_one(msg, ctx)
        return [] if resp is None else [resp]

    async def _handle_one(self, msg, ctx: dict):
        if not isinstance(msg, dict):
            return self._err(None, INVALID_REQUEST, "request must be an object")
        rpc_id = msg.get("id")
        is_notification = "id" not in msg

        if msg.get("jsonrpc") != "2.0" or not isinstance(msg.get("method"), str):
            if is_notification:
                return None
            return self._err(rpc_id, INVALID_REQUEST,
                             "missing jsonrpc=\"2.0\" or method")

        fn = self._methods.get(msg["method"])
        if fn is None:
            if is_notification:
                return None
            return self._err(rpc_id, METHOD_NOT_FOUND,
                             f"no such method: {msg['method']}")

        params = msg.get("params", {})
        if not isinstance(params, dict):
            return self._err(rpc_id, INVALID_PARAMS,
                             "params must be an object (named params only)")

        try:
            result = fn(params, ctx)
            if inspect.isawaitable(result):
                result = await result
        except RpcError as exc:
            if is_notification:
                return None
            return self._err(rpc_id, exc.code, exc.message, exc.data)
        except (TypeError, ValueError, KeyError) as exc:
            if is_notification:
                return None
            return self._err(rpc_id, INVALID_PARAMS, str(exc))
        except PermissionError as exc:
            if is_notification:
                return None
            return self._err(rpc_id, PERMISSION_DENIED, str(exc))
        except Exception as exc:  # noqa: BLE001 — never crash the daemon
            if is_notification:
                return None
            return self._err(rpc_id, INTERNAL_ERROR, f"{type(exc).__name__}: {exc}")

        if is_notification:
            return None
        return {"jsonrpc": "2.0", "id": rpc_id, "result": result}

    @staticmethod
    def _err(rpc_id, code: int, message: str, data=None) -> dict:
        return {"jsonrpc": "2.0", "id": rpc_id,
                "error": error_obj(code, message, data)}


def notification(method: str, params) -> str:
    """Serialize a server->client notification line (subscriptions)."""
    return json.dumps({"jsonrpc": "2.0", "method": method, "params": params},
                      separators=(",", ":"))
