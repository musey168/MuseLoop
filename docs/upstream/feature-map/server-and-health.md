# server-and-health（服务器与健康检查）

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

本条目中的代码引用已对照 commit `5a417bb55c4c32a1c7cc0255d20d274252603283` 核对过。

museloop 里其他所有东西都走同一个本地 HTTP server。如果它挂了、home 指错了、或者后端不对，
后续每一次检查都会以令人困惑的方式失败，所以要先检查它。

## 现有内容

- **`museloop-server`**：FastAPI server（`src/museloop/api/main.py`）。默认监听
  `127.0.0.1:9889`（`MUSELOOP_API_HOST`、`MUSELOOP_API_PORT`；
  `constants.py:519-520`）。
- **museloop home**：`~/.aws/museloop`，若设置了 `MUSELOOP_HOME_DIR` 则用后者
  （`constants.py:153-158`）。里面放着数据库（`db/`）、日志（`logs/`，每个终端一个文件，
  放在 `logs/terminal/` 下）、`settings.json` 和 server 锁。
- **server 锁**：museloop home 下的 `server.lock`。每个 home 只允许一个
  `museloop-server`（`utils/server_lock.py:57`）。
- **`museloop init`**：创建数据库、修复记忆并植入内置 skills
  （`cli/commands/init.py:213-225`）。
- **`museloop info`**：打印数据库路径；在 museloop 会话内部还会打印该会话的
  终端数量（`cli/commands/info.py:33-78`）。
- **`GET /health`**：server 的版本、当前终端后端，以及若干二进制探测结果
  （`api/main.py:2350-2405`）。
- 配置项与环境变量见 [configuration.md](../configuration.md)；接口参考见
  [api.md](../api.md)。

## 用户如何触达它

- `museloop-server`（参数：`--host`、`--port`、`--terminal tmux|herdr|herdr-app`、
  `--agents-dir`、`--decision <point>=off|shadow|on`）。
- `museloop init`、`museloop info`、`museloop --version`。
- `curl http://localhost:${MUSELOOP_API_PORT:-9889}/health`。
- Web 界面的 server 卡片从 `/health` 读取 `version`。

## 如何驱动它

```bash
museloop --version
```
```
museloop, version 2.5.5
```

```bash
museloop init
```
```
memory_repair mode=apply total=0 repaired=0 unchanged=0 skipped=0 failed=0
museloop initialized successfully. Seeded 16 builtin skills.
```

按 [scratch 环境准备](README.md#约定)导出临时变量并运行 `museloop init`，
然后在单独的终端里用 `museloop-server --port 19889` 启动 server：

```bash
curl -s "http://localhost:${MUSELOOP_API_PORT:-9889}/health" | python3 -m json.tool
```
```json
{
    "status": "ok",
    "service": "museloop",
    "version": "2.5.5",
    "terminal_backend": "tmux",
    "features": ["delegation_ceiling"],
    "provider_init_timeout": 60,
    "instance_label": null,
    "components": {
        "museloop": "ok",
        "herdr": "ok",
        "herdr-core": "unavailable",
        "claude": "unavailable"
    }
}
```

预期看到 `status: ok` 以及你指定的后端。`version` 应当与 `museloop --version` 一致。

```bash
museloop info
```
```
Database path: <scratch-home>/db/museloop.db
Not currently in a museloop session.
```

在另一个端口上启动第二个 server，验证「每个 home 只允许一个 server」这条规则：

```bash
museloop-server --port 19890
```
```
museloop: another server (PID <server-pid>, port 19889, started <timestamp>) already owns
     <scratch-home>
     Stop it, or run this instance with a different MUSELOOP_HOME_DIR and --port.
     Two servers on one data directory corrupt inbox delivery and terminal state.
…
ERROR:    Application startup failed. Exiting.
```

测试：`test/api/`、`test/utils/test_server_lock.py`、`test/api/test_server_lock_lifespan.py`。

## 哪些地方通常会骗人

- **`components.claude: "ok"` 不代表 Claude Code 能用。** 每个组件只是对 server 自己的
  `PATH` 做一次 `shutil.which()`，仅此而已：没有登录 shell，也没有版本检查
  （`api/main.py:2357-2358`、`api/main.py:2397-2404`）。那里只探测了 `claude` 这一个
  provider。所有 provider 都要用 `GET /agents/providers` 查（见
  [providers](providers.md)）。
- **`components.herdr: "ok"` 不代表 herdr server 在跑。** 它只说明 `herdr` 这个二进制
  在 `PATH` 上。决定后端的是 `terminal_backend`
  （`api/main.py:2362-2367`）。
- **换端口启动的第二个 server 同样会被拒绝。** 锁是按 museloop home 而非按端口计的
  （`utils/server_lock.py:57`；`api/main.py:1812-1825`）。要起一个 scratch server，
  得同时设置 `MUSELOOP_HOME_DIR` 和 `--port`。
- **被拒绝的 server 以状态码 3 退出，不是 1。** 锁代码抛的是
  `SystemExit(1)`（`utils/server_lock.py:223-226`），但它跑在 uvicorn 的启动流程里，
  而 uvicorn 把启动失败报告为退出码 3。只判断 `1` 的脚本会漏掉它。
  2026-11-20 在 museloop 2.5.5 上观察到。
- **在 museloop 的 agent 面板里，`museloop-server` 和 `museloop` 指向的是父级 server。**
  museloop 会把自己的 `MUSELOOP_API_HOST`、`MUSELOOP_API_PORT` 和 `MUSELOOP_HOME_DIR`
  传给每个面板（`utils/mcp_resolution.py:43-59`），而 tmux 允许名单放行任何 `MUSELOOP_*`
  变量（见 [tmux.md](../tmux.md#forwarding-env-vars-to-spawned-agents)）。所以从 agent
  面板里启动的测试或 scratch server 会用父级的 home，除非你自己设置这些变量。
- **`museloop info` 不是健康检查。** 只有当当前 tmux 会话（或 `MUSELOOP_SESSION_NAME`）
  以 `museloop-` 开头时它才会去调 server；在任何其他地方，不管 server 有没有在跑，
  它都只打印 "Not currently in a museloop session."（`cli/commands/info.py:43-78`）。
- **`museloop-server --host ::` 连不上自己的 agent。** server 只监听 IPv6，而 museloop
  传给 agent 的地址无法表达 IPv6 主机。用 `0.0.0.0`；这样 agent 会被指向
  `127.0.0.1`（`api/main.py:12776-12790`）。2026-10-26 实测。
