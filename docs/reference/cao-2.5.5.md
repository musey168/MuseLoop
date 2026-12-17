# 复刻基准：CAO 2.5.5

第一版界面的结构与交互 1:1 对照这个版本；配色、图标、文案用 MuseLoop 品牌。

- 上游仓库：https://github.com/awslabs/cli-agent-orchestrator
- 版本：tag `v2.5.5`
- 取参考源码：`git clone --branch v2.5.5 --depth 1 https://github.com/awslabs/cli-agent-orchestrator.git`
- 界面源目录：`web/src`
- 后端入口：`src/cli_agent_orchestrator/api/main.py`，119 条 HTTP 路由
- 终端流：`/terminals/{terminal_id}/ws`；服务端推原始 pty 字节，客户端发 `{"type":"input","data":...}` 和 `{"type":"resize","rows":..,"cols":..}`
- 界面文件清单：`ui-checklist.md`

## 基准核对记录

2026-12-18（票 #49）核对本机参考源码 `/Users/csb/Desktop/museloop-ref`（只读），
本文件写下的每一条都对得上，没有漂移：

| 本文件的说法 | 实测 | 结论 |
| --- | --- | --- |
| 版本 tag `v2.5.5` | `git describe --tags` → `v2.5.5`；HEAD `d094b4b chore: release v2.5.5 (#1467)`；`pyproject.toml` 的 `version = "2.5.5"` | 一致 |
| 界面源目录 `web/src` | 目录存在，界面文件在 `web/src/components/` 与 `web/src/components/workflow/` | 一致 |
| 界面文件清单 57 个 `.tsx` | `find web/src -name '*.tsx'`（排除 `test/`）得 57 个 | 一致 |
| 后端入口 `src/cli_agent_orchestrator/api/main.py`，119 条 HTTP 路由 | 该文件里 `@app.get/post/put/delete/patch` 装饰器共 119 处 | 一致 |
| 终端流 `/terminals/{terminal_id}/ws`，推原始 pty 字节 | `main.py:10787` 有 `@app.websocket("/terminals/{terminal_id}/ws")` | 一致 |
| 客户端发 `{"type":"input","data":...}` 与 `{"type":"resize","rows":..,"cols":..}` | `main.py:11164` 处理 `type == "resize"`，同段处理 input 帧 | 一致 |

结论：复刻基准仍然是 2.5.5，不改。
