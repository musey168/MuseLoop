"""Session identity regressions using real SQLite persistence and selection."""

from datetime import datetime
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock

import pytest
from sqlalchemy import create_engine
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import sessionmaker

from museloop.backends import registry
from museloop.backends.base import TerminalCleanupOutcome, TerminalCleanupResult
from museloop.clients import database as db
from museloop.models.agent_profile import AgentProfile
from museloop.models.flow import Flow
from museloop.services import flow_service as fs
from museloop.services import session_service as ss
from museloop.services import terminal_service as ts
from museloop.services.session_lock import session_lifecycle_lock
from museloop.utils.sqlite_connection import closing_transaction


@pytest.fixture(autouse=True)
def isolated_lifecycle(isolated_memory_db, tmp_path, monkeypatch):
    monkeypatch.setattr(ts, "TERMINAL_LOG_DIR", tmp_path / "logs")


def add_terminal(
    terminal_id, name, incarnation=None, *, current=False, failed=False, reclaimed=False
):
    db.create_terminal(
        terminal_id,
        name,
        f"w-{terminal_id}",
        "mock_cli",
        agent_profile=terminal_id,
        session_incarnation_id=incarnation,
        new_session_incarnation=current,
    )
    if failed:
        db.update_terminal_deferred_init_failure(terminal_id, {"message": f"failure-{terminal_id}"})
    if reclaimed:
        db.update_terminal_deferred_init_runtime_reclaimed(terminal_id, True)


def test_new_incarnation_and_terminal_roll_back_together():
    db.create_terminal(
        "original",
        "museloop-s",
        "w-original",
        "mock_cli",
        session_incarnation_id="inc-old",
        new_session_incarnation=True,
        idempotency_key="key",
        request_fingerprint="original",
    )
    with pytest.raises(IntegrityError):
        db.create_terminal(
            "replacement",
            "museloop-s",
            "w-replacement",
            "mock_cli",
            session_incarnation_id="inc-new",
            new_session_incarnation=True,
            idempotency_key="key",
            request_fingerprint="replacement",
        )
    assert db.get_session_incarnation("museloop-s") == "inc-old"
    assert db.get_terminal_metadata("replacement") is None


def test_legacy_schema_migration_creates_pointer_table_idempotently(tmp_path, monkeypatch):
    import sqlite3

    from museloop import constants

    path = tmp_path / "legacy.db"
    with closing_transaction(sqlite3.connect(path)) as conn:
        conn.execute(
            "CREATE TABLE terminals (id TEXT PRIMARY KEY, tmux_session TEXT, tmux_window TEXT, "
            "provider TEXT, agent_profile TEXT, last_active DATETIME)"
        )
        conn.execute(
            "INSERT INTO terminals VALUES ('legacy', 'museloop-s', 'w-legacy', 'mock_cli', NULL, NULL)"
        )
    engine = create_engine(f"sqlite:///{path}")
    monkeypatch.setattr(constants, "DATABASE_FILE", path)
    monkeypatch.setattr(db, "engine", engine)
    monkeypatch.setattr(db, "SessionLocal", sessionmaker(bind=engine))
    try:
        db.init_db()
        assert db.get_terminal_metadata("legacy")["session_incarnation_id"] is None
        assert db.update_terminals_session_incarnation(
            ["legacy"], "inc-current", session_name="museloop-s"
        )
        db.init_db()
        assert db.get_session_incarnation("museloop-s") == "inc-current"
        assert db.get_terminal_metadata("legacy")["session_incarnation_id"] == "inc-current"
    finally:
        engine.dispose()


@pytest.mark.parametrize("bad_id", ["missing", "other-session", "conflicting"])
def test_backfill_rejects_missing_or_conflicting_identity_atomically(bad_id):
    add_terminal("legacy", "museloop-s")
    add_terminal("other-session", "museloop-other")
    add_terminal("conflicting", "museloop-s", "another-inc")
    assert (
        db.update_terminals_session_incarnation(
            ["legacy", bad_id], "inc-current", session_name="museloop-s"
        )
        is False
    )
    assert db.get_session_incarnation("museloop-s") is None
    assert db.get_terminal_metadata("legacy")["session_incarnation_id"] is None


