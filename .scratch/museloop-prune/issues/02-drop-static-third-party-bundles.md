# 02: 删掉网页 IDE 与图表三方静态包

**What to build:** 仓库里不再携带网页版代码编辑器、语言高亮包和图表库这三个纯静态三方包。删掉后二进制和构建都变小，它们各自的许可文件也一起消失。

**删除范围:** `web/vscode-web/`、`web/monaco/`、`web/vendor/`；以及依赖它们的功能入口（工作区网页 IDE、代码高亮、统计图表）。

**Blocked by:** None (can start immediately)

**Status:** resolved

- [x] 三个静态包目录不存在
- [x] 依赖它们的前端入口与样式一并删除或降级，界面不报错
- [x] 不再有构建步骤引用这些目录
- [x] `go build ./...` 通过
- [ ] `go test ./...` 通过
- [x] 前端构建通过

## Comments

- 删除：`web/vscode-web/`、`web/monaco/`、`web/vendor/`（echarts）、`web/extensions/`（IDE 专用扩展）、`web/vscode.html|js|css`、`.gitattributes`（只剩这两条规则），以及只测它们的 `web/workspace_terminal_test.go`、`web/workspace_preparation_test.go`、`e2e/ui/03-workspace.spec.mjs`、`chatbot/src/WorkspaceIDE.jsx`、`chatbot/src/workspace-ide.css`、`chatbot/tests/workspace-ide.test.jsx`。
- 网页 IDE 入口整体删除：运行详情「工作区」页签、iframe、独立窗口、恢复按钮及其状态机（`web/app/runs.js`），`web/app.js` 的 `runWorkspace` 状态，`web/app/run-activation.js` 里依赖该状态的提示，chatbot 侧 IDE 页签，Go 侧 `/vscode.html` 盖章与 CSP 特例、`/extensions/` 与 `/vscode-web/` 的响应头。
- 后端工作区 API（`/api/runs/:id/workspace*`）与重试/恢复流程保留：重跑仍会触发后端恢复，只是不再有 IDE 界面。
- 图表降级：`web/app/obs-charts.js` 不再加载图表库（原本请求已删除的 `/vendor/echarts`），页面直接走内置 SVG 兜底并显示「简版图表」，不发起网络请求、不报错。
- 清理引用：`.gitignore`、`.dockerignore`、`.gitleaks.toml`、`scripts/check-public.py`、`webtest/scripts/merge-coverage.mjs`、`e2e/ui/fixtures.mjs`、`THIRD_PARTY_NOTICES.md`、`design.md`，以及 `web/observability.css`、`web/product-v4.css`、`web/i18n.js`、`web/app/hui-tooltip.js` 里的相关样式与选择器。
- 测试同步：`web/syntax_test.go`、`web/run_activation_test.go`、`web/obs_charts_test.go`、`web/brand_test.go`、`webtest/tests/runs-actions.test.mjs`、`webtest/tests/runs-detail.test.mjs`、`internal/httpapi/studio_test.go`、`internal/httpapi/static_routes_test.go`。
- 验证：`go build -p 2 ./...` 与 `go vet ./web/ ./internal/httpapi/` 通过；`go test ./web/` 155 项、`go test ./internal/httpapi/ -run 'TestStudio|TestStaticRoutes|TestRunWorkspace|TestWorkspace'` 80 项、webtest 602 项、chatbot 616 项全过；`npm --prefix chatbot run build` 通过。
- `go test ./...` 未勾选：全量跑完，失败项与导入基线完全一致（同样 14 个环境性失败，无新增、无减少）。
