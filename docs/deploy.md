# 本机部署

museloop 是本地优先的 Agent 控制面：服务跑在本机，Web 界面是唯一界面。
本文只讲本机部署（不用 Docker），开发与前端构建见 `web/README.md`。

## 1. 部署形态

### 服务入口

规格书里写的 `museloop serve` / `museloop dev` **还没有实现**。现在的服务入口是：

| 方式 | 命令 | 说明 |
|---|---|---|
| 打包后的入口脚本 | `museloop-server` | `pyproject.toml` 的 `[project.scripts]`，对应 `museloop.api.main:main` |
| 源码目录直接跑 | `python -m cli_agent_orchestrator.api.main` | 仓库当前的实际包名是 `cli_agent_orchestrator` |

`scripts/serve-local.sh` 会自动判断用哪条命令：包名重命名（`src/museloop`）落地后走
`museloop-server`，没落地就走 `PYTHONPATH=src` + `-m cli_agent_orchestrator.api.main`。

### 端口与监听地址

| 项 | 值 | 来源 |
|---|---|---|
| 默认监听 | `127.0.0.1:9889` | `src/cli_agent_orchestrator/constants.py` 的 `SERVER_HOST` / `SERVER_PORT` |
| 命令行覆盖 | `--host`、`--port` | `api/main.py` 的 `main()` |
| 环境变量覆盖 | `CAO_API_HOST`、`CAO_API_PORT` | 同上，优先级低于命令行 |

传了 `--host` / `--port` 时，服务端会把自己实际监听的地址写回 `CAO_API_HOST` /
`CAO_API_PORT`，供派给编程助手的 MCP 环境用。默认只监听回环地址，对外暴露需要自己
改 `--host` 并同时放宽 `CAO_ALLOWED_HOSTS`。

### Web 界面（静态目录）

- 前端源码在 `web/`，用 Vite 构建，产物直接输出到 `src/cli_agent_orchestrator/web_ui/`
  （见 `web/vite.config.ts` 的 `build.outDir`）。产物已入库，部署时**不用重新构建**。
- 服务端在 `api/main.py` 末尾把 `web_ui/` 挂到 `/`：
  `app.mount("/", StaticFiles(directory=WEB_DIST, html=True))`，只有 `index.html`
  存在时才挂。
- 前端用 hash 路由（`web/src/router.ts`），页面地址形如 `/#/agents`、`/#/flows`。
  hash 不发给服务端，所以服务端只需要 `/` 一条页面路径，刷新和深链都不会 404。

### 状态目录

所有状态落在 `$CAO_HOME_DIR`，默认 `~/.aws/cli-agent-orchestrator`，权限 `0700`：

| 路径 | 内容 |
|---|---|
| `db/cli-agent-orchestrator.db` | SQLite 库（会话、终端、记忆、工作流、事件），当前 28 张业务表 |
| `settings.json` | 统一配置；旧的 `config.json` 首次运行会自动并进来 |
| `logs/` | 服务日志、逐终端输出日志 |
| `skills/` | 已安装的技能说明包 |
| `fifos/` | 终端输出管道 |
| `locks/` | 文件锁 |
| `server.lock` | 服务实例排他锁：一个状态目录只能跑一个服务 |
| `agent-plugins/`、`agent-plugin-data/` | 插件与插件数据 |
| `.env` | 交给编程助手的环境变量 |

### `init` 做了什么

`museloop init`（源码形态 `python -m cli_agent_orchestrator.cli.main init`）三件事，
都是幂等的，重复跑安全：

1. `init_db()` —— 建 SQLite 库与表；
2. `reconcile_memory_startup()` —— 修记忆库；
3. `seed_default_skills()` —— 把 16 个内置技能拷进 `$CAO_HOME_DIR/skills`，
   已存在的跳过。

### 运行依赖

| 依赖 | 用途 | 缺失时的表现 |
|---|---|---|
| Python ≥ 3.11 | 服务本体 | 装不上 |
| `hc`（herdr-core） | 终端后端，museloop 唯一合法后端 | 退化到代码自带的 tmux 默认值（不合规） |
| Codex CLI | 编程助手 provider | 派工时失败 |

`/health` 会报各组件的可用性：

```json
{"status": "ok", "terminal_backend": "herdr-app",
 "components": {"cao": "ok", "herdr-core": "ok", "claude": "unavailable"}}
```

## 2. 部署步骤

```sh
cd /Users/csb/Desktop/museloop-deploy

uv sync                                              # 装依赖
python -m cli_agent_orchestrator.cli.main init       # 建库 + 拷内置技能
python -m cli_agent_orchestrator.api.main --host 127.0.0.1 --port 8000
```

起来之后：

- Web 界面：http://127.0.0.1:8000/
- 健康检查：http://127.0.0.1:8000/health
- 接口清单：http://127.0.0.1:8000/openapi.json

停服务：`Ctrl-C`（前台）或 `kill <进程号>`（后台）。

### 一条命令搞定

```sh
bash scripts/serve-local.sh --port 8000
```

