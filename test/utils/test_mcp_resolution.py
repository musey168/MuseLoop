"""Unit tests for museloop-mcp-server command resolution."""

import logging
from pathlib import Path
from unittest.mock import patch

import pytest

from museloop.utils.mcp_resolution import (
    MUSELOOP_MCP_SERVER_MODULE,
    museloop_server_env,
    resolve_museloop_mcp_command,
    resolve_mcp_server_config,
)

MOD = "museloop.utils.mcp_resolution"


class TestPassthrough:
    """Non-bundled commands are never rewritten."""

    def test_passthrough_for_non_museloop_command(self):
        cmd, args = resolve_museloop_mcp_command("uvx", ["--from", "pkg", "thing"])
        assert cmd == "uvx"
        assert args == ["--from", "pkg", "thing"]

    def test_passthrough_with_nonempty_args_returns_copy(self):
        """Passthrough must copy the args list, not alias the caller's."""
        original = ["--from", "pkg"]
        _, args = resolve_museloop_mcp_command("uvx", original)
        assert args == original
        args.append("mutated")
        assert original == ["--from", "pkg"]


class TestSiblingScript:
    """_sibling_script finds the console script next to sys.executable."""

    def test_returns_path_when_script_exists(self, tmp_path):
        from museloop.utils.mcp_resolution import (
            _SCRIPT_FILENAME,
            _sibling_script,
        )

        fake_python = tmp_path / "python3"
        fake_python.touch()
        (tmp_path / _SCRIPT_FILENAME).touch()
        with patch(f"{MOD}.sys") as mock_sys:
            mock_sys.executable = str(fake_python)
            assert _sibling_script() == str(tmp_path / _SCRIPT_FILENAME)

    def test_returns_empty_when_script_missing(self, tmp_path):
        from museloop.utils.mcp_resolution import _sibling_script

        fake_python = tmp_path / "python3"
        fake_python.touch()
        with patch(f"{MOD}.sys") as mock_sys:
            mock_sys.executable = str(fake_python)
            assert _sibling_script() == ""

    def test_returns_empty_for_empty_sys_executable(self):
        from museloop.utils.mcp_resolution import _sibling_script

        with patch(f"{MOD}.sys") as mock_sys:
            mock_sys.executable = ""
            assert _sibling_script() == ""


class TestArgsPreservation:
    """Caller-supplied args survive resolution in every tier."""

    def test_script_resolution_preserves_args(self):
        with (
            patch(f"{MOD}._sibling_script", return_value="/venv/bin/museloop-mcp-server"),
            patch(f"{MOD}.shutil.which", return_value=None),
        ):
            cmd, args = resolve_museloop_mcp_command("museloop-mcp-server", ["--log-level", "debug"])
        assert cmd == "/venv/bin/museloop-mcp-server"
        assert args == ["--log-level", "debug"]

    def test_module_fallback_appends_args_after_module(self):
        with (
            patch(f"{MOD}._sibling_script", return_value=""),
            patch(f"{MOD}.shutil.which", return_value=None),
            patch(f"{MOD}.sys") as mock_sys,
        ):
            mock_sys.executable = "/venv/bin/python3"
            cmd, args = resolve_museloop_mcp_command("museloop-mcp-server", ["--log-level", "debug"])
        assert cmd == "/venv/bin/python3"
        assert args == ["-m", MUSELOOP_MCP_SERVER_MODULE, "--log-level", "debug"]

    def test_resolved_args_are_a_copy(self):
        original = ["--flag"]
        with (
            patch(f"{MOD}._sibling_script", return_value="/venv/bin/museloop-mcp-server"),
            patch(f"{MOD}.shutil.which", return_value=None),
        ):
            _, args = resolve_museloop_mcp_command("museloop-mcp-server", original)
        args.append("mutated")
        assert original == ["--flag"]


