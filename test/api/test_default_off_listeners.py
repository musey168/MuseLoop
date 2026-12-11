"""Regression: `museloop-server` with no flags opens no listener beyond :9889.

The A2A / Agent Card transport is a separate, additive surface that must not
exist on this branch at all — no module, no lifespan wiring, no ``/a2a`` routes. This
asserts that stronger contract, plus the AG-UI surface's own default-off
behavior (no flags => 404).
"""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from museloop.api.main import app


@pytest.fixture(autouse=True)
def _no_surface_env(monkeypatch):
    # Ensure a clean env: no AG-UI / MCP Apps / legacy agent-card flags set.
    for var in (
        "MUSELOOP_AGENT_CARD_ENABLED",
        "MUSELOOP_AGENT_CARD_DISABLED",
        "MUSELOOP_AGUI_ENABLED",
        "MUSELOOP_MCP_APPS_ENABLED",
    ):
        monkeypatch.delenv(var, raising=False)


def test_a2a_surface_absent_from_this_build():
    """The A2A/Agent Card transport is not part of this branch."""
    with pytest.raises(ImportError):
        import museloop.a2a  # noqa: F401
    with pytest.raises(ImportError):
        import museloop.agent_card  # noqa: F401


def test_no_agent_card_listener_state_without_flag():
    """Default (no flag) => no listener handle and no /a2a routes are mounted."""
    with TestClient(app, base_url="http://localhost"):
        assert getattr(app.state, "agent_card_listener", None) is None
        paths = {getattr(route, "path", "") for route in app.routes}
        assert not any(p.startswith("/a2a") for p in paths)


def test_agui_surface_defaults_off():
    """No flags => the AG-UI routes 404 (byte-identical default posture)."""
    with TestClient(app, base_url="http://localhost") as client:
        assert client.get("/agui/v1/stream").status_code == 404
        # The POST binding of the same run (fanhongy's #1232 review): checked
        # before the body is read, so even a valid RunAgentInput gets the 404.
        # maxSeconds bounds the run, so a route that lost its guard serves a
        # one-second stream and this fails, instead of reading a stream that
        # never ends.
        run_input = {
            "threadId": "t",
            "runId": "r",
            "messages": [],
            "forwardedProps": {"museloop": {"maxSeconds": 1}},
        }
        assert client.post("/agui/v1/stream", json=run_input).status_code == 404
        resp = client.post("/agui/v1/emit_ui", json={"component": "progress", "props": {}})
        assert resp.status_code == 404
