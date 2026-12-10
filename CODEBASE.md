# museloop 代码库导览

本文给贡献者一张代码地图：运行时有哪些入口、代码落在哪个目录、一次请求怎么流过去。首次安装见 [README.md](README.md)；各专题的硬性契约仍以对应文档为准。

## 运行时入口

museloop 是一个本地客户端—服务端应用，对外有这些入口：

- `museloop`：Click 命令行，代码在 `src/museloop/cli/`。
- `museloop-server`：FastAPI 服务，代码在 `src/museloop/api/main.py`。
- `museloop-mcp-server`：面向会话内部智能体的 MCP 服务，代码在 `src/museloop/mcp_server/`。
- `museloop-ops-mcp-server`：面向外部调度的运维 MCP 服务，代码在 `src/museloop/ops_mcp_server/`。
- Web 界面：源码在 `web/`，构建产物随包分发，正常安装不需要前端工具链。

控制台脚本与插件入口都在 `pyproject.toml` 里声明。该用哪个入口，见 [docs/规格-接口.md](docs/规格-接口.md)。

## 目录职责

| 路径 | 负责什么 |
|---|---|
| `src/museloop/api/` | FastAPI 的 HTTP、SSE 与终端 WebSocket 接口 |
| `src/museloop/cli/` | `museloop` 子命令与命令行参数校验 |
| `src/museloop/mcp_server/` | 会话内的编排 MCP 工具 |
| `src/museloop/ops_mcp_server/` | 对外的运维 MCP 工具 |
| `src/museloop/services/` | 会话、终端、收件箱、工作流、配置、事件与插件服务 |
| `src/museloop/decisions/` | 启动决策：规则点、策略、设置、决策器、记录与遥测 |
| `src/museloop/backends/` | 终端后端抽象与 herdr 后端实现 |
| `src/museloop/clients/` | 服务与后端使用的 SQLite 等底层客户端 |
| `src/museloop/providers/` | 编程助手命令行适配器 |
| `src/museloop/models/` | Pydantic 领域模型与接口模型 |
| `src/museloop/schemas/` | 随包分发的 schema，含智能体配置档校验 |
| `src/museloop/utils/` | 配置档、技能、路径、工具与终端相关的辅助函数 |
| `src/museloop/agent_store/` | 内置智能体配置档 |
| `src/museloop/skills/` | 随 Python 包分发的技能 |
| `src/museloop/plugins/` | 事件插件接口、事件定义、发现机制与内置插件 |
| `src/museloop/agent_plugins/` | Agent Plugins 1.0.0 支持：清单校验、路径约束、来源解析、安装存储与 MCP 映射 |
| `src/museloop/security/` | 鉴权与授权辅助 |
| `src/museloop/telemetry/` | OpenTelemetry 的 span、指标与语义约定 |
| `src/museloop/templates/` | 智能体脚手架模板与 schema |
| `src/museloop_workflow/` | 独立的工作流编写与运行时包 |
| `web/` | React 界面源码与构建配置 |
| `test/` | 单元、接口、命令行、文档与集成测试 |

## 请求与服务流

命令行、Web 界面和两个 MCP 服务都只是把用户或智能体的动作翻译成请求，交给 `api/main.py` 处理。路由层只做传输层校验，有状态的工作下沉到 `services/` 下的模块。

创建会话和终端的典型路径：

```text
命令行、Web 界面或 MCP 客户端
  -> FastAPI 路由
  -> 会话 / 终端服务
  -> 终端后端
  -> 编程助手适配器
  -> 编程助手命令行进程
```

终端生命周期与 PTY 交互归终端后端；启动命令、初始化、状态识别、输入处理与退出行为归编程助手适配器。新增后端或新增助手时，这两层职责不要混。

## 编程助手与终端后端

`providers/` 下的适配器把各家编程助手收敛到 `providers/base.py` 的同一套接口，`providers/manager.py` 负责创建与跟踪实例，对外可选值定义在 `models/provider.py`。mock 适配器只是测试用的免凭据实现，不是推荐给用户的助手。

终端机制由 `backends/base.py` 抽象，用 `backends/factory.py` 与 `backends/registry.py` 选择具体实现。本项目的终端后端只有 herdr-core，不自建 PTY。适配器不要假设具体后端，需要什么就调基类给出的操作。

## 持久化与事件流

`clients/database.py` 负责会话、终端、收件箱消息等状态的 SQLite 访问，路径与默认值集中在 `constants.py`，统一配置由 `services/config_service.py` 与 `services/settings_service.py` 解析。

终端输出与状态变化经过 `fifo_reader.py`、`status_monitor.py`、`event_bus.py`、`sse_bus.py`、`inbox_service.py` 等服务流转。收件箱投递把即时投递、事件驱动与对账兜底结合起来，细节见 [docs/upstream/](docs/upstream/)。

工作流规格与运行由工作流服务和独立的 `src/museloop_workflow/` 包处理，定时任务由 `services/flow_service.py` 处理。

## 插件、安全与遥测

`plugins/base.py` 与 `plugins/events.py` 定义扩展契约，`plugins/registry.py` 从 `museloop.plugins` 入口组发现插件，内置实现在 `plugins/builtin/`。改 hook 行为前先读 [docs/规格-v1.md](docs/规格-v1.md)。

鉴权与授权辅助在 `security/`，网络白名单与服务默认值由配置和常量约束，对外部署注意事项写在 [SECURITY.md](SECURITY.md)。

遥测是可选能力，隔离在 `telemetry/` 下：不装 OpenTelemetry 相关依赖时基础功能照常可用。

## 前端与构建

`web/` 是浏览器界面的源码、测试与 Vite 构建，构建产物打进 `museloop-server` 的分发包。开发方式见 [web/README.md](web/README.md)。

打包、控制台脚本、可选依赖、包内文件与插件入口都由 `pyproject.toml` 决定。

## 文档维护约定

各专题文档是自己主题的唯一权威，其它地方只写摘要并链接过去，不要重复同一份契约：

- 首次运行与顶层导航写在 `README.md`。
- 架构、目录职责与服务流写在 `CODEBASE.md`。
- 命令行与接口清单写在 `docs/规格-接口.md`。
- 数据表清单写在 `docs/规格-数据表.md`。

改动公开命令、编程助手、配置档字段或接口族时，同一笔改动里要同步更新对应权威文档和相关链接。技术结论要对着命令行帮助、schema、源码或包元数据核过再写；本地路径与锚点在合并前要验证。

仓库搭建与必跑的测试命令见 [DEVELOPMENT.md](DEVELOPMENT.md)。
