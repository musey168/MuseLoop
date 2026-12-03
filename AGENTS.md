# Repository Guidelines

MuseLoop is an agent automation hub: a deterministic kernel that receives events, dispatches work to
command-line agents, and only asks the owner when a decision is needed. Our work happens on `dev`;
releases ship from `stable`.

## Branch Model

- `upstream` — read-only mirror of `KKKKhazix/agent-autoloop` `main`, updated only by the sync workflow.
- `dev` — default branch, where all development and pull requests land.
- `stable` — release line; `vX.Y.Z` tags are cut from it and never moved.

Upstream tags live under `refs/upstream-tags/`; our release tags own `refs/tags/`. Fetch upstream without `--tags`.

## Project Structure & Module Organization

- `kernel/` — pure decision core (no clock, randomness, or IO); `protocol/` — event and rule schemas.
- `host/`, `worker/`, `cli/` — process wiring, job runner, and the command line.
- `plugins/<name>/` — event sources, agents, and channels; new integrations belong here.
- `tests/` — `node:test` suites; `sim/` — simulator and invariant checks.
- `docs/` — protocol and plugin docs; `docs/agents/` — engineering-skill config.
- `docs/conventions.md` — the detailed engineering conventions; `CONTRIBUTING.md` — how to contribute.

## Build, Test, and Development Commands

- `npm ci` — install dev dependencies (Node 24+); the project keeps zero runtime dependencies.
- `npm run typecheck` — strict TypeScript check, no emit.
- `npm run format:check` — Prettier check at 120 columns; `npm run format` rewrites.
- `npm run test:quick` — unit suites without the long simulation.
- `npm test` — full suite including the 200k-step simulation; run before merging.
- `npm run test:nightly` — deep checks: kills, mutations, benchmark.
- `sh scripts/install-smoke.sh` — install/uninstall smoke test in a temporary HOME.

## Coding Style & Naming Conventions

TypeScript with `strict: true`, two-space indent, Prettier-managed (double quotes, semicolons). Files are
camelCase (`runEvents.ts`), directories lowercase (`plugins/feishu/`). User-facing text is plain Chinese; code
comments are English and explain only what the code cannot show. Never add a runtime dependency.

## Testing Guidelines

Tests use the built-in `node:test` runner: one behavior per test, and each file opens with a comment naming the
failure it prevents. Write the failing test first, then the fix. `scripts/ci-scope.sh` decides how much of the
suite a change needs.

## Commit & Pull Request Guidelines

Commit subjects follow Conventional Commits in Chinese, e.g. `fix(cli): 缺少参数值时停止执行命令 (#453)`. Open
pull requests against `dev` and state the behavior change, how you verified it, and the compatibility impact.

## Engineering Flow

All work follows the matt-pocock skill chain: `wayfinder` → `to-spec` → `to-tickets` → `implement` (with `tdd`)
→ `code-review` → `retro`. Repo-specific skill configuration lives under `docs/agents/`.

## Agent skills

### Issue tracker

Issues and specs live in this repository's GitHub Issues, driven by the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical roles keep their default names: `needs-triage`, `needs-info`, `ready-for-agent`,
`ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout: `GLOSSARY.md` at the root plus `docs/adr/`. See `docs/agents/domain.md`.
