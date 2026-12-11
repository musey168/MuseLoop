"""Agent Plugins 1.0.0 support — the portable open specification.

This package implements museloop's **client side** of the `Agent Plugins 1.0.0
<https://agent-plugins.org/specification>`_ specification: a thin
resolve → validate → install → deliver pipeline over plugin directories that
carry a ``plugin.json`` manifest, an optional ``skills/`` tree, and (Increment 2)
an optional ``mcp.json``.

**This is not museloop's event-plugin system.** ``museloop.plugins``
(``PluginRegistry``, the ``museloop.plugins`` entry-point group) is a separate,
unrelated subsystem for reacting to museloop lifecycle events, and this package
neither imports nor modifies it. The two are deliberately siblings rather than
nested so ``from museloop.plugins import ...`` stays unambiguous
at every import site.

Public surface
--------------
Importing this module is cheap: it re-exports the data models and the total
validator only. The installer, resolver, store, and projection engine are
imported from their own modules by the CLI/API layers that need them, keeping
the terminal-launch hot path free of plugin-management imports.
"""

from museloop.agent_plugins.models import (
    Author,
    DiscoveredSkill,
    Finding,
    InstallOutcome,
    MappedServer,
    PluginManifest,
    PluginRecord,
    PluginSource,
    PluginValidationReport,
    Severity,
    UninstallOutcome,
)
from museloop.agent_plugins.validation import validate_plugin

__all__ = [
    "Author",
    "DiscoveredSkill",
    "Finding",
    "InstallOutcome",
    "MappedServer",
    "PluginManifest",
    "PluginRecord",
    "PluginSource",
    "PluginValidationReport",
    "Severity",
    "UninstallOutcome",
    "validate_plugin",
]
