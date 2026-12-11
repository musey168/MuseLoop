"""Terminal backend abstraction layer.

This package provides the TerminalBackend ABC and concrete implementations
(TmuxBackend, HerdrBackend) that decouple MUSELOOP core services from any
specific terminal multiplexer.
"""

from museloop.backends.base import (
    TerminalBackend,
    TerminalBackendError,
    TerminalNotFoundError,
)
from museloop.backends.factory import BackendFactory, ConfigurationError

__all__ = [
    "BackendFactory",
    "ConfigurationError",
    "TerminalBackend",
    "TerminalBackendError",
    "TerminalNotFoundError",
]