class TestRuntimeResolution:
    """persisted=False (default): prefer the interpreter-sibling script."""

    def test_prefers_sibling_over_path(self):
        with (
            patch(f"{MOD}._sibling_script", return_value="/venv/bin/museloop-mcp-server"),
            patch(f"{MOD}.shutil.which", return_value="/usr/local/bin/museloop-mcp-server"),
        ):
            cmd, args = resolve_museloop_mcp_command("museloop-mcp-server", [])
        assert cmd == "/venv/bin/museloop-mcp-server"
        assert args == []

    def test_falls_back_to_path_when_no_sibling(self):
        with (
            patch(f"{MOD}._sibling_script", return_value=""),
            patch(f"{MOD}.shutil.which", return_value="/usr/local/bin/museloop-mcp-server"),
        ):
            cmd, args = resolve_museloop_mcp_command("museloop-mcp-server", [])
        assert cmd == "/usr/local/bin/museloop-mcp-server"
        assert args == []

    def test_falls_back_to_module_entrypoint(self):
        """No sibling, nothing on PATH → run the module via the interpreter."""
        with (
            patch(f"{MOD}._sibling_script", return_value=""),
            patch(f"{MOD}.shutil.which", return_value=None),
            patch(f"{MOD}.sys") as mock_sys,
        ):
            mock_sys.executable = "/usr/bin/python3"
            cmd, args = resolve_museloop_mcp_command("museloop-mcp-server", [])
        assert cmd == "/usr/bin/python3"
        assert args == ["-m", MUSELOOP_MCP_SERVER_MODULE]

    def test_module_fallback_tolerates_empty_sys_executable(self):
        """A frozen/embedded interpreter (sys.executable == '') must not crash."""
        with (
            patch(f"{MOD}._sibling_script", return_value=""),
            patch(f"{MOD}.shutil.which", return_value=None),
            patch(f"{MOD}.sys") as mock_sys,
        ):
            mock_sys.executable = ""
            cmd, args = resolve_museloop_mcp_command("museloop-mcp-server", [])
        assert cmd == "python3"  # best-effort fallback
        assert args == ["-m", MUSELOOP_MCP_SERVER_MODULE]


class TestPersistedResolution:
    """persisted=True: prefer the stable PATH launcher (survives upgrades)."""

    def test_prefers_path_over_sibling(self):
        """The versioned sibling path would go stale on upgrade; prefer PATH."""
        with (
            patch(f"{MOD}._sibling_script", return_value="/versioned/venv/bin/museloop-mcp-server"),
            patch(f"{MOD}.shutil.which", return_value="/home/u/.local/bin/museloop-mcp-server"),
        ):
            cmd, args = resolve_museloop_mcp_command("museloop-mcp-server", [], persisted=True)
        assert cmd == "/home/u/.local/bin/museloop-mcp-server"
        assert args == []

    def test_falls_back_to_sibling_when_not_on_path(self):
        with (
            patch(f"{MOD}._sibling_script", return_value="/versioned/venv/bin/museloop-mcp-server"),
            patch(f"{MOD}.shutil.which", return_value=None),
        ):
            cmd, args = resolve_museloop_mcp_command("museloop-mcp-server", [], persisted=True)
        assert cmd == "/versioned/venv/bin/museloop-mcp-server"
        assert args == []


