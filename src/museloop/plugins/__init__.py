"""Public API for the MUSELOOP plugin system."""

from museloop.plugins.base import MuseloopPlugin, hook
from museloop.plugins.events import (
    MuseloopEvent,
    PostCreateSessionEvent,
    PostCreateTerminalEvent,
    PostKillSessionEvent,
    PostKillTerminalEvent,
    PostSendMessageEvent,
)
from museloop.plugins.registry import PluginRegistry

__all__ = [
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
