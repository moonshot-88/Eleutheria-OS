"""aegisd server: asyncio Unix-socket JSON-RPC endpoint.

Socket: $AEGISD_SOCK, else $XDG_RUNTIME_DIR/aegisd.sock, else
/run/user/$UID/aegisd.sock. Permissions 0600 — the user's own widgets
and scripts are the only clients, other users are locked out.
"""

from __future__ import annotations

import asyncio
import json
import os
import signal
import time

from . import PROTOCOL, __version__
from .audio import AudioController
from .killswitch import KillSwitch
from .opsec import OpsecProbe
from .procs import ProcessSampler
from .rpc import Dispatcher, notification
from .telemetry import TelemetrySampler

BOOT_TIME = time.time()


def socket_path() -> str:
    explicit = os.environ.get("AEGISD_SOCK")
    if explicit:
        return explicit
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if runtime:
        return os.path.join(runtime, "aegisd.sock")
    return f"/run/user/{os.getuid()}/aegisd.sock"


def build_dispatcher() -> Dispatcher:
    """Wire every JSON-RPC method domain to its backend."""
    dp = Dispatcher()
    telemetry = TelemetrySampler()
    procs = ProcessSampler()
    audio = AudioController()
    opsec = OpsecProbe()
    switches = KillSwitch()
    started = time.monotonic()

    # -- system ---------------------------------------------------------
    @dp.method("system.ping")
    def _ping(_params, _ctx):
        return {
            "version": __version__,
            "protocol": PROTOCOL,
            "pid": os.getpid(),
            "uptime_s": round(time.monotonic() - started, 1),
            "host_boot_s": round(time.time() - BOOT_TIME, 1),
        }

    @dp.method("system.methods")
    def _methods(_params, _ctx):
        return dp.method_names

    # -- telemetry ------------------------------------------------------
    @dp.method("telemetry.snapshot")
    def _snapshot(_params, _ctx):
        return telemetry.snapshot()

    # -- processes ------------------------------------------------------
    @dp.method("procs.top")
    def _top(params, _ctx):
        return procs.top(
            sort=params.get("sort", "cpu"),
            limit=params.get("limit", 12),
        )

    @dp.method("procs.kill")
    def _kill(params, _ctx):
        return procs.kill(int(params["pid"]), int(params.get("signal", 15)))

    @dp.method("procs.renice")
    def _renice(params, _ctx):
        return procs.renice(int(params["pid"]), int(params["nice"]))

    # -- audio ----------------------------------------------------------
    @dp.method("audio.state")
    async def _audio_state(_params, _ctx):
        return await audio.state()

    @dp.method("audio.set_volume")
    async def _audio_vol(params, _ctx):
        return await audio.set_volume(
            params.get("device", "default"),
            params["percent"],
            kind=params.get("kind", "sink"),
        )

    @dp.method("audio.set_mute")
    async def _audio_mute(params, _ctx):
        return await audio.set_mute(
            params.get("device", "default"),
            bool(params["mute"]),
            kind=params.get("kind", "sink"),
        )

    @dp.method("audio.set_default")
    async def _audio_default(params, _ctx):
        return await audio.set_default(
            params["name"], kind=params.get("kind", "sink")
        )

    @dp.method("audio.move_stream")
    async def _audio_move(params, _ctx):
        return await audio.move_stream(
            int(params["stream"]), params["target"],
            kind=params.get("kind", "sink"),
        )

    # -- opsec ----------------------------------------------------------
    def _proc_names():
        try:
            return [p["name"] for p in procs.top(sort="rss", limit=400)]
        except Exception:  # noqa: BLE001 — probe must never fail the call
            return []

    @dp.method("opsec.state")
    async def _opsec_state(_params, _ctx):
        return await opsec.state(_proc_names())

    @dp.method("opsec.firewall")
    async def _opsec_fw(_params, _ctx):
        return await opsec.firewall()

    @dp.method("opsec.vpn")
    async def _opsec_vpn(_params, _ctx):
        return await opsec.vpn()

    @dp.method("opsec.dns")
    async def _opsec_dns(_params, _ctx):
        return await opsec.dns(_proc_names())

    # -- kill-switches ----------------------------------------------------
    @dp.method("killswitch.list")
    async def _ks_list(_params, _ctx):
        return await switches.list(audio)

    @dp.method("killswitch.set")
    async def _ks_set(params, _ctx):
        return await switches.set(
            params["target"], bool(params["enable"]), audio
        )

    # -- subscriptions ----------------------------------------------------
    @dp.method("telemetry.subscribe")
    def _subscribe(params, ctx):
        interval_ms = int(params.get("interval_ms", 2000))
        interval_ms = max(250, min(interval_ms, 60000))
        queue: asyncio.Queue = ctx["subscribe"]("telemetry")
        ctx["spawn"](_telemetry_feed(queue, telemetry, interval_ms))
        return {"subscribed": "telemetry", "interval_ms": interval_ms}

    async def _telemetry_feed(queue, sampler, interval_ms):
        try:
            while True:
                await asyncio.sleep(interval_ms / 1000)
                queue.put_nowait(sampler.snapshot())
        except asyncio.CancelledError:
            pass

    return dp


