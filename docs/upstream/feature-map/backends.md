# backends（后端概览）

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

backend 是 museloop 的智能体终端真正跑起来的地方。状态检测和收件箱投递在每种
backend 上都不一样，所以在 tmux 上通过的检查到 herdr 上可能就失败。
在信任某个状态之前，先弄清自己用的是哪种 backend。

本条目中的代码引用已对照 commit `5a417bb55c4c32a1c7cc0255d20d274252603283` 核对过。

## 现有内容

- **`tmux`**（默认，稳定）：`backends/tmux_backend.py`。museloop 读取窗格输出并
  匹配模式来检测状态；收件箱看门狗靠轮询。见 [tmux.md](../tmux.md)。
- **`herdr`**（实验性）：`backends/herdr_backend.py` 和
  `services/herdr_inbox_service.py`。一个 museloop 会话就是一个 herdr workspace，
  一个终端就是一个 tab。herdr 通过 Unix socket 上报智能体状态，所以收件箱投递是
  事件驱动的。见 [herdr.md](../herdr.md)。
- **`herdr-app`**（实验性）：`backends/herdr_app_backend.py`。终端跑在一个
  herdr-core（`hc`）会话里，Herdr 桌面应用可以把它显示出来。见
  [herdr-app.md](../herdr-app.md)。
- **`BackendFactory`** 在启动时挑一个（`backends/factory.py:27-107`）。

## 用户如何触达它

优先级从高到低（`backends/factory.py:3-4`、`services/config_service.py:230-233`）：

1. `museloop-server --terminal tmux|herdr|herdr-app`
2. `MUSELOOP_TERMINAL_BACKEND`
3. `settings.json` 里的 `terminal.backend`（或 `museloop config set terminal.backend <name>`）
4. `tmux`

会话名：herdr 用 `terminal.herdr_session` / `MUSELOOP_HERDR_SESSION`（默认 `museloop`），
herdr-app 用 `terminal.herdr_app_session` / `MUSELOOP_HERDR_APP_SESSION`
（默认 `museloop`，绝不用 `default`）。

## 怎么驱动它

这些用的是 `mock_cli`，所以不需要 provider 登录（怎么把它放到 `PATH` 上见
[providers](providers.md)）。在 herdr 上，要从一个 shell 里启动 herdr server，
并把 `test/providers/fixtures/bin` 放在 `PATH` 里：已经在跑的 herdr server 会保留它
原有的环境，所以先把现有的测试 server 停掉，并用一个临时会话名
（`backends/herdr_backend.py:1228-1248`）。

**tmux**，server 由普通的 `museloop-server` 启动：

```bash
curl -s http://localhost:9889/health | python3 -m json.tool | grep backend
```
```
    "terminal_backend": "tmux",
```

```bash
museloop launch --agents developer --provider mock_cli --headless "hello map"
tmux list-sessions
museloop shutdown --session museloop-<id>
```
```
Session created: museloop-<id>
Terminal created: developer-<suffix>
hello map
museloop-<id>: 1 windows …
✓ Shutdown session 'museloop-<id>'
```

**herdr**（在 museloop 2.5.4 配 herdr 0.9.3 上抓取），server 由
`museloop-server --terminal herdr` 启动，并设置了 `MUSELOOP_HERDR_SESSION=museloop-map`：

```bash
curl -s http://localhost:9889/health | python3 -m json.tool | grep -E 'backend|herdr'
```
```
    "terminal_backend": "herdr",
        "herdr": "ok",
        "herdr-core": "unavailable",
```

```bash
museloop launch --agents developer --provider mock_cli --headless "hello herdr"
herdr --session museloop-map workspace list
```
```
Session created: museloop-<id>
Terminal created: developer-<suffix>
hello herdr
{"id":"cli:workspace:list","result":{"type":"workspace_list","workspaces":[{"active_tab_id":"w1:t1","agent_status":"unknown","focused":true,"label":"museloop-<id>","number":1,"pane_count":1,"tab_count":1,"workspace_id":"w1"}]}}
```

