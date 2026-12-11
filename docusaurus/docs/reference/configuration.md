---
sidebar_position: 2
---

# 配置

museloop 把用户配置存在单个 JSON 文件里，并有一条统一的优先级链：

```
命令行参数  >  MUSELOOP_* 环境变量  >  settings.json  >  内置默认值
```

## 文件位置

```
~/.museloop/settings.json
```

用命令打印该路径：

```bash
museloop config path
```

## 完整配置结构

每个顶层键都是可选的。不需要覆盖的小节可以整段省略，`ConfigService` 会补上内置默认值。

```json
{
  "agents": {
    "dirs": {
      "kiro_cli": "~/.kiro/agents",
      "claude_code": "~/.aws/museloop/agent-store",
      "codex": "~/.aws/museloop/agent-store",
      "museloop_installed": "~/.aws/museloop/agent-context"
    },
    "extra_dirs": [],
    "disabled_dirs": [],
    "roles": {}
  },
  "skills": {
    "extra_dirs": []
  },
  "server": {
    "mcp_request_timeout": 30,
    "event_bus_max_queue_size": 1024,
    "provider_init_timeout": 60,
    "startup_prompt_handler_timeout": 20
  },
  "memory": {
    "enabled": true,
    "compile_mode": "llm",
    "flush_threshold": 0.85,
    "compile_timeout_s": 120.0,
    "lint_enabled": true
  },
  "terminal": {
    "backend": "herdr-app",
    "herdr_app_session": "museloop"
  },
  "apps": {
    "enabled": false,
    "static_dir": null
  },
  "network": {
    "allowed_hosts": [],
    "cors_origins": [],
    "ws_allowed_clients": []
  },
  "auth": {
    "jwks_uri": "",
    "audience": "",
    "issuer": ""
  },
  "logging": {
    "level": "INFO"
  }
}
```

## 配置项参考

### `agents`

控制 museloop 在哪些地方发现智能体 profile。

| 键 | 类型 | 说明 |
|-----|------|-------------|
| `dirs` | object | 按 provider 分键的智能体 profile 目录路径 |
| `extra_dirs` | array | 额外扫描 profile 的目录 |
| `disabled_dirs` | array | 被关掉的已配置目录（profile 只是隐藏，不会被删除） |
| `roles` | object | 自定义的角色到 allowedTools 映射。名字与内置角色（`supervisor`/`reviewer`/`developer`/`workflow_scout`）相同时会替换该内置角色，museloop 会记一条警告日志点名该角色 |

### `skills`

| 键 | 类型 | 说明 |
|-----|------|-------------|
| `extra_dirs` | array | 额外扫描 skill 的目录 |

### `server`

museloop 运行时的超时与缓冲区大小。只有确实遇到超时或队列溢出时才需要覆盖。

| 键 | 默认值 | 说明 |
|-----|---------|-------------|
| `mcp_request_timeout` | `30` | MCP server 与 museloop API 之间 HTTP 调用的秒数 |
| `event_bus_max_queue_size` | `1024` | 事件总线里每个订阅者最多缓冲的事件数 |
| `provider_init_timeout` | `60` | 等待 CLI 智能体进入 IDLE 的秒数（同时限制启动提示的处理时间） |
| `startup_prompt_handler_timeout` | `20` | 启动提示之间的空闲间隔（秒），超过后 handler 退出（Claude Code、Kimi CLI、Antigravity CLI 使用） |

### `memory`

| 键 | 默认值 | 说明 |
|-----|---------|-------------|
| `enabled` | `true` | 记忆子系统的总开关 |
| `compile_mode` | `"llm"` | `"llm"`（wiki 编译器）或 `"append"`（跳过 LLM 编译） |
| `flush_threshold` | `0.85` | 触发记忆 flush 的上下文占用比例 |
| `compile_timeout_s` | `120.0` | wiki 编译的墙钟超时 |
| `lint_enabled` | `true` | 开启记忆 wiki 的 lint。失败即关闭：环境变量或 `settings.json` 任一处显式写 `false` 就关闭，不受通常的优先级影响 |

