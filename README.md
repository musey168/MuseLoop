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

**museloop 把一整支 Agent 团队跑起来**：任务进来，Agent 在各自的终端里把活干完，
证据攒成一包，**人只做两件事：判断，和放行**。

它不自己实现智能体，只驱动你已经登录的那些命令行工具（Codex CLI 等），
所以你的订阅、鉴权、工具权限原样保留。

```
你 ──派活──▶ museloop 内核 ──派工──▶ 独立终端里的 worker（Codex CLI / Claude Code / …）
                                          │
你 ◀──放行── 证据与复核通道 ◀──结果──────┘
```

<details>
<summary>目录</summary>

- [它解决什么问题](#它解决什么问题)
- [它由什么组成](#它由什么组成)
- [架构](#架构)
- [能力一览](#能力一览)
- [快速开始](#快速开始)
- [命令行](#命令行)
- [Web 界面](#web-界面)
- [接入方式](#接入方式)
- [目录结构](#目录结构)
- [开发](#开发)
- [文档](#文档)
- [边界](#边界)
- [参与开发](#参与开发)
- [许可证](#许可证)

</details>

---

## 它解决什么问题

裸用命令行智能体有三个绕不开的瓶颈：

| 瓶颈 | 表现 | museloop 的做法 |
|---|---|---|
| **一次只能盯一个** | 想同时推进三件事，只能开三个终端自己轮着看 | 会话化编排：一个会话里主持节点与多个工作节点，各跑各的独立终端 |
| **人不可能一直在电脑前** | 智能体干到一半要你确认，人一走它就停在那儿 | 运行时与界面分离：终端由 herdr-core 持有，界面关了任务照跑 |
| **跑完了没人验收** | 智能体说「做完了」，你只能自己翻 diff 重新判断 | 工作流产出物 + 证据汇总，统一收敛到一个待放行队列，人只做终审 |

一句话：**museloop 只做指挥位**，agent 本体在终端里，状态在 SQLite 里，人只做判断和放行。

## 它由什么组成

museloop 自己只做三件事：**状态、证据、人机边界**。
剩下的能力，能接上游就接上游，不自己造第二套。

| 能力 | 谁的事 | 现在接的是谁 |
|---|---|---|
| 真正干活的智能体 | 上游 | Codex CLI、Claude Code、Kimi CLI、Qwen CLI 等 13 个 provider，插上就用你自己的登录态 |
| 终端运行时 | 上游 | herdr-core（`hc`）持有进程，界面关了终端还在 |
| 记忆 | 上游 | 宿主 codex 自己管 hindsight，museloop 不写不召回 |
| 编排、状态、证据、放行 | 本仓库 | 这是 museloop 的全部主业 |
| 人机界面 | 本仓库 | Web 控制台，13 个页面 |

这张表是**当前的装配状态，不是产品定义**：上游换形态、你要接新的执行引擎，加一行就行。
museloop 只保证下面三件事的定义稳定，缺一件，流水线就会断在半路：

1. **状态**：谁在干活、谁卡住了、谁干完了。优先用协议自报（OSC 7501、app-server 事件、hooks），
   拿不到就诚实显示「无状态」，不猜。
2. **审批与提问**：批准命令、批准改文件、回答问题、方案二选一，
   全部进同一个待办队列，处理结果回写到原 agent。agent 不许自己代答自己的审批。
3. **回报与熔断**：完成要主动回报，父 agent 不轮询；无人值守时循环必须有上限。

这几条的业界依据与本机实测证据，见 [docs/research/工作台形态调研.md](docs/research/工作台形态调研.md)。

## 架构

![museloop 架构：任务来源、内核、执行智能体、通知与复核通道、交付流水线](docs/images/museloop-architecture.svg)

当前的四层结构，自上而下（随上游与需求变，不是产品定义）：

1. **任务来源**：定时任务、GitHub Issues、手动派工、MCP 触发，都收敛成同一种「活儿」。
2. **museloop 内核**：选配置档案、定工作目录、把活交给真实终端；状态全部落 SQLite。
3. **执行智能体**：13 个 provider（Codex CLI、Claude Code、Kimi CLI、Qwen CLI、Cursor CLI、OpenCode CLI 等），
   插哪个就跑哪个，插上就用你自己的登录态。
4. **通知与复核通道**：Web 收件箱、工作区并排终端、MCP 应答、终端问答——**只有需要你判断时才打断你**。

几条踩过坑才定下来的设计：

- **运行时归运行时，界面归界面**：终端由 herdr-core 持有，界面只是它的一个客户端，关掉浏览器不影响任务。
- **状态是一等公民**：会话、终端、工作流、证据统一落 SQLite，进程重启不丢，投影可重建。
- **审批要统一，但不能伪造**：接口不支持某项能力时明确拒绝，不用「自动替你同意」来假装支持。
- **注意力是最稀缺的资源**：做完不叫你，需要你判断才叫你；回报有固定通道，循环有次数上限。

## 能力一览

| 能力 | 说明 | 入口 |
|---|---|---|
| 会话编排 | 主持节点 + 工作节点，各自独立终端，可并行、可串行、可交接 | `museloop launch` / `museloop session` |
| 多 provider 接入 | 13 个命令行智能体可插拔，统一成同一套会话模型 | `museloop install`、配置档案 |
| 配置档案 | 用 YAML 描述「这个智能体怎么启动」，可装、可校验、可版本化 | `museloop profile` |
| 工作流 | YAML 定义多步流水线，每步可回放、可对比，产出物可查 | `museloop workflow` |
| 定时任务 | 到点自动拉起智能体工作流，可启用可停用 | `museloop schedule` |
| 证据与放行 | 运行产出物、结论、教训分开存，人工终审才推进 | Web「工作流」页 |
| MCP 服务 | 对外暴露派工与终端原语，让别的智能体也能调度你 | `museloop-mcp-server` |
| 运维 MCP | 暴露会话、配置档、决策三类运维原语 | `museloop-ops-mcp-server` |
| Web 控制面 | 13 个页面：智能体、配置档案、会话、定时任务、工作流、插件、工作区、记忆、设置等 | <http://127.0.0.1:8000> |
| 集群工作节点 | 查看并拆除集群中的工作节点，与它们直接对话 | `museloop fleet` / `museloop worker` |
| 记忆与决策 | 记忆的存取关系、启动决策点，全部本地可查 | `museloop memory` / `museloop decisions` |
| 技能管理 | 已安装技能的安装、查看、移除 | `museloop skills` |

## 快速开始

```bash
# 1. 拉代码
git clone https://github.com/musey168/museloop.git
cd museloop

# 2. 装依赖（Python 3.11+，用 uv 管虚拟环境）
uv sync

# 3. 初始化本地状态库（幂等，状态落在 ~/.museloop）
museloop init

# 4. 起服务（后端 + Web 界面，不用 Docker）
scripts/serve-local.sh
```

浏览器打开 <http://127.0.0.1:8000>。日志在 `~/.museloop/logs/serve.log`，进程号在 `~/.museloop/serve.pid`。

也可以直接跑后端（等价于 `scripts/serve-local.sh` 里的服务部分，默认端口 9889）：

```bash
uv run museloop-server --host 127.0.0.1 --port 8000
```

派第一个工：

```bash
# 用 codex 配置档案起一个会话
museloop launch --agents codex --session-name 派工

# 看会话
museloop session list
museloop session status museloop-1a2b3c4d --workers

# 给会话发消息
museloop session send museloop-1a2b3c4d "把后端测试跑完并汇总结果" --timeout 600
```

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
| `museloop memory` | 管理记忆 |
| `museloop decisions` | 管理本地启动决策 |
| `museloop config` / `museloop env` | 查看修改统一配置与环境变量 |
| `museloop info` / `museloop shutdown` / `museloop update` | 看状态、关会话、升级 |
| `museloop mcp-server` | 启动对外 MCP 服务 |
| `museloop --skill` | 打印一份给 AI 智能体看的上手说明 |

## Web 界面

只有 Web 界面，没有桌面端，也没有 TUI（`museloop tui` 会明确告诉你它已被移除）。

| 页面 | 内容 |
|---|---|
| 智能体 | 智能体总览、健康状态、集群状态 |
| 配置档案 | 浏览、安装、编辑智能体配置档案 |
| 会话 | 新建智能体、发消息、看终端输出与产出物 |
| 定时任务 | 定时工作流的启停与运行记录 |
| 工作流 | 工作流规格、运行记录、产出物与计划审批 |
| 插件 | 智能体插件的安装与校验 |
| 工作区 | 并排显示多个终端 |
| 记忆 | 已存储的记忆及其关系 |
| 设置 | 智能体目录、记忆、技能的目录与访问设置 |

移动端另有两块：收件箱（要你处理的事）、新建智能体。
页面走 hash 路由（`#/workflows`、`#/agent/<id>`），刷新、后退都不会丢位置。

## 接入方式

| 方式 | 入口 | 适合 |
|---|---|---|
| Web | <http://127.0.0.1:8000> | 人 |
| 命令行 | `museloop …` | 人和脚本 |
| MCP | `museloop-mcp-server` | 让别的智能体调度你 |
| HTTP API | `/openapi.json`（102 条接口） | 集成与自建面板 |

## 目录结构

```
museloop/
├── src/museloop/            # 后端：API、CLI、MCP、provider、终端后端、状态库
├── src/museloop_workflow/   # 工作流运行时
├── web/                     # Web 控制面（React + Vite + Tailwind）
├── features/                # 171 条功能验收卡
├── docs/                    # 规格、ADR、上游文档、调研
├── docusaurus/              # 文档站
├── scripts/                 # 本机启动、发布、链接与依赖校验
├── design-tokens/           # 设计令牌
├── test/                    # pytest
└── pyproject.toml
```

## 开发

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

## 文档

| 位置 | 内容 |
|---|---|
| [docs/规格-v1.md](docs/规格-v1.md) | 技术栈、目录结构、验收体系、分期路线 |
| [docs/功能规格-P0.md](docs/功能规格-P0.md) | 功能定稿表，唯一功能基准 |
| [docs/规格-接口.md](docs/规格-接口.md) | CLI、HTTP、MCP 接口表 |
| [docs/规格-界面.md](docs/规格-界面.md) | Web 页面清单 |
| [docs/adr/](docs/adr/) | 架构决策记录 |
| [GLOSSARY.md](GLOSSARY.md) | 术语表 |
| [CODEBASE.md](CODEBASE.md) | 代码结构导航 |

## 边界

这个项目**不做**这些事，做了就散了：

- 不做桌面端、TUI、手机 App——只做 Web 界面。
- 不做集群与远程——终端跑在本机。
- 不做第三方插件市场。
- 不做模型选型——用哪个智能体由编程助手自己决定。
- 不自己实现智能体循环——只驱动已经登录的命令行工具。
- 不替人做决定：证据摆出来，放行还是人来。

## 参与开发

- [CONTRIBUTING.md](CONTRIBUTING.md) · [DEVELOPMENT.md](DEVELOPMENT.md) · [CODEBASE.md](CODEBASE.md)
- [SECURITY.md](SECURITY.md) · [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)
- 问题与规格走 GitHub Issues（`musey168/museloop`）

## 许可证

MIT，见 [LICENSE](LICENSE)。
