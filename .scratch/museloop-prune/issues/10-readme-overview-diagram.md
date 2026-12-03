# 10: README 加一张项目概览图

**What to build:** 仓库首页有一张自己画的 SVG 概览图，一眼看懂入口、内核、执行器和你之间的关系。

**改动范围:** 新增 `docs/assets/readme/overview.svg`；`README.md` 引用它。

**Blocked by:** None (can start immediately)

**Status:** resolved

- [x] 图里的模块名与仓库实际一致，不含上游品牌词
- [x] 浅色与深色模式都能正常显示
- [x] XML 合法，文字不溢出
- [x] README 引用路径正确

## Comments

- 图是手写 SVG（960×690，单文件），颜色用 CSS 变量，深色模式靠 `@media (prefers-color-scheme: dark)` 切换，不依赖外部字体和脚本。
- 内容按剪枝后的形态画：沙箱只留 local 驱动、状态都在一个 SQLite 文件、人工关口由人审批。
- 配色是自己定的蓝色强调色，与上游的暖橙配色不同；结构是同类「内核居中、四周插件、编号闭环」的画法，文字与布局全部自己写。
- 验证：`xmllint --noout` 通过；浅色和深色各渲染一次 PNG 目视检查，无溢出、无重叠。