### `terminal`

museloop 的终端后端只有 herdr-core 一个。

| 键 | 默认值 | 说明 |
|-----|---------|-------------|
| `backend` | `"herdr-app"` | 终端后端。museloop 只用 herdr-core |
| `herdr_app_session` | `"museloop"` | museloop 专用的 herdr-core 会话名。不能是 `default` —— 那是应用给你自己终端开的那一个 |

### `apps`

| 键 | 默认值 | 说明 |
|-----|---------|-------------|
| `enabled` | `false` | 开启 MCP Apps 界面（dashboard/agent/event-stream 视图） |
| `static_dir` | `null` | 覆盖构建产物 `apps_static/` 目录 |

### `network`（仅环境变量）

这些键在配置结构里存在，但运行时只有对应的 `MUSELOOP_*` 环境变量生效。

| 键 | 环境变量 | 说明 |
|-----|---------|-------------|
| `allowed_hosts` | `MUSELOOP_ALLOWED_HOSTS` | TrustedHostMiddleware 的 Host 头白名单 |
| `cors_origins` | `MUSELOOP_CORS_ORIGINS` | CORS 允许的浏览器来源 |
| `ws_allowed_clients` | `MUSELOOP_WS_ALLOWED_CLIENTS` | 允许接入 PTY WebSocket 的客户端 IP |

### `auth`（仅环境变量）

默认关闭。配好 IdP 时启用 &mdash; 也就是设置了 `AUTH0_DOMAIN` 或 `MUSELOOP_AUTH_JWKS_URI`（OAuth 2.1，RS256 JWT 按 IdP 的 JWKS 校验）&mdash; **或者**单独设置 `MUSELOOP_AUTH_LOCAL_TOKEN` 时启用（所有调用方都必须出示的共享密钥 bearer）。三个都没设时，API 信任任何能连上它端口的调用方；在共用工作站上，这就包括本机的其他用户和智能体。见[环境变量](environment-variables.md#网络与-auth仅环境变量-network-and-auth-env-var-only-)。

| 键 | 环境变量 | 说明 |
|-----|---------|-------------|
| `jwks_uri` | `MUSELOOP_AUTH_JWKS_URI` | 通用 IdP 的 JWKS 端点 |
| `audience` | `MUSELOOP_AUTH_AUDIENCE` | 期望的 token audience（IdP 模式） |
| `issuer` | `MUSELOOP_AUTH_ISSUER` | RFC 9728 PRM 端点使用的 issuer（IdP 模式） |
| &mdash; | `MUSELOOP_AUTH_LOCAL_TOKEN` | 单独设置时：激活 auth 的共享密钥 bearer。与 IdP 同时设置时：museloop 自己的客户端在内部调用中携带的机器 JWT |

### `logging`

| 键 | 默认值 | 说明 |
|-----|---------|-------------|
| `level` | `"INFO"` | museloop 服务日志文件的日志级别 |

## `museloop config` 命令行

```bash
# 取某个点分键解析后的值
museloop config get terminal.backend

# 设置一个值（写入 settings.json）
museloop config set terminal.backend herdr-app

# 列出所有已知键及其解析后的值
museloop config list

# 打印 settings.json 的绝对路径
museloop config path
```

## 优先级链

任何一个配置值，museloop 都按以下顺序解析：

1. **命令行参数** -- 例如 `museloop-server --terminal herdr-app`
2. **环境变量** -- 例如 `MUSELOOP_TERMINAL_BACKEND=herdr-app`
3. **settings.json** -- 文件里的值
4. **内置默认值** -- 源码里硬编码的值

## API 端点

| 方法 | 端点 | 说明 |
|--------|----------|-------------|
| `GET` | `/settings/agent-dirs` | 获取当前的智能体目录 |
| `POST` | `/settings/agent-dirs` | 更新智能体目录 |
| `GET` | `/settings/skill-dirs` | 获取 skill 存储路径与额外目录 |
| `POST` | `/settings/skill-dirs` | 设置额外的 skill 目录 |
| `GET` | `/settings/memory` | 记忆子系统状态 |