class TestResolveMcpServerConfig:
    """resolve_mcp_server_config wraps the resolver over a config dict."""

    def test_resolves_command_and_preserves_other_keys(self, monkeypatch):
        # The default-server case must be independent of the museloop running pytest.
        for name in ("MUSELOOP_API_HOST", "MUSELOOP_API_PORT", "MUSELOOP_HOME_DIR"):
            monkeypatch.delenv(name, raising=False)
        with (
            patch(f"{MOD}._sibling_script", return_value=""),
            patch(f"{MOD}.shutil.which", return_value="/usr/local/bin/museloop-mcp-server"),
        ):
            out = resolve_mcp_server_config(
                {
                    "type": "stdio",
                    "command": "museloop-mcp-server",
                    "args": [],
                    "env": {"MUSELOOP_TERMINAL_ID": "abc"},
                }
            )
        assert out["command"] == "/usr/local/bin/museloop-mcp-server"
        assert out["args"] == []
        assert out["type"] == "stdio"
        assert out["env"] == {"MUSELOOP_TERMINAL_ID": "abc"}

    def test_does_not_mutate_input(self):
        with (
            patch(f"{MOD}._sibling_script", return_value=""),
            patch(f"{MOD}.shutil.which", return_value="/usr/local/bin/museloop-mcp-server"),
        ):
            original = {"command": "museloop-mcp-server", "args": []}
            resolve_mcp_server_config(original)
        assert original["command"] == "museloop-mcp-server"

    def test_idempotent_after_resolution(self):
        """Re-resolving an already-resolved config is a no-op passthrough.

        Matters because install_service resolves, then the OpenCode translator
        may resolve again; the second pass must not double-transform.
        """
        with (
            patch(f"{MOD}._sibling_script", return_value=""),
            patch(f"{MOD}.shutil.which", return_value="/usr/local/bin/museloop-mcp-server"),
        ):
            once = resolve_mcp_server_config({"command": "museloop-mcp-server", "args": []})
            twice = resolve_mcp_server_config(once)
        assert once == twice
        assert twice["command"] == "/usr/local/bin/museloop-mcp-server"

    def test_persisted_forwarded(self):
        with (
            patch(f"{MOD}._sibling_script", return_value="/versioned/bin/museloop-mcp-server"),
            patch(f"{MOD}.shutil.which", return_value="/stable/bin/museloop-mcp-server"),
        ):
            out = resolve_mcp_server_config(
                {"command": "museloop-mcp-server", "args": []}, persisted=True
            )
        assert out["command"] == "/stable/bin/museloop-mcp-server"

    def test_custom_server_passthrough(self):
        out = resolve_mcp_server_config(
            {"type": "stdio", "command": "my-server", "args": ["--port", "9000"]}
        )
        assert out["command"] == "my-server"
        assert out["args"] == ["--port", "9000"]

    def test_commandless_url_server_passes_through_untouched(self):
        """A url/transport server (no command) must not gain command/args keys.

        Providers emit every present key, so injecting command=""/args=[] into
        an http/sse entry would corrupt it (e.g. codex would emit an invalid
        empty command override).
        """
        original = {"type": "http", "url": "https://example.com/mcp"}
        out = resolve_mcp_server_config(original)
        assert out == original
        assert "command" not in out
        assert "args" not in out
        # Still a copy, not the same object.
        out["type"] = "mutated"
        assert original["type"] == "http"

    def test_command_without_args_key_does_not_gain_args_for_passthrough(self):
        """A non-museloop command entry that omits args stays args-less."""
        out = resolve_mcp_server_config({"type": "stdio", "command": "my-server"})
        assert out["command"] == "my-server"
        assert "args" not in out

    def test_non_string_command_passes_through_without_crashing(self):
        """P2-1: ``AgentProfile.mcpServers`` is ``Dict[str, Any]``, so ``command``
        can reach here as a list (OpenCode's own format) or any other non-str
        value. The basename check must not call ``Path()`` on it."""
        out = resolve_mcp_server_config({"command": ["uvx", "x"]})
        assert out["command"] == ["uvx", "x"]

        out = resolve_mcp_server_config({"command": 123})
        assert out["command"] == 123


