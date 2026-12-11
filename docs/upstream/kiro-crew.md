# Kiro Crew

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

[Kiro Crew](https://github.com/kirodotdev/KiroCrew) 在你的机器上运行一个 gateway，
用来提供一个仪表盘：在浏览器里、在桌面应用里，或者通过隧道在手机上。在仪表盘里你与
agent 对话，这些 agent 跑在 `kas` 或 `claude` 这样的 ACP 后端上；你还可以添加 App ——
那些自带后端、页面和 agent 的包。本文讲的是如何从 Kiro Crew 里使用 museloop。

## museloop 为 Kiro Crew 提供什么

- **museloop Shelf App。** Kiro Crew 侧边栏里的一个页面，把每个 museloop 会话显示成
  一张卡片，并归入 Needs you、Live、Parked 和 Stale 四类。从卡片上你能看到主管
  （conductor）和它的 helper、向主管提问、回答正在等待的 helper、启动会话，以及在
  一个列出全部会话、默认全不勾选的确认对话框之后停止会话。它以示例的形式放在 museloop
  仓库里：
  [`examples/kiro-crew-museloop-shelf/`](../examples/kiro-crew-museloop-shelf/README.md)。
- **远程控制。** 从卡片上你可以打开一个绑定到该 museloop 会话的 Kiro Crew 聊天。你的
  消息会送到该会话的主管，它的回复会回到聊天里，于是你可以从手机上引导会话。
- **`museloop-ops-mcp`。** museloop 的运维 MCP server。中继聊天用到它的四个工具。
  任何 MCP client 都可以运行它来启动、查看、发消息和停止会话；见
  [`museloop-ops-mcp` server](control-planes.md#museloop-ops-mcp-server)。

museloop Shelf 不是 Kiro Crew 的内置功能，也不是 `museloop` 包的一部分。它的后端只
通过 loopback 上的 [HTTP API](api.md) 与 museloop 通信，museloop 始终是事实来源。

## 环境要求

| 项目 | 你需要什么 |
|---|---|
| Kiro Crew | `PATH` 上的 `kirocrew`，版本 0.12.2 或更高。0.12.2 是唯一测试过的版本。 |
| museloop | 在 loopback 上运行的 `museloop-server`，默认在 `http://127.0.0.1:9889`，鉴权关闭（默认）。 |
| `museloop-ops-mcp-server` | 安装时要在 `PATH` 上。它随 museloop 一起提供；没有它安装器会拒绝安装。 |
| 操作系统 | macOS 或 Linux。 |
| Node | 22.12 或更高，仅用于在你改完页面源码后重新构建页面。构建好的页面连同其输入的内容哈希一起提交，所以克隆下来不装 Node 也能安装。 |

Kiro Crew 仪表盘必须从源根路径提供服务，默认就是如此。

## 安装 museloop Shelf

在仓库的克隆里执行下面几步。

1. 如果 museloop 还没在跑，先启动它。它在前台运行，所以要在单独的终端里跑着别关；
   后续步骤在另一个 shell 里执行：

   ```bash
   museloop-server
   ```

2. 选择你信任这个 App 的方式。Kiro Crew 在你允许之前拒绝运行第三方 App 代码，而启用
   一个 App 意味着用你的用户账号权限运行它的后端。二选一：

   - `--trust-app` 只信任 `museloop-shelf`。这是推荐选项。
   - `--trust-all` 会设置 `agent.apps_allow_third_party=true`，即信任所有第三方 App，
     而不只是这一个。

   选择之前请先读 [信任这一步](../examples/kiro-crew-museloop-shelf/README.md#the-trust-step-in-plain-words)。

3. 运行安装器：

   ```bash
   examples/kiro-crew-museloop-shelf/install.sh --trust-app
   ```

   它打印的第一行 `Target:` 会说明它作用的是哪个 `HOME` 和哪个 gateway 端口。想先
   预演一下而不动你的 Kiro Crew，就加上 `--dry-run`。有两个选项会影响中继聊天：

   - `--museloop-url URL` 设置中继的 `museloop-ops-mcp-server` 使用的 museloop 地址
     （只接受 loopback 上的 `http`）。默认是 `MUSELOOP_SHELF_MUSELOOP_URL`（如果设置了），
     否则是 `http://127.0.0.1:9889`。它要保持与页面的 `museloop_url` 设置一致：
     两者不一致时 museloop Shelf 拒绝启动中继。
   - `--relay-model ID` 设置中继 agent 的模型，例如 `claude-haiku-4.5`，因为中继只是
     转发消息。默认是 `auto`。安装器只检查 ID 的形状，不检查你的使用权限。见
     [给中继换一个更便宜的模型](../examples/kiro-crew-museloop-shelf/README.md#a-cheaper-model-for-the-relay)。
     你也可以不用这个选项，而是在 Kiro Crew 里按 App 单独固定模型：
     Settings、Chat、Model、Apps、museloop Shelf 这一行（`apps.museloop-shelf.model`）。
     这个固定只在 agent 的模型为 `auto` 时生效。

4. 在仪表盘里给出会话授权同意。首次安装时安装器会以退出码 7 停下，并打印 Kiro Crew
   指向该 App 的链接。打开它，或者打开仪表盘进入 Apps、Library、museloop Shelf（尚未
   启用的 App 还不在侧边栏里），读一下这个 App 索要什么，然后在那里启用它。Kiro Crew
   只在仪表盘里接受这项同意，绝不从脚本接受。museloop Shelf 需要它，是因为 Kiro Crew
   会拒绝 App 那些设置聊天信任模式的调用（没有这项同意就拒绝），而 museloop Shelf 会把
   每个中继聊天设为 `normal` 信任模式。它不会批准任何工具请求。

5. 打开页面：在 Kiro Crew 仪表盘里，在侧边栏选 **museloop Shelf**（路由
   `/apps/museloop-shelf`）。如果页面提示该 App 没有可达的后端，就按你平常的方式重启
   Kiro Crew。

Kiro Crew 会在启动 App 时分配后端的 loopback 端口，所以你不用配置端口。

## 配置

打开 museloop Shelf 页面底部的 **Settings**。设置保存在 App 自己的
`data/config.json` 里：

| 设置项 | 默认值 | 作用 |
|---|---|---|
| `museloop_url` | `http://127.0.0.1:9889` | museloop 在哪。只接受 `127.0.0.1`、`localhost` 或 `::1` 上的 `http`。 |
| `poll_seconds` | 5 | 页面刷新间隔（3 到 60）。 |
| `warm_hours`、`stale_hours` | 1、48 | 标记会话为温热和陈旧的空闲时长。 |
| `persist_history` | 开启 | 保留已关闭 helper 的账目：ID 和时间，不含文本。 |

你没法给 App 传环境变量，所以 Settings 面板是把它指向另一个 museloop 的唯一办法。
完整表格见
[配置](../examples/kiro-crew-museloop-shelf/README.md#configuration)。

### 你的 ACP 后端决定中继聊天能触达什么

Kiro Crew 用其 `agent.acp_backend` 设置里指定的后端跑聊天。要看你的是哪个，运行
`kirocrew config get agent.acp_backend`。

- **`kas`。** 中继 agent 的工具列表是一份严格的允许名单：聊天只能拿到它的四个 museloop
  工具和 Kiro Crew 的 `wait` 工具，而且运行时不会征求你同意。你自己的 Claude Code 设置
  不起作用。你不需要加任何允许规则。
- **`claude`。** 中继聊天用你自己的 Claude Code 设置运行，所以你的插件、用户级 MCP
  server 及其他内置工具也会进入它。Kiro Crew 会拒绝在那里使用 shell 和 Claude Code 的
  文件编辑工具。在加入下面的允许规则之前，中继的五个工具每次调用都会征求你的许可。

在两种后端上，装在 Kiro Crew 里的 plugin 都能给每个 agent（包括中继 agent）添加一个
MCP server。

### 添加 Claude 允许规则（仅 claude 后端）

在 `claude` 后端上，把下面这条规则一次性加进你的 Claude Code 用户设置
（`~/.claude/settings.json`），合并进你已有的任何 `permissions.allow` 列表。它预先批准
那四个 museloop 工具和 Kiro Crew 的 `wait` 工具。museloop Shelf 绝不会改这个文件。

```json
{
  "permissions": {
    "allow": [
      "mcp__museloop-shelf_ops__send_session_message",
      "mcp__museloop-shelf_ops__get_terminal_status",
      "mcp__museloop-shelf_ops__read_session_output",
      "mcp__museloop-shelf_ops__get_session_info",
      "mcp__kirocrew-core__wait"
    ]
  }
}
```

这条规则是用户级的，按名字匹配。它还匹配了些什么，见
[一次性设置](../examples/kiro-crew-museloop-shelf/README.md#one-time-setup-the-claude-allow-rule)。
在 `kas` 上可以跳过这一步。

## 远程控制一个会话

1. 在会话卡片上按 **Remote control**。
2. 读一下提示的风险，以及 **What the chat can reach** 背后的细节，然后按
   **Accept and remote control**。museloop Shelf 会创建一个标题为
   "Remote control: <session>" 的聊天并打开它。
3. 在聊天里输入消息。中继 agent 会把它以 `[REMOTE-CONTROL]` 标签发给主管（以 `/` 开头的
   消息不带标签），等这一轮结束，然后在两条标记线之间显示回复。

记住以下几点：

- 空闲不等于完成。主管可能在 helper 还在干活时就处于空闲，所以中继 agent 会读每一条
  回复，中间带停顿地回头检查，并报告哪些 helper 仍在工作。
- 会话等待审批时，在会话卡片的 **Answer** 输入框里回答它，然后在聊天里选 Check again。
- 你可以直接继续给会话打字。此后你从聊天发来的消息会带上 `[REMOTE-CONTROL catch-up]`
  标签，会话的回复开头会先简述这段时间发生了什么。
- 卡片上的 **End relay** 停止的是聊天，绝不会停止 museloop 会话。

想一次完成启动会话并远程控制，就在 Start 对话框里勾选 **and remote control it**，
然后勾选 **I accept this risk**。完整行为见
[远程控制](../examples/kiro-crew-museloop-shelf/README.md#remote-control)，
中继文案见
[远程控制契约](../examples/kiro-crew-museloop-shelf/api-contract.md#remote-control)。

## 安全须知

- museloop 会话里的文本会到达中继聊天的模型，因此藏在其中的指令可能让模型去调用聊天
  拥有的工具。被允许的工具是运行而不问你的。在中继聊天里，除了那四个 museloop 工具和
  `wait` 之外，任何工具的权限请求都要拒绝。
- 在 `claude` 上使用中继期间，把 Claude Code 的 `defaultMode` 保持在非 `auto`、非
  `bypassPermissions` 的状态。如果启用了 Claude Code 沙箱，要显式设置
  `sandbox.autoAllowBashIfSandboxed: false`。
- 会话授权同意让 App 的后端可以作用于你本地的任何 Kiro Crew 聊天。museloop Shelf 的代码
  只用它来把自己的中继聊天设为 `normal` 信任模式；Kiro Crew 并不会强制这个限制。
- 后端只在 loopback 上与 museloop 和它自己的 Kiro Crew gateway 通信，不发遥测，不跑
  shell，也不存储消息文本。

细节在 App README 的这些章节里：
[信任这一步](../examples/kiro-crew-museloop-shelf/README.md#the-trust-step-in-plain-words)、
[聊天能触达什么](../examples/kiro-crew-museloop-shelf/README.md#what-the-chat-can-reach-read-this-first)、
[什么成立什么不成立](../examples/kiro-crew-museloop-shelf/README.md#what-holds-and-what-does-not)、
[它从不做什么](../examples/kiro-crew-museloop-shelf/README.md#what-it-never-does)
和 [隐私](../examples/kiro-crew-museloop-shelf/README.md#privacy)。

## 更新与卸载

要更新就拉取仓库并再跑一次同样的安装命令。安装器会运行 `kirocrew app update`，
Kiro Crew 会保留 App 的数据。Kiro Crew 还会保留已安装中继 agent 上设置好的模型，所以
新的 `--relay-model` 只有在卸载再重装之后才生效（然后还要在仪表盘里重新启用 museloop
Shelf）。从 0.1.0 版本更新会再次要求会话授权同意。

要卸载：

```bash
examples/kiro-crew-museloop-shelf/install.sh --uninstall                 # keeps data/
examples/kiro-crew-museloop-shelf/install.sh --uninstall --purge-data    # deletes data/ too
```

卸载会移除按 App 授予的信任。它绝不会改动 `agent.apps_allow_third_party`；如果你用
`--trust-all` 设置过它，用 `kirocrew config set agent.apps_allow_third_party false`
关掉。

## 故障排查

| 你看到的现象 | 怎么办 |
|---|---|
| 启用被拒绝并报 `app_execution_denied`，或安装器以 4 退出 | 用 `--trust-app` 或 `--trust-all` 再跑一次安装器。 |
| 安装器以 7 退出 | 在仪表盘里启用 museloop Shelf 以给出会话授权同意（安装步骤 4）。 |
| 安装器以 3 退出 | 页面的源码（`ui/src` 或它的构建配置）相对已提交的产物有变化，而 `PATH` 上没有 Node 22.12 或更高版本及 npm。装上 Node 让安装器重新构建，或传 `--no-build` 直接安装已提交的产物。 |
| 安装器以 6 退出 | 把 `museloop-ops-mcp-server` 放到 `PATH` 上，然后重跑。什么也没装上。 |
| `app 'museloop-shelf' has no reachable backend` | 按你平常的方式重启 Kiro Crew，并在 Kiro Crew 里查看该 App 的日志。 |
| "museloop is not reachable at ..." | 启动 `museloop-server`，或在 Settings 里修正 `museloop_url`。 |
| 远程控制报 `relay_museloop_mismatch` | 用 `--museloop-url` 设为页面的 `museloop_url`，再跑一次安装器。 |
| 远程控制报 `gateway_refused (session_approval_not_granted)` | 在仪表盘里启用 museloop Shelf。 |
| 中继的卡片提示有工具请求在等待 | 拒绝它，除非你用的是 `claude`、还没加允许规则、且聊天显示的是那五个中继工具之一。 |

完整表格见
[故障排查](../examples/kiro-crew-museloop-shelf/README.md#troubleshooting)。

## 相关文档

- [museloop Shelf README](../examples/kiro-crew-museloop-shelf/README.md)：完整指南、
  经过验证的行为与限制
- [museloop Shelf 提案](../examples/kiro-crew-museloop-shelf/PROPOSAL.md)：这个 App
  为什么存在，以及它是怎么设计的
- [museloop Shelf 后端契约](../examples/kiro-crew-museloop-shelf/api-contract.md)：
  路由与远程控制文案
- [控制平面](control-planes.md)：在 Web UI、CLI 和 `museloop-ops-mcp` 之间选择
- [Web UI](web-ui.md) 与 [MCP Apps](mcp-apps.md)：museloop 的另外两个可视化界面
