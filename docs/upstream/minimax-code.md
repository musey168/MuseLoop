# MiniMax Code Provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概述

`mcode` provider 在 museloop 的 tmux 窗口里把交互式 MiniMax Code CLI（`mcode`）作为
一个长期存活、多轮对话的 agent 运行。museloop 在一个 bootstrap 轮次里注入选定的
agent profile 和 skill 目录，然后通过一个终端本地的 MiniMax Plugin 暴露 `handoff`、
`assign`、`send_message` 等编排工具。

该 provider 面向公开的 `@minimax-ai/code` 包及其全屏 TUI。状态与响应提取是对照
`0.1.2` 校准的；如果后续版本的可见标记有变化，可能需要更新夹具。

## 安装与鉴权

安装公开包，并在 museloop 之外完成一次鉴权：

```bash
npm install -g @minimax-ai/code
mcode login
mcode --version
```

MiniMax Code 也可以使用其常规 `config.yaml` 里配置的 provider 凭据。绝不要把访问令牌
或 API key 写进 museloop profile，或提交到仓库里。

## 快速开始

```bash
museloop install developer --provider mcode
museloop-server
museloop launch --agents developer --provider mcode
```

用 frontmatter 把某个 profile 固定到这个 provider：

```yaml
---
name: minimax_developer
description: Developer backed by MiniMax Code
provider: mcode
role: developer
---

Implement the requested change and verify it.
```

museloop 只在终端本地那份 `config.yaml` 副本里设置 `defaultModel`。选择优先级依次是：
显式的会话/终端 API `model` 参数，然后是 profile 的 `model:`，然后是用户保存的
`defaultModel`。都没设置时，museloop 使用 `minimax/MiniMax-M3`。用户正常的配置不会被
改动。已保存的旧版和自定义选择、已经带限定符的模型键、以及 provider 设置都会保留。
任何显式的裸模型 ID 都会被规范化成 `minimax/<model-id>` 形式的键；例如 `MiniMax-M3`
变成 `minimax/MiniMax-M3`。带限定符的键遵循 MiniMax Code 所配置的托管模型源或
API-key 模型源。

例如，给一个 `mcode` agent profile 加上下面这段 frontmatter，然后用
`museloop launch --agents <profile-name> --provider mcode` 启动它：

```yaml
provider: mcode
model: minimax/MiniMax-M3
```

`museloop launch` 没有 `--model` 选项。模型选择要通过 profile 或会话/终端 API 来配置。

