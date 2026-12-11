# Herdr 应用后端

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

> **实验性。** `herdr-app` 后端需主动启用（opt-in）。默认后端是 [tmux](tmux.md)。

## 它是什么

使用 `herdr-app` 后端时，museloop 在专用的 herdr-core（`hc`）会话中运行它的终端，并由 Herdr 桌面应用显示它们：每个 museloop 会话对应一个 space，每个 museloop 终端对应一个 tab，按 museloop 会话和窗口命名。herdr-core 原生上报每个 agent 的状态（`working`、`blocked`、`idle`、`done`），因此 museloop 从 herdr-core 的事件流投递 inbox 消息，而非轮询终端输出。

该后端与 [herdr TUI 后端](herdr.md)（`terminal.backend: "herdr"`）不同，后者与 `herdr` 终端多路复用器通信。

## 前置条件

- 在运行 museloop 的机器上安装 herdr-core 0.1.21 或更高版本。用 `hc --version` 检查。museloop 会在 `PATH` 上先找 `hc`，再找 `herdr-core`。
- Herdr 桌面应用，如果你想看到这些终端。museloop 没有它也能工作。

## 启用它

选其一：

- `museloop config set terminal.backend herdr-app`
- 在 museloop-server 的环境中设置 `MUSELOOP_TERMINAL_BACKEND=herdr-app`
- `museloop-server --terminal herdr-app`

herdr-core 会话默认名为 `museloop`。要使用另一个名字，运行 `museloop config set terminal.herdr_app_session <name>` 或设置 `MUSELOOP_HERDR_APP_SESSION`。当该会话的核心未运行时，museloop-server 会启动它。它从不使用你的 `default` 会话，也就是应用为你自己的终端打开的那个会话。

用 `GET /health` 确认已生效：`terminal_backend` 为 `"herdr-app"`，并且当 `hc` 或 `herdr-core` 在 `PATH` 上时 `components["herdr-core"]` 为 `"ok"`（否则为 `"unavailable"`）。

## 在应用中显示它

在运行应用的机器上，把 museloop 核心添加为一台机器：

- museloop 在远程主机上：`hc machine add <ssh-host> --session museloop`
- museloop 与应用在同一台机器上：`hc machine add --via "sh -c" --name museloop-local --session museloop`

如果你改过名字，用你的 `terminal.herdr_app_session` 值替换 `museloop`。

## 一个专用的 museloop 窗口

如果你把 museloop 作为机器添加到主窗口中，它的会话会与你自己的工作混在一起。[`examples/herdr-app-museloop-window/`](../examples/herdr-app-museloop-window/) 是一个示例，展示了第二个 Herdr 窗口，它有自己的 app home 和自己的 herdr-core 会话。那个窗口只列出 museloop。它的 [README](../examples/herdr-app-museloop-window/README.md) 以快速开始（前置条件、安装、打开、移除）开篇，并涵盖每个选项、应用切换器名称与图标、升级与卸载。窗口的每个区域各司其职：

- **Sessions 和 Agents**，左侧边栏的两个区块。Sessions 为每个 museloop 会话列出一行（一个状态字形、它的名字，以及对于需要你处理或存在未读回复的会话，一个 `!` 方块或绿点；不绘制文字，文字在 tooltip 中），列表保持稳定顺序，最旧的会话在前，因此某个状态变化时不会有行跳动（标记、状态栏计数及其过滤器承载了注意提示）。Agents 把选中的会话显示为谁启动了谁的一棵树，每个 agent 一行，命名与其 Herdr tab 相同。某个状态的词（done、idle、working）在该行的 tooltip 中，放不下的名字以省略号结尾；拖动侧边栏边缘可将其加宽。它会列出会话的每个 agent；只有超过 12 个 agent 的会话才会把最深的 worker 折叠为 “N workers”，而某个 worker 上的图钉会把它对应的 tab 放到顶部栏。

- **顶部栏**放置聚焦会话所显示 agent 的 tabs，以及 **Schedules** 和 **Workflows** 按钮。

