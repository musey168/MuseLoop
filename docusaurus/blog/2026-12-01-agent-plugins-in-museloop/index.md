---
title: "Agent Plugins in museloop: what exists, and a worked example on two agent CLIs"
authors: [plauzy]
date: 2026-12-01
tags: [deep-dive]
description: "What Agent Plugins 1.0.0 is, what museloop has merged for it, and an attempted three-way comparison on one machine of giving two agent CLIs the same skills and MCP server, with its limits."
---

museloop is an open-source tool for engineers who run several AI coding CLIs as a team. Every agent CLI has its own plugin format, skills layout, hooks and MCP settings, and each one changes on its own release schedule. Before agents from two vendors can work together, someone has to bridge that gap by hand, and redo it whenever a CLI changes.

I work on museloop because I expect agents from different vendors to check each other and reach answers that no single vendor's agents reach alone. A model grading its own output [rates it too well](https://arxiv.org/abs/2410.21819); while I wrote these posts, reviewers on another model family caught claims the drafting model had stated with confidence.

That needs three things at once: diversity, real CLIs from different vendors; capability, each CLI at full strength with its own login and tools; and standardization, the same skills and MCP servers reaching all of them. museloop supplies the first two. [Agent Plugins 1.0.0](https://agent-plugins.org/specification) is the third: one open package of skills and MCP server settings that every CLI supporting it installs the same way, with [client extensions](https://agent-plugins.org/plugin-authors/client-extensions) for whatever stays vendor-specific. museloop has a [client](https://agent-plugins.org/client-implementers/implement-an-agent-plugins-client) for it, which I wrote. [The companion post](../2026-12-01-mcp-apps-ag-ui-agent-plugins/index.md) tells what went wrong while writing about it; this one is the how-to.

{/* truncate */}

![museloop as the harness between a person and real provider CLIs, with Agent Plugins highlighted among its three protocols](./d2-building-blocks-agent-plugins.svg)
*Where Agent Plugins sits. The diagrams in this post are drawn for it; they are not recordings.*

:::tip[TL;DR]

- What it is: one package of skills and MCP server settings, installed the same way on every agent CLI that supports the format.
- Why it matters: museloop runs real CLIs from different vendors, each at full strength; a package gives supported CLIs the same skills.
- Try it: install museloop's `museloop` package from the Claude Code or Codex marketplace, or run `museloop plugin add` with `MUSELOOP_AGENT_PLUGINS_ENABLED=1`.
- Limits: off by default. museloop checks the files on disk, not that a CLI loaded them. In my one-machine timing test, the museloop route was fastest in none of the four tests.

:::

## Why this matters

### Infrastructure as code, for agents

### Why an open format on real CLI processes

museloop runs each provider's real CLI with its own login, so a package has to land in the files that CLI reads. The specification defines no marketplace format, so museloop generates one catalog for Claude Code and one for Codex from the same package list.

### What museloop has today

[#584](https://github.com/musey168/museloop/pull/584) (merged 2026-09-20, for issue [#573](https://github.com/musey168/museloop/issues/573)) added `museloop plugin add`. Per the documentation, Kiro CLI and OpenCode get a package's MCP servers at install time, Claude Code, Codex and eight more get them at each launch, and Hermes and the `mock_cli` test provider get none. I measured only the Kiro path.

The documentation says [museloop's own packages](#museloops-own-packages) install in any client that implements Agent Plugins 1.0.0; support outside Kiro CLI and Claude Code is that client's claim, not something museloop verifies.

### See it run

<video width="100%" controls loop muted playsInline preload="metadata" poster={replayPoster} aria-label="Replay of a captured terminal transcript: museloop 2.5.5 from PyPI validates, installs, lists and removes the museloop-agent-plugin-lifecycle package from museloop main 6234f1f5; every command exits 0.">
  <source src={replayMp4} type="video/mp4" />
  Replay of a captured terminal transcript: museloop 2.5.5 from PyPI validates, installs, lists and removes the museloop-agent-plugin-lifecycle package from museloop main 6234f1f5; every command exits 0.
</video>

*A replay of a real terminal session (museloop 2.5.5, recorded 2026-11-24): validate, add, list and remove one package. The output is verbatim.*

## What a package is

![One Agent Plugins package goes through museloop plugin add into museloop's skill store; from there museloop hands its MCP servers to the provider CLIs that receive them, at install time or at launch depending on the provider](./package-path.svg)
*How one package reaches several CLIs through `museloop plugin add`.*

A package is a directory with a required [`plugin.json`](https://agent-plugins.org/plugin-authors/manifest), optional [skills under `skills/`](https://agent-plugins.org/plugin-authors/skills), and an optional [`mcp.json` for MCP servers](https://agent-plugins.org/plugin-authors/mcp-servers). Client-specific data goes in [client extensions](https://agent-plugins.org/plugin-authors/client-extensions), which other clients must ignore; the specification's source is on [GitHub](https://github.com/agentplugins/agent-plugins-spec). The [specification](https://agent-plugins.org/specification) marks version 1.0.0 as Published; its [client checklist](https://agent-plugins.org/client-implementers/conformance) is non-normative, and the project's [conformance suite](https://github.com/agentplugins/agent-plugins-conformance) collects evidence about client support, not whole-client certification.

museloop keeps its own record, not a certification. The conformance table in [`docs/agent-plugins.md`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md) has 28 rows for the 21 checklist items: 21 Implemented, 5 Delegated to the provider CLI, 1 Not implemented and 1 Not applicable. The one Not implemented row is skipping a skill that breaks the [Agent Skills](https://agentskills.io/specification) limits.

## museloop's own packages

museloop ships four packages from its own repository, including the skills the fleet that wrote these posts used:

| Package | Skills | Evals |
|---|---|---|
| [`museloop`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop): operate a fleet | [`museloop-session-management`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/skills/museloop-session-management/SKILL.md), [`museloop-supervisor-protocols`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/skills/museloop-supervisor-protocols/SKILL.md), [`museloop-worker-protocols`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/skills/museloop-worker-protocols/SKILL.md), [`museloop-agent-routing`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/skills/museloop-agent-routing/SKILL.md); plus the `museloop-ops` MCP server in [`mcp.json`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/mcp.json) | none |
| [`museloop-contributor`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop-contributor): work on museloop itself | [`museloop-contributing`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-contributor/skills/museloop-contributing/SKILL.md), [`museloop-provider`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-contributor/skills/museloop-provider/SKILL.md), [`museloop-event-plugin`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-contributor/skills/museloop-event-plugin/SKILL.md) | none |
| [`museloop-agent-plugin-lifecycle`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop-agent-plugin-lifecycle): make and check packages | [`museloop-agent-plugin-creator`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-creator/SKILL.md), [`museloop-agent-plugin-audit`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-audit/SKILL.md) | [creator](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-creator/evals/evals.json), [audit](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-audit/evals/evals.json) |
| [`museloop-ag-ui-builder`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop-ag-ui-builder): build [AG-UI](https://docs.ag-ui.com) views on museloop | [`agui-author`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-ag-ui-builder/skills/agui-author/SKILL.md) | [agui-author](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-ag-ui-builder/skills/agui-author/evals/evals.json) |

museloop tests the install path on itself: the CI job "Agent Plugins dog-food (shift-left recording)" ([`ci.yml`](https://github.com/musey168/museloop/blob/main/.github/workflows/ci.yml)) installs the `museloop` package through museloop's own commands, asserts each step, and records only when every assertion passes.

![museloop installing its own museloop package through its own museloop plugin commands, asserting each step](https://raw.githubusercontent.com/musey168/museloop/main/docs/media/agent-plugins-dogfood-demo.gif)
*The dog-food recording committed on `main` ([`docs/media/agent-plugins-dogfood-demo.gif`](https://github.com/musey168/museloop/blob/main/docs/media/agent-plugins-dogfood-demo.gif)), as described in [`docs/agent-plugins.md`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md); CI re-runs the recorder and uploads an artifact without updating this file.*

## Install one package first

### Route 1: a client's own marketplace

Commands as given in [`docs/agent-plugins.md`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md): these commands install the `museloop` operator package; the catalog lists `museloop-contributor`, `museloop-agent-plugin-lifecycle` and `museloop-ag-ui-builder` separately. The `museloop` package needs `uv` on PATH (its MCP server launches through `uvx`) and a running `museloop-server` at `http://127.0.0.1:9889`. If the museloop API has authentication enabled, the client that launches the package must also export `MUSELOOP_AUTH_LOCAL_TOKEN`; with authentication off, no variable is needed. Installing needs no museloop install; using the operator tools does.

In Claude Code, type these at its prompt (they are slash commands, not shell commands; updated 2026-12-03: I ran them with Claude Code 2.1.335, and the install asks for a scope; I chose user scope):

```text
/plugin marketplace add musey168/museloop
/plugin install museloop@museloop
```

For Codex, in a shell:

```bash
codex plugin marketplace add musey168/museloop
codex plugin add museloop@museloop
```

### Route 2: through museloop, the route measured in the worked example

These commands install `museloop-agent-plugin-lifecycle`. `add` projects each package skill into museloop's skill store, by symlink or copy. This package's two skills also ship as museloop built-ins, which `museloop init` and every `museloop-server` start copy into the skill store, and a skill already there wins. After either has run, `add` reports both skills `SKIPPED` and `list` shows them not projected.

1. Install museloop: `uv tool install 'museloop[agui]==2.5.5'`.
2. Clone museloop and give it a new, empty home, so that `add` projects both skills. Then validate, add and list with the gate on:

```bash
git clone https://github.com/musey168/museloop.git && cd museloop
export MUSELOOP_HOME_DIR="$(mktemp -d)"
env MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate agent-plugin/museloop-agent-plugin-lifecycle
env MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin add agent-plugin/museloop-agent-plugin-lifecycle
env MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin list
```

3. Remove the package when you are done. If a live session uses one of its skills, `remove` lists it and asks before removing:

```bash
env MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin remove museloop-agent-plugin-lifecycle
```

What I saw on macOS arm64 on 2026-11-29 (author-reported), with museloop 2.5.5 and every home and config directory pointed at a temporary folder, so no command could reach a real museloop server: without the gate, `validate` refused. With it, `validate` reported the package loadable with two skills, `add` projected both, `list` showed version 2.5.5, and `remove` (run with `--yes`; with no live session it does not prompt) exited 0 but logged a traceback on the empty database. After `museloop init`, `add` reported both skills `SKIPPED`.

## Limits and security

- An MCP server in a package is either a local server, run as a subprocess, which is third-party code on your machine, or a remote HTTP endpoint, which is a third-party service that receives your requests; assess both.
- museloop implements no trust model, signing or provenance check for plugins. Specification 1.0.0 calls `env` (9.2) and `headers` (7.2.1) values "visible package data", says plugins MUST NOT embed credentials or other secrets there, and defines no "portable credential-reference fields" (7.2.1).
- `museloop plugin validate` checks the manifest and MCP files against schema bytes pinned in the repository, without using the network; each skill's whole tree, for escaping symlinks; and each MCP server entry on its own. It reports the four Agent Skills limits only as warnings and still loads the skill.
- It does not show that a CLI loaded a skill or that an MCP server started; the conformance table marks starting and connecting as Delegated to the provider CLI. A component type museloop does not read is ignored, and one invalid skill or MCP entry is skipped with a finding while its siblings still load.
- Installing a plugin configures its MCP servers into managed profiles but does not add their tools to an `allowedTools` list that did not name them, though a profile with `"*"` or a matching `@` glob grants them anyway.
- If you use one CLI on one machine, a package gives you little over copying the skills by hand.

## A worked example

These measurements are author-reported, from one run on my machine on 2026-12-01 (UTC). The package is museloop's own public `museloop` package (4 skills and the `museloop-ops` MCP server) at `main` c9f2d25b, so anyone can test the same package. Both CLIs, Claude Code 2.1.333 and Kiro CLI 3.8.0, got it three ways. By median time, the museloop route was the fastest in none of the four tests (fresh install, update, remove and conflict). Per museloop's documentation, Claude Code gets a package's skills injected into its prompt and its MCP servers at launch, not as files on disk; no session was launched, so that result is untested.

### Setup

Arm a follows each CLI's documented steps: [skills](https://code.claude.com/docs/en/skills) and [MCP](https://code.claude.com/docs/en/mcp) for Claude Code, and [skills](https://kiro.dev/docs/skills.md) and [MCP configuration](https://kiro.dev/docs/mcp/configuration.md) for Kiro. Kiro's `mcp add` needs a login, so arm a edits Kiro's `mcp.json` file, as its documentation describes. Arm b is an 18-line shell script that installs or removes the whole package. Arm c is `museloop plugin add` and then `museloop install developer --provider kiro_cli`, with `MUSELOOP_AGENT_PLUGINS_ENABLED=1`.

The legs were a fresh install, an update to one skill, a remove, and a conflict leg where the CLIs already held a local skill with a package skill's name, an MCP entry pinned to 2.5.4 and a hand-written Kiro agent. Each arm ran three times per leg in rotated order (a b c c b a b a c), with museloop 2.5.5 and uv 0.13.9, on one macOS machine (Apple M5, 10 cores) whose one-minute load average was 11.4 to 14.2 at the start of each leg. The CLIs were real binaries with no login. Every run used temporary home, config and museloop directories, and the real installs that the script fingerprints were identical before and after. The script is public: [`bench.sh`](https://github.com/musey168/museloop/tree/main/examples/agent-plugins/agent-plugins-bench), sha256 starting `e258acff5f52`.

### Results

| Leg | Arm | Median ms (min–max) | Commands | Failed | Files added/modified/removed | Claude Code matches | Kiro matches |
|---|---|---|---|---|---|---|---|
| fresh | a | 277 (226–285) | 4 | 0 | 11/0/0 | 3/3 | 3/3 |
| fresh | b | 537 (471–568) | 1 | 0 | 11/0/0 | 3/3 | 3/3 |
| fresh | c | 441 (310–525) | 2 | 0 | 22/0/0 | 0/3 | 3/3 |
| update | a | 10 (9–17) | 2 | 0 | 0/2/0 | 3/3 | 3/3 |
| update | b | 533 (484–925) | 1 | 0 | 0/2/0 | 3/3 | 3/3 |
| update | c | 186 (182–939) | 1 | 0 | 0/3/0 | 0/3 | 3/3 |
| remove | a | 253 (243–253) | 4 | 0 | 0/2/8 | 3/3 | 3/3 |
| remove | b | 258 (239–278) | 1 | 0 | 0/2/8 | 3/3 | 3/3 |
| remove | c | 457 (405–477) | 1 | 0 | 0/2/16 | 3/3 | 3/3 |
| conflict | a | 307 (209–316) | 4 | 1 | 6/3/0 | 0/3 | 0/3 |
| conflict | b | 533 (462–585) | 1 | 0 | 6/4/2 | 3/3 | 3/3 |
| conflict | c | 369 (320–415) | 2 | 1 | 17/0/0 | 0/3 | 0/3 |

### What the runs showed

- "Matches package" is a content-hash check of the files on disk, not proof that a CLI loaded the skills; on remove, a match means no package skill is left. Kiro's 3 of 3 for arm c comes from the `skill://` glob in the `developer` agent that `museloop install` writes.
- The update arms do different work: arm a copies one skill, arm b re-runs the whole install, and arm c runs `museloop plugin add --force`.
- In the conflict leg, `museloop plugin add` exited 0 and skipped the colliding skill (`projection.preexisting_collision`), and `museloop install` refused to overwrite the hand-written Kiro agent. Arm a's `claude mcp add` exited 1 and kept the 2.5.4 entry, and its copy overwrote the local skill's `SKILL.md` but left the local skill's other file, so neither CLI matches. Arm b matches because it deletes the local skill, `notes.md` included.
- After remove, arms a and b each left 3 files (MCP settings) and arm c left 6 (the Kiro agent, its copies and lock files).
- An earlier run (museloop 2.5.4, a private 39-skill package, a less busy machine) showed the same arm c results and conflict-leg refusals; its times do not compare.

The marketplace route (Route 1) is a fourth install path; I did not measure it, so it has no row here.

## The record

I build museloop with the Kiro CLI and its spec-driven workflow. For these posts I ran a museloop fleet: Claude Code ran the session and drafted and reviewed, the Antigravity CLI drafted and scored, and Kiro made the commit. I wrote the brief, made the final calls and approved every change.

Issue and pull request states in this post are as of 2026-12-01 and will change.

### What museloop has merged

Eight of the Agent Plugins pull requests, the ones this post follows, are merged:

| PR | Merged | Commit |
|---|---|---|
| [#584](https://github.com/musey168/museloop/pull/584) | 2026-09-20 | 156cf1ed |
| [#1200](https://github.com/musey168/museloop/pull/1200) | 2026-11-04 | 012d7d5e |
| [#1236](https://github.com/musey168/museloop/pull/1236) | 2026-11-06 | cba4f89c |
| [#1253](https://github.com/musey168/museloop/pull/1253) | 2026-11-09 | dd91e8a2 |
| [#1369](https://github.com/musey168/museloop/pull/1369) | 2026-11-17 | 58aea18b |
| [#1392](https://github.com/musey168/museloop/pull/1392) | 2026-11-20 | 40f31ef0 |
| [#1428](https://github.com/musey168/museloop/pull/1428) ([#1409](https://github.com/musey168/museloop/issues/1409)) | 2026-11-20 | 73012bbe |
| [#1454](https://github.com/musey168/museloop/pull/1454) | 2026-11-23 | 73253e38 |

#### Versions, gate and status

Each of the four packages under [`agent-plugin/`](https://github.com/musey168/museloop/tree/main/agent-plugin) declares version 2.5.5 at `main` c9f2d25b and 2.5.3 in v2.5.5 (commit d094b4ba). museloop's v2.5.5 GitHub release was published on 2026-11-24 at 04:47 UTC, and its PyPI files were uploaded that day. [#1392](https://github.com/musey168/museloop/pull/1392) added a test that keeps package versions in step with the release, and the release workflow advances them.

Without `MUSELOOP_AGENT_PLUGINS_ENABLED` the `museloop plugin` command group errors out and the HTTP routes return 404, and the docs call the surface built but not shipped. At c9f2d25b the `plugin` verb does not appear in `museloop --help`. Graduation and required checks are maintainer decisions in issue [#1393](https://github.com/musey168/museloop/issues/1393), which is open; they moved there from [#1244](https://github.com/musey168/museloop/issues/1244), which the CLI error still names.

The documentation says the clients museloop exercises end to end are Kiro CLI and Claude Code. I did not run OpenCode or Codex.

My pull requests to museloop were made with the Kiro CLI; at `main` c9f2d25b, 50 of my 62 commits carry a `Co-authored-by: Kiro Agent` trailer.

import replayMp4 from './agent-plugins-cli-replay-2.5.5.mp4';
import replayPoster from './agent-plugins-cli-replay-2.5.5-poster.jpg';
