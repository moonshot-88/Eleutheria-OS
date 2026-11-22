"""aegis-audit — AegisOS privacy leak auditor.

Standalone (no aegisd dependency) so it can run in the live ISO, in a
rescue shell, or as a nightly background scanner. Every check reads
through an injectable SystemProbe, which makes the whole suite
fixture-testable off-Linux.
"""

__version__ = "0.2.0"
