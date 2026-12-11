# Control Planes

museloop has four inbound management surfaces and one outbound extension surface.
The right choice depends on who initiates the action and which transport that
caller can use — and, for one of them, on whether the sessions being managed are
on this machine at all.

## Surfaces at a glance

| Surface | Direction | Caller | Transport | Best for |
|---|---|---|---|---|
| [Web UI](web-ui.md) | Inbound | Human operator | HTTP and WebSocket | Interactive browser management |
| `museloop session` and the [session-management skill](../skills/museloop-session-management/SKILL.md) | Inbound | Human, script, CI job, or shell-capable agent | Shell to HTTP | Portable automation and one-off commands |
| `museloop-ops-mcp` | Inbound | External MCP-capable agent | MCP stdio to HTTP | Typed fleet-management tools |
| `museloop fleet` and `museloop worker` | Inbound | Human or script, from outside the cluster | Shell to HTTP, through a worker broker | Managing agents that run somewhere else |
| [Event Plugins](plugins.md) | Outbound | `museloop-server` | Python hooks to an external destination | Notifications, audit records, and observability |

These surfaces manage museloop from outside a session. The separate
`museloop-mcp-server` is an orthogonal, in-session surface through which museloop agents
coordinate with tools such as `handoff`, `assign`, and `send_message`. See the
[core MCP tools](../skills/museloop-supervisor-protocols/SKILL.md#core-mcp-tools)
and the guide to
[choosing between assign and handoff](../skills/museloop-supervisor-protocols/SKILL.md#choosing-between-assign-and-handoff).

## Inbound and outbound traffic

The Web UI, shell CLI, and `museloop-ops-mcp` send management requests into museloop.
Event plugins receive events from museloop and send them outward. A bidirectional
integration therefore needs both an inbound command path and an outbound
event plugin.

All inbound surfaces ultimately use the HTTP API. See the
[API overview](api.md) for route families and generated OpenAPI for individual
HTTP operations. For every surface but one that API is the `museloop-server` on this
machine; `museloop fleet` and `museloop worker` reach the same routes on a *remote*
`museloop-server`, one per agent, through a broker.

## Web UI

The browser dashboard is bundled with `museloop-server` and is the simplest surface
for interactively inspecting sessions and terminals. Its setup, remote-access,
and frontend-development details live in the [Web UI guide](web-ui.md).
To see and steer sessions from the Kiro Crew dashboard instead, use the museloop
Shelf App described in the [Kiro Crew guide](kiro-crew.md).

## Shell CLI

Use `museloop session` commands for scripts, CI, cron, or any caller that can execute
shell commands. `museloop launch` creates sessions and `museloop shutdown` removes them.
`museloop --skill` prints the agent-facing operating guide (preflight, launch, session
commands, statuses, delegation, and safety), and `museloop <group> --help` gives exact
syntax. The [session-management skill](../skills/museloop-session-management/SKILL.md)
adds profile discovery and worker communication.

For in-session delegation, `museloop agent assign --description "Review tests"` and
`museloop agent handoff --description "Review tests"` optionally label the new worker's
responsibility. The in-session MCP tools `assign`, `handoff`, and `assign_elastic`
accept the same optional `description` parameter. It is set on creation,
normalized, and truncated to 64 Unicode code points; later tasks and terminal
reuse do not overwrite it. Operators can edit it in Home or Agents. See the
[canonical description contract](api.md#terminal-descriptions) for normalization,
omission versus `null`, editing, and idempotency.

`museloop agent assign`, `museloop agent handoff` and `museloop agent send-message` take the
task text as a positional argument or, for anything longer than a shell argument
comfortably holds, from `--message-file PATH` (`-` reads stdin). The file is read
as UTF-8 and exactly one trailing newline is dropped, so a file written by an
editor sends the same text as the quoted argument would. The two forms are
mutually exclusive, and one is required:

```bash
museloop agent handoff reviewer --message-file review-task.md --json
git diff | museloop agent send-message --message-file - --to "$SUPERVISOR_TERMINAL_ID"
```

## Remote fleets

`museloop fleet` and `museloop worker` manage agents that are not on this machine. Every
other surface here addresses the `museloop-server` beside it; these two address a
cluster, where each agent has a `museloop-server` of its own inside its own pod.

One distinction is worth keeping straight because two commands are one word
apart and neither can do the other's job. `museloop shutdown` removes sessions on
this machine. `museloop fleet shutdown` releases workers in a cluster, and the
sessions inside them go with the workers.

In museloop docs, "fleet" names three different things: the machines coordinated by
`examples/fleet` (`fleet.json`, `museloop-ops-mcp`), the Kubernetes worker cluster that
`museloop fleet` manages through a worker broker, and the sessions and terminals one
`museloop-server` can see (the AG-UI "fleet snapshot"). Only the second is meant in
this section.

Two variables are the whole configuration:

```bash
export MUSELOOP_ELASTIC_BROKER_URL=http://127.0.0.1:9890   # a port-forward is enough
export MUSELOOP_ELASTIC_BROKER_TOKEN=...
museloop fleet status
```

`museloop fleet status` summarises the fleet and `museloop fleet shutdown` empties it.
`museloop worker list` names the workers, and the per-worker verbs — `status`, `send`,
`sessions`, `attach`, `logs`, `release` — are `museloop session`'s verbs pointed at
one of them. Note that the broker's lease record is what `list` reads, so it
also answers the question a deleted pod cannot: why a worker is gone.

The cluster side is a reference implementation rather than part of museloop: the
commands speak four HTTP routes and know nothing about Kubernetes, so any
scheduler that serves those routes can be driven by them. See
[`examples/museloop-clusters/kubernetes/eks/`](../examples/museloop-clusters/kubernetes/eks/)
for the broker, the manifests, and the contract itself.

## `museloop-ops-mcp` server

`museloop-ops-mcp` exposes operations such as profile installation, session launch,
and session inspection as typed MCP tools. Use it when a primary agent outside
museloop already speaks MCP and benefits from tool discovery and structured
arguments. The server forwards operations to a running `museloop-server`; it does
not replace the in-session `museloop-mcp-server`.

Start `museloop-server` before the MCP server. By default, both use
`http://localhost:9889`; when museloop uses a custom endpoint, set `MUSELOOP_API_HOST` and
`MUSELOOP_API_PORT` in the MCP server environment to match it.

For Claude Code, add this stdio server to `.mcp.json`:

```json
{
  "mcpServers": {
    "museloop-ops-mcp": {
      "command": "uvx",
      "args": [
        "--from",
        "git+https://github.com/musey168/museloop.git@main",
        "museloop-ops-mcp-server"
      ]
    }
  }
}
```

This is the operator setup: the client runs outside museloop, the server sees no
`MUSELOOP_TERMINAL_ID`, and no grant is needed. A `museloop-ops-mcp-server` process that
does see `MUSELOOP_TERMINAL_ID` (one started inside a museloop terminal) is gated on that
terminal's allowlist and needs `@museloop-ops-mcp-server`; see
[Tool Restrictions](tool-restrictions.md#museloop-ops-mcp-server-gates-the-operations-control-plane-separately).

For other MCP clients, configure the equivalent stdio command:

```bash
uvx --from git+https://github.com/musey168/museloop.git@main museloop-ops-mcp-server
```

The current tools are grouped by purpose:

- Profiles: `list_profiles`, `get_profile_details`, `install_profile`
- Launch and messaging: `launch_session`, `send_session_message`
- Terminal inspection: `read_session_output`, `get_terminal_status`,
  `get_terminal_output`
- Session lifecycle: `list_sessions`, `get_session_info`, `shutdown_session`

Installed [plugins](plugins.md#mcp-tool-surfaces) can register additional tools on this
server through `on_mcp_server`, the same hook `museloop-mcp-server` honours.

`launch_session` returns the resolved `provider` alongside `session_name` and
`terminal_id`, so a caller can confirm a worker landed on the provider it asked
for before sending work. museloop stores session names with a `museloop-` prefix
(`launch_session(session_name="acc-1")` creates `museloop-acc-1`); the name-taking
tools accept either the stored name or the bare name you passed at launch.

MCP tool discovery is authoritative for clients. The declarations in
[`ops_mcp_server/server.py`](../src/museloop/ops_mcp_server/server.py)
are the source of truth when the server surface changes.

For a runnable walkthrough of the full lifecycle — discover, launch, poll for
readiness, follow up, read output, shut down — see
[`examples/ops-mcp/`](../examples/ops-mcp/). It also documents the boundary
between this external plane and in-session orchestration, and the readiness
polling that `launch_session` requires because it returns before the provider is
up.

Choose the surface by caller:

| Caller | Preferred surface |
|---|---|
| Human in a browser | Web UI |
| Human in the Kiro Crew dashboard or a Kiro Crew chat | [museloop Shelf](kiro-crew.md) |
| Shell script, CI step, or cron job | `museloop session` |
| External MCP-capable agent | `museloop-ops-mcp` |
| Agent that can execute shell but not MCP | `museloop session` through the skill |
| Operator of agents running in a cluster | `museloop fleet` and `museloop worker` |
| Custom application | [HTTP API](api.md) |

## Outbound event plugins

Event plugins are Python extensions loaded by `museloop-server`. They subscribe to
lifecycle and message events and can forward those events to chat systems,
logs, metrics, or other destinations. They are event consumers, not an inbound
management protocol. They are unrelated to [Agent Plugins](agent-plugins.md),
which are portable packages of skills and MCP servers.

The [event plugins guide](plugins.md) owns installation, supported events,
troubleshooting, and authoring. The
[`museloop-event-plugin` skill](../skills/museloop-event-plugin/SKILL.md) provides guided
scaffolding.

## Related reading

- [Web UI](web-ui.md)
- [Kiro Crew and the museloop Shelf](kiro-crew.md)
- [HTTP API and PTY WebSocket](api.md)
- [Event Plugin guide](plugins.md)
- [Session-management skill](../skills/museloop-session-management/SKILL.md)
- [In-session MCP tools](../skills/museloop-supervisor-protocols/SKILL.md#core-mcp-tools)
- [Assign and handoff selection](../skills/museloop-supervisor-protocols/SKILL.md#choosing-between-assign-and-handoff)