脚本按顺序做四件事：`uv sync` → `init`（幂等）→ 后台启动服务 → 等 `/health`
返回 200 才打印访问地址。服务日志写在 `$CAO_HOME_DIR/logs/serve.log`，进程号写在
`$CAO_HOME_DIR/serve.pid`。

## 3. 启动脚本用法

```sh
bash scripts/serve-local.sh [选项]
```

| 选项 | 默认 | 说明 |
|---|---|---|
| `--host <地址>` | `127.0.0.1` | 监听地址 |
| `--port <端口>` | `8000` | 监听端口（服务自身的默认是 9889，脚本用 8000） |
| `--terminal <后端>` | `auto` | `auto` = 有 `hc` 就 `herdr-app`，否则退回 `tmux` 并给警告 |
| `--foreground` | 关 | 前台运行，`Ctrl-C` 停 |

停止：

```sh
kill $(cat ~/.aws/cli-agent-orchestrator/serve.pid)
```

几个刻意为之的行为：

- 端口上已经有服务在跑时直接报错退出。否则服务起不来，日志里只有一句
  `address already in use`，而健康检查会打到别人的服务上，误报「启动成功」。
- 后台进程用 `os.setsid` 另起一个会话（macOS 没有 `setsid` 命令，用 Python 的
  `os.setsid` 顶替）。启动方退出会话后服务还活着，不会被一起收走。
- 记进 `serve.pid` 的是服务进程自己的进程号，`kill` 一下就能真停掉。

## 4. 环境变量

| 变量 | 作用 | 默认 |
|---|---|---|
| `CAO_HOME_DIR` | 状态根目录 | `~/.aws/cli-agent-orchestrator` |
| `MUSELOOP_HOME_DIR` | 规格书里的名字，**代码没实现**；`serve-local.sh` 把它当 `CAO_HOME_DIR` 的别名 | 无 |
| `CAO_API_HOST` | 监听地址 | `127.0.0.1` |
| `CAO_API_PORT` | 监听端口 | `9889` |
| `CAO_TERMINAL_BACKEND` | 终端后端：`herdr-app` / `herdr` / `tmux` | `tmux`（不合规，museloop 只用 herdr-core） |
| `CAO_AGENTS_DIR` | 编程助手的配置目录 | `~/.kiro/agents` |
| `CAO_ALLOWED_HOSTS` | 允许的 Host 头，逗号分隔，防 DNS 重绑定 | `localhost,127.0.0.1` |
| `CAO_WS_ALLOWED_CLIENTS` | 允许连 WebSocket 的客户端 IP | `127.0.0.1,::1,localhost` |
| `CAO_WS_ALLOWED_ORIGINS` | 允许的 WebSocket Origin，逗号分隔 | 同源 |
| `CAO_CORS_ORIGINS` | 允许的跨域来源，逗号分隔 | 空 |
| `CAO_FORWARDED_ALLOW_IPS` | 信任的反代 IP，`*` 表示全信 | 回环 |
| `CAO_LOG_LEVEL` | 日志级别 | `INFO` |
| `CAO_AGUI_ENABLED` | 打开 AG-UI 平面 | 关 |
| `CAO_AGENT_PLUGINS_ENABLED` | 打开插件面 | 关 |
| `CAO_AUTH_LOCAL_TOKEN` | 本地令牌，设了就开鉴权 | 无（鉴权默认关） |
| `CAO_AUTH_JWKS_URI` / `AUTH0_DOMAIN` | 配了 IdP 就开鉴权 | 无 |

## 5. 冒烟测试

把每条路由打一遍，看哪些活着、哪些挂：

```sh
# 测已经在跑的服务
python scripts/deploy-smoke.py --base-url http://127.0.0.1:8000

# 自己起一个服务测完关掉（临时状态目录，不碰真实的 ~/.aws/cli-agent-orchestrator）
python scripts/deploy-smoke.py --base-url http://127.0.0.1:8000 --start
```

判定标准：**拿到任何 HTTP 响应就算路由活着**（200 / 404 / 422 都说明路由在），
连接失败、超时、5xx 才算失败。`/fleet/*` 在没配集群时回 503，属预期，不算失败。

请求怎么打：

- 路径里的 `{参数}` 换成不存在的占位值 `smoke-nonexistent`，写操作应回 404/400/422，
  不碰真实数据；
- 写操作发空 JSON 体 `{}`，缺必填字段应回 422；
- 没有路径参数的 DELETE（整表删除）跳过不发。

另外单独查两项静态产物：`/`（应回 200 且是 `text/html`）和 `/favicon.svg`。
Web 界面挂在 `/` 上，不在 `openapi.json` 里，不单独查就会漏掉「接口全活但页面
打不开」这种情况。

输出是一张「路由 / 方法 / 状态码 / 结果」的表，最后一行是汇总。

## 6. 页面与路由对照

规格书 `docs/规格-界面.md` 第 0.2 节定了 13 个页面，第 14 节有完整的「页面 → 接口」
对照表。这里给的是**当前实现的实际状态**：规格里写的是 `/api/...` 前缀，实现里
没有这个前缀，路由直接挂在根上。

