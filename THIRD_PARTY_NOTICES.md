# Third-Party Notices

## Platform editor distributions

- `web/monaco/`: Monaco Editor, MIT, Microsoft. The original `LICENSE` and `ThirdPartyNotices.txt` are included.
- `web/vscode-web/`: Code-OSS web distribution from `vscode-web@1.91.1`, based on Microsoft Visual Studio Code. The Code-OSS MIT license and upstream third-party notices are included in that directory. This is not the proprietary Microsoft-branded Visual Studio Code distribution.
- `go.mod` / `go.sum`: Go dependencies; complete original module licenses and notices are bundled in `third_party/go/THIRD_PARTY_NOTICES.txt`. Refresh with `python3 scripts/collect-go-notices.py --write` after reviewing dependency changes. Binary distributions must retain this bundle.

## Executor CLI packages

The Docker build downloads pinned Codex, CodeBuddy and DeepSeek Harness (`@deepseek-ai/dsh`, MIT) CLI packages from their provider registries. DeepSeek Harness depends on `@img/sharp-libvips-linux-x64` / `@img/sharp-libvips-linux-arm64`, unmodified prebuilt libvips shared libraries under LGPL-3.0-or-later; the library versions are listed in the package's `versions.json`, and their sources are available from https://github.com/libvips/libvips and https://github.com/lovell/sharp-libvips. Claude Code is proprietary and is not included in published images. When a conversation asks to install a missing CLI, the platform downloads the pinned `@anthropic-ai/claude-code` or `@deepseek-ai/dsh` package, or the public npm package for OpenCode, Kimi Code or Pi, into the installation's data directory. Cursor CLI and Antigravity are installed with their providers' installers. A LOOP sandbox that selects Claude Code, OpenCode, Kimi Code or Pi installs the same package on first use. These packages and their bundled dependencies retain the licenses/notices shipped by their providers and are subject to those providers' terms; they are not relicensed under LoopForge's MIT license. Provider accounts, credentials and service terms apply separately. The installed packages retain their original license/readme files.

The platform image also includes the official WeCom CLI `@wecom/cli@1.3.4` and its matching platform binary package, distributed under the MIT License, Copyright (c) 2026 WeCom. Their original license and readme files are retained in the image's npm package directories. Source: <https://github.com/WecomTeam/wecom-cli>.

The platform source was contributed by the repository owner from the recorded upstream master and is distributed under the root MIT license.
