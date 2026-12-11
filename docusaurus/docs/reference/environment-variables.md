---
sidebar_position: 3
---

# 环境变量

museloop 把 `MUSELOOP_*` 环境变量作为配置优先级链中的一层：命令行参数 > 环境变量 > settings.json > 默认值。

## 经 ConfigService 生效

这些变量与 `settings.json` 的键一一对应。设环境变量或设文件里的键，运行时效果相同。

| 环境变量 | 配置路径 | 类型 | 默认值 |
|---------|-------------|------|---------|
| `MUSELOOP_TERMINAL_BACKEND` | `terminal.backend` | str | `"tmux"` |
| `MUSELOOP_HERDR_SESSION` | `terminal.herdr_session` | str | `"museloop"` |
| `MUSELOOP_MCP_APPS_ENABLED` | `apps.enabled` | bool | `false` |
| `MUSELOOP_MCP_APPS_STATIC_DIR` | `apps.static_dir` | str | `null` |
| `MUSELOOP_LOG_LEVEL` | `logging.level` | str | `"INFO"` |
| `MUSELOOP_MEMORY_ENABLED` | `memory.enabled` | bool | `true` |
| `MUSELOOP_MEMORY_COMPILE_MODE` | `memory.compile_mode` | str | `"llm"` |
| `MUSELOOP_MEMORY_FLUSH_THRESHOLD` | `memory.flush_threshold` | float | `0.85` |
| `MUSELOOP_MEMORY_LINT_ENABLED` | `memory.lint_enabled` | bool | `true` |
| `MUSELOOP_MCP_REQUEST_TIMEOUT` | `server.mcp_request_timeout` | int | `30` |
| `MUSELOOP_EVENT_BUS_MAX_QUEUE_SIZE` | `server.event_bus_max_queue_size` | int | `1024` |
| `MUSELOOP_PROVIDER_INIT_TIMEOUT` | `server.provider_init_timeout` | int | `60` |
| `MUSELOOP_STARTUP_PROMPT_HANDLER_TIMEOUT` | `server.startup_prompt_handler_timeout` | int | `20` |

## 网络与 auth（仅环境变量）{#network-and-auth-env-var-only}

它们在配置结构里有对应键，但运行时只有环境变量真正生效。

| 环境变量 | 用途 | 备注 |
|---------|---------|-------|
| `MUSELOOP_ALLOWED_HOSTS` | 扩充 TrustedHostMiddleware 的 Host 头白名单 | 逗号分隔；是在回环默认值上扩充（不是替换） |
| `MUSELOOP_CORS_ORIGINS` | 扩充 CORS 允许的浏览器来源 | 逗号分隔 |
| `MUSELOOP_WS_ALLOWED_CLIENTS` | 扩充允许接入 PTY WebSocket 的客户端 IP | 逗号分隔；敏感安全项 |
| `MUSELOOP_FORWARDED_ALLOW_IPS` | 解析 X-Forwarded-For 时信任的代理 IP | 逗号分隔 |
| `MUSELOOP_AUTH_JWKS_URI` | IdP 的 JWKS 端点（设置后激活 auth） | 此时 bearer token 就是按该 JWKS 校验的 RS256 JWT |
| `MUSELOOP_AUTH_AUDIENCE` | 期望的 token audience | 仅 IdP 模式 |
| `MUSELOOP_AUTH_ISSUER` | RFC 9728 PRM 端点使用的 issuer | 仅 IdP 模式 |
| `MUSELOOP_AUTH_LOCAL_TOKEN` | 共享密钥 bearer token。**单独**设置（不配 IdP）时激活 auth：所有受 scope 限制的路由、PTY WebSocket 握手和 AG-UI 流都必须以 bearer 出示该值（比较前会去掉首尾空白；空值等于不启用 auth），其余一律拒绝：HTTP 401，WebSocket 上则以关闭码 4401 断开。在任何模式下都保持开放的路由，见配置指南的 “Default posture” 一节。与 IdP **同时**设置时，它反而是 museloop 自己的客户端在内部调用中携带的机器 JWT。 | 敏感安全项。用 `openssl rand -hex 32` 生成。三个 auth 变量都没设时，API 信任任何能连上它端口的调用方（默认只监听回环，也就是本机上的每个进程和用户）。 |

## 远程 fleet（仅环境变量）

