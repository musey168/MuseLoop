---
sidebar_position: 1
---

# CLI Commands

Complete reference for all museloop CLI commands.

## Global Options

```bash
museloop [command] --help    # Show help for any command
museloop --version           # Show version
```

## Entry Points

| Binary | Description |
|--------|-------------|
| `museloop` | Main CLI |
| `museloop-server` | API server (default port 9889) |
| `museloop-mcp-server` | MCP server |
| `museloop-ops-mcp-server` | Ops MCP server |

## Command Overview

| Command | Description |
|---------|-------------|
| `museloop launch` | Launch a session with an agent profile |
| `museloop session` | Manage museloop sessions (list, status, send) |
| `museloop shutdown` | Shutdown sessions |
| `museloop profile` | Manage agent profiles (list, show, find, validate, remove, templates, create) |
| `museloop schedule` | Manage scheduled flows (add, list, remove, disable, enable, run) |
| `museloop config` | Configuration management |
| `museloop init` | Initialize museloop |
| `museloop install` | Install agent profiles |
| `museloop env` | Environment management |
| `museloop mcp-server` | Start MCP server inline |
| `museloop info` | Show system info |
| `museloop memory` | Memory management |
| `museloop skills` | Skills management |
| `museloop terminal` | Terminal management |
| `museloop workflow` | Workflow management |
| `museloop update` | Update museloop to the latest version |
| `museloop decisions` | Manage launch decisions (status, set, tier, off, enable, list, match, …) |
| `museloop fleet` | Inspect and tear down a *remote* fleet's workers (status, shutdown) |
| `museloop worker` | Talk to one worker in a remote fleet (list, status, send, sessions, attach, logs, release) |
| `museloop flow` | **[Deprecated]** Alias for `schedule` |

Every command in this table acts on this machine — its `museloop-server`, its config, or its sessions — except `museloop fleet` and `museloop worker`, which address a remote cluster through that cluster's worker broker. Those two are configured entirely by environment and never fall back to the local server.

---

## museloop launch

Launch a session with an agent profile. This is the primary command for starting agent work.

```bash
museloop launch [MESSAGE] --agents PROFILE [OPTIONS]
```

### Options

