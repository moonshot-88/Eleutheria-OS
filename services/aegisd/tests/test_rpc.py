"""JSON-RPC dispatcher tests — protocol conformance without sockets."""

import asyncio
import json
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from aegisd.rpc import (  # noqa: E402
    INTERNAL_ERROR, INVALID_PARAMS, INVALID_REQUEST, METHOD_NOT_FOUND,
    PARSE_ERROR, Dispatcher, RpcError,
)


def make_dp() -> Dispatcher:
    dp = Dispatcher()

    @dp.method("math.add")
    def _add(params, _ctx):
        return params["a"] + params["b"]

    @dp.method("math.boom")
    def _boom(_params, _ctx):
        raise RpcError(-32000, "controlled failure", {"detail": 42})

    @dp.method("math.crash")
    def _crash(_params, _ctx):
        raise RuntimeError("uncontrolled")

    @dp.method("math.slow")
    async def _slow(params, _ctx):
        await asyncio.sleep(0)
        return params["x"] * 2

    return dp


def run(coro):
    return asyncio.run(coro)


class TestDispatch(unittest.TestCase):
    def setUp(self):
        self.dp = make_dp()

    def call(self, payload):
        line = payload if isinstance(payload, str) else json.dumps(payload)
        return run(self.dp.handle_line(line, {}))

    def test_simple_call(self):
        out = self.call({"jsonrpc": "2.0", "id": 1, "method": "math.add",
                         "params": {"a": 2, "b": 3}})
        self.assertEqual(out, [{"jsonrpc": "2.0", "id": 1, "result": 5}])

    def test_async_handler(self):
        out = self.call({"jsonrpc": "2.0", "id": 7, "method": "math.slow",
                         "params": {"x": 21}})
        self.assertEqual(out[0]["result"], 42)

    def test_method_not_found(self):
        out = self.call({"jsonrpc": "2.0", "id": 1, "method": "nope.nope"})
        self.assertEqual(out[0]["error"]["code"], METHOD_NOT_FOUND)

    def test_parse_error(self):
        out = self.call("{not json")
        self.assertEqual(out[0]["error"]["code"], PARSE_ERROR)
        self.assertIsNone(out[0]["id"])

    def test_invalid_request_shape(self):
        out = self.call({"id": 1, "method": "math.add"})  # no jsonrpc field
        self.assertEqual(out[0]["error"]["code"], INVALID_REQUEST)

    def test_positional_params_rejected(self):
        out = self.call({"jsonrpc": "2.0", "id": 1, "method": "math.add",
                         "params": [1, 2]})
        self.assertEqual(out[0]["error"]["code"], INVALID_PARAMS)

    def test_missing_param_key(self):
        out = self.call({"jsonrpc": "2.0", "id": 1, "method": "math.add",
                         "params": {"a": 1}})
        self.assertEqual(out[0]["error"]["code"], INVALID_PARAMS)

    def test_rpc_error_passthrough(self):
        out = self.call({"jsonrpc": "2.0", "id": 1, "method": "math.boom"})
        err = out[0]["error"]
        self.assertEqual(err["code"], -32000)
        self.assertEqual(err["data"], {"detail": 42})

    def test_unexpected_exception_becomes_internal(self):
        out = self.call({"jsonrpc": "2.0", "id": 1, "method": "math.crash"})
        self.assertEqual(out[0]["error"]["code"], INTERNAL_ERROR)

    def test_notification_yields_no_response(self):
        out = self.call({"jsonrpc": "2.0", "method": "math.add",
                         "params": {"a": 1, "b": 1}})
        self.assertEqual(out, [])

    def test_notification_error_swallowed(self):
        out = self.call({"jsonrpc": "2.0", "method": "nope.nope"})
        self.assertEqual(out, [])

    def test_batch(self):
        out = self.call([
            {"jsonrpc": "2.0", "id": 1, "method": "math.add",
             "params": {"a": 1, "b": 1}},
            {"jsonrpc": "2.0", "id": 2, "method": "math.slow",
             "params": {"x": 5}},
            {"jsonrpc": "2.0", "method": "math.add",
             "params": {"a": 9, "b": 9}},  # notification inside batch
        ])
        self.assertEqual(len(out), 2)
        self.assertEqual({r["id"] for r in out}, {1, 2})

    def test_empty_batch_invalid(self):
        out = self.call([])
        self.assertEqual(out[0]["error"]["code"], INVALID_REQUEST)

    def test_method_registry(self):
        self.assertEqual(
            self.dp.method_names,
            ["math.add", "math.boom", "math.crash", "math.slow"],
        )


if __name__ == "__main__":
    unittest.main()
