# server-and-health

Code citations in this entry were checked against commit `5a417bb55c4c32a1c7cc0255d20d274252603283`.

Everything else in museloop goes through one local HTTP server. If it's down, on the wrong
home, or on the wrong backend, every later check fails in confusing ways, so check it
first.

## What exists

- **`museloop-server`**: the FastAPI server (`src/museloop/api/main.py`). It
  listens on `127.0.0.1:9889` by default (`MUSELOOP_API_HOST`, `MUSELOOP_API_PORT`;
  `constants.py:519-520`).
- **The museloop home**: `~/.aws/museloop`, or `MUSELOOP_HOME_DIR` if set
  (`constants.py:153-158`). It holds the database (`db/`), the logs (`logs/`, with one
  file per terminal under `logs/terminal/`), `settings.json` and the server lock.
- **The server lock**: `server.lock` in the museloop home. One `museloop-server` per home
  (`utils/server_lock.py:57`).
- **`museloop init`**: creates the database, repairs memory and seeds the built-in skills
  (`cli/commands/init.py:213-225`).
- **`museloop info`**: prints the database path and, inside a museloop session, that session's
  terminal count (`cli/commands/info.py:33-78`).
- **`GET /health`**: the server's version, active terminal backend and a few
  binary probes (`api/main.py:2350-2405`).
- Settings and env vars: [configuration.md](../configuration.md). API reference:
  [api.md](../api.md).

## How a user reaches it

- `museloop-server` (flags: `--host`, `--port`, `--terminal tmux|herdr|herdr-app`,
  `--agents-dir`, `--decision <point>=off|shadow|on`).
- `museloop init`, `museloop info`, `museloop --version`.
- `curl http://localhost:${MUSELOOP_API_PORT:-9889}/health`.
- The web UI's server card reads `version` from `/health`.

## How to drive it

```bash
museloop --version
```
```
museloop, version 2.5.5
```

```bash
museloop init
```
```
memory_repair mode=apply total=0 repaired=0 unchanged=0 skipped=0 failed=0
museloop initialized successfully. Seeded 16 builtin skills.
```

Export the scratch variables and run `museloop init` as in [the scratch setup](README.md#conventions),
then start the server in its own terminal with `museloop-server --port 19889`:

```bash
curl -s "http://localhost:${MUSELOOP_API_PORT:-9889}/health" | python3 -m json.tool
```
```json
{
    "status": "ok",
    "service": "museloop",
    "version": "2.5.5",
    "terminal_backend": "tmux",
    "features": ["delegation_ceiling"],
    "provider_init_timeout": 60,
    "instance_label": null,
    "components": {
        "museloop": "ok",
        "herdr": "ok",
        "herdr-core": "unavailable",
        "claude": "unavailable"
    }
}
```

Expect `status: ok` and the backend you meant. The `version` should match
`museloop --version`.

```bash
museloop info
```
```
Database path: <scratch-home>/db/museloop.db
Not currently in a museloop session.
```

Check the one-server-per-home rule by starting a second server on another port:

```bash
museloop-server --port 19890
```
```
museloop: another server (PID <server-pid>, port 19889, started <timestamp>) already owns
     <scratch-home>
     Stop it, or run this instance with a different MUSELOOP_HOME_DIR and --port.
     Two servers on one data directory corrupt inbox delivery and terminal state.
…
ERROR:    Application startup failed. Exiting.
```

Tests: `test/api/`, `test/utils/test_server_lock.py`, `test/api/test_server_lock_lifespan.py`.

## What usually lies

- **`components.claude: "ok"` doesn't mean Claude Code works.** Each component is
  `shutil.which()` on the server's own `PATH`, nothing more: no login, no version
  check (`api/main.py:2357-2358`, `api/main.py:2397-2404`). `claude` is the only provider probed
  there. For every provider, use `GET /agents/providers` (see
  [providers](providers.md)).
- **`components.herdr: "ok"` doesn't mean a herdr server is running.** It only means the
  `herdr` binary is on `PATH`. What decides the backend is `terminal_backend`
  (`api/main.py:2362-2367`).
- **A second server is refused even on a different port.** The lock is per museloop home, not
  per port (`utils/server_lock.py:57`; `api/main.py:1812-1825`). For a scratch server,
  set both `MUSELOOP_HOME_DIR` and `--port`.
- **The refused server exits with status 3, not 1.** The lock code raises
  `SystemExit(1)` (`utils/server_lock.py:223-226`), but it runs inside uvicorn's startup,
  and uvicorn reports a failed startup as exit status 3. A script that checks for `1`
  misses it. Seen on 2026-11-20 on museloop 2.5.5.
- **Inside a museloop agent pane, `museloop-server` and `museloop` point at the parent server.** museloop
  passes its own `MUSELOOP_API_HOST`, `MUSELOOP_API_PORT` and `MUSELOOP_HOME_DIR` to every pane
  (`utils/mcp_resolution.py:43-59`), and the tmux allowlist lets any `MUSELOOP_*` variable
  through ([tmux.md](../tmux.md#forwarding-env-vars-to-spawned-agents)). So a test or
  scratch server started from an agent pane uses the parent's home, unless you set these
  variables yourself.
- **`museloop info` is not a health check.** It calls the server only when the current tmux
  session (or `MUSELOOP_SESSION_NAME`) starts with `museloop-`. Anywhere else it prints "Not
  currently in a museloop session." whether a server is running or not
  (`cli/commands/info.py:43-78`).
- **`museloop-server --host ::` can't be reached by its own agents.** The server listens
  IPv6-only, and the address museloop passes to agents can't express an IPv6 host. Use
  `0.0.0.0`; agents are then pointed at `127.0.0.1` (`api/main.py:12776-12790`).
  Checked live on 2026-10-26.
