# museloop Web 界面

museloop 的单页控制台：会话、智能体、流程和设置都在浏览器里操作。

## 依赖安全

用 npm 10+ 和 `npm ci`，并开启安装脚本。所有 `braces` 的使用方都通过私有的本地
`braces-compat` 适配层解析到已发布的加固分支 `@dieub/braces-depth-guard@3.0.3-pn.3`，
该适配层只做转发，不改依赖本身。未改动的分支 tarball 已[随仓库内置](../vendor/README.md)，
所以冷安装不依赖它还在 npm 上。保留 `.npmrc` 里的 `install-links=false` 设置，
安装项目时带上 `braces-compat/` 和 `../vendor/`。它那个遇错即停的 `postinstall` 会打上
[`../patches/@dieub+braces-depth-guard+3.0.3-pn.3.patch`](../patches/@dieub+braces-depth-guard+3.0.3-pn.3.patch)，
与文档站和 MCP Apps 工具链共用同一份补丁，用来额外限制无环 AST 祖先遍历的深度。
`npm run test:dependencies` 检查已安装的实现及其使用方；`npm run build` 会自动跑这些检查。

这是用一份审过的第三方实现替换掉了有问题的那份；它不是官方发布的修复版，也不是扫描器豁免。
完整图谱的 CI 覆盖、严格的 HIGH/CRITICAL 门禁，以及单独的缓解状态，见
[依赖安全](../SECURITY.md#full-dependency-gate)。

lockfile 里还包含 `source-map-js` 1.2.2；见
[上游安全公告](../SECURITY.md#additional-upstream-security-releases)。

## 架构

```
┌─────────────────────────────────────────────────────┐
│  Browser (localhost:5173 dev / localhost:9889 prod)  │
│                                                      │
│  ┌──────────┐  ┌──────────┐  ┌───────┐  ┌────────┐ │
│  │   Home   │  │  Agents  │  │ Flows │  │Settings│ │
│  └────┬─────┘  └────┬─────┘  └───┬───┘  └───┬────┘ │
│       └──────────────┴────────────┴──────────┘      │
│                       │                              │
│              ┌────────┴────────┐                     │
│              │   Zustand Store │                     │
│              └────────┬────────┘                     │
│                       │                              │
│              ┌────────┴────────┐                     │
│              │    api.ts       │                     │
│              │  (REST + WS)   │                     │
│              └────────┬────────┘                     │
└───────────────────────┼─────────────────────────────┘
                        │  HTTP / WebSocket
┌───────────────────────┼─────────────────────────────┐
│              museloop-server (:9889)                       │
│  REST API: /sessions, /terminals, /agents, /flows    │
│  WebSocket: /terminals/{id}/ws (live PTY)            │
│  Settings: /settings/agent-dirs                      │
└──────────────────────────────────────────────────────┘
```

### 技术栈

| 层 | 技术 |
|-------|------|
| UI 框架 | React 19 |
| 状态管理 | Zustand |
| 样式 | Tailwind CSS |
| 终端模拟器 | xterm.js |
| 图标 | Lucide React |
| 构建工具 | Vite |
| 测试 | Vitest + React Testing Library |
| 语言 | TypeScript |

### 数据流

1. **`api.ts`** —— HTTP 客户端，封装 `museloop-server` 的全部 REST 接口（会话、终端、智能体、流程、设置）。负责超时和错误响应。
2. **`store.ts`** —— Zustand store，存放应用状态（会话、当前会话、终端状态、snackbar 提示）。组件按状态切片订阅，只有数据变了才重渲染。
3. **组件** —— React 组件消费 store 并调用 `api.ts` 的函数。组件里不直接调 `fetch()`。

### 开发模式与生产模式

| 模式 | 前端 | 后端 | 地址 |
|------|------|------|-----|
| **开发** | `npm run dev`（Vite 开发服务器，带热更新） | `museloop-server` | `http://localhost:5173` |
| **生产** | `npm run build`（静态文件输出到 `src/museloop/web_ui/`） | `museloop-server` 从安装的包里直接提供打包好的界面 | `http://localhost:9889` |

开发模式下，Vite 把 API 请求（`/sessions`、`/terminals`、`/agents`、`/flows`、`/settings`、`/health`）代理到 9889 端口上的 `museloop-server`（配置在 `vite.config.ts`）。

### 在路径前缀下提供服务

默认界面的访问路径就是源站根路径。如果要挂在子路径下——比如反向代理把多个应用复用
到同一个主机名上——就用 Vite 的 `--base` 构建：

```bash
npm run build -- --base=/museloop/
```

代理需要在转发前把前缀去掉，这样 `museloop-server` 不用改配置，路由也不变。前缀要用
绝对路径并带结尾斜杠；相对的 base（比如 `./`）不行，因为应用要在运行时拼出绝对的 API 地址。

只加 `--base` 还不够：它只改写 `index.html` 和产物包里写死的资源引用，改不了应用在运行时
拼出来的地址。这些地址在 `api.ts` 里有三条通道——REST 的 `fetchJSON`、xterm 的 WebSocket
`terminalSocketUrl`、工作流事件流的 `eventStreamUrl`——它们都读同一个 `BASE`，而 `BASE`
来自 `import.meta.env.BASE_URL`。默认构建下 `BASE` 为空，这些地址不变。

## 页面与组件

### 首页（`DashboardHome.tsx`）

主面板，显示所有活跃会话及其终端。支持创建会话（选 provider 和智能体配置档）、删除会话，
以及轮询获取的实时终端状态。点击终端会打开终端视图。

### 配置档（`ProfilesPanel.tsx`）

通过配置档管理接口浏览智能体配置档的主从视图。挂载时拉一次目录（不轮询），搜索按 300ms
防抖、由服务端排序后按服务端顺序渲染。详情栏展示来源、provider、模型、角色、标签、能力，
以及 `duplicated_in` 遮蔽警告。本地 store 里的配置档支持编辑（原始文本，走 `/source`，
占位符不解析）、克隆和删除（需键入确认）；只读来源提供"克隆后自定义"。创建走
`ProfileCreateModal`；每次写入都先校验，错误项会拦住，警告项放行。

### 智能体（`AgentPanel.tsx`）

列出所有已配置目录（内置、本地 store、各 provider 专属、自定义）里发现的智能体配置档。
显示配置档名称、描述和来源标签。支持直接选 provider 和工作目录启动智能体。

### 流程（`FlowsPanel.tsx`）

管理基于 cron 的定时智能体会话。列出所有流程及其调度、下次运行时间和启用状态。
支持从 markdown 文件添加流程、启用/停用、手动触发和删除。

### 设置（`SettingsPanel.tsx`）

配置各 provider 的智能体配置档目录。通过 `/settings/agent-dirs` 接口读写
`~/.museloop/settings.json`。默认目录：

| Provider | 默认目录 |
|----------|----------|
| Kiro CLI | `~/.kiro/agents` |
| Claude Code | `~/.museloop/agent-store` |
| Codex | `~/.museloop/agent-store` |
| museloop 已安装 | `~/.museloop/agent-context` |

也可以再加额外的自定义目录，这些目录同样会被扫描配置档。

设置服务的后端细节见 [docs/upstream/settings.md](../docs/upstream/settings.md)。

### 终端视图（`TerminalView.tsx`）

通过 WebSocket（`/terminals/{id}/ws`）提供完整 PTY 终端访问。用 xterm.js 渲染终端，
并自动适配容器尺寸。

### 配套组件

| 组件 | 用途 |
|------|------|
| `InboxPanel.tsx` | 显示排队等待某个终端接收的智能体间消息 |
| `OutputViewer.tsx` | 提取并显示最后一条助手回复 |
| `StatusBadge.tsx` | 按状态着色的终端状态指示（空闲、处理中、已完成、报错） |
| `ConfirmModal.tsx` | 破坏性操作用的通用确认弹窗；可选的键入确认门禁（`confirmationText`） |
| `CustomSelect.tsx` | 统一样式的下拉选择组件；菜单挂到 `document.body`（不会被弹窗滚动容器裁掉，空间不足时向上翻转） |
| `ProfileCreateModal.tsx` | 按 schema 建配置档：从模板（防抖实时预览）和从零手填（按配置档 JSON-Schema 生成表单） |
| `ProfileEditorModal.tsx` | 原始文本编辑器，用来编辑（PUT，名字固定）和克隆（POST 成新名字） |
| `ValidationFindings.tsx` | 渲染有界的校验结论，带严重级别标记和省略标记约定 |
| `ErrorBoundary.tsx` | React 错误边界，带兜底界面 |

## 目录结构

```
web/
├── src/
│   ├── api.ts              # museloop-server 的 REST + WebSocket 客户端
│   ├── App.tsx             # 带标签导航的根组件
│   ├── store.ts            # Zustand 全局状态
│   ├── main.tsx            # React 入口
│   ├── index.css           # Tailwind CSS 引入
│   ├── components/
│   │   ├── DashboardHome.tsx
│   │   ├── ProfilesPanel.tsx
│   │   ├── ProfileCreateModal.tsx
│   │   ├── ProfileEditorModal.tsx
│   │   ├── ValidationFindings.tsx
│   │   ├── AgentPanel.tsx
│   │   ├── FlowsPanel.tsx
│   │   ├── SettingsPanel.tsx
│   │   ├── TerminalView.tsx
│   │   ├── InboxPanel.tsx
│   │   ├── OutputViewer.tsx
│   │   ├── StatusBadge.tsx
│   │   ├── ConfirmModal.tsx
│   │   ├── CustomSelect.tsx
│   │   └── ErrorBoundary.tsx
│   ├── hooks/
│   │   └── useGeneration.ts
│   └── test/
│       ├── setup.ts
│       ├── api.test.ts
│       ├── store.test.ts
│       ├── components.test.tsx
│       ├── profiles-panel.test.tsx
│       ├── profile-create-modal.test.tsx
│       ├── profile-editor.test.tsx
│       ├── validation-findings.test.tsx
│       ├── custom-select.test.tsx
│       └── use-generation.test.ts
├── vite.config.ts
├── tailwind.config.js
├── tsconfig.json
├── package.json
└── README.md               # （本文件）
```

## 开发

```bash
# 安装依赖
cd web/
npm install

# 启动开发服务器（需要 museloop-server 跑在 :9889）
npm run dev

# 跑测试
npm test

# 生产构建
npm run build
```

## 测试

```bash
# 跑前端测试
cd web/
npm test

# 从项目根目录跑
uv run pytest test/ -k "web"  # 后端接口测试
cd web/ && npm test            # 前端单元测试
```
