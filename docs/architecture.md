# Architecture

The platform keeps the upstream Go module name `museloop`, package boundaries and `MUSELOOP_` environment variables to reduce ongoing merge conflicts.

| Directory | Responsibility |
| --- | --- |
| `cmd/museloop` | API, worker or combined process |
| `cmd/museloop-runner` | Personal and pool execution machines |
| `cmd/museloop-mcp`, `cmd/museloop-gate-mcp` | Public MCP and structured gate results |
| `internal/engine` | LOOP graph, leases, scheduling, sandbox lifecycle and delivery. Ready branches execute together in the run workspace; rerunning one branch after a cancel restores cancelled siblings |
| `internal/repo` | SQLite persistence, one repository per business domain |
| `internal/httpapi` | HTTP/MCP handlers, one handler per business domain |
| `internal/runtime`, `internal/runner` | Executor protocols, credentials, isolation and artifacts |
| `internal/tracker` | Remote issue/PR adapters |
| `web` | Embedded upstream web interface, preferences and public sign-in |
| `migrations` | Explicit data migrations and optional public catalog |

The public edition adds account/password login and GitHub adapters. These feed the existing user, token, repository and delivery contracts; there is no separate public engine or in-memory production store. A remote repository identity beginning `github:` distinguishes GitHub owner/repository names from legacy tracker identities. The upstream `gongfengProjectId` JSON field carries this identity for compatibility.