- **右侧边栏**初始是隐藏的。顶部栏的一个按钮会在调度列表或工作流列表处打开它，某一行会显示该项的详情。你可以创建（禁用状态）、启用、禁用、运行和编辑调度，以及运行、取消、恢复、创建和编辑工作流。Schedules 需要路由 `POST /flows/validate` 和 `PUT /flows/{name}`。在没有 `POST /flows/validate` 的 museloop-server 上，Create 被禁用（该服务器的创建会武装该调度并覆盖同名调度），且表单会提示使用 `museloop schedule add` 和 `museloop schedule disable`。首次运行一个需要计划审批的工作流时，会显示该在终端中运行的 `museloop workflow approve` 命令：窗口没有审批按钮。

- **对话框**是用于每种表单的单一居中覆盖层：新会话、调度、工作流和工作流运行。在 macOS 上，Esc 和 Tab 在该覆盖层中是否按设计工作尚未验证。

- **状态栏**统计会话、正在询问的会话、回复和工作中的会话。每个计数都会过滤 Sessions 区块，它的 `?` 按钮解释这些计数的含义。

**用 AI 起草**（标记为“proposed”）从某个作者会话填充调度或工作流表单，窗口随后会删除该会话。你需要自己配置这个作者：`draftProfile` 必须指定一个 museloop agent profile，该 profile 声明恰好一个 MCP server，即 `museloop-mcp-server`，不设 `native_agent`，并运行在一个已安装且列在 `draftProviders` 中的原生（非 install-time）provider 上。窗口通过 museloop 机器上的 `curl` 读取 museloop。请求体（消息、调度 prompt、工作流源码、运行输入以及 Draft 描述）在 curl 运行期间会于 museloop 机器上的 `ps` 中可见，而环境变量值绝不会被发送。它需要一台处于 `herdr-app` 后端且不带 auth token 的 museloop-server。参见该示例的 [README](../examples/herdr-app-museloop-window/README.md) 了解前置条件、拓扑、限制与故障排查，以及它的 [CHECKLIST](../examples/herdr-app-museloop-window/CHECKLIST.md) 了解分步测试。

- 在运行应用的机器上，从该文件夹运行 `install.sh`。当 museloop 运行在另一台机器上时使用 `--museloop-ssh-host <host>`，当 museloop 跑在与应用相同的机器上时使用 `--local`。`install.sh --help` 会列出每个选项。
- 安装程序需要 `jq` 和 `hc` 0.1.21 或更高版本，且不从网络抓取任何内容。它会写一个启动器，默认位于 `~/.local/bin` 的 `herdr-museloop`，并在 macOS 上把 Herdr 应用的一份副本命名为 `museloop.app` 写入 `~/Applications`，这样 Dock 和 Cmd+Tab 都会显示 museloop（`--no-app-copy` 可跳过它）。Herdr 的更新器会在那份副本内运行，并可能用一个原版 Herdr bundle 替换它；启动器随后会在打开窗口前重新构建它。安装程序会读取 Herdr `main` 布局的两种形态：0.1.20 之前的那一种，以及 0.1.20 带来的那一种。
- 安装程序支持 macOS。在 Linux 上它会以退出码 4 退出。
- 安装程序绝不改变你主窗口的 app home，也不改变 museloop 使用的核心会话。`uninstall.sh` 会移除安装程序所创建的内容，并把窗口的 home 保留为 `<home>.removed-<epoch>`。

## museloop 如何使用核心

- **标签（Labels）。** 每个终端都带有 `museloop.managed=1`、`museloop.terminal_id`、`museloop.session`、`museloop.window` 和 `museloop.home`，外加应用的 `herdr.space` 和 `herdr.tab` 放置标签。同一个 museloop 会话中的每个终端都获得相同的 `herdr.space`，因此该会话的终端在应用中共享一个 space。
- **角色标签（Role labels）。** museloop 为某个 agent 创建的终端还带有 `museloop.profile`（agent profile 名称），以及——对于由同一节点上的 supervisor 通过 `assign` 或 `handoff` 创建的 worker——`museloop.caller`（supervisor 的终端 id）。museloop 在与上面那些标签同一次 `terminal.run` 调用中写入这两个标签，并且只有存在 caller 时才写入 `museloop.caller`。以下终端没有 `museloop.caller`：
  - 根终端，例如来自 `museloop launch` 的终端。
  - 由另一节点上的 supervisor 用 `target_host` 放置的 worker。该 supervisor 在此节点上没有终端，因此 museloop 不记录 caller。作为替代，`GET /terminals/{terminal_id}` 会在 museloop-server 重启之前返回该 supervisor 的 id 作为 `callback_terminal_id`。

  `museloop terminal restore` 重建的普通窗口没有 agent，因此两个标签都不带；在 museloop 加入它们之前创建的终端也都不带。对于这些，从 `GET /terminals/{terminal_id}` 读取 `agent_profile` 和 `caller_id`。tmux 和 herdr TUI 后端没有标签，并忽略它们。