| Option | Description |
|--------|-------------|
| `--agents TEXT` | Agent profile to launch **(required)** |
| `--session-name TEXT` | Name of the session (default: auto-generated) |
| `--headless` | Launch in detached mode (no interactive terminal) |
| `--provider TEXT` | Provider to use (default: profile provider or `kiro_cli`) |
| `--engine [v2\|v3\|kas]` | Kiro engine (`kiro_cli` only; default: the profile's engine, else `v2`; `kas` is an alias of `v3`). v3 is in preview: see [Kiro v3](https://github.com/musey168/museloop/blob/main/docs/kiro-cli.md#kiro-v3-preview) |
| `--allowed-tools TEXT` | Override allowedTools (repeatable) |
| `--async` | Send message and return immediately |
| `--auto-approve` | Skip confirmation prompt |
| `--yolo` | **[DANGEROUS]** Unrestricted tool access |
| `--working-directory TEXT` | Working directory (default: current directory) |
| `--memory` | Also launch a memory_manager terminal |
| `--env KEY=VALUE` | Forward environment variable to session (repeatable) |

### Examples

```bash
# Launch with a profile and an initial message
museloop launch "Fix the failing tests in src/" --agents code-reviewer

# Launch in headless (detached) mode
museloop launch "Run the full test suite" --agents test-runner --headless

# Launch with a custom session name
museloop launch "Deploy to staging" --agents deployer --session-name staging-deploy

# Launch with a specific provider
museloop launch "Refactor the auth module" --agents refactorer --provider claude_code

# Launch with environment variables forwarded
museloop launch "Build the project" --agents builder --env AWS_REGION=us-west-2 --env STAGE=beta

# Launch asynchronously (fire and forget)
museloop launch "Generate weekly report" --agents reporter --async

# Launch with memory manager
museloop launch "Research this codebase" --agents explorer --memory
```

---

## museloop session

Manage active museloop sessions.

:::note[Session names include the `museloop-` prefix]
`museloop launch --session-name my-session` creates a session named `museloop-my-session`.
The subcommands below take the full prefixed name; `museloop session list` shows the
exact values.
:::

### museloop session list

List all active sessions.

```bash
museloop session list [--json]
```

| Option | Description |
|--------|-------------|
| `--json` | Output in JSON format |

### museloop session status

Show status of a specific session.

```bash
museloop session status SESSION_NAME [--terminal ID] [--workers] [--json]
```

| Option | Description |
|--------|-------------|
| `--terminal ID` | Show status of a specific terminal within the session |
| `--workers` | Include worker status |
| `--json` | Output in JSON format |

### museloop session send

Send a message to a running session.

```bash
museloop session send SESSION_NAME MESSAGE [--terminal ID] [--async] [--timeout N]
```

| Option | Description |
|--------|-------------|
| `--terminal ID` | Target a specific terminal within the session |
| `--async` | Send and return immediately without waiting for response |
| `--timeout N` | Timeout in seconds to wait for response |

### Examples

```bash
# List all sessions
museloop session list

# List sessions in JSON format
museloop session list --json

# Check status of a session
museloop session status museloop-my-session

# Check status including workers
museloop session status museloop-my-session --workers

# Send a follow-up message to a session
museloop session send museloop-my-session "Now run the integration tests"

# Send a message to a specific terminal
museloop session send museloop-my-session "Check the logs" --terminal a1b2c3d4

# Send asynchronously
museloop session send museloop-my-session "Generate the report" --async

# Send with a timeout
museloop session send museloop-my-session "Run benchmarks" --timeout 300
```

---

## museloop shutdown

Shutdown one or all sessions.

```bash
museloop shutdown --all
museloop shutdown --session NAME
```

| Option | Description |
|--------|-------------|
| `--all` | Shutdown all active sessions |
| `--session NAME` | Shutdown a specific session by name |

### Examples

```bash
# Shutdown all sessions
museloop shutdown --all

# Shutdown a specific session
museloop shutdown --session museloop-staging-deploy
```

---

## museloop profile

Manage agent profiles. Profiles define agent behavior, tools, and configuration.

### museloop profile list

List all installed profiles.

```bash
museloop profile list
```

### museloop profile show

Display the full contents of a profile.

```bash
museloop profile show NAME_OR_PATH
```

### museloop profile validate

Validate a profile for correctness.

```bash
museloop profile validate NAME_OR_PATH
```

### museloop profile remove

Remove an installed profile.

```bash
museloop profile remove NAME [-y]
```

| Option | Description |
|--------|-------------|
| `-y` | Skip confirmation prompt |

### museloop profile find

Search profiles by keyword.

```bash
museloop profile find QUERY [--limit N] [--json]
```

| Option | Description |
|--------|-------------|
| `--limit N` | Maximum results to return (default: 10) |
| `--json` | Output in JSON format |

### museloop profile templates

List available profile templates.

```bash
museloop profile templates
```

### museloop profile create

Create a new profile from a template.

```bash
museloop profile create --template NAME --config FILE [--output-dir DIR]
```

| Option | Description |
|--------|-------------|
| `--template NAME` | Template to base the profile on, namespaced e.g. `aws/sqs-monitor` **(required)**. Run `museloop profile templates` to list. |
| `--config FILE` | Configuration file for profile creation **(required)** |
| `--output-dir DIR` | Directory to write the profile to |

### Examples

```bash
# List all installed profiles
museloop profile list

# Show a profile's configuration
museloop profile show code-reviewer

# Validate a profile file
museloop profile validate ./my-profile.md

# List available templates
museloop profile templates

# Create a new profile from a template
museloop profile create --template aws/sqs-monitor --config ./my-config.json

# Create a profile with a custom output directory
museloop profile create --template aws/stepfunction --config ./config.json --output-dir ./agents

# Remove a profile (with confirmation)
museloop profile remove old-profile

# Remove a profile without confirmation
museloop profile remove old-profile -y
```

---

## museloop schedule

Manage scheduled flows. Flows are automated sequences of agent operations that can run on a schedule.

### museloop schedule add

Add a new scheduled flow from a file.

```bash
museloop schedule add FILE_PATH
```

### museloop schedule list

List all scheduled flows.

```bash
museloop schedule list
```

### museloop schedule remove

Remove a scheduled flow.

```bash
museloop schedule remove NAME
```

### museloop schedule disable

Disable a scheduled flow (keeps configuration but stops execution).

```bash
museloop schedule disable NAME
```

### museloop schedule enable

Re-enable a disabled scheduled flow.

```bash
museloop schedule enable NAME
```

### museloop schedule run

Manually trigger a scheduled flow.

```bash
museloop schedule run NAME
```

### Examples

```bash
# Add a new scheduled flow
museloop schedule add ./flows/nightly-tests.md

# List all scheduled flows
museloop schedule list

# Manually run a flow
museloop schedule run nightly-tests

# Disable a flow temporarily
museloop schedule disable nightly-tests

# Re-enable it
museloop schedule enable nightly-tests

# Remove a flow entirely
museloop schedule remove nightly-tests
```

---

## museloop config

Configuration management for museloop settings.

```bash
museloop config
```

---

## museloop init

Initialize museloop in the current directory or environment.

```bash
museloop init
```

---

## museloop install

Install an agent profile. `AGENT_SOURCE` is required and may be a built-in
profile name, a local `.md` path, or a URL on an allowlisted host
(`github.com`, `raw.githubusercontent.com` by default).

```bash
museloop install AGENT_SOURCE [--provider PROVIDER] [--env KEY=VALUE] [--engine v2|v3|kas]
```

| Option | Description |
|--------|-------------|
| `--provider PROVIDER` | Provider to install for. Precedence: this flag, then the profile's `provider:` frontmatter, then `kiro_cli` |
| `--env KEY=VALUE` | Substitute a value into `${VAR}` placeholders in the profile (repeatable) |
| `--engine [v2\|v3\|kas]` | Kiro engine the agent file is for (`kiro_cli` only; `kas` is an alias of `v3`). `v3` writes one universal file both engines load; `v2` writes a v2-only file. Default: the profile's engine, else the installed file's format |

```bash
# Install a built-in profile
museloop install code_supervisor

# Install from a local file
museloop install ./my-agent.md

# Install for a specific provider
museloop install developer --provider claude_code

# Install a Kiro agent for the v3 engine (preview)
museloop install reviewer --provider kiro_cli --engine v3
```

---

## museloop update

Update museloop to the latest version. Automatically detects how museloop was installed (git, PyPI registry, or local) and runs the appropriate upgrade command.

```bash
museloop update
```

### Behavior by install method

| Install source | What `museloop update` does |
|----------------|------------------------|
| PyPI (`uv tool install museloop`) | Runs `uv tool upgrade museloop` |
| PyPI with version pin (`==2.3.0`, `<3.0`) | Runs `uv tool install 'museloop[<extras>]@latest' --upgrade --with …` (unpins, and passes museloop's extras and each `--with` package back), or stops before uv runs when it cannot carry one |
| Git (`uv tool install git+...`) | Runs `uv tool upgrade museloop --reinstall` |
| Local directory / editable | Prints guidance (cannot auto-update a local install) |

After updating, restart any running `museloop-server` to pick up the new version.

Packages you added to museloop's tool environment with `--with`, such as a decider, are kept by the
unpinned PyPI path and the git path, where uv reuses its install receipt. The version-pinned
path writes a new receipt, so `museloop update` passes museloop's extras and each recorded package back.
It exits non-zero before uv runs, and prints the receipt path with a command to finish by hand,
when it cannot do that: a git, URL, editable or marker entry, a wheel or directory that is gone,
or index settings recorded while any package is carried. A local install prints guidance and
carries nothing. Check your packages after an update; see
[the setup runbook](https://github.com/musey168/museloop/blob/main/docs/ephemeral-agents-agent-setup.md#3-install-the-decider-into-the-servers-python).

### Examples

```bash
# Update museloop
museloop update

# If installed from git, it will fetch the latest commits:
# $ uv tool upgrade museloop --reinstall
```

---

## museloop decisions

Manage launch decisions: whether a decider may choose a delegated agent's model size, effort or
CLI. Every decision point is off by default. See
[Launch decisions](https://github.com/musey168/museloop/blob/main/docs/decisions.md)
for what each point does and what a decider receives.

| Subcommand | What it does |
|------------|--------------|
| `status` | Show effective local settings, installed deciders and their recent outcomes |
| `set POINT STATE [--decider NAME]` | Set `model.route`, `effort.route`, `provider.route` or `task.features` to `off`, `shadow` or `on` |
| `off` | Turn every point off and wait for in-flight decider requests |
| `enable NAME` / `disable NAME` / `show NAME` | Run an installed decider's consent, revoke or status command (consent needs an interactive terminal) |
| `tier PROVIDER TIER [MODEL] [--unset]` | Map a provider's `small`, `medium` or `large` tier to a model id |
| `table POINT OPTION --profile NAME \| --role NAME` | Set the built-in `fixed_table` decider's answer |
| `exclude --add NAME \| --remove NAME` | Keep an installed profile on its own model |
| `tune [--on-timeout-ms N] [--threshold X] [--retention-days N]` | Change the timeout, confidence threshold or record retention |
| `list [--point P] [--since T] [--limit N]` | List content-free decision records, newest first |
| `purge [--before T \| --all] [--rotate-key]` | Delete records, optionally rotating the hash key |
| `match show \| check \| explain` | Show, check and explain the local model catalog |

```bash
museloop decisions status
museloop decisions set model.route shadow --decider fixed_table
museloop decisions off
```

---

## museloop env

Manage environment settings for museloop sessions.

```bash
museloop env
```

---

## museloop mcp-server

Start an MCP server inline (within the current process).

```bash
museloop mcp-server
```

---

## museloop info

Display information about the current museloop session (database path, active session context). For version info, use `museloop --version`.

```bash
museloop info
```

---

## museloop memory

Memory management for agent sessions.

```bash
museloop memory
```

---

## museloop skills

Skills management for agent capabilities.

```bash
museloop skills
```

---

## museloop terminal

Terminal management for multi-terminal sessions.

```bash
museloop terminal
```

---

## museloop workflow

Workflow management for complex multi-step operations.

```bash
museloop workflow
```

---

## museloop fleet

Inspect and tear down a museloop fleet's workers. A *fleet* is a cluster that runs one
agent per worker, each with its own `museloop-server`; these commands reach it through
the fleet's worker broker over HTTP and know nothing about Kubernetes.

Both `museloop fleet` and `museloop worker` read the same two variables and take no other
configuration:

```bash
export MUSELOOP_ELASTIC_BROKER_URL=http://127.0.0.1:9890   # a port-forward is enough
export MUSELOOP_ELASTIC_BROKER_TOKEN=...
```

Without both, every subcommand exits with `No fleet configured.` — neither group
ever falls back to the `museloop-server` on this machine. See
[Environment Variables](environment-variables.md#remote-fleets-env-var-only).

:::warning[`museloop shutdown` and `museloop fleet shutdown` are different commands]
`museloop shutdown` stops tmux sessions on **this machine**. `museloop fleet shutdown`
releases workers in a **remote cluster**, and the agent sessions inside them go
with the workers.
:::

### museloop fleet status

Summarise the fleet: whether the broker is reachable, and what it is holding.

```bash
museloop fleet status [--json]
```

| Option | Description |
|--------|-------------|
| `--json` | Output in JSON format |

A settled count is not an error count. `completed` and `released` are the normal
end of a task; `terminated`, `failed` and `expired` are the three the broker
records a reason for, and `museloop worker list --all` prints those reasons.

### museloop fleet shutdown

Release every live worker in the fleet.

```bash
museloop fleet shutdown [--yes] [--json]
```

| Option | Description |
|--------|-------------|
| `--yes`, `-y` | Skip the confirmation prompt |
| `--json` | Output in JSON format (requires `--yes`) |

This deletes the workers and their sessions; nothing is resumable afterwards. It
does **not** touch the supervisor, the panel, or the cluster itself — those are
deployed and removed by the cluster's own manifests, so this command cannot leave
you without the fleet you would use to make new workers.

`--json` cannot ask for confirmation without corrupting its own output, so it
requires `--yes`; the two together are the only unattended form. The exit code is
non-zero if any worker could not be released, in both modes.

### Examples

```bash
# Is the broker there, and what is it holding?
museloop fleet status

# Release everything, interactively
museloop fleet shutdown

# Release everything from a script, and fail the step if any worker survived
museloop fleet shutdown --yes --json
```

---

## museloop worker

Inspect and talk to one worker in a remote fleet. These are `museloop session`'s verbs
pointed at a single worker, and they name no scheduler: a worker is addressed the
same way whatever the fleet runs it as. Configuration is the two variables under
[`museloop fleet`](#museloop-fleet).

### museloop worker list

List the workers the broker knows about.

```bash
museloop worker list [--all] [--json]
```

| Option | Description |
|--------|-------------|
| `--all` | Include settled leases and the reason each settled |
| `--json` | Output in JSON format |

Settled leases are hidden by default and are the interesting rows when a
delegation claimed success and produced nothing: the broker's ledger records why
a worker is gone, which a deleted pod cannot answer and the supervisor's own
transcript does not contain.

### museloop worker status

Show a worker's lease and what its agent is doing.

```bash
museloop worker status WORKER_ID [--json]
```

| Option | Description |
|--------|-------------|
| `--json` | Output in JSON format |

Two sources, and both are needed: the lease says whether the cluster still
considers the worker alive, the terminal says whether the agent inside it is
working. They disagree in exactly the case worth catching — a Ready pod whose
agent finished minutes ago without saying so.

### museloop worker send

Send a message to a worker's agent and print its reply.

```bash
museloop worker send WORKER_ID MESSAGE [--async] [--timeout N]
```

| Option | Description |
|--------|-------------|
| `--async` | Send and return immediately, without waiting for the reply |
| `--timeout N` | Seconds to wait for the agent to finish (default 300; ignored with `--async`) |

Done-detection is the same logic a local `museloop session send` uses, with the status
read through the broker rather than re-implemented, so a worker running a provider
that idles mid-turn is not reported as hung.

### museloop worker sessions

List the sessions and terminals inside a worker.

```bash
museloop worker sessions WORKER_ID [--json]
```

| Option | Description |
|--------|-------------|
| `--json` | Output in JSON format |

### museloop worker attach

Talk to a worker's agent turn by turn until you exit.

```bash
museloop worker attach WORKER_ID
```

### museloop worker logs

Print a worker's container log — the smallest thing that makes a worker which
failed to boot diagnosable without handing the caller `kubectl`.

```bash
museloop worker logs WORKER_ID [-n LINES] [-f]
```

| Option | Description |
|--------|-------------|
| `-n`, `--tail LINES` | Lines to show (default 200) |
| `-f`, `--follow` | Stream new lines as they arrive |

### museloop worker release

Release one worker, deleting it and the session it was running.

```bash
museloop worker release WORKER_ID
```

### Examples

```bash
# What is live right now?
museloop worker list

# Why did that worker disappear?
museloop worker list --all

# Ask one worker a question and wait for its answer
museloop worker send a1b2c3d4 "summarise what you changed"

# Fire and forget
museloop worker send a1b2c3d4 "keep going" --async

# Follow a worker that never became ready
museloop worker logs a1b2c3d4 -f

# Hand one worker back without touching the rest of the fleet
museloop worker release a1b2c3d4
```

---

## Providers

museloop supports multiple agent providers. Specify a provider with the `--provider` flag on `museloop launch`.

| Provider | Description |
|----------|-------------|
| `kiro_cli` | Kiro CLI (default) |
| `claude_code` | Claude Code |
| `codex` | OpenAI Codex |
| `kimi_cli` | Kimi CLI |
| `copilot_cli` | GitHub Copilot CLI |
| `opencode_cli` | OpenCode CLI |
| `omp` | Oh My Pi |
| `hermes` | Hermes |
| `cursor_cli` | Cursor CLI |
| `antigravity_cli` | Antigravity CLI |

### Example

```bash
# Launch with Claude Code as the provider
museloop launch "Analyze this codebase" --agents analyst --provider claude_code

# Launch with Codex
museloop launch "Write unit tests" --agents test-writer --provider codex
```

---

## Deprecated Commands

| Command | Replacement |
|---------|-------------|
| `museloop flow` | Use `museloop schedule` instead |
