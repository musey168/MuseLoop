"""Observable default-off runtime for ASGI tests that omit lifespan startup."""

from dataclasses import dataclass
from pathlib import Path
from test.fixtures.app_state import app_state_items
from typing import NoReturn

import pytest


@dataclass
class RecordAccessGuard:
    accesses: int = 0

    def __call__(self) -> NoReturn:
        self.accesses += 1
        raise RuntimeError("default-off test runtime accessed decision records")

    def check(self) -> None:
        assert self.accesses == 0, "default-off test runtime accessed decision records"


def isolated_runtime(root: Path):
    from museloop.decisions.engine import DecisionEngine
    from museloop.decisions.registry import DeciderRegistry
    from museloop.decisions.settings import DecisionSettings
    from museloop.decisions.shadow import ShadowRunner
    from museloop.decisions.store import DecisionStore

    guard = RecordAccessGuard()
    store = DecisionStore(guard, root / "decision-hash.key")
    runtime = DecisionEngine(
        DeciderRegistry({}), store, ShadowRunner(store), settings_loader=DecisionSettings
    )
    return runtime, guard


@pytest.fixture(autouse=True)
def default_decision_runtime(tmp_path, monkeypatch):
    from museloop.api.main import app

    runtime, guard = isolated_runtime(tmp_path)
    monkeypatch.setitem(app_state_items(app), "decision_engine", runtime)
    yield runtime
    guard.check()
