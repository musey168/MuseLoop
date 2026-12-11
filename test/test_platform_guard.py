"""The POSIX-only import guard in ``museloop/__init__.py``.

Not publishing a Windows wheel is NOT the same as refusing to install on Windows:
pip falls back to the sdist, which builds and installs fine, and metadata cannot
express an OS constraint. So the guard at import time is the only thing standing
between a Windows operator and ``ModuleNotFoundError: No module named 'fcntl'``.
"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "src" / "museloop" / "__init__.py"


class TestWindowsIsRefusedAtImport:
    """The guard must refuse Windows with a sentence, and stay inert elsewhere."""

    def _exec(self) -> None:
        exec(  # noqa: S102 - executing our own source under a patched platform is the test
            compile(SOURCE.read_text(encoding="utf-8"), str(SOURCE), "exec"),
            {"__name__": "museloop"},
        )

    def test_import_on_win32_raises_and_says_why(self, monkeypatch):
        monkeypatch.setattr(sys, "platform", "win32")
        with pytest.raises(ImportError) as excinfo:
            self._exec()
        message = str(excinfo.value)
        # The diagnosis, the cause, and the way forward — a bare "unsupported" would leave
        # the operator no better off than the ModuleNotFoundError it replaces.
        assert "does not support Windows" in message
        assert "fcntl" in message and "tmux" in message
        assert "WSL2" in message

    @pytest.mark.parametrize("platform", ["darwin", "linux"])
    def test_the_guard_is_inert_on_supported_platforms(self, monkeypatch, platform):
        """The negative control. A guard that fires everywhere would break every install."""
        monkeypatch.setattr(sys, "platform", platform)
        self._exec()
