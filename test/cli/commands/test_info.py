"""Tests for info command."""

from unittest.mock import MagicMock, patch

from click.testing import CliRunner

from museloop.cli.commands.info import info


class TestInfoCommand:
    """Test museloop info command."""

    def test_info_not_in_tmux(self):
        """Test output when not running inside tmux and no env var."""
        runner = CliRunner()
        env_patch = {k: v for k, v in __import__("os").environ.items() if k != "MUSELOOP_SESSION_NAME"}
        with patch.dict("os.environ", env_patch, clear=True):
            with patch("subprocess.run", side_effect=FileNotFoundError):
                result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Database path:" in result.output
        assert "Not currently in a museloop session." in result.output

    def test_info_via_museloop_session_name_env_var(self):
        """Test that MUSELOOP_SESSION_NAME env var is used for herdr backend detection."""
        runner = CliRunner()
        mock_response = MagicMock()
        mock_response.status_code = 200
        mock_response.json.return_value = {"terminals": [{"id": "t1"}]}

        with patch.dict("os.environ", {"MUSELOOP_SESSION_NAME": "museloop-herdr-session"}):
            with patch("requests.get", return_value=mock_response):
                result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Session ID: museloop-herdr-session" in result.output
        assert "Active terminals: 1" in result.output

    def test_info_env_var_takes_precedence_over_tmux(self):
        """Test that MUSELOOP_SESSION_NAME env var takes precedence over tmux."""
        runner = CliRunner()
        mock_subprocess = MagicMock()
        mock_subprocess.stdout = "museloop-tmux-session\n"

        mock_response = MagicMock()
        mock_response.status_code = 200
        mock_response.json.return_value = {"terminals": []}

        with patch.dict("os.environ", {"MUSELOOP_SESSION_NAME": "museloop-herdr-session"}):
            with patch("subprocess.run", return_value=mock_subprocess) as mock_run:
                with patch("requests.get", return_value=mock_response):
                    result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Session ID: museloop-herdr-session" in result.output
        # tmux should NOT have been called since env var was present
        mock_run.assert_not_called()

    def test_info_in_tmux_non_museloop_session(self):
        """Test output when in tmux but not a museloop session."""
        runner = CliRunner()
        mock_result = MagicMock()
        mock_result.stdout = "my-random-session\n"

        with patch("subprocess.run", return_value=mock_result):
            result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Database path:" in result.output
        assert "Not currently in a museloop session." in result.output

    def test_info_in_museloop_session_server_responds(self):
        """Test output when in a museloop session and server is reachable."""
        runner = CliRunner()
        mock_subprocess = MagicMock()
        mock_subprocess.stdout = "museloop-test-session\n"

        mock_response = MagicMock()
        mock_response.status_code = 200
        mock_response.json.return_value = {"terminals": [{"id": "abc"}, {"id": "def"}]}

        with patch("subprocess.run", return_value=mock_subprocess):
            with patch("requests.get", return_value=mock_response):
                result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Database path:" in result.output
        assert "Session ID: museloop-test-session" in result.output
        assert "Active terminals: 2" in result.output

    def test_info_in_museloop_session_server_404(self):
        """Test output when in a museloop session but server returns 404."""
        runner = CliRunner()
        mock_subprocess = MagicMock()
        mock_subprocess.stdout = "museloop-test-session\n"

        mock_response = MagicMock()
        mock_response.status_code = 404

        with patch("subprocess.run", return_value=mock_subprocess):
            with patch("requests.get", return_value=mock_response):
                result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Session not found in museloop server" in result.output

    def test_info_in_museloop_session_server_unreachable(self):
        """Test output when in a museloop session but server is down."""
        import requests as req

        runner = CliRunner()
        mock_subprocess = MagicMock()
        mock_subprocess.stdout = "museloop-test-session\n"

        with patch("subprocess.run", return_value=mock_subprocess):
            with patch(
                "requests.get",
                side_effect=req.exceptions.ConnectionError("Connection refused"),
            ):
                result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Could not connect to museloop server" in result.output

    def test_info_maps_a_browser_view_session_to_its_owner(self):
        """Inside an agent pane, '#S' can name the museloopweb-* view a browser attached."""
        runner = CliRunner()

        def fake_run(argv, **kwargs):
            out = MagicMock()
            if argv[:2] == ["tmux", "display-message"]:
                out.stdout = "museloopweb-1a2b3c4d5e6f\n"
            elif argv[:2] == ["tmux", "show-options"]:
                # "=" makes tmux match the name exactly, never as a prefix.
                assert argv[-2:] == ["=museloopweb-1a2b3c4d5e6f", "@museloop_web_view_of"]
                out.stdout = "museloop-test-session\n"
            return out

        mock_response = MagicMock()
        mock_response.status_code = 200
        mock_response.json.return_value = {"terminals": [{"id": "abc"}]}

        env = {k: v for k, v in __import__("os").environ.items() if k != "MUSELOOP_SESSION_NAME"}
        with patch.dict("os.environ", env, clear=True):
            with patch("subprocess.run", side_effect=fake_run):
                with patch("requests.get", return_value=mock_response):
                    result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Session ID: museloop-test-session" in result.output

    def test_info_a_view_without_a_readable_owner_is_not_a_museloop_session(self):
        runner = CliRunner()

        def fake_run(argv, **kwargs):
            if argv[:2] == ["tmux", "show-options"]:
                raise __import__("subprocess").CalledProcessError(1, argv)
            out = MagicMock()
            out.stdout = "museloopweb-1a2b3c4d5e6f\n"
            return out

        env = {k: v for k, v in __import__("os").environ.items() if k != "MUSELOOP_SESSION_NAME"}
        with patch.dict("os.environ", env, clear=True):
            with patch("subprocess.run", side_effect=fake_run):
                result = runner.invoke(info)

        assert result.exit_code == 0
        assert "Not currently in a museloop session." in result.output