| 规格路由 | 页面 | 规格要的接口 | 当前实现 |
|---|---|---|---|
| `/` | 总览页 | `GET /api/root` | 无 `/root`；只能用 `GET /sessions`、`GET /flows`、`GET /workflows/runs`、`GET /agents/profiles` 自己聚合 |
| `/agents` | Agent 列表 | `GET /api/agents` | 无运行时 Agent 列表；只有 `GET /agents/profiles`、`GET /agents/providers`（配置档与 provider） |
| `/tasks` | 任务看板 | `GET /api/tasks` | 未实现 |
| `/flows` | 流程运行页 | `GET /api/flows`、`POST /api/flows/{名}/runs` | 已有：`GET /flows`、`POST /flows`、`GET /flows/{名}`、`POST /flows/{名}/run`、`POST /flows/validate` |
| `/sessions/:sid` | 会话详情 | `GET /api/sessions/{会话号}` | 已有：`GET /sessions`、`GET /sessions/{session_name}`、`POST /sessions/{名}/label`、`DELETE /sessions/{名}` |
| `/sessions/:sid/terminals/:tid` | 终端实时页 | `WS /api/terminals/{终端号}/stream` | 已有，路径名不同：`WS /terminals/{terminal_id}/ws`、`GET /terminals/{终端号}/output`、`POST /terminals/{终端号}/input` |
| `/goals` | 目标看板 | `GET /api/goals` | 未实现 |
| `/evidence` | 证据页 | `GET /api/evidence` | 未实现 |
| `/diffs` | Diff 汇总页 | `GET /api/diffs` | 未实现 |
| `/features` | 功能总览页 | `GET /api/features` | 未实现（`features/` 目录里有 171 条功能的清单，接口还没有） |
| `/events` | 事件流页 | `GET /api/events`(SSE) | 已有：`GET /events`、`GET /events/history` |
| `/skills` | 技能与提示词页 | `GET /api/skills` 等 | 部分：`GET /skills/{名称}`、`GET /settings/skill-dirs`、`POST /settings/skill-dirs`；`GET /plugins`、`POST /plugins/validate` 存在但默认关（`CAO_AGENT_PLUGINS_ENABLED`） |
| `/settings` | 设置页 | `GET /api/settings` 等 | 部分：`GET/POST /settings/agent-dirs`、`GET/POST /settings/skill-dirs`、`GET /settings/memory` |

已实现的接口共 127 条，冒烟测试一次全过（见第 5 节）。剩下的缺口是接口本身没写，
不是部署问题。

## 7. 常见问题

**`uv sync` 过了，但 `museloop-server` 报 `ModuleNotFoundError: No module named 'museloop'`**

已知的基线问题，不是部署姿势不对：`pyproject.toml` 的 wheel 包路径写的是
`src/museloop` 和 `src/museloop_workflow`，仓库里的实际目录是
`src/cli_agent_orchestrator` 和 `src/cao_workflow`。Hatchling 照着写的不存在的目录
打了一个空壳 wheel —— `uv sync` 不报错，`import museloop` 一定失败。

绕过办法（本仓库当前就靠它跑）：`PYTHONPATH=src`，然后
`python -m cli_agent_orchestrator.api.main`。`scripts/serve-local.sh` 与
`scripts/deploy-smoke.py` 已经内置了这个回退，不用手动加。

**端口被占**

`scripts/serve-local.sh` 会直接报「已经有服务在跑」。换端口 `--port 8001`，
或者先停掉占用的那个（`lsof -nP -iTCP:8000 -sTCP:LISTEN` 查占用）。

**启动报 `another server (PID ...) already owns ...`**

同一个状态目录已经有服务在跑。`server.lock` 是排他锁：两个实例共用一份数据会弄坏
收件箱投递和终端状态，服务端直接拒绝启动。要么停掉旧的，要么换状态目录：

```sh
MUSELOOP_HOME_DIR=~/.museloop-dev bash scripts/serve-local.sh --port 8001
```

**`/health` 里 `herdr` 是 `unavailable`**

这正常。`herdr` 是老的多路复用器，museloop 不用它，用的是 herdr-core（`hc`），
对应 `herdr-core: ok`。`herdr-core` 是 `unavailable` 才说明真有问题：装上 `hc`
（`which hc`）即可；没装时脚本会退回 tmux 并给警告。

**Web 界面打不开，但 `/health` 是 200**

前端产物没构建。产物应该在 `src/cli_agent_orchestrator/web_ui/index.html`；
不在就进 `web/` 跑 `npm ci && npm run build`。另外注意页面用的是 hash 路由，
地址是 `/#/agents` 而不是 `/agents`，后者回 404（JSON）。

**想换状态目录**

```sh
MUSELOOP_HOME_DIR=~/.museloop bash scripts/serve-local.sh
```

`CAO_HOME_DIR` 在 `constants.py` 里是导入时求值的，必须在启动服务**之前**设好。

