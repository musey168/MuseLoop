# Web UI、TUI 与 AG-UI

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

## 现有内容

- 低于 1024 px 时，手机外壳在底栏提供 Agents（Home）、Inbox、New agent 和 More。
  桌面端的 Agents 标签在手机上是 Sessions。当页面可见时，Inbox 轮询每个会话，
  并在失败后退避。点击某一行可打开该 agent。New 在 `#/new` 上打开其对话框，
  并在 hash 变化时关闭它。返回规则在“用户如何触达它”下描述。
  从 New 发起的 spawn 失败会保持表单打开；从 Sessions Spawn Agent
  按钮发起的失败则关闭它。
  覆盖式对话框会让手机底栏失效；内联的 Add Agent 表单不会，
  即使在其会话被取消选择之后。
  在桌面端，仅手机可用的 Inbox 与 More hash 会改为显示 Home。
- 临时终端在 Home、agent 面板、Workspace agent 标签与切换器，以及手机 agent 详情视图中
  在 profile 旁显示一个小标记；普通终端没有标记。
- 手机 agent 屏幕显示最近的纯文本输出，而非完整滚动历史。
  它的滚动缓冲在输入时可能重置或截断较旧的字节；实时终端
  另行可用（`src/museloop/services/terminal_service.py:6921`，
  `web/src/components/mobile/AgentDetail.tsx:82`）。
- `status_generation` 为终端状态做版本标记，但两个不同的 prompt
  可能共享同一个 generation。手机发送服务器最近输出和输出 generation 的摘要，
  以及来自 `/answer-options` 的服务器 run ID。
  `/answer` 对按键和回答都要求这两者；缺失或过时的绑定、
  服务器重启以及重复回答都会收到 409
  （`src/museloop/api/main.py:6057`，
  `src/museloop/api/main.py:6141`）。
- 快捷回复是针对可识别 prompt 的一键回答：Hermes 的审批一次
  以及 Codex 经验证的审批弹窗。Hermes 的编号 prompt、Claude Code 菜单
  以及未知 prompt 没有映射的快捷回复；在适当处使用可用的导航
  键，或打开实时终端。在等待期间键入的回答，仅对已映射 prompt 使用受保护的
  `/answer`；未映射的回答会收到 422。
  没有 `status_generation` 的后端会把手机用户引导到实时终端。
  不在等待时的消息使用受保护的 `/input`；409 会刷新视图。

## 用户如何触达它

- 点击手机底栏，或打开 `#/inbox`、`#/more` 或 `#/new`。当 New 是在此页面中打开时，
  取消或成功的 spawn 会通过浏览器 Back 返回；
  直接访问 `#/new` 链接则返回 Sessions，且不新增历史记录。
- 查看 Home 与 agent 面板列表、Workspace agent 标签或快速切换器（Alt+K，或终端之外的
  Ctrl/Cmd+K）中、临时 profile 旁的标记，以及在手机 agent 详情视图中
  查看它的 `ephemeral` 标记。
- 在手机上从 Home 打开一个 agent，或导航到 `#/agent/<terminal-id>`。
  标签有它们自己的 hash 路由。
- 当终端等待回答且上报 `status_generation` 时，点按一个受支持的快捷回复。
  发送回答会隐藏快捷回复，直到 `status_generation` 变化。如果 prompt 在已回答的那个 generation 上
  仍然打开，该栏会先显示 **Answer sent; waiting for the agent.**
  只有当在回答之后至少六秒才开始的某次状态读取，仍报告在该 generation 上等待时，它才提供
  **Open live terminal**；它从不提供手机重试或方向键。
  在提交之前，编号的 Hermes prompt 仍可使用导航
  箭头。在按下某个箭头或遇到 prompt 变化的 409 之后，该栏会重新加载选项，并请用户
  在再次点按前检查 prompt（`web/src/components/mobile/MessageBar.tsx:175`）。
  如果快捷回复加载失败，该栏会说明失败并提供重试；
  它不会把该失败当作已知的空菜单。

## 如何驱动它

```bash
uv run --python 3.12 --all-extras pytest -q -o addopts='' -p no:cacheprovider test/api/test_prompt_answer_route.py test/api/test_scope_coverage.py::test_prompt_answer_requires_write_scope
```

预期 provider、过时 prompt、双击和写作用域这些用例通过。
在本分支上观察到：`60 passed, 2 warnings in 1.24s`（上述 pytest 命令配合隔离的测试临时根目录；
警告来自既有的 Pydantic 模型配置弃用）。
安装 Node 后，运行 `cd web && npm test -- --run src/test/message-bar.test.tsx src/test/latest-output.test.tsx`。
要测试手机外壳，运行 `cd web && npm test -- src/test/bottom-bar.test.tsx src/test/inbox-screen.test.tsx src/test/more-screen.test.tsx src/test/app-routes.test.tsx`。
预期四个通过的测试文件，覆盖导航、Inbox 加载与失败、More 以及 hash 路由。
从 `web/` 下，运行一次 `npm run test:e2e:install`，然后
`npx playwright test e2e/phone.spec.ts e2e/desktop.spec.ts --project=chromium-390x844 --project=desktop-1280 --project=desktop-1024 --workers=1`。
预期手机与桌面 Chromium 检查针对 fixture 支持的生产构建通过。
要检验临时标记，运行：

```bash
npm --prefix web test -- --run src/test/agent-description-views.test.tsx src/test/agent-detail.test.tsx src/test/workspace-panel.test.tsx
```

预期该标记仅出现在临时终端行上。

## 通常有哪些假象

- 症状：输入后旧的终端文本消失。原因：最新的滚动
  缓冲并非完整历史。修复：使用实时终端或磁盘上的日志来查看
  历史（`src/museloop/services/terminal_service.py:6921`）。
- 症状：等待中的 prompt 收到 409。原因：状态 generation、绑定的
  输出或服务器 run 发生了变化，或该版本已被回答。prompt 变化会让该栏重新加载选项；
  在再次点按前检查 prompt。
  对于一个已确认仍然打开的已回答 prompt，使用 **Open live terminal**——
  手机无法对该 generation 重试（`src/museloop/api/main.py:6137`，
  `web/src/components/mobile/MessageBar.tsx:119`，
  `web/src/components/mobile/MessageBar.tsx:195`）。