这两个变量由 `utils/fleet.py` 直接读取，配置结构里没有对应键，`settings.json` 里也没有，且没有默认值。它们是 [`museloop fleet` 与 `museloop worker`](cli-commands.md#museloop-fleet) 的全部配置：两个都没设时，每个子命令都以 `No fleet configured.` 退出，而不会回退到本机的 `museloop-server`。

| 环境变量 | 用途 | 备注 |
|---------|---------|-------|
| `MUSELOOP_ELASTIC_BROKER_URL` | fleet 的 worker broker 基础 URL | 例如端口转发后是 `http://127.0.0.1:9890` |
| `MUSELOOP_ELASTIC_BROKER_TOKEN` | 作为 `X-museloop-Broker-Token` 发送的共享密钥 | 敏感安全项：它授权释放 worker 并向其智能体发送输入，请把它当作写权限凭证对待 |

museloop 集群里的 supervisor pod 已经设好这两个变量，所以在 pod 内跑 `museloop fleet status` 不需要任何配置。

## 服务端与运行时

| 环境变量 | 用途 | 默认值 |
|---------|---------|---------|
| `MUSELOOP_API_HOST` | museloop-server 的绑定地址 | `127.0.0.1` |
| `MUSELOOP_API_PORT` | museloop-server 的端口 | `9889` |
| `MUSELOOP_INSTANCE_LABEL` | 这台服务的短名，显示在 Web 界面标题旁和浏览器标签页里，`GET /health` 会以 `instance_label` 字段返回。用它区分同时打开的两个界面，比如本地服务和集群 supervisor。`/health` 不需要 token，所以不要往里放任何私密信息 | *(无)* |
| `MUSELOOP_PYTE_STATUS` | 开启 pyte 渲染的状态检测 | `true` |
| `MUSELOOP_EAGER_INBOX_DELIVERY` | 对支持的 provider，在 PROCESSING 期间就投递收件箱消息 | `false` |
| `MUSELOOP_INBOX_SUBMIT_CONFIRMATION` | 每次投递收件箱消息后，等接收方开始处理，并补救被吞掉的 Enter（issue #78）。投递丢失时，每次补救最多给该终端加 8 秒。设为 `false` 可恢复粘贴即忘的投递方式 | `true` |
| `MUSELOOP_DELEGATION_PICKUP_TIMEOUT_SECONDS` | 消息投递给某个 worker 后，如果它一直空转、看不出有开工迹象，多久之后把它最后一次响应转发给等待中的调用方，并附上消息可能没被取走的警告 | `300` |
| `MUSELOOP_ENABLE_WORKING_DIRECTORY` | 在编排工具上开启 `working_directory` 参数 | `false` |
| `MUSELOOP_ENABLE_SENDER_ID_INJECTION` | 自动把 supervisor 终端 ID 追加到 assign 消息里 | `true` |

## 每个终端（自动设置）

这些变量由 museloop 写进每个终端的环境，用于路由与识别。不要手动设置。

| 环境变量 | 用途 |
|---------|---------|
| `MUSELOOP_TERMINAL_ID` | 本终端的唯一 8 位十六进制 ID（由 tmux 会话环境设置） |
| `MUSELOOP_SESSION_NAME` | 所属 museloop 会话的名字（仅 herdr 后端；默认的 tmux 后端只设置 `MUSELOOP_TERMINAL_ID`） |
| `MUSELOOP_WORKFLOW_RUN_ID` | 工作流运行标识（执行工作流时） |
| `MUSELOOP_WORKFLOW_STEP_ID` | 当前工作流步骤标识 |
| `MUSELOOP_WORKFLOW_GENERATION` | 运行代数，恢复时递增 |

## provider 专用

| 环境变量 | 用途 |
|---------|---------|
| `MUSELOOP_AGENTS_DIR` | 覆盖 Kiro CLI 智能体目录（默认：`~/.kiro/agents`） |
| `MUSELOOP_GRAPH_EXPORT_ROOT` | 覆盖图导出的限制根目录 |
| `MUSELOOP_PROFILE_ALLOWED_HOSTS` | 允许从 URL 安装 profile 的白名单（逗号分隔） |

## 托管环境文件

museloop 还支持一个托管的 `.env` 文件，位于 `~/.aws/museloop/.env`。这里的值在智能体 profile 加载或安装时被替换进去 &mdash; 它们**不会**注入到智能体的终端环境里。要把真实环境变量传给会话，用 `museloop launch --env KEY=VALUE`。文件由以下命令管理：

```bash
# 设置一个变量
museloop env set MY_API_KEY sk-abc123

# 列出变量
museloop env list

# 删除一个变量
museloop env unset MY_API_KEY
```

`.env` 文件里的变量可以在智能体 profile 中用 `${VAR}` 语法引用。流程提示词走另一套机制：`[[key]]` 占位符由流程脚本 JSON `output` 对象里的值填充。