class ClientSession:
    """One connected client: reads framed requests, writes responses and
    any subscribed notification streams."""

    def __init__(self, dispatcher: Dispatcher,
                 reader: asyncio.StreamReader,
                 writer: asyncio.StreamWriter) -> None:
        self.dp = dispatcher
        self.reader = reader
        self.writer = writer
        self.queues: dict[str, asyncio.Queue] = {}
        self.tasks: list[asyncio.Task] = []

    def _subscribe(self, topic: str) -> asyncio.Queue:
        queue: asyncio.Queue = asyncio.Queue(maxsize=64)
        self.queues[topic] = queue
        return queue

    def _spawn(self, coro) -> None:
        self.tasks.append(asyncio.ensure_future(coro))

    async def run(self) -> None:
        pumper = asyncio.ensure_future(self._pump_notifications())
        try:
            while True:
                line = await self.reader.readline()
                if not line:
                    break
                line = line.strip()
                if not line:
                    continue
                ctx = {"subscribe": self._subscribe, "spawn": self._spawn}
                for response in await self.dp.handle_line(
                    line.decode(errors="replace"), ctx
                ):
                    self.writer.write(
                        (json.dumps(response, separators=(",", ":")) + "\n")
                        .encode()
                    )
                await self.writer.drain()
        except (ConnectionResetError, BrokenPipeError):
            pass
        finally:
            pumper.cancel()
            for task in self.tasks:
                task.cancel()
            self.writer.close()

    async def _pump_notifications(self) -> None:
        while True:
            await asyncio.sleep(0.05)
            for topic, queue in self.queues.items():
                while not queue.empty():
                    try:
                        payload = queue.get_nowait()
                    except asyncio.QueueEmpty:
                        break
                    self.writer.write(
                        (notification(topic, payload) + "\n").encode()
                    )
            await self.writer.drain()


async def serve(sock_path: str | None = None) -> None:
    """Run the daemon until SIGTERM/SIGINT."""
    path = sock_path or socket_path()
    if os.path.exists(path):
        os.unlink(path)

    dispatcher = build_dispatcher()

    async def on_client(reader, writer):
        await ClientSession(dispatcher, reader, writer).run()

    server = await asyncio.start_unix_server(on_client, path=path)
    os.chmod(path, 0o600)

    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGTERM, signal.SIGINT):
        try:
            loop.add_signal_handler(sig, stop.set)
        except NotImplementedError:  # non-Unix: plain KeyboardInterrupt
            pass

    async with server:
        await stop.wait()
    try:
        os.unlink(path)
    except OSError:
        pass
