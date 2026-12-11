---
name: museloop-agent-plugin-audit
description: Audit an existing Agent Plugins 1.0.0 package - check its plugin.json manifest and mcp.json against museloop's vendored schemas, and mechanically check every Agent Skill it ships against the name pattern, the 64-character name bound, folder-equals-name, the 1024-character description limit and the 500-line body limit, four of which museloop's validator only warns about. Use when the user says "audit this Agent Plugin", "is this package conformant", "check these skills against the Agent Skills limits", "museloop plugin validate says loadable, is it really fine", or "run gate 1 over skills/". Its validator script needs no museloop install and opens no network connection itself; its first run needs its three declared dependencies available. Not for authoring a new Agent Plugin (use museloop-agent-plugin-creator). Not for museloop event plugins, the Python packages that react to museloop-server lifecycle events (use museloop-event-plugin). Not for auditing a client-specific agent plugin before migrating it (use migrate-agent-plugin).
---

# Audit an Agent Plugin

Check an existing Agent Plugins 1.0.0 package against two things: the vendored
manifest schemas, and the Agent Skills limits. The second half is the reason this
skill exists. **museloop does not enforce four of the five skill rules below (the name
pattern, the 64-character name bound, the 1024-character description limit and
the 500-line body limit). `museloop plugin validate` reports them only as warnings and
loads the skill anyway.**

This skill audits a package that already follows the Agent Plugins 1.0.0
structure. It is not a pre-migration review of a client-specific agent plugin;
that is `migrate-agent-plugin`'s job.

## What museloop checks, and what it does not

museloop's skill loader (behind `museloop skills add`, the skill catalog and
`museloop plugin add`) skips a skill for exactly three things:

1. frontmatter `name` is missing or blank;
2. frontmatter `description` is missing or blank
   (`src/museloop/models/skill.py`);
3. the folder name differs from the frontmatter `name`
   (`src/museloop/utils/skills.py`).

**It loads a skill that breaks the Agent Skills name pattern, the 64-character name
bound, the 1024-character description limit or the 500-line body limit.**

`museloop plugin validate` reports each of those four as a `WARNING` with the same code
this skill uses (`skill.name_pattern`, `skill.name_length`,
`skill.description_length`, `skill.body_length`). A warning leaves the package
loadable and the exit status at 0, and the skill is still loaded and delivered.
museloop releases before issue #1154 report nothing for them: the over-limit experiment
for issue #1153 (task T3) observed `"loadable": true` with `"findings": []` for a
2000-character description and for a 600-line body. Reproduce the length case in a
temporary directory:

```bash
W=$(mktemp -d); mkdir -p "$W/pkg/skills/long-desc"
printf '{"$schema":"https://agent-plugins.org/schemas/1.0.0/plugin.schema.json","name":"pkg"}' > "$W/pkg/plugin.json"
printf -- '---\nname: long-desc\ndescription: %s\n---\nbody\n' "$(printf 'x%.0s' $(seq 1 2000))" \
  > "$W/pkg/skills/long-desc/SKILL.md"
MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate --json "$W/pkg"   # loadable true, one skill.description_length warning, exit 0
rm -rf "$W"
```

So a package that passes `museloop plugin validate` has not been shown to meet the
Agent Skills limits: read its warnings. Do not tell anyone museloop rejects an
over-limit skill. This skill's validator reports the four limits as `LIMIT`
findings that make it exit 1, needs no museloop install, and also checks a bare
`skills/` directory.

## Prior art: a checklist, by hand

This is not the first audit aid for Agent Plugins. The `migrate-agent-plugin`
skill (museloop carries it as a conformance fixture under
`test/agent_plugins/fixtures/canonical-example/`) ships
`references/validation-checklist.md`, which covers naming **by hand**: one
checkbox says the manifest `name` "satisfies the v1 length and character rules",
another that the frontmatter `name` "matches the directory name and Agent Skills
naming rules". It is 30 human checkboxes. **It mentions neither the 1024-character
description limit nor the 500-line body limit.** This skill's addition is that
the checks are mechanical, and that it covers those two limits.

## The five skill rules

Every skill is checked against all five. The body is the text after the closing
`---` of the frontmatter, stripped; a whole-file line count over-counts. The name
pattern for rule 1 is:

```text
^[a-z0-9]+(-[a-z0-9]+)*$
```

