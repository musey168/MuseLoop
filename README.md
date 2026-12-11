<p align="center">
  <img src="docs/images/museloop-banner.svg" alt="museloop：本地优先的 Agent 控制面" width="100%">
</p>

<p align="center">
  <a href="LICENSE"><img alt="许可证 MIT" src="https://img.shields.io/badge/license-MI%20T-059669?style=flat-square&labelColor=0f0f14"></a>
  <img alt="Python 3.11+" src="https://img.shields.io/badge/python-3.11%2B-3776AB?style=flat-square&labelColor=0f0f14">
  <img alt="FastAPI" src="https://img.shields.io/badge/api-FastAPI-059669?style=flat-square&labelColor=0f0f14">
  <img alt="React + Vite" src="https://img.shields.io/badge/web-React%20%2B%20Vite-61DAFB?style=flat-square&labelColor=0f0f14">
  <img alt="SQLite" src="https://img.shields.io/badge/state-SQLite-003B57?style=flat-square&labelColor=0f0f14">
  <img alt="终端后端 herdr-core" src="https://img.shields.io/badge/terminal-herdr--core-16A0B5?style=flat-square&labelColor=0f0f14">
</p>

# museloop

museloop 跑在本机，把活派给跑在独立终端里的命令行智能体，干完把产出物和证据收回来，人只做判断和放行。

任务从 Web 界面、命令行或 MCP 进来，走同一套内核。museloop 不实现智能体，也不替人选模型：
它管派工、状态、证据和放行这一层，智能体仍然跑在你自己的终端里，用你自己的登录态和工具权限。

## 架构

![museloop 架构图：任务来源进内核，内核派工给终端里的命令行工具，证据落进本地状态库，人复核后放行](docs/images/museloop-architecture.svg)

- **任务来源**：定时任务、GitHub Issue、MCP 调用、手动派工。
- **内核**：会话与状态、证据与产出物、审批与放行、派工与终端，全部落在一个本地 SQLite 库里。
- **执行环境**：13 个命令行智能体（Codex CLI、Claude Code、Kimi CLI、Qwen CLI、Cursor CLI、OpenCode CLI 等），装哪个跑哪个。
- **你**：只看证据，给结论。

终端由 herdr-core 持有，浏览器只是它的一个客户端，关掉页面任务照跑。

## 快速开始