def test_delete_retry_preserves_old_failure_and_sidecar(monkeypatch):
    add_terminal("old-fail", "museloop-s", "inc-old", failed=True, reclaimed=True)
    add_terminal("current", "museloop-s", "inc-current", current=True)
    assert ts._write_deferred_failure_fallback("old-fail", {"message": "retained"})
    sidecar = ts._deferred_failure_fallback_path("old-fail")
    backend = MagicMock()
    backend.session_exists_strict.side_effect = [True, False]
    backend.kill_session.return_value = True
    monkeypatch.setattr(ss, "get_backend", lambda: backend)
    monkeypatch.setattr(ts, "capture_terminal_snapshot", db.get_terminal_metadata)
    monkeypatch.setattr(ts, "dismantle_terminal_runtime", lambda *args, **kwargs: True)

    assert ss.delete_session("museloop-s") == {"deleted": ["museloop-s"], "errors": []}
    assert ss.delete_session("museloop-s") == {"deleted": ["museloop-s"], "errors": []}
    assert db.get_terminal_metadata("current") is None
    assert db.get_terminal_metadata("old-fail")["deferred_init_failure"] is not None
    assert sidecar.is_file()
    assert db.get_session_incarnation("museloop-s") == "inc-current"


def test_failed_only_current_incarnation_stays_visible_after_restart(monkeypatch):
    add_terminal("old-fail", "museloop-s", "inc-old", failed=True, reclaimed=True)
    add_terminal("current", "museloop-s", "inc-current", current=True, failed=True)
    # A new ORM session reads only durable state; no provider or process-local
    # identity survives this simulated restart.
    backend = MagicMock()
    backend.session_exists.return_value = True
    backend.list_sessions.return_value = [{"id": "museloop-s"}]
    monkeypatch.setattr(ss, "get_backend", lambda: backend)
    assert [
        row["id"] for row in ss.list_current_session_terminals("museloop-s", backend_exists=True)
    ] == ["current"]
    result = ss.get_session("museloop-s")
    assert [(row["id"], row["status"]) for row in result["terminals"]] == [("current", "error")]
    assert ss.list_sessions()[0]["agent_profile"] == "current"
    with session_lifecycle_lock("museloop-s"):
        assert ts._resolve_existing_session_incarnation_locked("museloop-s") == "inc-current"


def test_old_pending_row_does_not_define_replacement(monkeypatch):
    db.create_terminal(
        "old-pending",
        "museloop-s",
        "w-old",
        "mock_cli",
        deferred_init_external_owner=True,
        session_incarnation_id="inc-old",
    )
    ts._purge_stale_session_rows_for_recreate("museloop-s")
    add_terminal("current", "museloop-s", "inc-current", current=True)
    assert [
        row["id"] for row in ss.list_current_session_terminals("museloop-s", backend_exists=True)
    ] == ["current"]
    with session_lifecycle_lock("museloop-s"):
        assert ts._resolve_existing_session_incarnation_locked("museloop-s") == "inc-current"
    assert db.get_terminal_metadata("old-pending") is not None


def test_failed_legacy_terminal_is_backfilled_only_after_exact_proof(monkeypatch):
    add_terminal("old-fail", "museloop-s", "inc-old", failed=True, reclaimed=True)
    add_terminal("legacy", "museloop-s", failed=True)
    backend = MagicMock()
    backend.cleanup_terminal_exact.return_value = TerminalCleanupResult(
        TerminalCleanupOutcome.STILL_PRESENT
    )
    monkeypatch.setattr(ts, "get_backend", lambda: backend)
    with session_lifecycle_lock("museloop-s"):
        incarnation = ts._resolve_existing_session_incarnation_locked("museloop-s")
    backend.cleanup_terminal_exact.assert_called_once_with(
        "legacy", "museloop-s", "w-legacy", close=False
    )
    assert db.get_session_incarnation("museloop-s") == incarnation
    assert db.get_terminal_metadata("legacy")["session_incarnation_id"] == incarnation
    assert db.get_terminal_metadata("old-fail")["session_incarnation_id"] == "inc-old"
    add_terminal("new-window", "museloop-s", incarnation)
    assert [
        row["id"] for row in ss.list_current_session_terminals("museloop-s", backend_exists=True)
    ] == ["legacy", "new-window"]


def test_failed_legacy_sibling_joins_healthy_conductor_after_exact_proof(monkeypatch):
    add_terminal("conductor", "museloop-s")
    add_terminal("sibling", "museloop-s", failed=True)
    add_terminal("historical", "museloop-s", failed=True)
    backend = MagicMock()
    backend.cleanup_terminal_exact.side_effect = [
        TerminalCleanupResult(TerminalCleanupOutcome.STILL_PRESENT),
        TerminalCleanupResult(TerminalCleanupOutcome.ABSENT),
    ]
    monkeypatch.setattr(ts, "get_backend", lambda: backend)
    with session_lifecycle_lock("museloop-s"):
        incarnation = ts._resolve_existing_session_incarnation_locked("museloop-s")
    assert db.get_terminal_metadata("conductor")["session_incarnation_id"] == incarnation
    assert db.get_terminal_metadata("sibling")["session_incarnation_id"] == incarnation
    assert db.get_terminal_metadata("historical")["session_incarnation_id"] is None
    assert [
        row["id"] for row in ss.list_current_session_terminals("museloop-s", backend_exists=True)
    ] == ["conductor", "sibling"]


