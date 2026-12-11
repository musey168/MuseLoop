# museloop 本机部署说明

本机部署，不用 Docker。要装的东西只有三样：Python 环境、museloop 状态目录、一个 Web 服务进程。

## 1. 部署形态

| 事项 | 实际情况 |
|---|---|
| 服务进程 | `museloop-server`（等价于 `python -m cli_agent_orchestrator.api.main`），FastAPI + uvicorn |
| 监听地址 | 默认 `127.0.0.1:9889`，由 `CAO_API_HOST` / `CAO_API_PORT` 或 `--host` / `--port` 决定 |
| Web 界面 | 后端自带的静态文件，产物在 `src/cli_agent_orchestrator/web_ui/`，启动时挂到根路径 `/` |
| 状态目录 | `CAO_HOME_DIR`，默认 `~/.aws/cli-agent-orchestrator` |
| 数据库 | SQLite，落在 `<状态目录>/db/cli-agent-orchestrator.db` |
| 配置 | 统一在 `<状态目录>/settings.json`；旧的 `config.json` 首次运行会自动并进来 |
| 终端后端 | `herdr-app`（走 herdr-core 的 `hc`）、`herdr`（老 herdr 多路复用器）、`tmux` 三选一 |
| 运行时依赖 | Python ≥ 3.11、uv、SQLite；终端功能另需 herdr-core 的 `hc` |
| 并发限制 | 一个状态目录只能跑一个服务实例（`<状态目录>/server.lock` 排他锁） |

Web 界面的来源：`web/` 是 Vite 工程，`npm run build` 的输出目录直接指向
`src/cli_agent_orchestrator/web_ui/`。后端启动时读这个目录，有 `index.html` 就把静态文件挂到 `/`。
所以改了前端必须重新构建并把产物放回该目录，否则页面还是旧的。

## 2. 前置条件

