# 使用 tmux 会话

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

所有 museloop 智能体会话都跑在 tmux 里。你可以直接 attach 到某个会话，实时观察或与智能体交互。

## 常用命令

```bash
# List all sessions
tmux list-sessions

# Attach to a session
tmux attach -t <session-name>

# Detach from session (inside tmux)
Ctrl+b, then d

# Switch between windows (inside tmux)
Ctrl+b, then n          # Next window
Ctrl+b, then p          # Previous window
Ctrl+b, then <number>   # Go to window number (0-9)
Ctrl+b, then w          # List all windows (interactive selector)

# Delete a session (cleanly, via museloop)
museloop shutdown --session <session-name>
```

## 交互式窗口选择器

**列出所有窗口（Ctrl+b，然后按 w）：**

![tmux 窗口选择器](./assets/tmux_all_windows.png)

## 向派生出来的智能体转发环境变量

默认情况下，只有很紧的一组允许名单环境变量（`HOME`、`PATH`、`SHELL`，以及 `MUSELOOP_*` / `KIRO_*` / `MISE_*` / `AWS_*` 前缀）会传到 tmux 内派生出的智能体。这个过滤既让 `tmux new-session -e` 的 argv 保持在内核上限以内，也避免 museloop 自己跑在某个 provider 内部时出现嵌套会话死循环。

要把额外的变量转发给**主管以及同一会话中之后派生出的每一个 worker**（通过 `assign` / `handoff` / Web 界面），给 `museloop launch` 传 `--env KEY=VALUE`：

```bash
museloop launch --agents code_supervisor \
  --env MNEMOSYNE_DIR=/root/mnemosyne \
  --env ISAAC_CHANNEL=room:engineering
```

这个参数可以重复传。值走请求体而不是 URL，所以密钥不会落进 museloop-server 的 HTTP 访问日志。

在 CLI 边界上会被拒绝的：

- 匹配 `CLAUDE` / `CODEX_` / `__MISE_` 的键（预留给 provider 鉴权——那 6 个 `CLAUDE_CODE_USE_*` / `CLAUDE_CODE_SKIP_*` 鉴权开关被明确放进允许名单）。
- 在 provider CLI 首次调用工具之前就决定面板里跑什么的键：`LD_*` 与 `DYLD_*` 加载器系列以及 `GCONV_PATH`；`PATH`、`HOME` 与 `SHELL`，它们决定 shell 启动时用的程序和 rc 文件；shell 钩子 `BASH_ENV`、`ENV`、`ZDOTDIR`、`PROMPT_COMMAND`、`PS0`、`PS1`、`PS2`、`PS4`；解释器钩子 `PYTHONSTARTUP`、`PYTHONPATH`、`PYTHONHOME`、`PYTHONUSERBASE`、`PERL5OPT`、`PERL5LIB`、`PERLLIB`、`NODE_OPTIONS`、`NODE_PATH`、`RUBYOPT`、`RUBYLIB`；以及 `AWS_CONFIG_FILE` / `AWS_SHARED_CREDENTIALS_FILE`，provider CLI 启动时鉴权会读它们（某个 profile 的 `credential_process` 会执行文件里指定的命令）。这些位置上的值会在智能体第一次调用工具之前就以操作者身份执行，所以没有允许名单。这是拒绝名单，会落后于新 provider 和新的启动钩子。只有在智能体自己运行程序时才起作用的变量（`GIT_SSH_COMMAND`、`EDITOR`、`PAGER`）不会被拒：智能体能不能运行程序，取决于工具策略。
- 不符合 `[A-Za-z_][A-Za-z0-9_]*` 的键（非 POSIX 名字会搞坏 shell）。
- 大于等于 2048 字节的值（单变量上限，用来让 tmux 的 argv 保持在内核限制以内——见 PR #246）。

转发出去的变量保存在 museloop-server 的进程内存里，会话删除时随之丢弃；重启 museloop-server 也会清空。

### 通过 ops-MCP 的 `launch_session` 工具

外部智能体通过 `museloop-ops` MCP server 驱动 museloop 时，用 `launch_session` 上的
`env_vars` 映射转发同样的变量——与 `museloop launch --env` 是同一套机制、
同一套校验、同样的请求体投递方式：

```python
launch_session(
    agent_profile="code_supervisor",
    env_vars={
        "MNEMOSYNE_DIR": "/root/mnemosyne",
        "ISAAC_CHANNEL": "room:engineering",
    },
)
```

工具边界上执行的是同样的规则——被封禁的
`CLAUDE` / `CODEX_` / `__MISE_` 前缀（那 6 个 `CLAUDE_CODE_USE_*` /
`CLAUDE_CODE_SKIP_*` 开关在允许名单里）、上面那些加载器/shell/解释器启动键、
非 POSIX 键、以及大于等于 2048 字节的值——所以服务器会拒绝的条目，会让工具调用
明确报错，而不是悄悄消失。CLI、ops-MCP 工具和 `POST /sessions` 本身共用同一个
校验器（`utils/forwarded_env.py`），这样几条路径不会走偏；直接发 HTTP 的调用方会
收到 422，并指明是哪个键。

## 回滚深度（`history-limit`）

museloop 与你共用默认的 tmux server，并且在创建面板之前，会把该 server 的
**全局** `history-limit` 提升到 50000 行（如果当前值更低的话）。它绝不会把你已经
设得更高的值调低；如果读不到当前值，它就原样不动这个选项。

原因：worker 的回复是从面板的回滚缓冲里读回来的。tmux 默认保留 2000 行，比
museloop 尝试读取的最大深度（5000 行）要浅，所以一条长回复加上 TUI 收尾时的
重绘，就可能把响应整个挤出回滚缓冲，导致主管收到的是被截断的回复，或者什么都没
收到（#728）。50000 与仓库推荐的 `.tmux.conf` 一致。

影响面：因为这个选项是全局的，你在该 server 上新建的窗口和会话也会拿到提升后的
值。已经存在的面板保持它们已有的回滚深度；其上限之后是否会变，取决于 tmux 版本
（3.7 起，提升后的值对之后到达的输出生效；3.7 之前，已存在的面板保持创建时的
上限）。内存是按需惰性分配的，只由真正被填满的面板占用：一个保存 50000 行、
每行 100 字符的面板大约占 38 MB 的 tmux 内存，而 2000 行时大约 1.8 MB。

要调整这个下限，在 museloop-server 的环境里设置 `MUSELOOP_TMUX_HISTORY_LIMIT`。
`MUSELOOP_TMUX_HISTORY_LIMIT=0` 会完全关闭提升；小于 5000 的值意味着最深层的
提取读不出来，museloop 会把它们裁剪到面板能容纳的范围。

## 注意事项

- museloop 的会话名会自动加上 `museloop-` 前缀。在 `tmux attach`、`museloop session send` 或 `museloop shutdown` 里引用会话时要用带前缀的名字（例如 `museloop-my-task`）。拆除流程从不遗留那个命名空间：`museloop shutdown --session my-task` 和 `DELETE /sessions/my-task` 实际作用的都是 `museloop-my-task`；而且 museloop 拒绝杀掉名字没有该前缀的 tmux 会话，所以与操作者共用同一个 tmux server 的个人会话不会被误伤。
- 优先用 `museloop shutdown` 而不是 `tmux kill-session`：`museloop shutdown` 会先让每个 provider 干净退出，再拆掉 tmux 会话，从而避免残留的 CLI 进程。