def test_legacy_live_view_and_deferred_teardown_keep_exact_sibling_membership(monkeypatch):
    add_terminal("conductor", "museloop-s")
    add_terminal("sibling", "museloop-s", failed=True)
    add_terminal("historical", "museloop-s", failed=True)
    backend = MagicMock()
    backend.cleanup_terminal_exact.side_effect = (
        lambda terminal_id, *args, **kwargs: TerminalCleanupResult(
            TerminalCleanupOutcome.STILL_PRESENT
            if terminal_id == "sibling"
            else TerminalCleanupOutcome.ABSENT
        )
    )
    backend.session_exists_strict.side_effect = [True, False, False]
    backend.kill_session.return_value = True
    monkeypatch.setattr(ss, "get_backend", lambda: backend)
    assert [
        row["id"] for row in ss.list_current_session_terminals("museloop-s", backend_exists=True)
    ] == ["conductor", "sibling"]
    monkeypatch.setattr(ts, "capture_terminal_snapshot", db.get_terminal_metadata)
    attempts = iter([True, False, True])
    monkeypatch.setattr(ts, "dismantle_terminal_runtime", lambda *args, **kwargs: next(attempts))
    assert ss.delete_session("museloop-s")["errors"]
    incarnation = db.get_session_incarnation("museloop-s")
    assert incarnation is not None
    assert db.get_terminal_metadata("sibling")["session_incarnation_id"] == incarnation
    backend.cleanup_terminal_exact.side_effect = AssertionError(
        "backend identity is no longer available"
    )
    assert ss.delete_session("museloop-s")["errors"] == []
    assert ss.delete_session("museloop-s")["errors"] == []
    assert db.get_terminal_metadata("sibling") is None
    assert db.get_terminal_metadata("historical")["deferred_init_failure"] is not None


