# museloop 视图护栏

museloop 对 `ui://museloop/*` 视图强制的全部专属不变量。这些要求超出了 MCP Apps 基础规范
—— museloop 的视图是手写的单文件 React bundle，约束比 `create-mcp-app` 脚手架模板更严。

## 1. 默认关闭（`MUSELOOP_MCP_APPS_ENABLED`）

整个 MCP Apps 入口由一个环境变量把门：

```bash
export MUSELOOP_MCP_APPS_ENABLED=true
```

未设置或为 `false` 时，不注册任何资源，不挂载任何 app 工具，服务端的行为和
不启用 MCP Apps 特性时完全一致。这是**端到端**的门禁 —— 同时作用于
`ext_apps/apps.py` 里的资源注册和 `mcp_server/app_tools.py` 里的工具注册。

**为什么：** 默认关闭意味着 MCP Apps 不会影响没有主动开启的用户。它简化了测试
（基线行为不变），也保证这个特性默认不增加攻击面。

## 2. 无 JIT 的 bundle

museloop 的 bundle 里不能有任何 JIT（即时编译）构造：

- 不能有 `eval()`
- 不能有 `new Function()`
- 不能有 `Function.prototype.constructor` 这类花招
- 不能有运行时编译出来的模板代码

**为什么：** MCP App 宿主的内容安全策略（CSP）把 `script-src` 设为 `'self' 'unsafe-inline'`，
并且**不含** `'unsafe-eval'`。任何 JIT 构造都会触发运行时的 CSP 违规，视图会静默失败。

**要避开的东西：**
- 使用 `eval` 的 CSS-in-JS 库（例如较老版本的 styled-components）
- 编译成 `new Function` 的模板引擎
- 某些打包器里会退化成 `eval` 的动态 import 表达式

**CI 门禁：**
```bash
cd museloop_mcp_apps
npm run scan:jit
```

它会跑 `scripts/scan-jit.mjs`，扫描 `apps_static/` 下所有构建产物的 JIT 特征。
只要有命中，构建就失败。

## 3. 仅 HTTP 边界

`mcp_server/*` 里的所有代码触达 Backplane 状态时，**只能**通过 HTTP 调用
`API_BASE_URL`（默认 `http://127.0.0.1:9889`）上的 FastAPI 服务。禁止直接 import
`clients.tmux`、`clients.database` 或任何其他持有状态的模块。

**为什么：** HTTP 边界就是治理层 —— 它负责执行鉴权范围、校验载荷、发出插件事件，
并提供唯一的审计面。绕过它意味着变更操作逃出了治理。

**CI 门禁：**
```bash
uv run pytest test/test_http_only_boundary.py -v
```

这是一个基于 AST 的护栏，静态分析 `mcp_server/` 和 `ext_apps/` 里的 import，
确保没有直接的状态访问。

## 4. bundle 体积预算

每个单文件 HTML 产物都有 gzip 后的体积上限。这个预算防止新依赖或过度内联把 bundle 撑大。

**CI 门禁：**
```bash
cd museloop_mcp_apps
npm run check:size
```

它会跑 `scripts/check-bundle-size.mjs`，把 `apps_static/` 下每个产物 gzip 一遍，
再和 `package.json` 或配置文件里定义的预算对比。

**控制体积的小办法：**
- 通过 `src/shared/` 共享代码（按入口分别做 tree-shaking）
- 别引入大体积的工具库；按需 import
- 加新依赖之前先看它对体积的影响

## 5. 覆盖率棘轮

测试覆盖率（行覆盖率）相对仓库根目录 `.coverage-baseline.json` 里记录的基线，
只允许升不允许降。

**CI 门禁：**
```bash
cd museloop_mcp_apps
npm run coverage:ratchet
```

它会跑 `scripts/coverage-ratchet.mjs`：
1. 从 `.coverage-baseline.json` 读取下限
2. 和 `coverage/coverage-summary.json`（Vitest 用 V8 provider 产出）对比
3. 实测覆盖率低于下限时失败

**如果你的改动拉低了覆盖率：** 合并前给新代码补测试。如果是工具链升级导致测量口径变了，
重新打基线并写明理由。

## 在本地跑完所有门禁

合并前的完整检查顺序：

```bash
cd museloop_mcp_apps

# Build all views
npm run build:all

# Gate 1: JIT-free
npm run scan:jit

# Gate 2: Bundle size
npm run check:size

# Gate 3: Tests + coverage
npm test -- --coverage

# Gate 4: Coverage ratchet
npm run coverage:ratchet

# Gate 5: HTTP-only boundary (from repo root)
cd ..
uv run pytest test/test_http_only_boundary.py -v

# Gate 6: Type check
cd museloop_mcp_apps
npm run typecheck
```

这六项全过之后，CI 才会合并改动 `museloop_mcp_apps/` 或 `ext_apps/` 的 PR。

## 汇总表

| 门禁 | 命令 | 检查什么 |
|------|---------|------------|
| 默认关闭 | （设计不变量） | 只有设置了环境变量特性才生效 |
| 无 JIT | `npm run scan:jit` | 构建产物里没有 eval/new Function |
| 仅 HTTP | `pytest test/test_http_only_boundary.py` | mcp_server/ 里没有直接读状态的 import |
| bundle 体积 | `npm run check:size` | gzip 后体积在预算内 |
| 覆盖率 | `npm run coverage:ratchet` | 行覆盖率 ≥ 基线下限 |
| 类型检查 | `npm run typecheck` | TypeScript 编译无错 |
