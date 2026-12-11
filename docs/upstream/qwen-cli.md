# Qwen Code provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 可以用 `--provider qwen_cli` 启动 Qwen Code。这延续了 SparkyWen 在
[PR #412](https://github.com/musey168/museloop/pull/412) 中的工作，
在 [issue #376](https://github.com/musey168/museloop/issues/376) 里跟踪。

## 安装与鉴权

按 [官方安装指南](https://qwenlm.github.io/qwen-code-docs/en/users/quickstart/)
安装 Qwen Code。使用 Qwen **0.28 或更高版本**（需要 `--json-file`）。
检查 `qwen --version`，在 museloop 之外先启动一次 `qwen`，完成交互式登录和首次运行
设置，再去启动智能体。该 provider 使用既有的原生登录；它既不复制凭据，也不替换
`HOME`。

Qwen 账号鉴权（包括 **Qwen Subscription**）和 OpenAI 兼容 API 鉴权都由 Qwen 自己
处理。Qwen 账号订阅和 Alibaba Coding Plan 的 API key 是两条不同的鉴权路径。当已经
选中了一个可用的原生订阅登录时，不需要 API key。参见
[Qwen 鉴权文档](https://qwenlm.github.io/qwen-code-docs/en/users/configuration/auth/)。

最初的测试素材是在 Qwen 0.19.x 上录制的。Qwen 0.28 换了最终回复的标记；该 provider
能识别它的 `◆` 最终答案，并排除 `∴` 思考面板。响应提取走原生 JSON 输出。

## 启动

```bash
museloop install developer --provider qwen_cli
museloop launch --agents developer --provider qwen_cli --auto-approve
```

使用 **tmux** 后端。该 provider 尚未在 herdr 上验证通过。
一个 profile 可以直接指定 Qwen：

```yaml
---
name: qwen-developer
description: Implement and verify the assigned task
provider: qwen_cli
role: developer
# Optional: use an id available to your selected native authentication.
# model: qwen4-max
mcpServers:
  museloop-mcp-server:
    type: stdio
    command: museloop-mcp-server
    args: []
---
Implement the assigned task and report changes and verification results.
```

启动时显式指定的模型会覆盖 profile 里的模型。两者都没设置时，Qwen 使用它自己的原生
选择。museloop 不改变鉴权方式，也不改推理设置。这些设置请用 Qwen 自己支持的配置来
调。

## Profile、skills 与 MCP

museloop 通过 `--append-system-prompt` 追加角色、skill 目录和建议性工具策略；它不会
替换 Qwen 内置的编码提示词。Qwen 原生的全局设置和 skills 依然可用。项目上下文遵循
Qwen 的配置；如果你的项目用的是 `AGENTS.md` 而不是 Qwen 默认的 `QWEN.md`，请配置
相应的上下文文件名。

每个终端会拿到一个私有、权限为 0600 的 `--mcp-config` 文件。server 字段被保留，
可选的 `args` 与 `env` 被归一化，并注入 `MUSELOOP_TERMINAL_ID`。museloop Agent
Plugin 的 **stdio** MCP server 会合并进这个文件。在 Qwen 里原生配置的远程 MCP 仍由
Qwen 自己负责；通过 museloop 的 agent plugin 映射器投递远程 transport 不在这个适配器
的声明范围内。配置文件在清理时和初始化失败时都会被删除。

Qwen 自带一个 team 版 `send_message` 工具，它的名字与 museloop 的 MCP
`send_message` 冲突；启动时用 `--exclude-tools send_message` 排除原生工具。
智能体应当用 `mcp__museloop-mcp-server__send_message` 来做 museloop 回调。

## 状态与响应处理

每次启动还会在 `MUSELOOP_HOME_DIR/tmp/qwen/<terminal-id-hash>/`（权限 0700）下拿到一个
私有、权限 0600 的 `--json-file` 日志。这个持久路径让重启后的 museloop 能重新连上一个
仍在运行的 CLI；它不会重启 CLI，也不会另开一段对话。最终输出来自原生 assistant 文本
块；思考、工具结果和嵌套 agent 事件都被排除。新的派发在粘贴前会先给日志打检查点，
所以上一轮的答案无法满足新一轮。残缺的 JSON 记录会等待换行；日志缺失或损坏时
fail closed。原始终端输出绝不会被当成最终答案。日志里可能含有私密上下文，会随终端
一起删除；不要把它当测试素材发布出去。

该 provider 用合成后的终端画面判断就绪状态，包括对「处理中」的复查，所以原始的
只追加日志里残留的过时 spinner 不会让一个已完成的回合一直被占住。保持
`MUSELOOP_PYTE_STATUS=true`（默认值）。必须用字面量 `true`；该 provider 不会改动
共享的环境变量布尔解析器。

- 首次输入之前就绪的合成器是 `idle`；在原生用户事件确认了当前派发、且合成器回来
  之后是 `completed`。
- 活跃的 `esc to cancel` 提示表示 `processing`。
- 没有正常就绪合成器的审批提示是 `waiting_user_answer`。已完成回答里的
  「Do you want to proceed」之类的措辞不算对话框。
- 识别到的致命 CLI 错误是 `error`；无法识别的画面保持 `unknown`。

启动轮询和终端调用会让出服务器的事件循环。主题/工作区设置保持原有的启动行为。
识别到的 Qwen 0.28 鉴权选择器会让初始化迅速失败并给出诊断信息；它绝不会被自动
回答。重试前请检查网络连通性和原生登录状态。敲一次 Enter 会提交带括号粘贴的输入。
响应提取会去掉工具面板和选择器行，并拒绝只有思考或为空的响应，而不是把原始终端
输出当成答案返回。

初始化遵守服务器的 `provider_init_timeout` 及其 per-profile 覆盖值，启动对话框阶段
和就绪阶段都有 180 秒的下限。`startup_prompt_handler_timeout` 的空闲计时只在第一个
对话框被回答之后才开始，并在之后每个对话框被回答后重置。

## 工具限制与上限

CLI 以 `--approval-mode yolo` 启动。museloop 的 `allowedTools` 限制**只作用于提示词，
不是强制沙箱**。在这个 provider 上，被限制的角色必须按「拥有不受限的工具访问权」
来对待。参见[工具限制](tool-restrictions.md#provider-强制机制)。

Qwen 原生有 `qwen --resume`，但 Qwen 的会话恢复没有通过 museloop 的 HTTP 恢复契约
暴露出来。

不支持自动恢复被吞掉的收件箱提交：这个适配器不会回读 Qwen 的输入框。如果一条消息
仍留在输入框里未发出，请在提交或重试之前先查看终端，避免重复输入。

像 `/compress` 和 `/stats` 这样的本地斜杠命令，要直接在 Qwen 终端里执行，不要通过
museloop 的消息输入框或输入 API。Qwen 不会为这些命令发出正常的用户日志事件，所以
它们执行完后 museloop 可能仍停在 `processing`，或者直到下一次普通提示才肯接受
最后一次答案提取。该适配器保留了日志确认守卫，避免把被吞掉的提交误判成成功完成。

## 开发检查

```bash
uv sync --locked --all-extras --dev
uv run pytest test/providers/test_qwen_cli_unit.py test/providers/test_qwen_cli_regressions.py -o addopts=
# Use the ONE native auth store; put test conversations in a separate directory.
export QWEN_HOME="${QWEN_HOME:-$HOME/.qwen}"
export QWEN_RUNTIME_DIR="$(mktemp -d)"
uv run pytest test/e2e/ -k QwenCli -m e2e -o addopts=
```

实况测试会启动一个独立的 museloop server，使用一次性的 museloop 状态。它们显式复用
`QWEN_HOME`，并用 `QWEN_RUNTIME_DIR` 隔离会话与运行时。原生 Qwen 配置（含 hooks 和
MCP）照常生效。请使用为这些测试配置好鉴权的账号。**不要复制订阅凭据**：刷新令牌可能
会轮换，导致原来的存储失效；Qwen 也会拒绝文件符号链接。测试素材和日志里不会出现任何
凭据内容。