- **`museloop.waiting`。** 等待 worker 的终端带有 `museloop.waiting`，即其打开的委派边（delegation edge）数量：每有一个带回调的 `assign`（默认情况）算一个，每有一个期望回复或发往发送者所创建终端的 `send_message` 算一个，直到回复、自动转发或 worker 结束将其关闭为止。museloop 在一条边打开或关闭时设置它，当计数为 0 时移除它（不等待任何东西的终端不带 `museloop.waiting`），而委派清扫（每 30 秒一次）会在此服务器的每个终端上设置或移除它，以纠正遗漏的更新。有一条路径关闭边时不设置该标签，而把纠正留给清扫：终端行的批量删除，会话拆除和某个工作流终端的回收会用到它。删除单个终端、worker 结束、worker 启动失败都会立即设置它。`handoff` 不设置任何东西。只有 herdr-app 后端会写它，且 caller 无法通过 `extra_labels` 设置它。读取这些标签的客户端（例如 Herdr 窗口）可以用它来区分一个等待其 worker 的 agent 与一个已完成的 agent。
- **`museloop.home`。** 这个标签标识 museloop-server：其解析后的 museloop home 目录（`MUSELOOP_HOME_DIR`）的 SHA-256 前 16 个十六进制数字。多个 home 不同的 museloop-server 可以共享同一个核心。每一个只看到、协调并杀死自己 `museloop.home` 名下的终端。使用相同会话名的两个服务器共享该会话在应用中的 space。当其中一个仍有终端在其中时，两者都不会移除该 space。
- **连接（Connections）。** 每个 `hc connect` 子进程都是一条到核心的连接。一个 museloop-server 为一个请求保留一条连接、一条用于事件流，另外为它打过字的每个 museloop 终端各保留一条用于输入的连接。因此若有 N 个这样的终端，就有 N + 2 个子进程（在 herdr-core 0.1.21 下每个约占 2.4 MB 内存）。输入为每个终端各用一条连接，是因为 herdr-core 一次只应答一条连接上的一个请求，并且当某人在该终端中留有草稿时，它可以把一次发送挂起长达 60 秒。在共享连接上，那会挂起发往其他每个终端的输入。某终端的输入连接在 museloop 杀死该终端时、当该终端已从核心中消失时、以及 museloop-server 停止时关闭。
- **Tab 顺序（Tab order）。** 应用会把新被接管的 tab 紧跟在被选中的 tab 之后，那个 tab 通常是 conductor。每次接管和每次布局变化之后，museloop 都会把它自己的 tabs 恢复顺序：每个 tab 跟在其创建它的终端的标签之后（`caller_id`），同级按创建顺序排列。museloop 只移动它自己的 tabs，且限于它们已占据的位置之内。它不拥有的 tab（你在 museloop space 中的自己的 tab，或另一个 museloop-server 的 tab）保持其位置，因此共享一个 space 的两个服务器不会互相撤销。如果你把某个 museloop tab 拖到别处，museloop 会在下次布局变化时把它移回。
- **协调（Reconcile）。** 每次事件流连接时，museloop 都会把自己的数据库与核心进行比较。只有当核心在该服务器的 `museloop.home` 下、对该终端有记录，且每条这样的记录都已结束时，它才会删除一条 museloop 终端行。核心从未听说过的行会被保留，包括来自 tmux 或 herdr TUI 后端的行。它还会杀死带有本服务器标签但无对应行的活终端。

## 需要了解的行为

