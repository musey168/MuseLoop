# 新增一个 `ui://museloop/<name>` 视图

用新视图资源扩展 museloop MCP Apps 入口的分步流程。

## 前置条件

- 环境里设了 `MUSELOOP_MCP_APPS_ENABLED=true`
- 有该视图构建好的单文件 HTML 产物。本仓库只提供预构建的产物，不带前端源码树和打包器
  配置，所以产物来自仓库外部。

## 目录结构

一个叫 `my-view` 的新视图需要两样东西：

```
src/museloop/ext_apps/
└── apps.py                          # Register the ui://museloop/my-view resource

apps_static/
└── my-view.html                     # Built single-file artifact (inlined CSS/JS)
```

## 分步流程

### 1. 在 `ext_apps/apps.py` 里注册资源 URI

给新 URI 加一个常量，并把它映射到产物文件名：

```python
MY_VIEW_RESOURCE_URI = "ui://museloop/my-view"

# Add to _RESOURCE_FILES dict:
_RESOURCE_FILES = {
    DASHBOARD_RESOURCE_URI: "dashboard.html",
    AGENT_RESOURCE_URI: "agent.html",
    EVENT_STREAM_RESOURCE_URI: "event-stream.html",
    MY_VIEW_RESOURCE_URI: "my-view.html",       # ← new
}

# Add to PREFERRED_FRAMES dict:
PREFERRED_FRAMES = {
    ...
    MY_VIEW_RESOURCE_URI: {"width": 800, "height": 600},  # ← new
}
```

### 2. 产出单文件产物

视图必须以**一个** HTML 文件的形式交付，CSS 和 JS 全部内联：宿主把它加载进沙箱化的
iframe，外层套着严格的 CSP，所以别的东西一概取不到，`eval`/`new Function` 也被禁止。
任何能把一切内联的打包器都行；产物只有一个要求：有一个 `#root` 挂载点，
以及一次 bridge 调用，比如 `callTool("render_my_view", {})` 用来取数据。

### 3. 用 `ui_meta(...)` 标记渲染工具

在 `mcp_server/app_tools.py` 里，注册渲染这个视图数据的工具时，把资源 URI 传进去：

```python
ok &= _register(
    render_my_view, "render_my_view", ["model", "app"], MY_VIEW_RESOURCE_URI, None
)
```

`ui_meta(...)` 调用会自动加上 `_meta.ui.resourceUri`、`preferredFrameSize`、
`prefersBorder`、`csp` 和 `domain`。

### 4. 验证

```bash
# The artifact resolves and the view renders
uv run museloop-mcp-server &
curl -s "ui://museloop/my-view" >/dev/null   # or the host's resource read
```

发布前用 grep 检查产物里有没有 `eval(` 和 `new Function` —— 宿主 CSP 两个都拦，
用了任何一个的 bundle 会渲染成空白。

### 5. 测仅 HTTP 边界

跑 AST 护栏，确认新代码没有 import `clients.*`：

```bash
uv run pytest test/test_http_only_boundary.py -v
```

## 护栏检查清单

合并新视图之前，逐项确认：

- [ ] **默认关闭**：只有 `MUSELOOP_MCP_APPS_ENABLED=true` 时视图才注册
- [ ] **无 JIT**：bundle 里没有 `eval` 或 `new Function`（`npm run scan:jit`）
- [ ] **仅 HTTP 边界**：`mcp_server/*` 只通过 HTTP 触达状态（`test_http_only_boundary.py`）
- [ ] **bundle 体积预算**：gzip 后体积在限制内（`npm run check:size`）
- [ ] **覆盖率棘轮**：测试覆盖率没有下降（`npm run coverage:ratchet`）
- [ ] **单文件输出**：`vite-plugin-singlefile` 产出一个 HTML 产物
- [ ] **CSP 安全**：结构化的 `_meta.ui.csp` 只声明回环地址的 `connectDomains`

## 常见问题

- **视图中没有出现在宿主里**：确认资源已在 `_RESOURCE_FILES` 中注册，且构建好的产物存在于
  `apps_static/`。
- **运行时 CSP 违规**：检查有没有用外部域名；`connectDomains` 里只允许
  `http://127.0.0.1:9889` 和 `http://localhost:9889`。
- **构建因 JIT 特征失败**：找那些内部用了 `eval` 的第三方库；换成无 JIT 的替代品。