M3 是这个适配器已验证的默认模型。公开的
[`@minimax-ai/code@0.6.12` 包](https://www.npmjs.com/package/@minimax-ai/code/v/0.6.12)
要求使用带限定符的 `provider/model` 键，并且其托管目录和 API-key 目录中都包含 M3。
它的 Flash 条目是 `MiniMax-M3.1-Flash-Preview`，而不是最终的
`MiniMax-M3.1-Flash` 键，所以 museloop 不会宣称支持最终版 Flash，也不会把那个键
别名到 Preview。模型发现和推理由 CLI 负责；museloop 的 `/agents/providers` 响应保持
其通用的 `name`、`binary`、`installed` 结构。

## 运行时行为

museloop 启动的命令大致等价于：

```text
env MINIMAX_DATA_DIR=<private-terminal-data> TERM=xterm-256color \
  mcode '<profile, skill catalog, policy, and bootstrap instruction>'
```

bootstrap 会要求 MiniMax Code 保留所提供的指令，并回复 `MUSELOOP_MCODE_READY`。
museloop 会等这一轮稳定下来，才投递第一个任务。之后收件箱消息采用括号粘贴后加一次
回车。MiniMax Code 可以在处理过程中排队输入，因此支持急切收件箱投递。

museloop 把 TUI 的 `Loading` 或 `Running` 活动行识别为处理中，把审批选择器识别为等待
用户回答，把 `Completed in` 加上编辑器识别为已完成。最后一条消息的提取只返回最后那
个 assistant 块；思考行、工具面板、耗时说明和编辑器都被略去。

## 鉴权与 Plugin 隔离

每个终端都会得到一个位于下列位置之下的确定性私有目录：

```text
<MUSELOOP_HOME_DIR>/providers/minimax_code/<sha256-terminal-id>/
```

museloop 只从 `MINIMAX_DATA_DIR`（或 `~/.minimax`）复制下列这些已有的鉴权/配置路径：

- `config.yaml`
- `local-runtime.auth.json`
- `cli-auth/`

它不会复制用户安装的 Plugin。私有根目录和各子目录使用 `0700` 权限；复制和生成的
文件使用 `0600` 权限。museloop 在正常清理过程中会删除该终端目录，并且能在
`museloop-server` 重启之后重建这项清理。

对于带 `mcpServers` 的 profile，museloop 会生成一个包含 `servers.mcp.json` 的本地
MiniMax Plugin。stdio server 会收到终端专属的 `MUSELOOP_TERMINAL_ID`；基于 URL 的
`http` 和 `sse` profile 条目会被序列化成 MiniMax Code 的 `streamable-http` 和 `sse`
传输，并保留各自的 header。工具调用超时设为 600 秒，这样同步 handoff 不会被默认的
MCP 超时切断。绝对可执行路径会被转换成裸命令加上一个终端本地的 `PATH` 前缀，因为
MiniMax Plugin schema 要求命令由 PATH 解析。

已安装的 [agent plugin](agent-plugins.md) 声明的 MCP server 会在启动时被合并进这个
生成的 Plugin，和 profile 自带的那些合并在一起 —— 每次创建终端时重新计算，而不是持久
化，所以路径不会失效。这里有一条约束是这个 provider 特有的：MiniMax Plugin schema 只
接受匹配 `^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$` 的 server 名字，所以像 `Acme` 这样
的 agent-plugin server 会对 `mcode` 跳过并给出报告，而对其他 provider 正常投递。之所以
跳过而不是透传，是因为序列化器会在创建终端时拒绝这种名字，那样你损失的就不是一个
工具，而是整个 agent。

## 工具限制

MiniMax Code 没有公开的原生开关来支持 museloop 的 `allowedTools` 词汇。受限的 profile
会在 bootstrap 提示词里收到 museloop 共用的安全指令。这是软性的、建议性的约束：模型
可以无视这些指令，所以不要把 `mcode` 用于安全关键的受限 worker。`--yolo` 仍然会把
museloop profile 解析成不受限的 `['*']`。

生成的 Plugin 只包含所选 profile 声明的 MCP server。这缩小了注入的 Plugin 表面，但
并没有硬性禁用 MiniMax Code 的内置工具。

## 故障排查

### 登录界面或鉴权错误

在普通终端里运行 `mcode login`，确认 `mcode` 能正常启动。如果设置了
`MINIMAX_DATA_DIR`，就在同一个数据目录里完成鉴权。

### 编排工具不见了

确认 `museloop-mcp-server` 与 `museloop-server` 安装在同一个 Python 环境里，然后重建
终端。museloop 会在启动时重新生成 Plugin 及其终端 ID。

### 终端一直处于处理中或输出不完整

attach 到对应的 tmux 会话，检查可见的 `Loading`、`Running`、审批和 `Completed in`
标记。报告解析回归时，请附上脱敏后的面板抓取内容以及 `mcode --version`。

## 验证

```bash
PYTHONPATH=src .venv/bin/python -m pytest \
  test/providers/test_minimax_code_unit.py \
  test/providers/test_provider_manager_unit.py -k minimax_code \
  -q -o 'addopts='

PYTHONPATH=src .venv/bin/python -m pytest -m e2e \
  test/e2e/test_handoff.py test/e2e/test_assign.py \
  test/e2e/test_send_message.py test/e2e/test_allowed_tools.py \
  test/e2e/test_supervisor_orchestration.py \
  -k MiniMaxCode -v -o 'addopts='
```

### Agent-plugin 的 MCP 工作目录

它的 MCP 配置格式没有工作目录键（2026-09-16 对照厂商自己的 MCP 文档核实过），所以
museloop 通过 `/bin/sh -c 'cd -- "$1" && shift && exec "$@"'` 启动 server 来携带 agent
plugin 声明的 `cwd`。`exec` 会替换掉 shell，环境变量原样传递，参数边界也得以保留，
因为每个参数始终是独立的 argv 元素。在没有 `/bin/sh` 的主机上，这样的 server 会被以
`mcp.cwd_unsupported` 跳过，而不是在错误的目录里启动。
完整的按 provider 分类表格见 [Agent Plugins](agent-plugins.md)。
