# Devcontainer Feature (museloop)

This document describes how to use the official museloop devcontainer feature, how to validate it locally, and how it should be released.

## Goal

Install museloop inside a devcontainer with one feature block, optionally build Web UI assets, and optionally autostart `museloop-server`.

## Options

The feature supports these options:

- `version` (string, default: `latest`) - git ref to checkout (`latest`, tag, or commit SHA)
- `webui` (boolean, default: `false`) - build web assets during install
- `port` (string, default: `9889`) - server port used by entrypoint autostart
- `autostart` (boolean, default: `false`) - run `museloop-server` when container starts

## Usage

### 1) Published feature usage (recommended)

Use after publishing to GHCR:

```json
{
  "features": {
    "ghcr.io/musey168/museloop/museloop:2": {
      "version": "latest",
      "webui": false,
      "port": "9889",
      "autostart": false
    }
  }
}
```

### 2) Local feature usage (for development and testing)

Use directly from the repository checkout:

```json
{
  "features": {
    "./.devcontainer/features/museloop": {
      "version": "latest",
      "webui": false,
      "port": "9889",
      "autostart": false
    }
  }
}
```

If you enable `webui: true`, ensure `npm` is available in the container (for example by adding `ghcr.io/devcontainers/features/node:1`).

## Validation

### Mandatory smoke checks

Run in the target container environment:

```bash
sudo VERSION=latest WEBUI=false AUTOSTART=false bash .devcontainer/features/museloop/install.sh
museloop --help
museloop-server --help
```

### Optional full checks

```bash
sudo VERSION=latest WEBUI=true AUTOSTART=false bash .devcontainer/features/museloop/install.sh
```

Then verify one of these web artifact layouts exists for the selected version:

- `/usr/local/share/museloop/repo/web/dist/index.html` (older layout)
- `/usr/local/share/museloop/repo/src/museloop/web_ui/index.html` (current layout)

## Notes

- Default repo source is official upstream: `https://github.com/musey168/museloop.git`
- `REPO_URL` may be overridden only for testing/custom forks
- Feature manifest depends on `ghcr.io/devcontainers/features/python:1` to guarantee `pip` availability

## Release Plan

1. Keep feature in draft PR until smoke checks pass.
2. Merge into `main` after review.
3. Build and publish feature artifact to `ghcr.io/musey168/museloop/museloop` with major tag `:2` and immutable version tag.
4. Update repository docs/examples to use published registry reference.
5. Run post-release verification by creating a fresh devcontainer from the published feature block.
6. Announce availability in release notes and include rollback note (pin to previous known-good feature tag).
