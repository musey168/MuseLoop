# Contributing

LoopForge's platform lives at the repository root. Read `AGENTS.md` before changing it.

For platform changes, preserve upstream engine, repository and handler boundaries. Keep identity, provider and deployment adaptations explicit. Add a regression test for a behavioral fix and document schema or runner-protocol compatibility changes.

The platform binary embeds the chatbot frontend from `web/native-chat`, so build it (Node 22+) before the Go checks; this also runs the chatbot tests.

```bash
bash scripts/build-chatbot.sh
go test -p=2 ./... -count=1 -timeout=180s
go vet ./...
python3 scripts/check-public.py
bash scripts/scan-secrets.sh
```

Community contributions do not require private source manifests or hash updates. Maintainers keep source synchronization records locally, separate from the public CI checks. See [the maintenance policy](docs/upstream-sync.md).

Run the [public browser acceptance suite](e2e/public/README.md) for authentication, preferences or execution changes. Paid model and external knowledge tests require explicit operator configuration; state passed, failed, skipped and not-run checks accurately.

Platform pull requests run the `core`, `webtest`, `browser`, and `first-run` jobs in parallel. The stable check `platform-required` passes when all four succeed. A repository administrator has to mark `platform-required` as a required status check in GitHub branch protection. This repository does not change that GitHub setting.

Public pull requests must not contain credentials, private infrastructure, employee access defaults or production datasets. Preserve existing user files. Keep source attribution and third-party licenses. Describe the problem, resulting behavior and the validation actually performed in the PR.

## Issue status labels

To help external contributors tell which issues are still under evaluation versus ready to work on, the repository uses a mutually exclusive set of status labels:

- `needs-triage`: Newly opened and awaiting maintainer classification.
- `need more info`: Needs additional details or reproduction steps before triage can proceed.
- `discussion`: Under design or roadmap discussion.
- `pending`: On hold or blocked by prerequisite architectural changes or scheduling.
- `accepted`: Confirmed and ready to be worked on.
- `in progress`: A maintainer or community contributor is actively working on it.

Collaboration labels can be combined with status labels:

- `help wanted`: Maintainers welcome community pull requests.
- `good first issue`: A scoped task suitable for a first contribution.

External contributors should look for issues labeled `accepted` together with `help wanted` (or `good first issue`). Please leave a comment on the issue before starting implementation so maintainers can mark it `in progress` and avoid duplicated effort.
