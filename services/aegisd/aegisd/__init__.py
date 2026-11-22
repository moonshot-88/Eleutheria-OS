"""aegisd — AegisOS local control daemon.

Pure-stdlib asyncio JSON-RPC server on /run/user/$UID/aegisd.sock.
Sub-packages are import-light: telemetry/procs/audio/opsec/killswitch only
shell out at call time, so RSS stays well under the 15 MB budget.
"""

__version__ = "0.2.0"
PROTOCOL = "aegisd/1"