@pytest.mark.parametrize("kind", ["failure", "completion"])
@pytest.mark.parametrize("bad_write", [False, True])
def test_sidecars_complete_short_writes_and_reject_false_byte_counts(monkeypatch, kind, bad_write):
    failure = {"kind": "provider_init_error", "message": 'model "invalid" is not configured'}
    if kind == "failure":
        writer = lambda: ts._write_deferred_failure_fallback("failed", failure)
        target = ts._deferred_failure_fallback_path("failed")
    else:
        writer = lambda: ts._write_deferred_init_complete_fallback("failed")
        target = ts._deferred_init_complete_fallback_path("failed")
    assert writer()
    original = target.read_bytes()
    write = ts.os.write

    def short_write(fd, payload):
        count = write(fd, payload[: max(1, len(payload) // 2)])
        return len(payload) if bad_write else count

    monkeypatch.setattr(ts.os, "write", short_write)
    assert writer() is (not bad_write)
    assert target.read_bytes() == original
    assert not target.with_name(target.name + ".tmp").exists()
    if kind == "failure":
        assert ts._read_deferred_failure_fallback("failed") == failure


def test_pointer_read_failure_blocks_all_teardown(monkeypatch):
    add_terminal("current", "museloop-s", "inc-current", current=True)
    backend = MagicMock()
    monkeypatch.setattr(ss, "get_backend", lambda: backend)
    monkeypatch.setattr(
        ss, "get_session_incarnation", MagicMock(side_effect=RuntimeError("DB unavailable"))
    )
    capture = MagicMock()
    monkeypatch.setattr(ts, "capture_terminal_snapshot", capture)
    with pytest.raises(RuntimeError, match="DB unavailable"):
        ss.delete_session("museloop-s")
    capture.assert_not_called()
    backend.kill_session.assert_not_called()
    assert db.get_terminal_metadata("current") is not None


def test_conflicting_unanchored_rows_block_session_teardown(monkeypatch):
    add_terminal("one", "museloop-s", "inc-one")
    add_terminal("two", "museloop-s", "inc-two")
    backend = MagicMock()
    capture = MagicMock()
    monkeypatch.setattr(ss, "get_backend", lambda: backend)
    monkeypatch.setattr(ts, "capture_terminal_snapshot", capture)
    with pytest.raises(ts.TerminalRecordCorruptError, match="conflicting incarnation"):
        ss.delete_session("museloop-s")
    backend.kill_session.assert_not_called()
    capture.assert_not_called()
    assert len(db.list_terminals_by_session("museloop-s")) == 2


def test_unknown_failed_legacy_identity_blocks_teardown(monkeypatch):
    add_terminal("failed", "museloop-s", failed=True)
    backend = MagicMock()
    backend.cleanup_terminal_exact.return_value = TerminalCleanupResult(
        TerminalCleanupOutcome.UNKNOWN
    )
    monkeypatch.setattr(ss, "get_backend", lambda: backend)
    with pytest.raises(ts.TerminalRecordCorruptError, match="Could not verify"):
        ss.delete_session("museloop-s")
    backend.kill_session.assert_not_called()
    assert db.get_terminal_metadata("failed") is not None


def test_unanchored_historical_failure_is_never_claimed_by_delete(monkeypatch):
    add_terminal("old-fail", "museloop-s", "inc-old", failed=True, reclaimed=True)
    backend = MagicMock()
    backend.session_exists_strict.return_value = False
    monkeypatch.setattr(ss, "get_backend", lambda: backend)
    monkeypatch.setattr(ts, "capture_terminal_snapshot", MagicMock())
    ss.delete_session("museloop-s")
    assert db.get_terminal_metadata("old-fail") is not None
    assert ss.list_current_session_terminals("museloop-s", backend_exists=True) == []
    assert len(ss.list_current_session_terminals("museloop-s", backend_exists=False)) == 1


@pytest.mark.asyncio
async def test_create_and_add_window_share_identity_even_after_failure(monkeypatch):
    backend = MagicMock()
    backend.session_exists.side_effect = [False, True]
    backend.supports_event_inbox.return_value = True
    backend.create_window.return_value = "w-new-window"
    monkeypatch.setattr(registry, "_backend", backend)
    ids = iter(["first001", "second01"])
    monkeypatch.setattr(ts, "generate_terminal_id", lambda: next(ids))
    monkeypatch.setattr(
        ts.agent_profiles,
        "load_agent_profile",
        lambda _: AgentProfile(name="developer", description="Developer"),
    )
    monkeypatch.setattr(ts, "get_herdr_inbox_service", lambda: None)
    provider_manager = MagicMock()
    provider_manager.create_provider.return_value = AsyncMock()
    monkeypatch.setattr(ts, "provider_manager", provider_manager)
    first = await ts.create_terminal(
        "mock_cli", "developer", session_name="museloop-s", new_session=True
    )
    db.update_terminal_deferred_init_failure(first.id, {"message": "provider rejected model"})
    second = await ts.create_terminal(
        "mock_cli", "developer", session_name="museloop-s", new_session=False
    )
    assert first.session_incarnation_id == second.session_incarnation_id
    assert db.get_session_incarnation("museloop-s") == first.session_incarnation_id
    assert [
        row["id"] for row in ss.list_current_session_terminals("museloop-s", backend_exists=True)
    ] == [first.id, second.id]


@pytest.mark.asyncio
async def test_absent_flow_preserves_history_and_retries_ordinary_cleanup(monkeypatch):
    name = "museloop-flow-review"
    add_terminal("old-fail", name, "inc-old", failed=True, reclaimed=True)
    add_terminal("cleanup", name, "inc-current", current=True)
    flow = Flow(
        name="review",
        file_path="/unused",
        schedule="* * * * *",
        agent_profile="developer",
        provider="mock_cli",
        script="",
        enabled=True,
        next_run=datetime.now(),
    )
    backend = MagicMock()
    backend.session_exists.return_value = False
    monkeypatch.setattr(fs, "get_backend", lambda: backend)
    monkeypatch.setattr(fs, "get_flow", lambda _: flow)
    monkeypatch.setattr(fs, "_parse_flow_file", lambda _: ({}, "prompt"))
    monkeypatch.setattr(fs, "db_update_flow_run_times", MagicMock())
    monkeypatch.setattr(fs, "send_input", MagicMock())
    launch = AsyncMock(return_value=SimpleNamespace(id="new-window"))
    monkeypatch.setattr(fs, "create_terminal", launch)
    provider_manager = MagicMock()
    provider_manager.cleanup_provider.side_effect = [False, True]
    monkeypatch.setattr(fs, "provider_manager", provider_manager)
    assert await fs.execute_flow("review") is False
    launch.assert_not_called()
    assert db.get_terminal_metadata("cleanup") is not None
    assert await fs.execute_flow("review") is True
    assert db.get_terminal_metadata("cleanup") is None
    assert db.get_terminal_metadata("old-fail")["deferred_init_failure"] is not None
    assert [call.args[0] for call in provider_manager.cleanup_provider.call_args_list] == [
        "cleanup",
        "cleanup",
    ]