- Python 3.11 以上（`uv` 会自己装）
- [uv](https://docs.astral.sh/uv/)
- 终端后端二选一：装 herdr-core（`hc`，museloop 的既定方案），或本机已有 `tmux`

## 3. 部署步骤

```sh
cd <仓库目录>

# 第一步：装依赖
uv sync

# 第二步：初始化状态库（幂等，重复跑安全）
PYTHONPATH=src uv run python -m cli_agent_orchestrator.cli.main init

# 第三步：起服务
PYTHONPATH=src uv run python -m cli_agent_orchestrator.api.main --host 127.0.0.1 --port 8000
```

第二步会做三件事：

1. 建 SQLite 库 `<状态目录>/db/cli-agent-orchestrator.db`（当前实现建 28 张业务表）
2. 内存数据一致性修复
3. 把 16 个内置技能播种到 `<状态目录>/skills/`

### 关于 `museloop` 和 `museloop-server` 命令

`pyproject.toml` 里 `[tool.hatch.build.targets.wheel] packages` 写的是 `src/museloop`，
但源码目录现在还是 `src/cli_agent_orchestrator`。两边对不上，所以：

- `uv sync` **不会报错**，但装出来的是个空包（wheel 里只有 dist-info，没有模块）
- `.venv/bin/museloop` 和 `.venv/bin/museloop-server` 一跑就报
  `ModuleNotFoundError: No module named 'museloop'`

绕法就是上面命令里的 `PYTHONPATH=src` 加 `python -m`。
包名重命名（`src/museloop`）落地后，两个入口脚本自然可用，本文档里的命令届时直接去掉 `PYTHONPATH=src` 即可。
`scripts/serve-local.sh` 和 `scripts/deploy-smoke.py` 会自己判断用哪种方式，不用手工区分。

## 4. 启动脚本

`scripts/serve-local.sh` 把上面三步串起来，并等 `/health` 返回 200 才报访问地址。

```sh
# 后台启动，默认 127.0.0.1:8000
scripts/serve-local.sh

# 换端口、换绑定地址
scripts/serve-local.sh --port 8123 --host 127.0.0.1

# 前台跑，Ctrl-C 停
scripts/serve-local.sh --foreground

# 指定终端后端（默认 auto：有 hc 就用 herdr-app，其次 herdr，最后 tmux）
scripts/serve-local.sh --terminal herdr-app
```

脚本做的事：`uv sync` → `init` → 后台起服务 → 等 `/health` 返回 200 → 打印访问地址。
日志写到 `<状态目录>/logs/serve.log`，进程号写到 `<状态目录>/serve.pid`。

停止服务：

```sh
kill "$(cat ~/.aws/cli-agent-orchestrator/serve.pid)"
```

## 5. 环境变量

| 变量 | 作用 | 默认值 |
|---|---|---|
| `CAO_HOME_DIR` | 状态根目录，所有数据都在它下面 | `~/.aws/cli-agent-orchestrator` |
| `CAO_API_HOST` | 服务监听地址 | `127.0.0.1` |
| `CAO_API_PORT` | 服务监听端口 | `9889` |
| `CAO_AGENTS_DIR` | 编程助手的配置目录 | `~/.kiro/agents` |
| `CAO_TERMINAL_BACKEND` | 终端后端，取值 `tmux` / `herdr` / `herdr-app` | `tmux` |
| `CAO_LOG_LEVEL` | 日志级别 | 未设置 |

规格书里写的 `MUSELOOP_HOME_DIR` 代码里还没有。`scripts/serve-local.sh` 认这个名，
会把它当 `CAO_HOME_DIR` 的别名；直接跑 `museloop-server` 时只有 `CAO_HOME_DIR` 有效。

状态目录结构：

```
~/.aws/cli-agent-orchestrator/
├── db/          SQLite 数据库
├── logs/        服务日志、终端日志
├── skills/      技能包（init 时播种内置的）
├── settings.json 统一配置
├── .env         环境变量
├── fifos/       终端输出管道
├── locks/       文件锁
└── tmp/         临时文件
```

## 6. 端口与访问地址

| 地址 | 用途 |
|---|---|
| `http://127.0.0.1:8000/` | Web 界面 |
| `http://127.0.0.1:8000/health` | 健康检查，返回服务状态与依赖可用性 |
| `http://127.0.0.1:8000/openapi.json` | 接口清单，冒烟测试按它遍历 |

服务默认只监听回环地址。`--host 0.0.0.0` 可以对外暴露，但鉴权默认关闭
（OAuth 2.1 那层不配就等于全放行），暴露到公网前先把鉴权配好。

## 7. 冒烟测试

`scripts/deploy-smoke.py` 从 `/openapi.json` 取出全部路由，逐个发一个请求，
输出「路由 / 方法 / 状态码 / 结果」表格，最后汇总失败条数。全过返回 0，有失败返回 1。

```sh
# 测已经在跑的服务
python3 scripts/deploy-smoke.py --base-url http://127.0.0.1:8000

# 自己起一个服务测完再关（用临时状态目录，不碰真实数据）
python3 scripts/deploy-smoke.py --base-url http://127.0.0.1:8123 --start
```

本机没有 `python` 这个命令时用 `python3`；想用项目虚拟环境就 `uv run python scripts/deploy-smoke.py`。

判定标准：拿到任何 HTTP 响应就算通过（200、404、422 都说明路由活着），
连接失败、超时、5xx 才算失败。

请求怎么发的：

- 路径里的 `{参数}` 换成不存在的占位值，写操作应回 404 / 400 / 422，不碰真实数据
- 写操作发空 JSON 体，缺必填字段应回 422
- 没有路径参数的 DELETE（整表删除）跳过不发

## 8. 13 个 Web 页面对应的路由

`docs/规格-界面.md` 定的 13 个页面与后端路由的对照，以及当前实现的落地情况。

| 页面 | 规格路由 | 规格要求的后端路由 | 当前实现 |
|---|---|---|---|
| 总览页 | `/` | `GET /api/root` | 无只读投影，前端自己拼 `/sessions`、`/agents/profiles` |
| Agent 列表 | `/agents` | `GET /api/agents` | 走 `GET /agents/profiles`、`GET /agents/providers` |
| 任务看板 | `/tasks` | `GET /api/tasks` | 无任务概念，任务落在 `GET /workflows/runs` |
| 流程运行页 | `/flows` | `GET /api/flows` | 有：`GET /flows`、`GET /workflows`、`GET /workflows/runs` |
| 会话详情 | `/sessions/:sid` | `GET /api/sessions/{会话号}` | 有：`GET /sessions/{session_name}` |
| 终端实时页 | `/sessions/:sid/terminals/:tid` | `WS /api/terminals/{终端号}/stream` | 有 HTTP 版：`GET /terminals/{id}/output`、`/output/range`、`POST /terminals/{id}/input`、`/key` |
| 目标看板 | `/goals` | `GET /api/goals` | 无 |
| 证据页 | `/evidence` | `GET /api/evidence` | 无独立证据表，产物在 `GET /workflows/runs/{run_id}/artifacts` |
| Diff 汇总页 | `/diffs` | `GET /api/diffs` | 无 |
| 功能总览页 | `/features` | `GET /api/features` | 无 |
| 事件流页 | `/events` | `GET /api/events` | 有：`GET /events`、`GET /events/history`、`GET /workflows/runs/{run_id}/events` |
| 技能与提示词页 | `/skills` | `GET /api/skills` | 部分有：`GET /skills/{name}`、`GET /settings/skill-dirs`，无列表接口 |
| 设置页 | `/settings` | `GET /api/settings` | 有：`GET /settings/agent-dirs`、`GET /settings/memory`、`GET /settings/skill-dirs` |

两点差异要注意：

1. 规格书定的是 `/api` 前缀，当前实现的路由**不带**这个前缀，直接挂在根路径上。
2. 规格书定的是路径路由（`/agents`、`/tasks`），当前 Web 界面用的是 **hash 路由**
   （`#/home`、`#/agents`、`#/flows`、`#/settings`、`#/memory`、`#/workflows`、`#/plugins`、`#/workspace`）。
   后端没有 SPA 回退，直接访问 `/agents` 会 404，这是当前形态的正常表现。

## 9. 常见问题

**`uv sync` 成功但 `museloop` 命令报 ModuleNotFoundError**

包名重命名还没落地，见第 3 节。用 `PYTHONPATH=src` 加 `python -m` 跑，或者直接用
`scripts/serve-local.sh`。

**启动脚本报 `SERVER_PID: unbound variable`**

老版本 bash（macOS 自带 3.2）会把紧跟在变量名后面的中文全角字符算进变量名。
脚本里所有变量引用都写成 `${VAR}` 形式，出现这个问题说明脚本是旧版本，重新拉一下。

**端口被占用**

```sh
lsof -nP -iTCP:8000 -sTCP:LISTEN
```

换端口：`scripts/serve-local.sh --port 8123`。注意启动脚本会先等 `/health`，
端口被别人占着时它会误判成自己起来了，所以脚本同时盯进程号，进程一死就报错。

**启动报 `another server (PID ...) already owns ...`**

同一个状态目录已经有服务在跑。两个实例共用一份数据会弄坏收件箱投递和终端状态，
服务端直接拒绝启动。看 `cat <状态目录>/server.lock` 知道占用的是哪个进程。
要么停掉旧的，要么换个状态目录：

```sh
CAO_HOME_DIR=~/.museloop-dev scripts/serve-local.sh --port 8123
```

**健康检查里 `herdr: unavailable`**

这是老 herdr 多路复用器的探测结果，跟 museloop 没关系。
museloop 用的是 herdr-core（`hc`），对应 `herdr-core: ok`。

**终端功能报错**

先确认 `hc` 在 PATH 里：`which hc`。没装就装 herdr-core，
或者用 `--terminal tmux` 临时顶一下（仅调试用，museloop 的正式方案是 herdr-core）。

**改了前端页面没变**

Web 界面是构建产物，要重新构建并放回 `src/cli_agent_orchestrator/web_ui/`：

```sh
cd web && npm ci && npm run build
```