- **保留的终端（Kept terminals）。** 应用为它显示的终端设置 `keep`。当某个 agent 丢失时，herdr-core 用一个 shell 替换它，museloop 随后关闭那个 shell。
- **原生 `error` 被忽略。** herdr-core 在一轮失败后会把终端的状保持在 `error`，即使该 agent 已回到其提示符处。museloop 不把这当作错误：它会像没有上报状态时那样读取 agent 的屏幕，因此终端继续接受输入。inbox 消息在 `error` 上不投递；它们会在下一个 `idle` 或 `done` 时发出。
- **inbox 投递在一轮结束后约等 10 秒。** 当 agent 上报 `idle` 或 `done` 时，museloop 首先等待其输出稳定（与其他后端相同的 10 秒完成等待），并在此期间把该终端上报为 processing。因此一条排队的消息大约在一轮结束 10 秒后才到达它，而非立即。
- **发送会等待。** herdr-core 会等到某人最后一次按键之后 3 秒，以及等到其未完成的草稿（最长 60 秒）。新终端在其最初的 10 秒内也会等待其输出稳定。
- **Enter 在粘贴后 200 ms 到来。** herdr-core 在粘贴后固定的 200 ms 按下 Enter，museloop 无法为每次发送向它要求更长的间隔（只有 herdr-core 模板才能设置）。有些 agent 需要更长：在 tmux 上 museloop 会为 Claude Code 等 2 秒。因此 museloop 会检查每次 inbox 投递：如果该 agent 在 8 秒内没有开始，且消息仍在其提示符框中，museloop 会再次按 Enter，最多两次。发给新 worker 的第一个任务也用类似方式检查。
- **不带 Enter 的按键。** 不带 Enter 发送的文本（例如一个简短的菜单回答）会通过 `terminal.keys` 逐键键入。它限于 64 个可打印字符，且这些字符须是 `terminal.keys` 作为键名接受的：大小写字母、数字，以及如 `-`、`/`、`.`、`=` 这样未按 Shift 的标点。空格作为 `space` 键发送。诸如 `?`、`!`、`_` 或 `:` 这类需按 Shift 的标点会被拒绝，且不键入任何内容。
- **历史深度（History depth）。** museloop 每个终端至多读取 2000 行历史。herdr-core 0.1.21 返回约 3000 屏幕行，而比终端更宽的一行会占据不止一行。
- **停止核心。** 先从应用中移除机器条目（`hc machine rm museloop-local`，或应用中的机器列表），然后用 `HC_SESSION=museloop hc server stop` 停止核心。如果你先停止核心，应用的重连可能会再次启动它。

## 从 herdr TUI 迁移

如果你曾用 herdr TUI 做自己的工作，`scripts/herdr_tui_to_app.py` 会把它一次性复制到应用中。它读取该 TUI（herdr 0.9.x），为每个 pane 创建一个 herdr-core 终端，放置得使应用为每个 TUI workspace 显示一个 space、为每个 TUI tab 显示一个 tab。Claude Code 和 Codex pane 会被重新启动，并以它们原有的参数恢复它们的 agent 会话。其他每个 pane 在其最后的工作目录中获得一个登录 shell。该脚本只读取 TUI，绝不改动它。

```bash
python3 scripts/herdr_tui_to_app.py                               # dry run: print the plan
python3 scripts/herdr_tui_to_app.py --tui-session default --apply # create the terminals
python3 scripts/herdr_tui_to_app.py --rename-only                 # name spaces and tabs later
```

- 目标是你的 `default` hc 会话，即应用打开的那个。用 `--hc-session <name>` 更改它。
- 除非传入 `--include-museloop`，否则会跳过 TUI 的 `museloop` 会话。museloop 自己的终端不会移动：在你把 `terminal.backend` 切换到 `herdr-app` 之后，启动新的 museloop 会话。协调逻辑会把旧的 herdr TUI 行留在数据库中不动。
- 再次运行是安全的。每个终端带有 `migrated.from` 标签，脚本会跳过它已复制过的 pane。
- 运行 `python3 scripts/herdr_tui_to_app.py --help` 查看每个选项。`--self-test` 运行其离线检查。

## 故障排查

- 列出 museloop 核心的终端：`HC_SESSION=museloop hc ls`（`--all` 包含已完成的）。
- 检查核心：`HC_SESSION=museloop hc server status`。
- 在应用的机器上，列出应用已知的机器：`hc machine ls`。
- 如果 museloop-server 是在某个应用终端内启动的，它会忽略继承的 `HC_TERMINAL_ID`、`HC_TERMINAL_SOCKET`、`HC_SCOPE` 和 `HC_SOCKET`，因此它总是与它自己会话的核心通信。这包括 `museloop attach` 和浏览器终端。
