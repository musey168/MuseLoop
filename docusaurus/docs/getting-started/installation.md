---
sidebar_position: 1
---

# 安装

## 前置条件

- **Python 3.11+**
- **herdr-core** —— museloop 唯一的终端后端，负责起会话、读写终端流、看智能体状态。
  装好后用 `hc --version` 确认版本；museloop 在 `PATH` 上先找 `hc`，再找 `herdr-core`。
- 机器上装了**至少一个受支持的 AI CLI 智能体**：
  - [Claude Code](https://docs.anthropic.com/en/docs/claude-code)（`npm install -g @anthropic-ai/claude-code`）—— 需要 Anthropic API key
  - [Kiro CLI](https://kiro.dev) —— 需要 AWS 凭证（这是默认 provider）
  - [Codex](https://github.com/openai/codex) —— 需要 OpenAI API key
  - 或者以下任意一个：Copilot CLI、Cursor CLI、Kimi CLI、Qwen Code、OpenCode CLI、Hermes、
    Antigravity CLI、Grok Build CLI、MiniMax Code、Oh My Pi
- **uv**（推荐）—— 一个快速的 Python 包管理器。安装它：
  ```bash
  curl -LsSf https://astral.sh/uv/install.sh | sh
  ```

## 安装 museloop

import Tabs from '@theme/Tabs';
import TabItem from '@theme/TabItem';

<Tabs>
<TabItem value="uv" label="uv（推荐）">

```bash
uv tool install museloop
```

</TabItem>
<TabItem value="pip" label="pip">

```bash
pip install museloop
```

</TabItem>
<TabItem value="source" label="从源码">

```bash
git clone https://github.com/musey168/museloop.git
cd museloop
uv tool install .
```

</TabItem>
</Tabs>

## 启动 API server

museloop 用一个本地 API server 协调会话。在一个专门的终端里启动它：

```bash
museloop-server
```

应该会看到类似这样的输出：
```
INFO:     Started server process
INFO:     Uvicorn running on http://127.0.0.1:9889
```

在你能用 `museloop launch`、`museloop session` 或任何编排命令之前，这个 server **必须正在运行**。没有它，命令会以 `Failed to connect to museloop-server` 失败。

:::tip
在你工作期间，让 `museloop-server` 一直跑在它自己的终端标签里。
:::

仓库里还有一个本机启动脚本 `scripts/serve-local.sh`，它跑同一套服务但默认监听
`127.0.0.1:8000`，并在启动前初始化状态库：

```bash
scripts/serve-local.sh               # 后台运行，监听 127.0.0.1:8000
scripts/serve-local.sh --foreground  # 前台运行，Ctrl-C 停
```

## 验证安装

在另一个终端里：

```bash
museloop --version
# museloop, version 2.x.x

museloop profile list
# 显示可用的智能体 profile
```

## 更新

```bash
museloop update
```

它会自动识别你的安装方式（PyPI、git、本地）并运行对应的升级命令。细节见 [`museloop update`](../reference/cli-commands.md#museloop-update)。

:::note
`museloop update` 要求 museloop 是以 uv tool 安装的。如果你是用 pip 装的，改用 `pip install --upgrade museloop`。
:::

## 装了哪些东西

| 命令 | 用途 |
|---------|---------|
| `museloop` | 启动和管理智能体会话的主 CLI |
| `museloop-server` | 协调会话的 API server（端口 9889） |
| `museloop-mcp-server` | 把编排工具暴露给智能体的 MCP server |
| `museloop-ops-mcp-server` | 供外部集成使用的运维 MCP server |

配置与数据存放在 `~/.museloop/`，其中 `settings.json` 是统一配置文件，`.env` 是受管环境变量文件。
换 provider 不用换目录；只有用 Kiro CLI 时才需要 AWS 凭证。
