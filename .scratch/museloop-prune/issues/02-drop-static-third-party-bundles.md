# 02: 删掉网页 IDE 与图表三方静态包

**What to build:** 仓库里不再携带网页版代码编辑器、语言高亮包和图表库这三个纯静态三方包。删掉后二进制和构建都变小，它们各自的许可文件也一起消失。

**删除范围:** `web/vscode-web/`、`web/monaco/`、`web/vendor/`；以及依赖它们的功能入口（工作区网页 IDE、代码高亮、统计图表）。

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] 三个静态包目录不存在
- [ ] 依赖它们的前端入口与样式一并删除或降级，界面不报错
- [ ] 不再有构建步骤引用这些目录
- [ ] `go build ./...` 通过
- [ ] `go test ./...` 通过
- [ ] 前端构建通过
