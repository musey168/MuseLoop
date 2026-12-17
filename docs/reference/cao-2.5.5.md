# 复刻基准：CAO 2.5.5

第一版界面的结构与交互 1:1 对照这个版本；配色、图标、文案用 MuseLoop 品牌。

- 上游仓库：https://github.com/awslabs/cli-agent-orchestrator
- 版本：tag `v2.5.5`
- 取参考源码：`git clone --branch v2.5.5 --depth 1 https://github.com/awslabs/cli-agent-orchestrator.git`
- 界面源目录：`web/src`
- 后端入口：`src/cli_agent_orchestrator/api/main.py`，119 条 HTTP 路由
- 终端流：`/terminals/{terminal_id}/ws`；服务端推原始 pty 字节，客户端发 `{"type":"input","data":...}` 和 `{"type":"resize","rows":..,"cols":..}`
- 界面文件清单：`ui-checklist.md`
