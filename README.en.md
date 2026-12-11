# museloop

A local-first scheduling layer for coding agents: it watches the board, picks up tasks,
hands them to the Codex CLI inside isolated git worktrees, then verifies the result,
opens the pull request, handles the feedback, and moves on to the next task.

中文版：[README.md](README.md)

## Current status

**The specification is final; no implementation code yet.** The repository currently holds
documentation and the directory skeleton only.

| Phase | Content |
|---|---|
| Specification | Done, see [docs/规格-总览.md](docs/规格-总览.md) |
| 1. Core loop | Not started: storage, issue model, GitHub/GitLab adapters, claiming & leases, hard dispatch, worktree isolation, app-server driver |
| 2. Verification & feedback | Four verification layers, seven reaction kinds, human gates, review inbox |
| 3. UI & ledger | Dashboard, JSON API, OpenAPI, Prometheus, cost ledger |
| 4. Orchestration | Soft dispatch, scheduled jobs, roles, conditional routing, conversational start, LOOP templates |
| 5. Completion & production | Remaining five task sources, crash recovery, packaging & docs |

## Shape

```
   GitHub/GitLab/...  ──┐
   File-based / board  ──┤
                        ▼
              ┌─────────────────┐
              │  museloop 引擎  │  dispatch · isolate · verify · feedback
              └────┬───────┬────┘
                   │       │ HTTP
                   ▼       ▼
         codex app-server  127.0.0.1:7878
         (resident, thread = session)  dashboard / API / /metrics
                   │
                   ▼
         ~/Desktop/mwt/<issue-id>   ← git worktree
```

## Highlights

- **Local-first, single binary**: no Docker, no always-on database server; uses the git,
  codex CLI and ssh/gh already on your machine.
- **Real isolation**: one `git worktree` per issue, with four lifecycle hooks for external actions.
- **Feedback-driven**: a red CI run, an unfinished review or a merge conflict sends the agent
  back on its own — nobody has to nudge it.
- **Traceable**: SQLite (WAL) records the whole chain: who claimed what, what ran, what it cost.
- **Clear human boundary**: agents never block waiting for input; anything needing you lands
  in the review inbox.

## Commands

The CLI is `musey` (the product is museloop; the command takes the author name).

| Command | Purpose |
|---|---|
| `musey init` | Generate the two-layer configuration skeleton |
| `musey serve` | Start the engine |
| `musey doctor` | Health check |
| `musey status` | Engine status |
| `musey issue list\|show\|add\|claim\|release\|dispatch` | Issues |
| `musey run list\|show\|watch` | Runs |
| `musey say "<one sentence>"` | Start a task conversationally |
| `musey inbox list\|approve\|reject\|rerun` | Review inbox |
| `musey cost report` | Cost report |
| `musey upgrade` | Check for a new release |

Full table: [docs/规格-接口.md](docs/规格-接口.md).

## Documentation

| File | Content |
|---|---|
| [docs/规格-总览.md](docs/规格-总览.md) | Scope, components, five delivery phases, hard constraints, non-goals |
| [docs/功能规格.md](docs/功能规格.md) | Feature-by-feature specification and acceptance criteria |
| [docs/规格-架构.md](docs/规格-架构.md) | Components, directory layout, key sequences, concurrency model |
| [docs/规格-数据表.md](docs/规格-数据表.md) | SQLite tables and indexes |
| [docs/规格-接口.md](docs/规格-接口.md) | CLI commands, HTTP endpoints, Prometheus metrics, OpenAPI |
| [docs/规格-界面.md](docs/规格-界面.md) | Dashboard pages |
| [docs/功能选型.md](docs/功能选型.md) | Which feature came from Sortie and which from LoopForge |
| [docs/adr/](docs/adr/) | Architecture decision records |
| [GLOSSARY.md](GLOSSARY.md) | Glossary |

## Credits

The feature design draws on three open-source projects; code and specifications are handled
under their respective licenses:

- [Sortie](https://github.com/sortie-ai/sortie) (Apache-2.0) — feedback reactions, Codex
  protocol integration, cost brakes
- [LoopForge](https://github.com/Tencent/LoopForge) (MIT) — flow orchestration, roles,
  human gates, approval inbox
- [OpenAI Symphony](https://github.com/openai/symphony) (Apache-2.0) — the orchestration loop
  specification, the in-repo policy file (its `WORKFLOW.md` ↔ our repo-level `museloop.yaml`)
  and its observability requirements. It ships an Elixir reference implementation; we adopt
  it as a specification reference only, not as a feature source.

Reference checkouts live at `~/Desktop/museloop-ref/` and are read-only. Attribute any
reused specification or logic as their licenses require.

## License

MIT, see [LICENSE](LICENSE). Author: musey.
