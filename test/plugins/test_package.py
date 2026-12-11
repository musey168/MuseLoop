"""Smoke tests for the public MUSELOOP plugin package API."""

from museloop.plugins import (
    MuseloopEvent,
    MuseloopPlugin,
    PluginRegistry,
    PostCreateSessionEvent,
    PostCreateTerminalEvent,
    PostKillSessionEvent,
    PostKillTerminalEvent,
    PostSendMessageEvent,
    __all__,
    hook,
)
from museloop.plugins.base import MuseloopPlugin as BaseMuseloopPlugin
from museloop.plugins.base import hook as base_hook
from museloop.plugins.events import MuseloopEvent as BaseMuseloopEvent
from museloop.plugins.events import (
    PostCreateSessionEvent as BasePostCreateSessionEvent,
)
from museloop.plugins.events import (
    PostCreateTerminalEvent as BasePostCreateTerminalEvent,
)
from museloop.plugins.events import PostKillSessionEvent as BasePostKillSessionEvent
from museloop.plugins.events import PostKillTerminalEvent as BasePostKillTerminalEvent
from museloop.plugins.events import PostSendMessageEvent as BasePostSendMessageEvent
from museloop.plugins.registry import PluginRegistry as BasePluginRegistry


class TestPluginPackageAPI:
    """Tests for the plugin package's public exports."""

    def test_public_imports_resolve_to_expected_symbols(self) -> None:
        """Importing from the package should resolve to the concrete implementation objects."""

        assert MuseloopPlugin is BaseMuseloopPlugin
        assert hook is base_hook
        assert MuseloopEvent is BaseMuseloopEvent
        assert PostSendMessageEvent is BasePostSendMessageEvent
        assert PostCreateSessionEvent is BasePostCreateSessionEvent
        assert PostKillSessionEvent is BasePostKillSessionEvent
        assert PostCreateTerminalEvent is BasePostCreateTerminalEvent
        assert PostKillTerminalEvent is BasePostKillTerminalEvent
        assert PluginRegistry is BasePluginRegistry

    def test___all___contains_exactly_the_phase_two_public_api(self) -> None:
        """The package __all__ should expose exactly the documented public symbols."""

        assert __all__ == [
            "MuseloopPlugin",
            "hook",
            "MuseloopEvent",
            "PostSendMessageEvent",
            "PostCreateSessionEvent",
            "PostKillSessionEvent",
            "PostCreateTerminalEvent",
            "PostKillTerminalEvent",
            "PluginRegistry",
        ]