class TestServerEnv:
    """A runtime bundled server learns the address and home of the museloop that launched it."""

    @staticmethod
    def _set(monkeypatch, **values):
        for key in ("MUSELOOP_API_HOST", "MUSELOOP_API_PORT", "MUSELOOP_HOME_DIR"):
            monkeypatch.delenv(key, raising=False)
        for key, value in values.items():
            monkeypatch.setenv(key, value)

    def test_runtime_bundled_entry_gains_the_set_variables(self, monkeypatch):
        self._set(monkeypatch, MUSELOOP_API_PORT="9899", MUSELOOP_HOME_DIR="/srv/museloop-b")
        monkeypatch.setattr(f"{MOD}.MUSELOOP_HOME_DIR", Path("/srv/museloop-b"))
        with patch(f"{MOD}._sibling_script", return_value="/venv/bin/museloop-mcp-server"):
            out = resolve_mcp_server_config(
                {"command": "museloop-mcp-server", "env": {"MUSELOOP_TERMINAL_ID": "abc"}}
            )
        assert out["env"] == {
            "MUSELOOP_API_PORT": "9899",
            "MUSELOOP_HOME_DIR": "/srv/museloop-b",
            "MUSELOOP_TERMINAL_ID": "abc",
        }

    def test_relative_museloop_home_dir_is_forwarded_as_the_resolved_absolute_path(self, monkeypatch):
        """P2-1: a relative ``MUSELOOP_HOME_DIR`` must not re-resolve against a
        child's (different) cwd. ``museloop_server_env`` must forward the already-
        resolved absolute path (``constants.MUSELOOP_HOME_DIR``), not the raw env
        text, even though the raw text is what's set in ``os.environ``."""
        self._set(monkeypatch, MUSELOOP_HOME_DIR="museloop-home")
        monkeypatch.setattr(f"{MOD}.MUSELOOP_HOME_DIR", Path("/srv/resolved/museloop-home"))
        assert museloop_server_env() == {"MUSELOOP_HOME_DIR": "/srv/resolved/museloop-home"}

    def test_museloop_home_dir_absent_when_env_unset(self, monkeypatch):
        self._set(monkeypatch)
        monkeypatch.setattr(f"{MOD}.MUSELOOP_HOME_DIR", Path("/default/home"))
        assert "MUSELOOP_HOME_DIR" not in museloop_server_env()

    def test_wildcard_host_is_mapped_to_loopback(self, monkeypatch):
        """#1075 note 4: an env-only MUSELOOP_API_HOST=0.0.0.0 must get the same
        127.0.0.1 mapping main() applies to the --host flag, so the two paths
        agree on what address a client can actually connect to."""
        self._set(monkeypatch, MUSELOOP_API_HOST="0.0.0.0")
        assert museloop_server_env() == {"MUSELOOP_API_HOST": "127.0.0.1"}

    def test_non_wildcard_host_passes_through(self, monkeypatch):
        self._set(monkeypatch, MUSELOOP_API_HOST="10.0.0.5")
        assert museloop_server_env() == {"MUSELOOP_API_HOST": "10.0.0.5"}

    def test_the_entry_own_env_wins(self, monkeypatch):
        self._set(monkeypatch, MUSELOOP_API_PORT="9899")
        with patch(f"{MOD}._sibling_script", return_value="/venv/bin/museloop-mcp-server"):
            out = resolve_mcp_server_config(
                {"command": "museloop-mcp-server", "env": {"MUSELOOP_API_PORT": "7000"}}
            )
        assert out["env"] == {"MUSELOOP_API_PORT": "7000"}

    def test_persisted_custom_and_default_entries_gain_nothing(self, monkeypatch):
        self._set(monkeypatch, MUSELOOP_API_PORT="9899")
        with (
            patch(f"{MOD}._sibling_script", return_value=""),
            patch(f"{MOD}.shutil.which", return_value="/usr/local/bin/museloop-mcp-server"),
        ):
            persisted = resolve_mcp_server_config({"command": "museloop-mcp-server"}, persisted=True)
        custom = resolve_mcp_server_config({"command": "my-server"})
        assert "env" not in persisted and "env" not in custom
        self._set(monkeypatch)
        with patch(f"{MOD}._sibling_script", return_value="/venv/bin/museloop-mcp-server"):
            default = resolve_mcp_server_config({"command": "museloop-mcp-server"})
        assert "env" not in default

    def test_uvx_launched_entry_named_museloop_mcp_server_gains_the_address(self, monkeypatch):
        """#1075 P3-1 asked for ``uvx`` launches to be covered. They are, by
        SHAPE: ``is_bundled_museloop_server`` sees the console-script name in
        ``args``. The entry name passed here is incidental; the same entry gains
        the address under any name (see ``TestCoordinatesAreShapeGated``)."""
        self._set(monkeypatch, MUSELOOP_API_PORT="9899")
        out = resolve_mcp_server_config(
            {"command": "uvx", "args": ["--from", "pkg", "museloop-mcp-server"]},
            name="museloop-mcp-server",
        )
        assert out["env"] == {"MUSELOOP_API_PORT": "9899"}
        # Shape-matching only adds the address; it does not touch the uvx command.
        assert out["command"] == "uvx"

    def test_absolute_path_entry_gains_the_address_by_final_segment(self, monkeypatch):
        """An entry started by an absolute path is the museloop server when the
        path's final segment is the bare console-script name."""
        self._set(monkeypatch, MUSELOOP_API_PORT="9899")
        out = resolve_mcp_server_config({"command": "/opt/museloop/bin/museloop-mcp-server"})
        assert out["env"] == {"MUSELOOP_API_PORT": "9899"}

    def test_non_museloop_server_never_gains_the_address(self, monkeypatch):
        """Nothing this entry launches is the bundled server (no token with the
        console-script basename, no module entrypoint), so no address is added —
        even via uvx, and whatever the entry is named."""
        self._set(monkeypatch, MUSELOOP_API_PORT="9899")
        out = resolve_mcp_server_config(
            {"command": "uvx", "args": ["--from", "pkg", "my-server"]},
            name="my-server",
        )
        assert "env" not in out

    @pytest.mark.parametrize(
        "config,name",
        [
            ({"command": "/usr/local/bin/my-museloop-mcp-server"}, None),
            ({"command": "museloop-mcp-server-dev"}, None),
            ({"command": "node"}, "museloop-mcp-server-2"),
        ],
    )
    def test_near_miss_entries_never_gain_the_address(self, monkeypatch, config, name):
        """P3-1: these entries each contain ``museloop-mcp-server`` as a substring
        of a basename or of the entry name, but no launched token equals the
        console-script name exactly. A substring regression in
        ``is_bundled_museloop_server`` (``MUSELOOP_MCP_SERVER_COMMAND in token``) would
        wrongly match them; the name is never consulted."""
        self._set(monkeypatch, MUSELOOP_API_PORT="9899")
        kwargs = {"name": name} if name is not None else {}
        out = resolve_mcp_server_config(config, **kwargs)
        assert "env" not in out

    def test_persisted_entry_never_gains_the_address_even_by_name(self, monkeypatch):
        """``persisted=True`` is the off switch even for an entry whose shape IS
        the bundled server — a persisted config outlives this process and may
        be read by another museloop."""
        self._set(monkeypatch, MUSELOOP_API_PORT="9899")
        out = resolve_mcp_server_config(
            {"command": "uvx", "args": ["--from", "pkg", "museloop-mcp-server"]},
            name="museloop-mcp-server",
            persisted=True,
        )
        assert "env" not in out


