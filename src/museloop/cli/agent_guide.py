"""Agent-facing help text for the ``museloop`` CLI.

Plain string constants, stdlib only: ``museloop --help`` and ``museloop --skill`` must
work on a machine where nothing else in MUSELOOP can be imported or initialized.
Keep this module free of package imports.
"""

# ``\b`` stops Click from rewrapping the two lines into one paragraph.
FOOTER = (
    "\b\n"
    "AI agent? If a MUSELOOP skill is already in your context, skip this.\n"
    "Otherwise run: museloop --skill"
)


AGENT_GUIDE = """\
---
name: museloop
description: Operate CLI Agent Orchestrator (MUSELOOP) from outside it. Start agent sessions, delegate a task to a worker agent, check status and output, and shut down. Use when the user asks to use MUSELOOP or the museloop CLI.
---

# MUSELOOP

MUSELOOP (CLI Agent Orchestrator) runs coding-agent CLIs (Kiro, Claude Code, Codex,
and others) as terminals inside tmux (or herdr, when `museloop config get terminal.backend` says
`herdr`), behind a local HTTP server, `museloop-server`. Agents in a session
delegate work to each other. You drive it with the `museloop` CLI.

Check where you are first. If `MUSELOOP_TERMINAL_ID` is set, MUSELOOP launched you and
your injected MUSELOOP skills apply (`museloop-worker-protocols`,
`museloop-supervisor-protocols`). This guide is for an agent outside MUSELOOP.

## Pick an entry point

- One task, wait for the answer: `museloop agent handoff`.
- A supervised multi-agent session you check on later: `museloop launch --headless`,
  then `museloop session`.
- A repeatable multi-step pipeline: `museloop workflow`. Ask the user before
  running one.
- Your host speaks MCP: `museloop-ops-mcp-server` exposes launch, send, status,
  output and shutdown tools.

## Preflight

1. Is the server up? `curl -sf http://localhost:9889/health`. If not, ask the
   user to run `museloop-server` in its own terminal. It runs in the foreground on
   127.0.0.1:9889 (`MUSELOOP_API_HOST` and `MUSELOOP_API_PORT` override). `museloop init` is
   optional; the server sets up its database and skills when it starts.
2. Pick a profile. `museloop profile list` shows installed profiles and
   `museloop profile find "<keywords>" --json` searches them. Built-ins include
   code_supervisor, developer and reviewer. Install one with
   `museloop install <name|path|url>`. A local profile with the same name as a
   built-in wins.
3. Pick a provider only if the user asked for one. Precedence: `--provider`,
   then the profile's `provider:` field, then `kiro_cli`. `museloop install --help`
   lists the provider IDs.

State lives under `~/.museloop/` (`MUSELOOP_HOME_DIR` relocates it).

## Delegate one task

```
museloop agent handoff <profile> "<task>" --working-directory '<abs path>' [--timeout 600] [--json]
```

This creates a worker, sends the task, blocks until the worker finishes,
prints its output, and deletes the worker. It works outside MUSELOOP by creating a
fresh session. The worker's terminal ID goes to stderr as soon as the worker
exists, so an interrupted handoff still leaves you a handle. Exit codes: 0
done, 1 failed or timed out, 130 interrupted.

To avoid blocking, add `--no-wait`, then poll with `museloop agent status <terminal_id>`,
read the output with `museloop agent result <terminal_id>`, and free the worker with
`museloop agent cancel --delete <terminal_id>`. `museloop agent assign` needs
`MUSELOOP_TERMINAL_ID`, so it does not work from outside MUSELOOP.

## Run a session

```
museloop launch --agents <profile> --headless --auto-approve --session-name <name> --working-directory '<abs path>' "<task>"
```

- `--headless` is required. Without it MUSELOOP attaches the session to your terminal.
- `--auto-approve` skips the confirmation prompt and leaves the tool policy as
  it is. Whether that policy is enforced depends on the provider; read the
  `Enforcement:` line that launch prints. `--yolo` removes every restriction;
  use it only when the user asks for it.
- With a task, launch waits for the provider to start and confirm delivery,
  then up to 300 s for the result, and prints it. `--async` returns once the
  server confirms delivery.
- Sessions are stored as `museloop-<name>`; MUSELOOP adds the prefix if you leave it out.
  Use the prefixed name in later commands.

Then use:

- `museloop session list`
- `museloop session status museloop-<name> [--workers] [--json]` (the conductor first;
  `--json` gives terminal IDs)
- `museloop session send museloop-<name> "<message>" [--async] [--timeout 300]` (send
  follow-ups to the conductor, not to its workers)

Terminal statuses: `unknown`, `idle`, `processing`, `completed`,
`waiting_user_answer`, `error`. Status is read from the screen, so check it
against the output tail; if they disagree, trust the output. A timeout is not a
failure: check the status before doing anything else, and never re-send the
same task.

## How delegation behaves

- A handoff worker is deleted on success, so looking it up afterwards returns
  not-found. That is expected.
- An assigned worker keeps running until it is deleted, and reports back
  through the inbox.
- Inbox messages are delivered only when the target is `idle` or `completed`.
- `museloop agent handoff --use-worktree` gives a worker its own git worktree under
  `<repo>/.museloop/worktrees/`. Deleting the terminal discards uncommitted
  changes in it.

## Side effects and safety

- MUSELOOP memory is delivered through prompts by default and does not write project
  files. The opt-in `memory.injection.write_project_files=true` compatibility
  mode may change `.claude/CLAUDE.md`, `AGENTS.md`, or `.kiro/steering/`,
  depending on the provider.
- Shut down only what you started: `museloop shutdown --session museloop-<name>`. Never
  run `museloop shutdown --all`. Do not send to or stop a session you did not
  launch without asking the user.
- These act immediately, with no confirmation prompt: `museloop shutdown`,
  `museloop agent cancel --delete`, `museloop worker release`, `museloop schedule remove`,
  `museloop skills remove`, `museloop memory compact`, `museloop memory import --conflict replace`,
  `museloop update`.
- Keep your own note of each session you launch (name, profile, directory,
  purpose). MUSELOOP does not record the purpose.

## Syntax and more

The installed CLI is the authority for syntax: run `museloop <group> --help`. Never
probe a mutating command by leaving out its arguments.

- `museloop agent`: delegate to and inspect workers
- `museloop session`, `museloop terminal`: drive sessions and individual terminals
- `museloop profile`, `museloop install`: find and install agent profiles
- `museloop workflow`: multi-step pipelines
- `museloop schedule`: scheduled flows (needs the server)
- `museloop config`, `museloop env`: settings and environment variables
- `museloop memory`, `museloop skills`: agent memory and the skill store
- `museloop fleet`, `museloop worker`: remote clusters
"""
