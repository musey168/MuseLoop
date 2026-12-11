---
title: "I used an agent fleet to write about an agent fleet tool. Here is what broke."
authors: [plauzy]
tags: [deep-dive, mcp]
date: 2026-12-01
description: "After days of AI drafts, an AI review suggested approving two boring posts about museloop. Fixing them meant using AI the way museloop is built to be used: as drafters and checkers, with one human gate."
---

[museloop](https://github.com/musey168/museloop) is an open-source tool for engineers who run several AI coding CLIs together. I spent days getting a fleet of AI agents to write two posts about it, and the last version was boring. I use museloop to run one loop: AI agents from different vendors draft, a second model family checks, CI runs from the cheapest check to the costliest, and a person decides at one gate. Each fix that person makes belongs in a rule the next agent starts with. That loop is what finally fixed these two posts. museloop adds three open protocols to it; none was used to write these posts. With AG-UI, a person answers a Claude Code permission prompt from a browser. MCP Apps shows what the fleet is doing. Agent Plugins gives every agent CLI that supports it the same skills. Next I want to use these protocols with robot fleets.

On that last version, an independent AI review on the pull request (Kiro Crew) [found nothing still open and suggested approval](https://github.com/musey168/museloop/pull/1531#issuecomment-7182042443). Nobody had asked whether anyone would want to read it.

What fixed them was using the agents the way museloop is built to be used: not as one writer, but as drafters and checkers from different vendors. Then they wait for me.

{/* truncate */}

:::tip[TL;DR]

- The payoff: the loop museloop is built for, which fixed these posts; see [The payoff](#the-payoff-museloop-builds-museloop).
- What broke first: an AI review suggested approving boring AI-drafted posts about museloop.
- What museloop adds: three open protocols. AG-UI is how museloop asks a person, MCP Apps shows what the fleet is doing, and Agent Plugins sets what every agent knows. All three are off by default.
- Where it could go: the same protocols on shared, multi-tenant servers and robot fleets.

:::

## What went wrong

I opened the rendered page. One line said ["Status is as checked on 2026-11-26"](https://github.com/musey168/museloop/blob/79d4ca154d8c5f752e27af39ffdb9844b294a898/docusaurus/blog/2026-11-29-mcp-apps-ag-ui-agent-plugins/index.md#L62). It was one of 17 status lines carrying seven different dates, each stamped by a separate fix round. Adding links to the Agent Plugins specification turned up a sentence of ours saying the specification ["defines no conformance suite"](https://github.com/musey168/museloop/blob/79d4ca154d8c5f752e27af39ffdb9844b294a898/docusaurus/blog/2026-11-29-agent-plugins-in-museloop/index.md#L51); the project has had [one](https://github.com/agentplugins/agent-plugins-conformance) since September. Counted in separate rounds, the two posts gave two different totals for my own commits: 50 in one and 56 in the other. Both were right, for different points in the history.

When I decided the work was not good enough, one message to the supervisor put a hold on every agent in the fleet: no commits, no pushes. No agent had raised the problem on its own.

More model time was not going to fix this. Each round asked an AI to write a better post, and what came back was the same post with more hedges. I was leaning on the AI to write the post.

![Two ways to use AI for writing. Left: one model rewrites after each reviewer comment and the output stays boring. Right: a person sets intent and holds the gate while a museloop supervisor hands drafting, verifying, opposing and cold reading to separate agents](./d1-crutch-vs-crux.svg)
*Left: how the first rounds ran. Right: the roles described below. This version used drafters and reviewers on two model families. The diagrams in this post are drawn for it; they are not recordings.*

## Five roles, and why they work

None of these roles is new. Cross-checking, taking the author's own input first, an adversarial reviewer, a reader with fresh eyes and a single human decision point are standard practice in review and in multi-agent orchestration, and each one answers a known limit. A model that grades its own output rates it too well ([self-preference bias](https://arxiv.org/abs/2410.21819)). AI suggestions pull writing toward a generic default ([Agarwal, Naaman and Vashistha, CHI 2025](https://arxiv.org/abs/2409.11360)). People who are interrupted keep pace by working faster, at the cost of more stress ([Mark, Gudith and Klocke, CHI 2008](https://dl.acm.org/doi/10.1145/1357054.1357072)), so a person's attention is best spent at one gate, not spread across every step. In a museloop fleet each role is a seat. museloop has no feature for this; these are existing pieces, lined up.

![museloop as the harness between a person and real provider CLIs, with three blocks plugged in: Agent Plugins for what agents know, MCP Apps for what the fleet is doing, AG-UI for when a person decides](./d2-building-blocks.svg)
*The three protocols and the question each answers. Each is off by default.*

### Cross-check: a second model family checks the first

museloop runs different vendors' CLIs side by side under one supervisor, each with its own login and tools, so a claim drafted on one model family can be checked by a worker on another. For this version, drafters on two model families wrote from a shared facts file, and reviewers on two families scored the drafts before they were merged.

What helped most was boring: gathering the facts once. Every live fact (issue states, release versions, commit counts) went into one file before anyone wrote, and the drafters only wrote. By the fleet's own log timestamps, the next round, from brief to merged draft, took about 15 minutes.

### Human input first

The author's material and decisions come before any drafting. In museloop, the run-time form of this is a run that stops for a person. When a Claude Code agent hits a permission prompt, museloop turns it into an [AG-UI interrupt](https://github.com/musey168/museloop/pull/1107): a card appears in a browser, a person clicks Approve or Reject, and only then does museloop type the answer into the CLI's own dialog.

This works end to end for Claude Code permission prompts only; question and plan dialogs are not interrupts yet, and an open issue, [#405](https://github.com/musey168/museloop/issues/405), warns that a worker's callback can still answer one. A run that should ask the author a question still needs a supervisor told to ask.

### An adversarial reviewer

In a museloop fleet, a reviewer whose job is to attack is a worker profile with one instruction: find what is wrong with this draft, and do not rewrite it. museloop has no special opponent feature, but it does enforce "do not rewrite": a profile with the [`reviewer` role](https://github.com/musey168/museloop/blob/main/docs/tool-restrictions.md#built-in-roles) gets read-only tools, and on Claude Code, Kiro CLI and Copilot CLI the CLI itself refuses a blocked tool. On Codex and Antigravity the limit is a system-prompt instruction only. The reviewer is a separate CLI process, possibly on another vendor's model, and its answer comes back to the supervisor as a message.

### A cold reader

A reader who saw the drafting fills gaps without noticing them. A museloop worker starts as a fresh CLI with none of the drafting conversation: it gets its profile, its skills, any memory museloop injects and the message it is handed. Hand it the rendered post and ask where it had to guess. It is still a model: a stand-in for a reader.

### One human gate

Taste is the one role no seat fills, and museloop cannot supply it. What it can do is gather the decisions at one gate, so the person is interrupted only when a decision is needed. After my hold, an instruction the agents obeyed, nothing was pushed until I said go.

### How I knew it got better

A person at the gate still needs a measure, or "better" means whoever reviewed last. So each revision round was scored blind against the closed #1531 draft: three reviewers across two model families, one on one family and two on the other, rated both on the same nine-dimension rubric, calibrated against [another post on this blog](../2026-11-09-dark-factory-with-museloop/index.md). The new version had to be preferred by two of three and could not fall on evidence, accuracy or credibility. The scores are model judgments, not ground truth. What is fixed is the procedure, so each round is a step you can keep or throw away. One round preferred this post three to zero and still failed it on accuracy, over claims I then fixed.

## What museloop does today, underneath

### AG-UI: a permission prompt as an interrupt

[AG-UI](https://docs.ag-ui.com) ([spec and SDKs](https://github.com/ag-ui-protocol/ag-ui)) is an open protocol for how an agent talks to a frontend. museloop serves two AG-UI surfaces from `museloop-server`: an ambient stream that narrates the fleet, and a run plane that owns interrupts and takes answers. Both follow AG-UI 1.0 and pass the stock client's event verifier. They are off unless `MUSELOOP_AGUI_ENABLED` is set or MCP Apps is on. Answering a prompt needs `museloop:write` when authorization is configured; with none configured (the default), any caller that can reach the local port can answer.

![A permission prompt's path: a CLI in a tmux pane stops at its prompt; museloop's approval bridge opens an AG-UI interrupt on the run plane; the museloop Dojo or the operator dashboard shows an approval card; Approve or Reject goes back as a resume; museloop types the answer into the CLI's own dialog](./prompt-path.svg)
*How one permission prompt travels, as the sections below describe it.*

![The AG-UI Dojo's museloop Tool Approval page: a user asks whether anything is waiting, a Claude Code permission-request card appears with Approve and Reject, Approve is chosen, and the card clears](./approve.gif)
*An approval card in the [AG-UI Dojo](https://dojo.ag-ui.com): a Claude Code permission request appears, Approve is chosen, and the card clears. From the AG-UI pull request listed in "The record".*

<video width="100%" controls loop muted playsInline preload="metadata" poster={dashboardPoster} aria-label="museloop operator dashboard against a private museloop 2.5.5 server with mock_cli terminals: generative-UI cards arrive, an assign call opens in the session timeline, and an approval injected into a mock_cli pane is approved and shown as delivered.">
  <source src={dashboardMp4} type="video/mp4" />
  museloop operator dashboard against a private museloop 2.5.5 server with mock_cli terminals: generative-UI cards arrive, an assign call opens in the session timeline, and an approval injected into a mock_cli pane is approved and shown as delivered.
</video>

*The operator dashboard with `mock_cli` terminals: generative-UI cards arrive, an assign opens in the session timeline, and an injected approval is approved. Details in "The record".*

An answer the CLI cannot accept is refused before anything is typed, because a keystroke into a live dialog cannot be undone. An "edit" answer to a Claude Code prompt is refused this way; I don't claim edit for any provider.

How much reaches AG-UI depends on how museloop launches each CLI:

| Provider | museloop's default launch | Can a profile bring prompts back? |
|---|---|---|
| Kiro CLI | `--trust-all-tools` | no |
| Antigravity CLI | `--dangerously-skip-permissions` | no; `permissionMode` isn't read |
| Claude Code | `--dangerously-skip-permissions` | yes, with `permissionMode` |

Under `--trust-all-tools`, Kiro CLI never stops for a tool approval; museloop answers its one startup consent dialog itself. Antigravity's flag skips tool approvals but not its workspace-trust dialog, which museloop accepts at startup in the same way. Claude Code's card offers approve and deny, so "Try it" uses it.

### MCP Apps: the fleet inside an MCP host

[MCP Apps](https://modelcontextprotocol.io/extensions/apps) ([SEP-1865](https://github.com/modelcontextprotocol/modelcontextprotocol/pull/1865), [`ext-apps`](https://github.com/modelcontextprotocol/ext-apps)) lets an [MCP](https://modelcontextprotocol.io) host render sandboxed views. museloop ships `ui://museloop/*` views for a fleet dashboard, a per-agent view, an event stream and a graph, off by default behind `MUSELOOP_MCP_APPS_ENABLED`. The current PyPI release does not contain the built views, so build them from a checkout.

![museloop's MCP Apps views built from a checkout in museloop's Node test host with fixture data: the fleet dashboard, one agent's detail view, and the governance event stream updating.](./mcp-apps-views-main-6234f1f5.gif)
*The MCP Apps views built from a checkout, in museloop's test host with fixture data. Details in "The record".*

### Agent Plugins: one set of skills for every seat

Every seat in the fleet that wrote this post loaded the same skills from museloop's skill store. Agent Plugins is the open package format museloop uses to ship those skills, and MCP server settings, to other clients. `museloop plugin add` installs a package; the surface is gated closed behind `MUSELOOP_AGENT_PLUGINS_ENABLED`. [The Agent Plugins post](../2026-12-01-agent-plugins-in-museloop/index.md) is the how-to.

<video width="100%" controls loop muted playsInline preload="metadata" poster={replayPoster} aria-label="Replay of a captured terminal transcript: museloop 2.5.5 from PyPI validates, installs, lists and removes the museloop-agent-plugin-lifecycle package; every command exits 0.">
  <source src={replayMp4} type="video/mp4" />
  Replay of a captured terminal transcript: museloop 2.5.5 from PyPI validates, installs, lists and removes the museloop-agent-plugin-lifecycle package; every command exits 0.
</video>

*A replay of a captured transcript: `museloop` validates, adds, lists and removes one package. Details in "The record".*

### What we built with it

CI ([`ci.yml`](https://github.com/musey168/museloop/blob/main/.github/workflows/ci.yml)) re-runs the recorders behind the five demos below (two embedded, three linked) and fails the build if an example's assertions fail. Four run offline on synthetic data; the viewer demo starts `museloop-server`. None uses a provider CLI.

**[`ag-ui-supervisor-dashboard`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-supervisor-dashboard)**: A supervisor's view of its workers, folded from the ambient stream.

![SupervisorDashboardStream example asserting its fold logic](https://raw.githubusercontent.com/musey168/museloop/main/docs/media/ag-ui-supervisor-dashboard-demo.gif)

**[`ag-ui-session-timeline`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-session-timeline)**: One session's events across agents, in order, with delegation tracked ([GIF](https://github.com/musey168/museloop/blob/main/docs/media/ag-ui-session-timeline-demo.gif)).

**[`ag-ui-handoff-approval`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-handoff-approval)**: A handoff between agents that waits for a person to approve it.

![AgentHandoffWithApproval example asserting the approval lifecycle](https://raw.githubusercontent.com/musey168/museloop/main/docs/media/ag-ui-handoff-approval-demo.gif)

**[`ag-ui-cross-provider-sync`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-cross-provider-sync)**: Shared state kept in step across providers until it converges ([GIF](https://github.com/musey168/museloop/blob/main/docs/media/ag-ui-cross-provider-sync-demo.gif)).

**[`ag-ui-eventsource-viewer`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-eventsource-viewer)**: The raw stream in one HTML file with no dependencies, rendering six generative-UI components ([GIF](https://github.com/musey168/museloop/blob/main/docs/media/ag-ui-eventsource-viewer-demo.gif)).

Four more examples have no GIF. [`museloop-dojo`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/museloop-dojo) is museloop's static Dojo page for the same approval path (the GIF earlier is the upstream AG-UI Dojo). [`ag-ui-operator-dashboard`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-operator-dashboard) is the dashboard video above. [`ag-ui-stock-client-live`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-stock-client-live) runs in CI as a check against the run plane. [`ag-ui-meta-dogfood`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-meta-dogfood) is a committed capture of the ambient stream that a unit test re-checks.

*Every GIF in this section is the file committed on `main`, in [`docs/media/`](https://github.com/musey168/museloop/tree/main/docs/media); the post links to it instead of copying it.*

## What is still unsolved

- The fleet could not tell good from correct. Every check it ran was a check of truth. Taste stayed a human job, and I don't expect a prompt to change that.
- Question and plan dialogs do not become interrupts yet, so a person cannot answer them from a browser.
- The laptop rule, that the AG-UI surface needs no sign-in, database server, broker or cluster, is a design rule. No recorded run has shown it.
- The end-to-end approval script runs on a developer machine, not in CI: it needs a local tmux server and a logged-in coding CLI.
- The current PyPI release ships no built MCP Apps views.
- `emit_ui` props reach stream readers unchanged (checked as JSON and capped at 8 KB, not filtered), so they must not carry secrets.

## The payoff: museloop builds museloop

![A loop: run the fleet, a person reviews at the gate, fixes become a skill or a check, the skill is packaged as an Agent Plugin, and the next run starts with it](./d3-compounding-loop.svg)
*The loop museloop is built for. It is a design: no fix from this round has been packaged as a plugin yet.*

museloop checks itself the way this post was checked. The seats that drafted these posts loaded [`museloop-contributing`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-contributor/skills/museloop-contributing/SKILL.md), museloop's own rules for working on museloop, which also ships in the [`museloop-contributor`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop-contributor) Agent Plugins package. Checks run from cheapest to costliest. On every pull request, [CI](https://github.com/musey168/museloop/blob/main/.github/workflows/ci.yml) runs the unit tests against the [`mock_cli`](https://github.com/musey168/museloop/blob/main/src/museloop/providers/mock_cli.py) provider, the Agent Plugins [schema](https://github.com/musey168/museloop/tree/main/src/museloop/schemas/agent_plugins/1.0.0), [package](https://github.com/musey168/museloop/blob/94acb195f251f010f925fedea95d6499aebbaa76/Makefile#L55) and [link](https://github.com/musey168/museloop/blob/94acb195f251f010f925fedea95d6499aebbaa76/Makefile#L61) checks in the [`Makefile`](https://github.com/musey168/museloop/blob/main/Makefile), and the [skill drift check](https://github.com/musey168/museloop/blob/main/test/test_museloop_contributing_skill_accuracy.py) that fails when `museloop-contributing` stops matching the repository. The demos record themselves: the shift-left recording jobs in CI render the [AG-UI viewer](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-eventsource-viewer/tools) and [construct demos](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-construct-demos/tools), failing if assertions fail, and "[Agent Plugins dog-food](https://github.com/musey168/museloop/tree/main/examples/agent-plugins/agent-plugins-dogfood) (shift-left recording)" has museloop install its own [`museloop`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop) package through its own [`museloop plugin`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md) commands, asserting each step. Then the real protocol: the [AG-UI stream tests](https://github.com/musey168/museloop/blob/main/test/api/test_agui_stream_conformance.py) against the pinned [`@ag-ui/client`](https://www.npmjs.com/package/@ag-ui/client) verifier, and the MCP Apps views in an [e2e host harness](https://github.com/musey168/museloop/tree/main/museloop_mcp_apps/e2e). A person decides last. When a person has to fix something, the fix belongs in the skill, so the next seat starts with it.

![Shift left: museloop builds museloop. Five stages from cheapest to costliest: the museloop-contributing skill, also shipped as an Agent Plugins package, museloop seats across Claude Code, Kiro CLI and Antigravity, repo checks on every pull request, AG-UI and MCP Apps protocol and host checks, and a person at the gate; a fix goes back into the skill](./d4-museloop-builds-museloop.svg)
*Each stage catches what it can before the next, costlier one.*

## Where this is going

The five roles are not specific to blog posts. They are how a team of agents should work whenever a person answers for the result, and the three protocols are what let museloop run those roles across agents it did not write. The AG-UI epic, [#519](https://github.com/musey168/museloop/issues/519), states the aim: many real CLI agents behind one AG-UI surface. Agent Plugins does the same for what agents know (open decisions: [#1393](https://github.com/musey168/museloop/issues/1393)), and the specification it follows already has a [1.1.0 working draft](https://github.com/agentplugins/agent-plugins-spec/blob/main/spec/1.1.0.md). museloop 3.0 ([#777](https://github.com/musey168/museloop/issues/777), an open proposal) would take the harness from one laptop to a shared, multi-tenant server. [#1429](https://github.com/musey168/museloop/pull/1429), merged for [#1160](https://github.com/musey168/museloop/issues/1160), adds tests that pin how AG-UI and Agent Plugins behave today: one operator, one shared stream and one shared plugin store, with no tenant boundary. Tenant isolation waits on [#778](https://github.com/musey168/museloop/issues/778).

The same pattern reaches past software. In museloop's robotics examples ([#845](https://github.com/musey168/museloop/issues/845)), four CLI agents run a simulated factory line in MuJoCo ([the factory-floor post](../2026-10-29-a-digital-team-runs-a-robot-floor/index.md)). [#1166](https://github.com/musey168/museloop/issues/1166) proposes replaying one of those runs as an AG-UI timeline, so a person can watch the handoffs, assigns and approvals of a robot fleet in the same dashboard used here; its pull request, [#1482](https://github.com/musey168/museloop/pull/1482), is open and replays a scripted `mock_cli` run. When an agent's next step moves a machine rather than a file, a second checker and one human gate stop being optional ([why physical AI needs orchestration](../2026-10-11-physical-ai-needs-orchestration/index.md)).

## Try it, one step at a time

Prerequisites: tmux 3.3 or later, [uv](https://docs.astral.sh/uv/), Python 3.11 or later; for step 3, a logged-in Claude Code; and for step 4, Node.js 20.19 or later on 20.x, or 22.12 or later, with npm.

Compatibility: this post describes `main`; the latest PyPI release is 2.5.5. I last ran steps 1, 2 and 4 on 2026-11-29 (museloop 2.5.5, macOS arm64, Node.js 22.23.5), with throwaway museloop homes on other ports: the stream sent `RUN_STARTED` and `STATE_SNAPSHOT`, the views built, and `museloop-mcp-server` listed the four `ui://museloop/*` views over stdio, not in an MCP App host. `uv sync` chose CPython 3.15.2 and failed to build `rpds-py` without Rust; `uv sync --python 3.12` worked. Step 3 needs 2.5.5 or `main`: 2.5.4 lacks the run-plane fix from [#1107](https://github.com/musey168/museloop/pull/1107), and the page then waits for its 150-second backstop ([Dojo README](https://github.com/musey168/museloop/blob/main/examples/ag-ui/museloop-dojo/README.md)).

### 1. Install and clone

Install 2.5.5 from PyPI:

```bash
uv tool install 'museloop[agui]==2.5.5'
```

Or install `main`:

```bash
uv tool install 'museloop[agui] @ git+https://github.com/musey168/museloop.git@main' --upgrade
```

Clone museloop; run every later command from the checkout:

```bash
git clone https://github.com/musey168/museloop.git
cd museloop
```

### 2. Ambient stream

Start the server, then watch:

```bash
MUSELOOP_AGUI_ENABLED=1 museloop-server
```

```bash
curl -N http://localhost:9889/agui/v1/stream
```

### 3. Answer a prompt in the museloop Dojo

This launches a real Claude Code agent under your real `HOME`. I ran it on 2026-12-01 (museloop 2.5.5 from PyPI, Claude Code 2.1.334, macOS arm64).

From the checkout, serve the page:

```bash
cd examples/ag-ui/museloop-dojo && python3 -m http.server 8790 --bind 127.0.0.1
```

In a second shell, start a server with AG-UI on and the page's origin allowed:

```bash
export MUSELOOP_HOME_DIR="$(mktemp -d)"; echo "$MUSELOOP_HOME_DIR"
MUSELOOP_AGUI_ENABLED=1 MUSELOOP_CORS_ORIGINS=http://localhost:8790 \
  museloop-server --host 127.0.0.1 --port 9890
```

In a third shell in the checkout, install and launch the profile:

```bash
export MUSELOOP_HOME_DIR=<the directory the second shell printed>
export MUSELOOP_API_HOST=127.0.0.1 MUSELOOP_API_PORT=9890
museloop install examples/ag-ui/museloop-dojo/dojo-approver.md
museloop launch --agents dojo-approver --session-name dojo-demo \
  --working-directory "$(mktemp -d)" --headless --auto-approve --async "Do your task now."
```

`--auto-approve` skips only `museloop launch`'s own confirmation; the file write still prompts.

Open `http://localhost:8790/index.html?endpoint=http://127.0.0.1:9890`, click **Connect**, then **Approve**. The card appears once the agent prompts, and Approve writes `approved-by-dojo.txt` in the agent's directory. With Claude Code 2.1.334, 2.5.5 shows reason `claude-code:unknown_prompt`; `main` shows `claude-code:permission_request` ([#1515](https://github.com/musey168/museloop/pull/1515)).

Tear down from the third shell: `museloop shutdown --session museloop-dojo-demo`, stop both servers with Ctrl-C, and remove the `MUSELOOP_HOME_DIR` directory.

### 4. MCP Apps views

- First stop the step 2 server (Ctrl-C in its shell).
- If you ran step 3, start in a new shell or run `unset MUSELOOP_HOME_DIR MUSELOOP_API_HOST MUSELOOP_API_PORT` first, so the server and an MCP host use the default port 9889.
- Use a checkout, not PyPI: run `uv sync --python 3.12` and `(cd museloop_mcp_apps && npm ci && npm run build:all)`, then start `MUSELOOP_MCP_APPS_ENABLED=true uv run museloop-server`.
- Point an MCP App host at `uv run --directory <path-to-your-museloop-checkout> museloop-mcp-server` with [`MUSELOOP_MCP_APPS_ENABLED=true`](https://github.com/musey168/museloop/blob/6234f1f5a91092f582425047f192a9106ea039d9/src/museloop/ext_apps/apps.py#L205-L215) in that server's env (or `apps.enabled` in museloop's `settings.json`); [`uv run`](https://docs.astral.sh/uv/reference/cli/#uv-run) uses the checkout's environment, not the `uv tool install`.

With no credential configured, the surface, `submit_command` mutations included, uses museloop's unauthenticated, localhost-only trust model. `MUSELOOP_AUTH_LOCAL_TOKEN` set alone turns on a shared-secret bearer that every caller must present. With an identity provider (`MUSELOOP_AUTH_JWKS_URI` and `MUSELOOP_AUTH_AUDIENCE`), the MCP server still needs `MUSELOOP_AUTH_LOCAL_TOKEN` for its mutations.

See [`docs/mcp-apps.md`](https://github.com/musey168/museloop/blob/main/docs/mcp-apps.md), [`docs/agui.md`](https://github.com/musey168/museloop/blob/main/docs/agui.md) and [`docs/agent-plugins.md`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md).

## The record

I build museloop with the Kiro CLI and its spec-driven workflow. For these posts I ran a museloop fleet: Claude Code ran the session and drafted and reviewed, the Antigravity CLI drafted and scored, and Kiro made the commit. I wrote the brief, made the final calls and approved every change.

Issue and pull request states below are as of 2026-12-01 and will change.

### Sources for the story

- The earlier, closed draft and its review: [#1531](https://github.com/musey168/museloop/pull/1531). This version: [#1580](https://github.com/musey168/museloop/pull/1580), closing [#1465](https://github.com/musey168/museloop/issues/1465).
- Question and plan dialogs: [#405](https://github.com/musey168/museloop/issues/405), open.
- The laptop rule's unticked criterion: [#519](https://github.com/musey168/museloop/issues/519), open.
- The Agent Plugins conformance suite: [agentplugins/agent-plugins-conformance](https://github.com/agentplugins/agent-plugins-conformance).

### Release status

At `b784b909` on `main` 50 of my pull requests had been merged into museloop, all since 2026-06-28. 13 are in 2.5.4; all 50 are in v2.5.5 (tag commit `d094b4ba`), published on GitHub 2026-11-24 04:47 UTC and on PyPI at 05:17 UTC. museloop drives 13 provider CLIs ([provider list at v2.5.5](https://github.com/musey168/museloop/blob/d094b4baaf4900f59178e06134550cc5e16031ce/src/museloop/models/provider.py#L7-L21)).

| Protocol | Pull requests | Gate |
|---|---|---|
| MCP Apps | [#332](https://github.com/musey168/museloop/pull/332), [#346](https://github.com/musey168/museloop/pull/346), [#347](https://github.com/musey168/museloop/pull/347); views in release wheels: [#1509](https://github.com/musey168/museloop/pull/1509) (merged 2026-11-30, after 2.5.5) | `MUSELOOP_MCP_APPS_ENABLED` |
| AG-UI | [#436](https://github.com/musey168/museloop/pull/436), [#485](https://github.com/musey168/museloop/pull/485), [#1107](https://github.com/musey168/museloop/pull/1107), [#1111](https://github.com/musey168/museloop/pull/1111), [#1115](https://github.com/musey168/museloop/pull/1115), [#1117](https://github.com/musey168/museloop/pull/1117); 1.0 rules: [#1198](https://github.com/musey168/museloop/pull/1198), [#1232](https://github.com/musey168/museloop/pull/1232), [#1243](https://github.com/musey168/museloop/pull/1243), [#1267](https://github.com/musey168/museloop/pull/1267) | `MUSELOOP_AGUI_ENABLED`, or MCP Apps on |
| Agent Plugins | [#584](https://github.com/musey168/museloop/pull/584), [#1200](https://github.com/musey168/museloop/pull/1200), [#1233](https://github.com/musey168/museloop/pull/1233), [#1236](https://github.com/musey168/museloop/pull/1236); graduation: [#1393](https://github.com/musey168/museloop/issues/1393), open, moved from [#1244](https://github.com/musey168/museloop/issues/1244) | `MUSELOOP_AGENT_PLUGINS_ENABLED` |
| Contributor skills | [#448](https://github.com/musey168/museloop/pull/448), [#1121](https://github.com/musey168/museloop/pull/1121), [#1197](https://github.com/musey168/museloop/pull/1197), [#1343](https://github.com/musey168/museloop/pull/1343), [#1369](https://github.com/musey168/museloop/pull/1369) | none |

<details>
<summary>Approvals and the Dojo</summary>

- [#1107](https://github.com/musey168/museloop/pull/1107): a stock client sees `RUN_FINISHED` after an approve, a deny, or a resume with nothing pending; Claude Code 2.1.310's Bash and Write prompts become interrupts. [#1512](https://github.com/musey168/museloop/issues/1512) reports museloop 2.5.5 classifying the reason as `unknown_prompt` with Claude Code 2.1.331 and 2.1.332 (approve and deny still work); fixed on `main` by [#1515](https://github.com/musey168/museloop/pull/1515) (merged 2026-12-01), not yet in a release.
- [#1115](https://github.com/musey168/museloop/pull/1115): "edit" on a Claude Code prompt is refused with a 422 or `RUN_ERROR` before anything is typed. [#1117](https://github.com/musey168/museloop/pull/1117): a resume with no approval bridge gets a 404.
- [#1111](https://github.com/musey168/museloop/pull/1111): the museloop Dojo page. The approval recording comes from [ag-ui-protocol/ag-ui#2216](https://github.com/ag-ui-protocol/ag-ui/pull/2216), open, recorded at `3b17df02` against museloop `f8da9364` and Claude Code 2.1.330; its live client check passed on 2.5.5 and `main` on 2026-12-01.
- Tests: [`test/api/test_agui_run_finishes.py`](https://github.com/musey168/museloop/blob/main/test/api/test_agui_run_finishes.py), [`test/services/agui/test_claude_code_permission_options.py`](https://github.com/musey168/museloop/blob/main/test/services/agui/test_claude_code_permission_options.py), and the `AG-UI stock-client live (AC3)` CI job.

</details>

<details>
<summary>The AG-UI 1.0 rules and the operator dashboard</summary>

- [#1198](https://github.com/musey168/museloop/pull/1198) (merged 2026-11-04) brought the run plane to 1.0: `RUN_STARTED` declares `protocolVersion: "1.0"` (asserted by [`test/services/agui/test_run_plane_protocol_version.py`](https://github.com/musey168/museloop/blob/main/test/services/agui/test_run_plane_protocol_version.py)), museloop's `GENERATIVE_UI` frame becomes `CUSTOM museloop.generative_ui`, an unknown resume entry is skipped with a warning instead of failing the run, and the `[agui]` extra pins the 1.0.x SDK.
- [#1232](https://github.com/musey168/museloop/pull/1232) (merged 2026-11-06) did the same for the ambient stream, a breaking change. `GET /agui/v1/stream` is now one AG-UI 1.0 run per connection, with `data:`-only frames, and each session and terminal is a subagent run with a fresh ID. A client that needs the pre-1.0 wire can request `?framing=museloop-legacy`, which is deprecated.
- [#1243](https://github.com/musey168/museloop/pull/1243) stops the stream announcing a sender that isn't a real terminal as a subagent; [#1267](https://github.com/musey168/museloop/pull/1267) closed the review follow-ups.

[`examples/ag-ui/ag-ui-stock-client-live/verify-ambient.mjs`](https://github.com/musey168/museloop/blob/main/examples/ag-ui/ag-ui-stock-client-live/verify-ambient.mjs) runs `@ag-ui/client`'s `verifyEvents` over the conformance captures from [`test/api/test_agui_stream_conformance.py`](https://github.com/musey168/museloop/blob/main/test/api/test_agui_stream_conformance.py), and drives a live `HttpAgent` run against `POST /agui/v1/stream`; the `AG-UI stock-client live (AC3)` job runs both. Copied onto [#1232](https://github.com/musey168/museloop/pull/1232)'s base, that test file fails 42 tests and one never ends; on its head, all 43 pass.

- [#1248](https://github.com/musey168/museloop/pull/1248) (merged 2026-11-08, `c690e21a`) added [`examples/ag-ui/ag-ui-operator-dashboard/`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-operator-dashboard), a React page, with no server-side change, that reads those two surfaces and answers approvals. Approval cards come only from the run plane's interrupts, so an `approval_card` frame on the ambient stream can't fake one. Decisions go back as one `resume[]`, and **Edit** appears only when the interrupt's schema accepts edited arguments.
- [#1233](https://github.com/musey168/museloop/pull/1233) (merged 2026-11-11, `a89cee45`) delivered [#1116](https://github.com/musey168/museloop/issues/1116): a recorded, scrubbed museloop Dojo trace with leak and drift guards, a recorder with keyless `--mock` and `--offline` modes, and a fourth Agent Plugin, `museloop-ag-ui-builder`. The dashboard gained a session timeline ([#1293](https://github.com/musey168/museloop/pull/1293)), which a browser test checks in CI with the six components ([#1297](https://github.com/musey168/museloop/pull/1297)), and shows off-list `emit_ui` refusals from a metadata-only record ([#1295](https://github.com/musey168/museloop/pull/1295)); the stream ends a call a reconnect skipped ([#1296](https://github.com/musey168/museloop/pull/1296)).

None of this is in 2.5.4.

Upstream, [ag-ui-protocol/ag-ui#2216](https://github.com/ag-ui-protocol/ag-ui/pull/2216) is open, not merged. It would add `@ag-ui/museloop`, an `HttpAgent` subclass, and one Dojo feature, `tool_approval`.

</details>

<details>
<summary>The fleet view</summary>

[#1312](https://github.com/musey168/museloop/pull/1312) merged on 2026-11-13 as `367f53f3` and added a Fleet panel to the operator dashboard: terminals grouped by runner, each with its live status and profile, and the host's load.

Limits, author-reported: `runner_id` is always `null` on `main` (remote runners are on `3.0-beta1`, where [#1298](https://github.com/musey168/museloop/pull/1298) merged), so grouping by runner is only exercised with synthetic data in the dashboard's tests, and the real remote path is unverified.

</details>

### Media

- Operator dashboard video: museloop 2.5.5 from PyPI, dashboard from `main` `6234f1f5`, `mock_cli` terminals, recorded 2026-11-24. The script made the `emit_ui` calls and the assign, and injected the approval prompt. After Approve the card reads "delivered (decision applied: not reported by the run plane)".
- MCP Apps views: built from `main` `6234f1f5`, recorded 2026-11-24 in museloop's Node e2e host harness with fixture data, not in a real MCP App host. [WebM](./mcp-apps-views-main-6234f1f5.webm).
- Agent Plugins replay: `museloop` 2.5.5 from PyPI with `MUSELOOP_AGENT_PLUGINS_ENABLED=1`, package from `main` `6234f1f5`, recorded 2026-11-24; output verbatim.

My pull requests to museloop were made with the Kiro CLI; at `main` c9f2d25b, 50 of my 62 commits carry a `Co-authored-by: Kiro Agent` trailer.

import dashboardMp4 from './ag-ui-operator-dashboard-mock-2.5.5.mp4';
import dashboardPoster from './ag-ui-operator-dashboard-mock-2.5.5-poster.jpg';
import replayMp4 from './agent-plugins-cli-replay-2.5.5.mp4';
import replayPoster from './agent-plugins-cli-replay-2.5.5-poster.jpg';