| # | Rule | Limit | What `museloop plugin validate` does |
|---|---|---|---|
| 1 | Name pattern | the pattern above | warns, still loads |
| 2 | Name length | at most 64 characters | warns, still loads |
| 3 | Folder name equals frontmatter `name` | exact | skips the skill |
| 4 | Description length | at most 1024 characters | warns, still loads |
| 5 | Body length | at most 500 lines | warns, still loads |

The full rule set, every finding code and its severity are in
[references/rules.md](references/rules.md).

## Two validators, reported separately

This skill uses two validators and keeps their findings apart: museloop's appear
under their own `museloop.` codes, never as the bundled validator's.

**1. The bundled validator, `scripts/validate_agent_plugin.py`.** It is a single
Python file with a PEP 723 block declaring `jsonschema` and `pyyaml`, both of which
it imports, plus `referencing`, the library `jsonschema` uses to resolve schema
references, which it also imports. Run it with `uv run --script`. **It does not
need museloop installed, and it opens no network connection itself**: schema references
resolve only against the two bundled schemas and any other retrieval is refused.
Its first run needs its three declared dependencies available, which means a uv
cache that already holds them or a reachable package index. It validates the manifest against a bundled
copy of the schema bytes under this skill's `schemas/1.0.0/`, and refuses to run
(exit 2) unless those bytes hash to the sha256 values museloop records in
`src/museloop/schemas/agent_plugins/1.0.0/PIN.json`. When it runs
inside a museloop checkout or installed wheel, it also finds museloop's `PIN.json` and
refuses to run if the two pins disagree. It never fetches a schema: the `$schema`
URL in a manifest is an identifier, compared as a string.

**2. museloop's own validator, `museloop plugin validate --json`.** This needs a museloop
install, and it needs `MUSELOOP_AGENT_PLUGINS_ENABLED` set to a truthy value. museloop strips
the value and lowercases it, then compares it against `1`, `true` and `yes`. The
bundled validator runs it only when that variable is already set in its
environment, and reports its verdict on a line of its own. When the variable is
unset it says so and skips this step; it does not set the variable for you.

**With `MUSELOOP_AGENT_PLUGINS_ENABLED` unset, `museloop plugin validate` exits 1, prints a
refusal on stderr, and emits no JSON and no conformance result.** That exit 1 says
nothing about the package.

### Telling the exit-1 cases apart

`museloop plugin validate --json` exits 1 in more than one situation, so **the exit
status is not the discriminator. Whether stdout parses as JSON is.**

| Situation | Exit | stdout |
|---|---|---|
| Gate set, package loadable | 0 | JSON, `"loadable": true` |
| Gate set, a FATAL finding | 1 | JSON, `"loadable": false` |
| Gate set, path does not exist (observed) | 1 | JSON, `"loadable": false`, finding `plugin.root_invalid` |
| Gate unset | 1 | nothing; refusal text on stderr |

If stdout parses, read `loadable` and `findings`. If it does not parse, you know
only that this was not a FATAL report; do not conclude "the gate was unset" from
the missing JSON alone. Report the stderr text you actually saw. The bundled
validator does exactly that: no JSON from `museloop plugin validate` while the gate is
set stops the audit with exit 2 and quotes the first stderr line. So does a run
that does not finish within 120 seconds. When museloop's JSON does arrive, every
finding in it is reported as a `WARNING` named `museloop.<code>`, so a skill museloop
skips changes the audit's exit status even while museloop still says loadable.

### Schema validation is not the same as an allowlist comparison

Some validators check a manifest by comparing its keys with a hand-written list of
allowed keys, or by comparing that list with a schema's property set. That is not
validating against the schema: it misses types, the `name` pattern, the `const`
on `$schema`, and nested closed objects such as `author`. The bundled validator
runs the vendored JSON Schema (draft 2020-12) over the manifest and over
`mcp.json`. When you cite any other validator, say which of the two it does.

## Locate the script

The validator ships inside this skill's own directory, at
`scripts/validate_agent_plugin.py`. `load_skill` returns this text without that
directory, so set `SCRIPT` to whichever one of these copies you have:

```bash
# Seeded by `museloop init` (the skill as museloop installs it):
SCRIPT="${MUSELOOP_HOME_DIR:-$HOME/.museloop}/skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py"
# From a museloop checkout's repository root, or an installed Agent Plugin's package root:
SCRIPT=skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py
```

Use the seeded path when you work from any other directory, such as your own
project. Run `test -f "$SCRIPT"` before going on: a missing script is not an
audit result.

