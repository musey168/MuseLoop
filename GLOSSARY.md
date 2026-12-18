# MuseLoop 桌面 App

MuseLoop 的 macOS 桌面应用：把 CAO 的全部页面与功能、herdr-core 的全部能力装进一个双击就能用的产品。本文件只定义这个项目专有的词。

## 角色与会话

**conductor**：
负责拆任务、派活、验收的 **terminal**，自己不写代码。
_Avoid_: 调度器、编排器、orchestrator session、master

**worker**：
被 **conductor** 派活、真正改代码的 **terminal**。
_Avoid_: 工人、agent、子代理

**terminal**：
一个 agent 进程所在的伪终端。CAO 的 terminal 与 herdr-core 的 terminal 是同一个实体，App 里只显示一条记录。
_Avoid_: 窗口、pane、tab

**CAO session**：
一次编排会话，包含一个 **conductor** 和若干 **worker**。
_Avoid_: 会话（单独写「会话」时必须写全称）

**hc session**：
herdr-core 的终端命名空间。App 自带后端用的是名为 `museloop` 的 **hc session**，与用户自己的 `default` 分开。
_Avoid_: session、herdr 会话

**回执**：
**worker** 交回给 **conductor** 的结构化结果：改了哪些文件、怎么自测的。
_Avoid_: 结果、汇报、output

## 编排能力

**派活**：
把任务交给 **worker** 并立即返回，不等结果。
_Avoid_: 委派、assign、dispatch

**交接**：
把任务交给 **worker** 并等它做完再返回。
_Avoid_: handoff、同步派活

**profile**：
一个角色的配置：职责说明、模型、可用工具。
_Avoid_: 角色、模板、persona

**provider**：
CAO 启动 agent 命令行的适配层，例如 codex。
_Avoid_: harness、驱动、后端

**worktree**：
`git worktree` 的一份副本。**派活** 时可以要求 **worker** 在独立 **worktree** 里干活。
_Avoid_: 分支副本、沙箱

**inbox**：
**terminal** 之间的消息投递队列，**worker** 的 **回执** 经它送回 **conductor**。
_Avoid_: 消息队列

**memory**：
跨会话保留的长期事实与决定，按作用域分层。
_Avoid_: 记忆库、知识库、context

**workflow**：
用 Python 脚本写的多步编排，由 CAO 执行。
_Avoid_: 流程、pipeline

**flow**：
按时间表自动触发的 agent 流程。
_Avoid_: 定时任务、cron

**fleet**：
CAO 的多节点 worker 视图。
_Avoid_: 集群

**machine**：
herdr-core 里通过 ssh 或命令接入的远端核心。
_Avoid_: 主机、服务器、节点

## 运行与界面

**自带运行时**：
随 App 打包的后端：可重定位的 CPython + 上游发布包 `cli-agent-orchestrator`（含它的 Web 界面）+ `Herdr Core.app` + 启动器 + 许可证。App 只用这一份，不探测、不复用、不回落用户机器上已装的东西。
_Avoid_: 内置后端、daemon、LaunchAgent

**启动器**：
`Contents/Resources/bin/` 里那几个脚本。路径全部从自己所在位置算出来，不写死任何一台机器；`cao-server` 那份还带看门狗，App 没了就把自己和 core 一起收掉。
_Avoid_: wrapper、shell 脚本

**数据目录**：
App 自己的 `~/Library/Application Support/MuseLoop/`（`CAO_HOME_DIR` 与 herdr 的 `XDG_*` 都指这里）。不读用户机器上 CAO / herdr-core 的既有数据。
_Avoid_: CAO_HOME、配置目录

**覆盖层**：
用 `WKUserScript` 注入到 CAO 界面上的表层定制：藏顶栏页签、品牌、亮色主题、中文字典。只改人类看得见的部分，上游代码一个字节都不改。
_Avoid_: 补丁、魔改、主题包

**原生外壳**：
App 自己画的那一层：左侧导航、品牌区、语言切换、启动态与失败态。
_Avoid_: 壳、容器

**品牌素材包**：
MuseLoop 的应用图标、logo、吉祥物、托盘图标的源文件与产物，放在 `brand/`。
_Avoid_: 品牌层、主题包
