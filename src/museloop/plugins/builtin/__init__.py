"""Built-in MUSELOOP plugins bundled with the package.

These plugins ship in-tree so a stock ``pip install museloop``
gets memory-context injection for Claude Code, Kiro CLI, and Codex CLI out of the box.
They are registered via the ``museloop.plugins`` entry point in the top-level
``pyproject.toml`` so discovery uses the same path as third-party plugins.
"""