workspace 的 `label` 就是 museloop 的会话名。herdr 上的收件箱投递会记录它的触发方式
（`trigger: herdr-event`、`herdr-settle`、`settled-sweep`、`reconcile-sweep`），所以
`grep trigger: ~/.aws/museloop/logs/museloop_*.log` 能看出事件通路是否还活着
（[herdr.md](../herdr.md#event-driven-inbox-delivery)）。

**herdr-app**，配一个临时的 `HOME` 和 `MUSELOOP_HOME_DIR`，并让 `hc` 0.1.22 在 `PATH` 上：

```bash
export MUSELOOP_API_PORT=19889 MUSELOOP_HERDR_APP_SESSION=<scratch-session> HC_SESSION=<scratch-session>
museloop-server --port 19889 --terminal herdr-app
curl -s http://localhost:19889/health | python3 -m json.tool | grep -E 'backend|herdr'
```
```
    "terminal_backend": "herdr-app",
        "herdr": "unavailable",
        "herdr-core": "ok",
```

```bash
museloop launch --agents developer --provider mock_cli --headless "hello app map"
museloop session status museloop-<id> --json
HC_SESSION=<scratch-session> hc ls
```
```
Session created: museloop-<id>
Terminal created: developer-<suffix>
hello app map
{"session":"museloop-<id>","conductor":{"id":"<terminal-id>","provider":"mock_cli","status":"completed","last_output":"hello app map",…}}
{"hidden_finished":0,"terminals":[{"name":"museloop-<id>",…}]}
```

只停掉那个临时的 core：`HC_SESSION=<scratch-session> hc server stop`。
见 [herdr-app.md](../herdr-app.md#enable-it) 及其
[专用 museloop 窗口](../herdr-app.md#a-dedicated-museloop-window)。

测试：`test/backends/`（例如 `test_herdr_backend.py`、
`test_herdr_inbox_service.py`）。

## 哪些地方会骗你

- **临时的 `MUSELOOP_HOME_DIR` 并不能隔离 backend。** tmux 用的是你默认的 tmux
  server（[tmux.md](../tmux.md#scrollback-depth-history-limit)）。herdr 则是根据 `HOME`
  （或 `XDG_CONFIG_HOME`）和会话名去找自己的 socket，所以一个用默认 `museloop`
  会话名起的临时 server 会连到你真实的 herdr 会话
  （`backends/herdr_backend.py:1205-1216`）。要完全隔离开，还得设置 `HOME`
  （或换一个 `terminal.herdr_session`）。tmux 则要设置私有的 `TMUX_TMPDIR`
  **并且**用 `env -u TMUX -u TMUX_PANE museloop-server` 启动 server；在智能体窗格内部，
  tmux 给 `TMUX` 的优先级高于 `TMUX_TMPDIR`（见 [DEVELOPMENT.md](../../DEVELOPMENT.md#running-tests)）。
  跑 `tmux list-sessions` 之前也把这两个变量清掉。
  绝不要对共享的 tmux server 执行 `museloop shutdown --all`。
- **你 shell 里残留的 `MUSELOOP_TERMINAL_BACKEND` 会压过 `settings.json`。** 一个导出过它
  的 shell 或窗格会悄悄改变在那里启动的每一次 server 和每一轮测试所用的 backend
  （`services/config_service.py:230`）。测试随后会在收件箱和派发代码上失败，
  而这些代码在改动里根本没被碰过。检查 `curl /health` 里的 `terminal_backend`，
  并在测试前取消 `MUSELOOP_*` 和 `HERDR_*`。
- **herdr.md 说必须在 `museloop-server` 启动之前先跑起 herdr。其实不必。**
  socket 不存在时 museloop 会自己启动 `herdr --session <name> server`，
  并最多等它 15 秒（`backends/herdr_backend.py:1218-1263`）。
  [herdr.md](../herdr.md#socket-connection-errors-in-museloop-logs) 里的故障排查文字
  写在这之前。herdr.md 还把 `--terminal` 列成 `tmux` 或 `herdr`；`herdr-app` 同样被接受
  （`api/main.py:12737-12742`）。
- **那个 herdr server 会比 `museloop-server` 活得久。** 它在自己的会话里启动
  （`start_new_session=True`，`backends/herdr_backend.py:1243-1248`）。测试跑完
  或临时 server 收工之后，会残留一个 `herdr --session museloop server` 进程。
  在你自己的 `HOME` 下按它持有的 socket 找出属于自己的那个，只停掉它。见于 2026-11-20。
- **在 tmux 上能用的 `--env` 值到 herdr 上可能失败。** 在 herdr 上，带 shell 字符
  （如 `$ ; | & ! * ? < >`）的转发值会导致终端创建失败；tmux 则接受它
  （`backends/herdr_backend.py:1294-1299`）。
- **在 herdr 上 server 重启后 `museloop session list` 是空的。** 这通常是预期行为：
  启动时会删掉那些 herdr tab 已经消失的数据库行，并记录
  `Startup DB cleanup: removed N ghost terminal(s)`
  （`services/herdr_inbox_service.py:469`）。
- **会话在 herdr 里可见，但在 museloop 里看不到。** `terminal.herdr_session` 和
  herdr 实际运行所在的会话名不一致。用
  `herdr --session <name> workspace list` 对比
  （[herdr.md](../herdr.md#session-visible-in-herdr-but-not-in-museloop)）。
- **只有环境变量允许名单能到达 tmux 智能体。** 除了 `HOME`、`PATH`、`SHELL`、
  `USER`、`LANG`、`LC_ALL`、`LC_CTYPE`、`TERM`、`SSH_AUTH_SOCK`、`DISPLAY`、
  `XDG_RUNTIME_DIR`、`QWEN_HOME`、`QWEN_RUNTIME_DIR`、`DO_NOT_TRACK` 和六个
  允许名单内的 `CLAUDE_CODE_*` 开关之外，museloop 还会转发未被拦截的 `MUSELOOP_*`、
  `KIRO_*`、`MISE_*` 和 `AWS_*` 键（`clients/tmux.py:1330-1366`、`1411-1432`）。
  其他允许的键请用 `museloop launch --env KEY=VALUE`；`AWS_CONFIG_FILE` 和
  `AWS_SHARED_CREDENTIALS_FILE` 即使加了 `--env` 也会被拦截
  （`utils/forwarded_env.py:94-99`、`clients/tmux.py:1379-1400`）。
- **museloop 会把全局的 tmux `history-limit` 提到 50000。** 同一个 server 上你自己的
  tmux 窗口也会跟着变（[tmux.md](../tmux.md#scrollback-depth-history-limit)）。
- **在 herdr-app 上，原生的 `error` 状态会被忽略。** 收件箱投递在一次轮次结束后
  还要再等大约 10 秒，所以别指望「立刻送达」
  （[herdr-app.md](../herdr-app.md#behavior-to-know-about)）。