## Run the audit

Against an Agent Plugin root (a directory holding `plugin.json`):

```bash
uv run --script "$SCRIPT" ./agent-plugin/museloop
```

To include museloop's own verdict, set the gate inline on the same command:

```bash
MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run --script "$SCRIPT" ./agent-plugin/museloop
```

To check a directory of skills that is not a package, use `--skills-dir`. This is
the mode gate 1 uses over this repository's `skills/`:

```bash
uv run --script "$SCRIPT" --skills-dir skills/
```

**`skills/` in this repository is not an Agent Plugin root.** It holds
`skills/plugin.json`, an inert manifest with no `$schema`, so the positional form
rejects it with a FATAL finding. `--skills-dir` treats each immediate child that
contains a `SKILL.md` as one skill and **ignores everything else**: a `plugin.json`
at the top of the directory, and any child without a `SKILL.md`, such as
`skills/vendor/`. It prints an `ignored:` line for each. It reads no manifest, so
the manifest checks do not run in this mode.

### Exit status

| Exit | Meaning |
|---|---|
| 0 | No finding above advisory. |
| 1 | At least one finding: FATAL, SKIPPED, LIMIT or WARNING. |
| any other | The audit itself failed: bad arguments, an unreadable or missing input, schema bytes that do not hash to the pin, or a crash. Its findings, if any, are not a result. |

Treat exit 2 as "the audit did not happen", never as "findings" and never as
"clean". The script never reads stdin.

## Reading the output

Each finding is one line: severity, code, subject in brackets, message. The last
line is a summary with a count per severity and the exit status.

| Severity | Makes the package unloadable? | Meaning |
|---|---|---|
| `FATAL` | **yes** | museloop would reject the whole package. Almost always the manifest. |
| `SKIPPED` | no | museloop would drop one skill, or MCP, and load the rest. |
| `LIMIT` | no | Breaks an Agent Skills limit. museloop loads the skill anyway; `museloop plugin validate` reports the same condition only as a `WARNING`. |
| `WARNING` | no | museloop reports it and loads the package, for example an unrecognized top-level manifest key. |
| `ADVISORY` | no | Input for a human judgement. Never changes the exit status. |

The manifest is checked with museloop's two tolerances mirrored, so the verdict matches
museloop's: an unrecognized top-level key and a non-object `extensions` are WARNINGs
and are dropped before schema validation. Every other schema violation, including
an unknown key inside `author`, is FATAL.

### The description listing is advisory, and only a listing

In package mode, whenever it could read the manifest, the audit emits one
`ADVISORY` line, `manifest.description_listing`. It prints the manifest's declared
`description` beside the names of the skills that would load: a skill reported
`SKIPPED` is left out of the list. A manifest can describe skills the
package does not ship, and every mechanical check here still passes. **The audit
does not judge whether the two correspond.** That is a question about meaning, and
it is yours to answer by reading the line. The advisory alone never makes the
audit exit non-zero.

## Step by step

1. Set `SCRIPT` (see "Locate the script"), then run the bundled validator
   against the package root. Record the exit status.
2. If exit is 2, fix the cause it printed and run again. Nothing else is a result.
3. Read every FATAL first: the package does not load until they are gone.
4. Read SKIPPED: each one is a skill or an MCP server museloop will silently drop.
   Compare the discovered skill list with what the package is meant to ship.
5. Read LIMIT: fix each skill until it is inside the limits.
6. Read the ADVISORY listing and decide whether the description is accurate.
7. Run again with `MUSELOOP_AGENT_PLUGINS_ENABLED=1` set inline to add museloop's verdict.
   Report the two validators' results separately. Each LIMIT finding also
   appears there as a `museloop.skill.*` WARNING: one condition, seen by both.

## When you report an audit

- Quote the command and its exit status.
- Quote the summary line verbatim.
- Name which validator produced each finding.
- Say "loadable" only about museloop's verdict, and say that museloop only warns about the four limits.
- Do not say the package meets the Agent Skills limits unless the bundled
  validator ran and exited 0 or 1 with no LIMIT finding.

## Related skills

- `museloop-agent-plugin-creator`: author a new Agent Plugin from an empty directory.
- `museloop-event-plugin`: museloop event plugins, which are unrelated to Agent Plugins.
- `migrate-agent-plugin`: convert a client-specific agent plugin to the portable
  structure.
