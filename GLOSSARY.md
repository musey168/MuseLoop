# MuseLoop 桌面 App

MuseLoop 的 macOS 桌面应用：用原生界面驱动 CAO 编排多智能体，用 herdr-core 保活终端。本文件只定义这个项目专有的词。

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
herdr-core 的终端命名空间。CAO 的终端落在名为 `cao` 的 **hc session** 里，与日常用的 `default` 分开。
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

**daemon**：
本项目的常驻后台进程，只有两个：`cao-server` 与 herdr-core，都由 LaunchAgent 管理。
_Avoid_: 服务、后端进程

**原生状态**：
herdr-core 给出的 agent 状态事实事件。CAO 直接采用它，不解析屏幕内容。
_Avoid_: 状态检测、idle 检测

**系统页**：
App 里承载 CAO 命令行独有能力（Web 界面没有对应面板）的原生页面，靠起 `cao` 子进程并解析文本输出实现。
_Avoid_: 设置页、杂项页

**App 状态**：
App 自己的界面偏好，例如窗口布局和最近会话。编排状态不在这里，它属于 CAO。
_Avoid_: 本地缓存

**提示词预设**：
存进 App 状态的一段常用任务原文，一键填进任务输入框，不自动发送。
_Avoid_: 模板、快捷指令、宏

**复刻基准**：
第一版界面结构与交互的对照版本，钉在 CAO Web UI 2.5.5。
_Avoid_: 参考项目、上游

**品牌素材包**：
MuseLoop 的应用图标、logo、吉祥物、托盘图标的源文件与产物，放在 `brand/`。
_Avoid_: 品牌层、主题包