class TestCoordinatesAreShapeGated:
    """The launching museloop's coordinates are gated on ``is_bundled_museloop_server`` alone.

    #1089 added a NAME clause to ``resolve_mcp_server_config`` so ``uvx`` and
    absolute-path launches gained the address. Both already match by SHAPE, and the
    name clause handed this museloop's coordinates to any entry merely *called*
    ``museloop-mcp-server``, whatever it launched -- which surfaced as
    ``test_accepts_normal_names_and_env_keys`` being green in CI (no ``MUSELOOP_*``
    exported) and red for every developer with ``MUSELOOP_HOME_DIR`` set. #1062's
    identity forwarder had already refused name trust for the same reason. These
    tests pin the convergence: shape in, name out, and the refusal is visible.
    """

    #: Every entry here is NOT the bundled server, whatever it is named. The first
    #: row is the exact fixture of the test that was red on main.
    NOT_BUNDLED = [
        ({"command": "cmd", "args": [], "env": {"API_KEY": "v"}}, "museloop-mcp-server"),
        ({"command": "node", "args": ["server.js"]}, "museloop-mcp-server"),
        ({"command": "uvx", "args": ["--from", "pkg", "my-server"]}, "museloop-mcp-server"),
        ({"command": "uvx", "args": ["--from", "pkg", "my-server"]}, "my-server"),
        ({"command": "python3", "args": ["-m", "some.other.module"]}, "museloop-mcp-server"),
        ({"command": "python3", "args": [MUSELOOP_MCP_SERVER_MODULE]}, "museloop-mcp-server"),
        ({"command": "/usr/local/bin/my-museloop-mcp-server"}, None),
        ({"command": "museloop-mcp-server-dev"}, None),
        ({"command": "node"}, "museloop-mcp-server-2"),
        ({"command": ["uvx", "x"]}, "museloop-mcp-server"),
        ({"command": 123}, "museloop-mcp-server"),
        ({"type": "http", "url": "https://example.com/mcp"}, "museloop-mcp-server"),
    ]

    #: Every launch shape the resolver can emit or a profile can write for the
    #: bundled server, mostly under names that are NOT ``museloop-mcp-server``.
    BUNDLED = [
        ({"command": "museloop-mcp-server"}, None),
        ({"command": "museloop-mcp-server", "args": []}, "orchestrator"),
        ({"command": "/opt/museloop/bin/museloop-mcp-server"}, "orchestrator"),
        ({"command": "C:\\museloop\\Scripts\\museloop-mcp-server.exe"}, None),
        (
            {"command": "uvx", "args": ["--from", "museloop", "museloop-mcp-server"]},
            "orchestrator",
        ),
        ({"command": "/venv/bin/python3", "args": ["-m", MUSELOOP_MCP_SERVER_MODULE]}, "orchestrator"),
        ({"command": ["uvx", "museloop-mcp-server"]}, None),
    ]

    COORDS = {"MUSELOOP_API_HOST": "10.0.0.5", "MUSELOOP_API_PORT": "9777", "MUSELOOP_HOME_DIR": "/srv/museloop-gate"}

    @staticmethod
    def _resolve(config, name):
        kwargs = {"name": name} if name is not None else {}
        with (
            patch(f"{MOD}._sibling_script", return_value="/venv/bin/museloop-mcp-server"),
            patch(f"{MOD}.shutil.which", return_value=None),
        ):
            return resolve_mcp_server_config(config, **kwargs)

    def test_coordinate_injection_is_shape_gated_under_every_env_combination(self, monkeypatch):
        """ONE test over the whole table under all eight set/unset combinations of
        the three coordinates, so the class "green in CI, red with ``MUSELOOP_*``
        exported" cannot recur: CI runs the exported combinations too."""
        import itertools

        monkeypatch.setattr(f"{MOD}.MUSELOOP_HOME_DIR", Path(self.COORDS["MUSELOOP_HOME_DIR"]))
        failures = []
        for flags in itertools.product((False, True), repeat=len(self.COORDS)):
            expected_env = {}
            for (key, value), is_set in zip(self.COORDS.items(), flags):
                monkeypatch.delenv(key, raising=False)
                if is_set:
                    monkeypatch.setenv(key, value)
                    expected_env[key] = value
            for config, name in self.NOT_BUNDLED:
                out = self._resolve(config, name)
                if out.get("env") != config.get("env"):
                    failures.append(("not bundled", flags, name, config, out.get("env")))
            for config, name in self.BUNDLED:
                out = self._resolve(config, name)
                got = out.get("env", {})
                if got != expected_env:
                    failures.append(("bundled", flags, name, config, got))
        assert failures == []

    def test_uvx_shape_gains_the_address_under_any_name(self, monkeypatch):
        """The under-match #1089 left: a ``uvx --from ... museloop-mcp-server`` entry
        whose key is NOT ``museloop-mcp-server`` is still the bundled server by shape
        (#1062 ``is_bundled_museloop_server``), so it gains the address."""
        for key in ("MUSELOOP_API_HOST", "MUSELOOP_HOME_DIR"):
            monkeypatch.delenv(key, raising=False)
        monkeypatch.setenv("MUSELOOP_API_PORT", "9777")
        out = resolve_mcp_server_config(
            {"command": "uvx", "args": ["--from", "museloop", "museloop-mcp-server"]},
            name="orchestrator",
        )
        assert out["env"] == {"MUSELOOP_API_PORT": "9777"}
        assert out["command"] == "uvx"

    def test_module_entrypoint_shape_gains_the_address_under_any_name(self, monkeypatch):
        """Same for ``<python> -m museloop.mcp_server.server``, the
        form :func:`resolve_museloop_mcp_command` itself falls back to."""
        for key in ("MUSELOOP_API_HOST", "MUSELOOP_HOME_DIR"):
            monkeypatch.delenv(key, raising=False)
        monkeypatch.setenv("MUSELOOP_API_PORT", "9777")
        out = resolve_mcp_server_config(
            {"command": "/venv/bin/python3", "args": ["-m", MUSELOOP_MCP_SERVER_MODULE]},
            name="orchestrator",
        )
        assert out["env"] == {"MUSELOOP_API_PORT": "9777"}

    def test_name_only_match_gains_nothing_and_is_logged(self, monkeypatch, caplog):
        """The pin for the decision: an entry NAMED ``museloop-mcp-server`` that launches
        something else gains no coordinate, and the refusal is one WARNING line
        naming the entry, so the operator learns why the server reached no museloop."""
        monkeypatch.setenv("MUSELOOP_API_PORT", "9777")
        monkeypatch.setenv("MUSELOOP_HOME_DIR", "/srv/museloop-gate")
        monkeypatch.delenv("MUSELOOP_API_HOST", raising=False)
        monkeypatch.setattr(f"{MOD}.MUSELOOP_HOME_DIR", Path("/srv/museloop-gate"))
        caplog.set_level(logging.WARNING, logger=MOD)
        out = resolve_mcp_server_config(
            {"command": "cmd", "args": [], "env": {"API_KEY": "v"}}, name="museloop-mcp-server"
        )
        assert out["env"] == {"API_KEY": "v"}
        assert out["command"] == "cmd"
        warnings = [r for r in caplog.records if r.levelno == logging.WARNING]
        assert len(warnings) == 1
        assert "'museloop-mcp-server'" in warnings[0].getMessage()
        assert "'cmd'" in warnings[0].getMessage()
        assert "no museloop coordinates" in warnings[0].getMessage()

    def test_no_warning_when_the_shape_matches_or_the_name_is_ordinary(self, monkeypatch, caplog):
        monkeypatch.setenv("MUSELOOP_API_PORT", "9777")
        caplog.set_level(logging.WARNING, logger=MOD)
        self._resolve(
            {"command": "uvx", "args": ["--from", "pkg", "museloop-mcp-server"]}, "museloop-mcp-server"
        )
        self._resolve({"command": "cmd"}, "my-server")
        self._resolve({"command": "cmd"}, None)
        assert [r for r in caplog.records if r.levelno == logging.WARNING] == []

    def test_every_museloop_server_env_caller_in_the_package_is_pinned_here(self):
        """Every injection of this museloop's coordinates goes through a known writer:
        the shape-gated resolver, and each herdr backend's launch environment
        (both build the env of the terminal process museloop itself creates, the same
        disposition as ``MUSELOOP_TERMINAL_ID`` there). A new direct caller of
        ``museloop_server_env()`` is another place the gate can be bypassed, so it has
        to update this list on purpose."""
        import ast

        src = Path(__file__).resolve().parents[2] / "src" / "museloop"
        calls_per_file: dict = {}
        for path in sorted(src.rglob("*.py")):
            tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
            # Names this module binds to the function, including ``import ... as``.
            local_names = {"museloop_server_env"}
            for node in ast.walk(tree):
                if isinstance(node, ast.ImportFrom):
                    for alias in node.names:
                        if alias.name == "museloop_server_env" and alias.asname:
                            local_names.add(alias.asname)
            for node in ast.walk(tree):
                if not isinstance(node, ast.Call):
                    continue
                func = node.func
                is_call = (isinstance(func, ast.Name) and func.id in local_names) or (
                    isinstance(func, ast.Attribute) and func.attr == "museloop_server_env"
                )
                if is_call:
                    rel = path.relative_to(src).as_posix()
                    calls_per_file[rel] = calls_per_file.get(rel, 0) + 1
        # Exactly one call in each known writer. A second call inside any of
        # these files (say, on the persisted branch) is as much a new injection
        # site as a new file, so the count is pinned, not just the membership.
        assert calls_per_file == {
            "utils/mcp_resolution.py": 1,
            "backends/herdr_backend.py": 1,
            "backends/herdr_app_backend.py": 1,
        }