需要 Python 3.11+ 和 [uv](https://docs.astral.sh/uv/)。

```bash
git clone https://github.com/musey168/museloop.git
cd museloop

uv sync                 # 装依赖
museloop init           # 初始化本地状态库（幂等，状态落在 ~/.museloop）
scripts/serve-local.sh  # 起后端和 Web 界面，不用 Docker
```

脚本默认监听 <http://127.0.0.1:8000>；端口被别的程序占着时会直接报出来，
换端口用 `scripts/serve-local.sh --port 8010`。

日志在 `~/.museloop/logs/serve.log`，进程号在 `~/.museloop/serve.pid`，
停止服务：`kill $(cat ~/.museloop/serve.pid)`。

派第一个工：

```bash
museloop launch --agents codex --session-name dispatch   # 起一个会话
museloop session list                                # 看有哪些会话
museloop session status museloop-1a2b3c4d --workers  # 看节点状态
museloop session send museloop-1a2b3c4d "把后端测试跑完并汇总结果" --timeout 600
```

会话名只能用字母、数字、下划线和连字符，首字符不能是连字符。

## 它能做什么

- **会话编排**：主持节点加多个工作节点，各跑各的独立终端，可以并行、串行、交接。
- **多 provider 接入**：13 个命令行智能体统一成同一套会话模型，用你自己的登录态。
- **配置档案**：用 YAML 描述「这个智能体怎么启动」，可安装、可校验、可版本化。
- **工作流**：YAML 定义多步流水线，每步可回放、可对比，产出物可查。
- **定时任务**：到点自动拉起智能体工作流，可启用可停用。
- **证据与放行**：产出物、结论、教训分开存，人工终审才推进。
- **MCP 服务**：对外暴露派工与终端原语，让别的智能体也能调度你。
- **技能管理**：已安装技能的安装、查看、移除。

## Web 界面

| 页面 | 内容 |
|---|---|
| 首页 | 智能体总览、健康状态、集群状态 |
| 配置档案 | 浏览、安装、编辑智能体配置档案 |
| 智能体 | 新建智能体、发消息、看终端输出与产出物 |
| 定时任务 | 定时工作流的启停与运行记录 |
| 设置 | 智能体目录、记忆、技能的目录与访问设置 |
| 记忆 | 已存储的记忆及其关系 |
| 工作流 | 工作流规格、运行记录、产出物与计划审批 |
| 插件 | 智能体插件的安装与校验 |
| 工作区 | 并排显示多个终端 |

窄屏下另有收件箱、新建智能体、更多三块。页面走 hash 路由（`#/workflows`、`#/agent/<id>`），刷新和后退都不丢位置。

## 命令行

`museloop --help` 列出全部命令。常用的这些：

| 命令 | 作用 |
|---|---|
| `museloop init` | 初始化本地状态库与目录 |
| `museloop launch` | 用指定配置档案启动会话 |
| `museloop session` | 列出会话、发消息、查状态 |
| `museloop agent` | 在命令行里调度其它智能体 |
| `museloop worker` / `museloop fleet` | 查看与对话集群工作节点、拆除节点 |
| `museloop profile` | 管理智能体配置档案 |
| `museloop install` | 按名称、路径或 URL 安装配置档案 |
| `museloop workflow` | 编写、查看、提交工作流规格 |
| `museloop schedule` | 管理定时智能体工作流 |
| `museloop terminal` | 管理终端实例 |
| `museloop skills` | 管理已安装技能 |
| `museloop memory` / `museloop decisions` | 管理记忆与本地启动决策 |
| `museloop config` / `museloop env` | 查看修改统一配置与环境变量 |
| `museloop info` / `museloop shutdown` / `museloop update` | 看状态、关会话、升级 |
| `museloop mcp-server` | 启动对外 MCP 服务 |
| `museloop remote` | 注册并检查实验性的远程机器 |

## 配置

| 位置 | 放什么 |
|---|---|
| `~/.museloop/` | 状态库、运行日志、进程号 |
| 配置档案（YAML） | 每个智能体怎么启动：命令、工作目录、环境变量、允许的工具 |
| 环境变量 | `MUSELOOP_HOME_DIR` 换状态根目录，其余看 `museloop env` |

装好的配置档案可以用 `museloop profile list` 看，`museloop profile show <名称>` 看细节。

## 对外接入

| 方式 | 入口 | 适合 |
|---|---|---|
| Web | `scripts/serve-local.sh` 起的本地服务 | 人 |
| 命令行 | `museloop …` | 人和脚本 |
| MCP | `museloop-mcp-server` | 让别的智能体调度你 |
| HTTP API | `/openapi.json` 有完整接口表 | 集成与自建面板 |

## 本地开发

```bash
# 后端
uv sync
uv run pytest -q

# 前端
cd web
npm install
npm run test        # vitest
npm run build       # tsc + vite build
npm run test:e2e    # playwright

# 文档站
cd docusaurus
npm install
npm start
```

## 参与开发

- [CONTRIBUTING.md](CONTRIBUTING.md)：怎么提 PR、怎么过门禁
- [DEVELOPMENT.md](DEVELOPMENT.md)：环境、目录、调试
- [CODEBASE.md](CODEBASE.md)：代码结构导航
- [SECURITY.md](SECURITY.md)：安全问题怎么报
- [GLOSSARY.md](GLOSSARY.md)：术语表
- 问题和规格走 [GitHub Issues](https://github.com/musey168/museloop/issues)

## 许可证

MIT，见 [LICENSE](LICENSE)。
