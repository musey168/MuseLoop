---
sidebar_position: 6
---

# Herdr App 后端

:::caution[实验性]
`herdr-app` 后端需要手动开启。默认后端是 tmux。问题请报到 [github.com/musey168/museloop/issues](https://github.com/musey168/museloop/issues)。
:::

使用 `herdr-app` 后端时，museloop 把自己的终端跑在一个专属的 herdr-core（`hc`）会话里，由 Herdr 桌面应用展示：每个 museloop 会话一个 space，每个 museloop 终端一个 tab，命名取自 museloop 的会话与窗口。herdr-core 原生上报每个智能体的状态（`working`、`blocked`、`idle`、`done`），所以 museloop 直接从 herdr-core 的事件流投递 inbox 消息，不再轮询终端输出。

这个后端与 [herdr TUI 后端](https://github.com/musey168/museloop/blob/main/docs/herdr.md)（`terminal.backend: "herdr"`）是两回事，后者对接 `herdr` 终端复用器。本页只讲 app 后端。完整参考见仓库里的 [docs/herdr-app.md](https://github.com/musey168/museloop/blob/main/docs/herdr-app.md)。

## 前置条件

- 运行 museloop 的机器上装有 herdr-core 0.1.21 或更高版本。用 `hc --version` 检查。museloop 会在 `PATH` 上先找 `hc`，再找 `herdr-core`。
- Herdr 桌面应用——如果你想看到那些终端。没有它 museloop 照样工作。

## 开启

任选一种：

```bash
museloop config set terminal.backend herdr-app     # 持久化
MUSELOOP_TERMINAL_BACKEND=herdr-app museloop-server     # 通过 museloop-server 的环境变量
museloop-server --terminal herdr-app               # 仅本次运行
```

herdr-core 会话默认叫 `museloop`。想换一个，运行 `museloop config set terminal.herdr_app_session <name>`，或设置 `MUSELOOP_HERDR_APP_SESSION`。该会话的 core 没在运行时，museloop-server 会把它启动起来。它绝不会使用 `default` 会话，也就是应用给你自己的终端打开的那个：`museloop config set` 接受这个值，但只要 `terminal.herdr_app_session`（或 `MUSELOOP_HERDR_APP_SESSION`）是 `default`，museloop-server 就拒绝启动 `herdr-app` 后端。

用 `GET /health` 确认已生效：`terminal_backend` 为 `"herdr-app"`；当 `hc` 或 `herdr-core` 在 `PATH` 上时，`components["herdr-core"]` 为 `"ok"`（否则为 `"unavailable"`）。

## 在应用里显示它

在应用运行的那台机器上，把 museloop 的 core 添加为一台机器：

```bash
# museloop 在远程主机上
hc machine add <ssh-host> --session museloop

# museloop 与 app 在同一台机器上
hc machine add --via "sh -c" --name museloop-local --session museloop
```

如果你改过 `terminal.herdr_app_session`，用你的值替换 `museloop`。

## 专属的 museloop 窗口

如果你在主窗口里把 museloop 添加为机器，它的会话会和你的工作混在一起。仓库里有一个示例：第二个 Herdr 窗口，拥有自己的 app home 和自己的 herdr-core 会话，因此这个窗口只列出 museloop。它展示 museloop 会话列表、所选会话的智能体树（谁启动了谁）、展示其智能体的顶栏 tab，以及放定时任务和工作流（museloop 流程）的侧边栏。这是一套 macOS 配置：Mac 上需要 Herdr 应用 0.1.16 或更高、`jq`、`hc` 0.1.21 或更高，外加一个跑在 `herdr-app` 后端、没有 auth token 的 museloop-server。

![museloop 窗口：会话列表、某个会话里由一个 conductor 及其 worker 组成的智能体树、顶栏 tab，以及状态栏计数](../../static/img/herdr-app-museloop-window.png)

*窗口里是临时服务器上的演示数据。这些终端是替代品，不是真实智能体。*

在应用运行的那台机器上，从示例目录执行：

```bash
sh install.sh --local                  # museloop 跑在这台 Mac 上……
sh install.sh --museloop-ssh-host HOST      # ……或者跑在 `ssh HOST` 能到达的 HOST 上
~/.local/bin/herdr-museloop                 # 打开窗口（安装器写的启动器）
```

安装器不会改动你主窗口的 app home。`sh uninstall.sh` 会删掉它造出来的东西。前置条件、选项、其他拓扑和排障说明都在 [herdr-app-museloop-window 示例](https://github.com/musey168/museloop/tree/main/examples/herdr-app-museloop-window) 的 README 里。

## 角色与等待标签

每个终端都带有 `museloop.managed`、`museloop.terminal_id`、`museloop.session`、`museloop.window` 和 `museloop.home`，外加应用自己的 `herdr.space` 与 `herdr.tab` 定位标签。museloop 为智能体创建的终端还多带三个标签，Herdr 窗口这类客户端可以读到：

| 标签 | 取值 | 何时存在 |
|-------|-------|--------------------|
| `museloop.profile` | 智能体的 profile 名 | museloop 为智能体创建的终端 |
| `museloop.caller` | supervisor 的终端 id | 同一节点上的 supervisor 通过 `assign` 或 `handoff` 创建的 worker |
| `museloop.waiting` | 未关闭的委派边数量 | 正在等待 worker 的终端；数量为 0 时不存在 |

根终端（例如 `museloop launch` 创建的）没有 `museloop.caller`。另一节点上的 supervisor 用 `target_host` 放置的 worker 也没有：这种情况 `GET /terminals/{terminal_id}` 改为在 `callback_terminal_id` 里返回那个 supervisor 的 id，直到 museloop-server 重启为止。`museloop terminal restore` 重建的普通窗口既没有 `museloop.profile` 也没有 `museloop.caller`，museloop 加上这些标签之前创建的终端同样如此。对它们，请从 `GET /terminals/{terminal_id}` 读 `agent_profile` 和 `caller_id`。tmux 与 herdr TUI 后端没有标签。

`museloop.waiting` 按边计数：每个带回调的 `assign`（默认如此）算一条，每个期待回复、或发给发送方自己创建的终端的 `send_message` 也算一条，直到回复、自动转发或 worker 结束把它关掉。`handoff` 不计边。边打开或关闭时 museloop 更新该标签，并且每 30 秒重新检查一次该服务器的所有终端。只有 `herdr-app` 后端会写它，调用方无法通过 `extra_labels` 设置。

`museloop.home` 标识 museloop-server：取其解析后的 museloop home 目录（`MUSELOOP_HOME_DIR`）的 SHA-256 前 16 位十六进制数字。多个 home 不同的 museloop-server 可以共用一个 core，每个只看见、核对并杀死带自己 `museloop.home` 的终端。

:::note[版本]
角色与等待标签，以及专属窗口用来创建和编辑定时任务的流程路由（`POST /flows/validate` 和 `PUT /flows/{name}`），都不在 v2.5.5 里。它们需要比该版本更新的 museloop-server。
:::

## 需要了解的行为

- **原生 `error` 会被忽略。** 一轮失败后，herdr-core 会把终端状态留在 `error`，即使智能体已经回到自己的提示符。museloop 不把这当成错误：它会像没有状态上报时那样去读智能体屏幕，所以终端仍能接收输入。inbox 消息不在 `error` 下投递；它们会在下一次 `idle` 或 `done` 时发出。
- **一轮结束后，inbox 投递要等大约 10 秒。** 当智能体上报 `idle` 或 `done`，museloop 先等它的输出平息（与其他后端相同的 10 秒完成等待），其间把该终端报成处理中。
- **发送会等人。** 从某人上次在该终端按键算起满 3 秒，herdr-core 才会往终端里打字；遇到某人未完成的草稿，一次发送最多会扣住 60 秒。
- **不带回车的按键。** 不带回车发出的文本（例如简短的菜单回答）逐个按键输入，限制为 herdr-core 认可为键名的 64 个可打印字符：字母、数字，以及 `-`、`/`、`.`、`=` 这类未按 shift 的标点。`?`、`!`、`_`、`:` 这类上档标点会被拒绝，什么都不输入。
- **Tab 顺序。** 应用把新 tab 放在当前选中项之后。每次接管和布局变化后，museloop 会把自己那些 tab 重新排好：每个 tab 跟在创建它的终端所属 tab 之后，同级之间按创建顺序。museloop 不拥有的 tab 保持原位。
- **核对。** 每次事件流连上时，museloop 都把数据库和 core 比一遍。只有在 core 中存在该终端在本服务器 `museloop.home` 下的记录、且所有这类记录都已结束时，它才会删掉一行 museloop 终端记录。core 从未听说过的行，包括来自 tmux 或 herdr TUI 后端的行，都不动。
- **停掉 core。** 先从应用里移除机器条目（`hc machine rm museloop-local`，或用应用的机器列表），再运行 `HC_SESSION=museloop hc server stop`。如果先停 core，应用的重连可能又把它启动起来。

[完整参考](https://github.com/musey168/museloop/blob/main/docs/herdr-app.md) 里讲了更多内容，包括每个 museloop-server 保持的连接、对慢速智能体的回车重试，以及历史深度。

## 从 Herdr TUI 迁移

museloop 自己的会话不会迁移。把 `terminal.backend` 切到 `herdr-app` 之后，请启动新的 museloop 会话。核对过程会把旧的 herdr TUI 行留在数据库里不动。

如果你也用 herdr TUI 做自己的工作，`scripts/herdr_tui_to_app.py` 可以把它一次性复制进应用。它读取 TUI（herdr 0.9.x），为每个 pane 创建一个 herdr-core 终端，于是应用展示时一个 TUI 工作区对应一个 space、一个 TUI tab 对应一个 tab。Claude Code 和 Codex 的 pane 会重新启动，并用原始参数恢复各自的智能体会话。其他 pane 则在它最后的工作目录里得到一个登录 shell。该脚本只读 TUI，绝不改动它。

```bash
python3 scripts/herdr_tui_to_app.py                               # 试运行：打印计划
python3 scripts/herdr_tui_to_app.py --tui-session default --apply # 创建终端
python3 scripts/herdr_tui_to_app.py --rename-only                 # 稍后再命名 space 和 tab
```

- 目标是你的 `default` hc 会话，也就是应用打开的那个。用 `--hc-session <name>` 改。
- TUI 的 `museloop` 会话会被跳过，除非传入 `--include-museloop`。
- 重复运行是安全的：每个终端带一个 `migrated.from` 标签，脚本会跳过已经复制过的 pane。
- `--help` 列出所有选项，`--self-test` 跑它的离线检查。

## 排障

```bash
HC_SESSION=museloop hc ls               # 列出 museloop core 的终端（--all 包含已结束的）
HC_SESSION=museloop hc server status    # 检查 core
hc machine ls                      # 在应用那台机器上：应用已知的机器
```

如果 museloop-server 是在应用的终端里启动的，它会忽略继承来的 `HC_TERMINAL_ID`、`HC_TERMINAL_SOCKET`、`HC_SCOPE` 和 `HC_SOCKET`，因此它总是和自己所属会话的 core 通信。`museloop attach` 和浏览器终端也一样。
