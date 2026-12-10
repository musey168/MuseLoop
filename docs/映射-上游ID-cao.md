# 上游功能 ID → museloop 规格条目 映射表

> 上游来源：`docs/功能清单-cao.md`（CAO `awslabs/cli-agent-orchestrator`，commit `372500b`，708 条）。
> 对照规格：`docs/功能规格-P0.md`（第一批 P0-001~P0-116，第二批 P1-001~P1-065，待拍板 D-01~D-08）。
> 处置含义：**留** = 已被规格表某条覆盖；**砍** = 落在第 1 节已砍类别内；**待定** = 对应第 4 节 D-01~D-08；**未处置** = 三者都不是，需用户决策。

## 1. 全量映射（708 条）

| 上游ID | 上游功能名 | 上游路径:行号 | 处置 | 对应规格编号或砍类别 | 判定依据 |
|---|---|---|---|---|---|
| CA-A01 | `cao --help` / `-V` | src/cli_agent_orchestrator/cli/main.py:24-149 | 留 | P0-099 | 与 P0-099 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/main.py:24） |
| CA-A02 | `cao --skill` | src/cli_agent_orchestrator/cli/main.py:127-135 | 留 | P0-099 | 与 P0-099 借鉴位同一文件（src/cli_agent_orchestrator/cli/main.py:24） |
| CA-A03 | `cao agent` | src/cli_agent_orchestrator/cli/commands/agent.py:117-168 | 留 | P0-001 | 与 P0-001 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/agent.py:139） |
| CA-A04 | `cao agent assign` | src/cli_agent_orchestrator/cli/commands/agent.py:139-251 | 留 | P0-001 | 与 P0-001 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/agent.py:139） |
| CA-A05 | `cao agent handoff` | src/cli_agent_orchestrator/cli/commands/agent.py:209-338 | 留 | P0-001 | 与 P0-001 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/agent.py:139） |
| CA-A06 | `cao agent send-message` | src/cli_agent_orchestrator/cli/commands/agent.py:339-369 | 留 | P0-002 | 与 P0-002 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/agent.py:339） |
| CA-A07 | `cao agent status` | src/cli_agent_orchestrator/cli/commands/agent.py:370-390 | 留 | P0-002 | 与 P0-002 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/agent.py:339） |
| CA-A08 | `cao agent result` | src/cli_agent_orchestrator/cli/commands/agent.py:391-406 | 留 | P0-002 | 与 P0-002 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/agent.py:339） |
| CA-A09 | `cao agent cancel` | src/cli_agent_orchestrator/cli/commands/agent.py:407-434 | 留 | P0-002 | 与 P0-002 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/agent.py:339） |
| CA-A10 | `cao config` | src/cli_agent_orchestrator/cli/commands/config.py:31-34 | 留 | P0-100 | 与 P0-100 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/config.py:31） |
| CA-A11 | `cao config get` | src/cli_agent_orchestrator/cli/commands/config.py:36-46 | 留 | P0-100 | 与 P0-100 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/config.py:31） |
| CA-A12 | `cao config set` | src/cli_agent_orchestrator/cli/commands/config.py:47-60 | 留 | P0-100 | 与 P0-100 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/config.py:31） |
| CA-A13 | `cao config list` | src/cli_agent_orchestrator/cli/commands/config.py:80-85 | 留 | P0-100 | 与 P0-100 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/config.py:31） |
| CA-A14 | `cao config path` | src/cli_agent_orchestrator/cli/commands/config.py:87-91 | 留 | P0-100 | 与 P0-100 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/config.py:31） |
| CA-A15 | `cao decisions` | src/cli_agent_orchestrator/cli/commands/decisions.py:22-27 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A16 | `cao decisions status` | src/cli_agent_orchestrator/cli/commands/decisions.py:29-39 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A17 | `cao decisions set` | src/cli_agent_orchestrator/cli/commands/decisions.py:40-56 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A18 | `cao decisions tier` | src/cli_agent_orchestrator/cli/commands/decisions.py:57-68 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A19 | `cao decisions table` | src/cli_agent_orchestrator/cli/commands/decisions.py:69-78 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A20 | `cao decisions exclude` | src/cli_agent_orchestrator/cli/commands/decisions.py:79-86 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A21 | `cao decisions tune` | src/cli_agent_orchestrator/cli/commands/decisions.py:87-103 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A22 | `cao decisions list` | src/cli_agent_orchestrator/cli/commands/decisions.py:104-112 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A23 | `cao decisions purge` | src/cli_agent_orchestrator/cli/commands/decisions.py:113-142 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A24 | `cao decisions enable/disable/show` | src/cli_agent_orchestrator/cli/commands/decisions.py:143-172 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A25 | `cao decisions off` | src/cli_agent_orchestrator/cli/commands/decisions.py:124-142 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A26 | `cao decisions match show/check/explain` | src/cli_agent_orchestrator/cli/commands/decisions.py:174-403 | 砍 | 决策平台与自动选模型 | decisions 命令族属于已砍的决策平台 |
| CA-A27 | `cao env` | src/cli_agent_orchestrator/cli/commands/env.py:14-20 | 留 | P1-060 | 与 P1-060 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/env.py:14） |
| CA-A28 | `cao env set/get/list/unset` | src/cli_agent_orchestrator/cli/commands/env.py:22-60 | 留 | P1-060 | 与 P1-060 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/env.py:14） |
| CA-A29 | `cao fleet` | src/cli_agent_orchestrator/cli/commands/fleet.py:25-42 | 砍 | 集群与远程执行 | fleet 命令面向集群部署 |
| CA-A30 | `cao fleet status` | src/cli_agent_orchestrator/cli/commands/fleet.py:41-79 | 砍 | 集群与远程执行 | fleet 命令面向集群部署 |
| CA-A31 | `cao fleet shutdown` | src/cli_agent_orchestrator/cli/commands/fleet.py:80-155 | 砍 | 集群与远程执行 | fleet 命令面向集群部署 |
| CA-A32 | `cao flow` | src/cli_agent_orchestrator/cli/commands/schedule.py:140-152 | 留 | P0-112 | `cao flow` 是 schedule 的别名，同属定时任务登记与触发 |
| CA-A33 | `cao info` | src/cli_agent_orchestrator/cli/commands/info.py:33-81 | 留 | P0-011 | `cao info` 是会话与终端自省，落在会话管理面 |
| CA-A34 | `cao init` | src/cli_agent_orchestrator/cli/commands/init.py:213-227 | 留 | P0-101 | 与 P0-101 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/init.py:213） |
| CA-A35 | `cao install` | src/cli_agent_orchestrator/cli/commands/install.py:63-162 | 留 | P0-102 | 与 P0-102 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/install.py:63） |
| CA-A36 | `cao launch` | src/cli_agent_orchestrator/cli/commands/launch.py:156-672 | 留 | P0-010 | 与 P0-010 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/launch.py:156） |
| CA-A37 | `cao mcp-server` | src/cli_agent_orchestrator/cli/commands/mcp_server.py:8-15 | 留 | P0-050 | 与 P0-050 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/mcp_server.py:8） |
| CA-A38 | `cao memory` | src/cli_agent_orchestrator/cli/commands/memory.py:57-218 | 砍 | CAO 记忆系统 | memory 命令族属上游记忆系统 |
| CA-A39 | `cao memory doctor` | src/cli_agent_orchestrator/cli/commands/memory.py:200-276 | 待定 | D-01 | 记忆体检命令，正对应待定项 D-01 |
| CA-A40 | `cao memory repair` | src/cli_agent_orchestrator/cli/commands/memory.py:277-400 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A41 | `cao memory vault status` | src/cli_agent_orchestrator/cli/commands/memory.py:401-476 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A42 | `cao memory vault scan` | src/cli_agent_orchestrator/cli/commands/memory.py:477-533 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A43 | `cao memory vault reconcile` | src/cli_agent_orchestrator/cli/commands/memory.py:534-556 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A44 | `cao memory vault rebuild` | src/cli_agent_orchestrator/cli/commands/memory.py:557-579 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A45 | `cao memory vault migrate` | src/cli_agent_orchestrator/cli/commands/memory.py:580-640 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A46 | `cao memory list` | src/cli_agent_orchestrator/cli/commands/memory.py:641-785 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A47 | `cao memory show` | src/cli_agent_orchestrator/cli/commands/memory.py:786-826 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A48 | `cao memory delete` | src/cli_agent_orchestrator/cli/commands/memory.py:827-859 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A49 | `cao memory clear` | src/cli_agent_orchestrator/cli/commands/memory.py:860-905 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A50 | `cao memory lint` | src/cli_agent_orchestrator/cli/commands/memory.py:906-1010 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A51 | `cao memory compact` | src/cli_agent_orchestrator/cli/commands/memory.py:1011-1059 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A52 | `cao memory heal` | src/cli_agent_orchestrator/cli/commands/memory.py:1060-1219 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A53 | `cao memory export` | src/cli_agent_orchestrator/cli/commands/memory.py:1220-1310 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A54 | `cao memory import` | src/cli_agent_orchestrator/cli/commands/memory.py:1311-1448 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A55 | `cao memory promote` | src/cli_agent_orchestrator/cli/commands/memory.py:1449-1549 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A56 | `cao memory relationships list/inspect/promote/reject` | src/cli_agent_orchestrator/cli/commands/memory.py:1550-1636 | 砍 | CAO 记忆系统 | memory 子命令属上游记忆系统 |
| CA-A57 | `cao plugin` | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:141-159 | 砍 | Agent Plugin 市场 | plugin 命令面向 Agent Plugin 市场 |
| CA-A58 | `cao plugin add` | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:160-208 | 砍 | Agent Plugin 市场 | plugin 命令面向 Agent Plugin 市场 |
| CA-A59 | `cao plugin list` | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:209-249 | 砍 | Agent Plugin 市场 | plugin 命令面向 Agent Plugin 市场 |
| CA-A60 | `cao plugin validate` | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:250-271 | 砍 | Agent Plugin 市场 | plugin 命令面向 Agent Plugin 市场 |
| CA-A61 | `cao plugin remove` | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:272-307 | 砍 | Agent Plugin 市场 | plugin 命令面向 Agent Plugin 市场 |
| CA-A62 | `cao profile` | src/cli_agent_orchestrator/cli/commands/profile.py:98-108 | 留 | P1-061 | profile 命令族对应规格 P1-061（查改配置档与模板） |
| CA-A63 | `cao profile list` | src/cli_agent_orchestrator/cli/commands/profile.py:109-128 | 留 | P1-061 | profile 命令族对应规格 P1-061（查改配置档与模板） |
| CA-A64 | `cao profile show` | src/cli_agent_orchestrator/cli/commands/profile.py:129-176 | 留 | P1-061 | profile 命令族对应规格 P1-061（查改配置档与模板） |
| CA-A65 | `cao profile validate` | src/cli_agent_orchestrator/cli/commands/profile.py:177-219 | 留 | P1-061 | profile 命令族对应规格 P1-061（查改配置档与模板） |
| CA-A66 | `cao profile remove` | src/cli_agent_orchestrator/cli/commands/profile.py:220-249 | 留 | P1-061 | profile 命令族对应规格 P1-061（查改配置档与模板） |
| CA-A67 | `cao profile templates` | src/cli_agent_orchestrator/cli/commands/profile.py:250-268 | 留 | P1-061 | profile 命令族对应规格 P1-061（查改配置档与模板） |
| CA-A68 | `cao profile create` | src/cli_agent_orchestrator/cli/commands/profile.py:269-337 | 留 | P1-061 | profile 命令族对应规格 P1-061（查改配置档与模板） |
| CA-A69 | `cao profile find` | src/cli_agent_orchestrator/cli/commands/profile.py:338-382 | 留 | P1-061 | profile 命令族对应规格 P1-061（查改配置档与模板） |
| CA-A70 | `cao remote` | src/cli_agent_orchestrator/cli/commands/remote.py:20-24 | 砍 | 集群与远程执行 | remote 命令面向远程节点 |
| CA-A71 | `cao remote add` | src/cli_agent_orchestrator/cli/commands/remote.py:25-41 | 砍 | 集群与远程执行 | remote 命令面向远程节点 |
| CA-A72 | `cao remote list` | src/cli_agent_orchestrator/cli/commands/remote.py:42-54 | 砍 | 集群与远程执行 | remote 命令面向远程节点 |
| CA-A73 | `cao remote remove` | src/cli_agent_orchestrator/cli/commands/remote.py:55-65 | 砍 | 集群与远程执行 | remote 命令面向远程节点 |
| CA-A74 | `cao remote check` | src/cli_agent_orchestrator/cli/commands/remote.py:66-81 | 砍 | 集群与远程执行 | remote 命令面向远程节点 |
| CA-A75 | `cao schedule` | src/cli_agent_orchestrator/cli/commands/schedule.py:11-15 | 留 | P0-112 | 与 P0-112 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/schedule.py:11） |
| CA-A76 | `cao schedule add/remove` | src/cli_agent_orchestrator/cli/commands/schedule.py:16-57 | 留 | P0-112 | 与 P0-112 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/schedule.py:11） |
| CA-A77 | `cao schedule enable/disable` | src/cli_agent_orchestrator/cli/commands/schedule.py:58-84 | 留 | P0-112 | 与 P0-112 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/schedule.py:11） |
| CA-A78 | `cao schedule run` | src/cli_agent_orchestrator/cli/commands/schedule.py:122-139 | 留 | P0-112 | 与 P0-112 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/schedule.py:11） |
| CA-A79 | `cao session` | src/cli_agent_orchestrator/cli/commands/session.py:75-88 | 留 | P0-011 | session 命令族对应会话增删查与投递 |
| CA-A80 | `cao session list` | src/cli_agent_orchestrator/cli/commands/session.py:89-148 | 留 | P0-011 | session 命令族对应会话增删查与投递 |
| CA-A81 | `cao session status` | src/cli_agent_orchestrator/cli/commands/session.py:149-256 | 留 | P0-011 | session 命令族对应会话增删查与投递 |
| CA-A82 | `cao session send` | src/cli_agent_orchestrator/cli/commands/session.py:257-339 | 留 | P0-011 | session 命令族对应会话增删查与投递 |
| CA-A83 | `cao shutdown` | src/cli_agent_orchestrator/cli/commands/shutdown.py:44-78 | 留 | P0-011 | session 命令族对应会话增删查与投递 |
| CA-A84 | `cao skills` | src/cli_agent_orchestrator/cli/commands/skills.py:152-156 | 留 | P1-041 | 与 P1-041 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/skills.py:152） |
| CA-A85 | `cao skills add` | src/cli_agent_orchestrator/cli/commands/skills.py:157-169 | 留 | P1-041 | 与 P1-041 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/skills.py:152） |
| CA-A86 | `cao skills remove` | src/cli_agent_orchestrator/cli/commands/skills.py:170-185 | 留 | P1-041 | 与 P1-041 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/skills.py:152） |
| CA-A87 | `cao skills list` | src/cli_agent_orchestrator/cli/commands/skills.py:219-234 | 留 | P1-041 | 与 P1-041 借鉴位同一文件（src/cli_agent_orchestrator/cli/commands/skills.py:152） |
| CA-A88 | `cao terminal restore` | src/cli_agent_orchestrator/cli/commands/terminal.py:14-27 | 留 | P1-002 | 与 P1-002 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/terminal.py:14） |
| CA-A89 | `cao tui` | src/cli_agent_orchestrator/cli/commands/tui.py:90-141 | 砍 | CAO 全部界面 | TUI 入口属上游终端界面 |
| CA-A90 | `cao update` | src/cli_agent_orchestrator/cli/commands/update.py:369-434 | 留 | P1-063 | 自升级命令，规格 P1-063 明确保留 |
| CA-A91 | `cao worker` | src/cli_agent_orchestrator/cli/commands/worker.py:43-55 | 砍 | 集群与远程执行 | worker 命令操作的是 fleet 集群工人 |
| CA-A92 | `cao worker list` | src/cli_agent_orchestrator/cli/commands/worker.py:56-76 | 砍 | 集群与远程执行 | worker 命令操作的是 fleet 集群工人 |
| CA-A93 | `cao worker status` | src/cli_agent_orchestrator/cli/commands/worker.py:77-149 | 砍 | 集群与远程执行 | worker 命令操作的是 fleet 集群工人 |
| CA-A94 | `cao worker send` | src/cli_agent_orchestrator/cli/commands/worker.py:150-193 | 砍 | 集群与远程执行 | worker 命令操作的是 fleet 集群工人 |
| CA-A95 | `cao worker sessions` | src/cli_agent_orchestrator/cli/commands/worker.py:194-226 | 砍 | 集群与远程执行 | worker 命令操作的是 fleet 集群工人 |
| CA-A96 | `cao worker attach` | src/cli_agent_orchestrator/cli/commands/worker.py:227-274 | 砍 | 集群与远程执行 | worker 命令操作的是 fleet 集群工人 |
| CA-A97 | `cao worker logs` | src/cli_agent_orchestrator/cli/commands/worker.py:275-296 | 砍 | 集群与远程执行 | worker 命令操作的是 fleet 集群工人 |
| CA-A98 | `cao worker release` | src/cli_agent_orchestrator/cli/commands/worker.py:297-309 | 砍 | 集群与远程执行 | worker 命令操作的是 fleet 集群工人 |
| CA-A99 | `cao workflow` | src/cli_agent_orchestrator/cli/commands/workflow.py:373-377 | 留 | P1-005 | workflow 命令族对应规格 P1-005 |
| CA-A100 | `cao workflow create` | src/cli_agent_orchestrator/cli/commands/workflow.py:378-431 | 留 | P1-005、P1-007 | workflow create 属于流程定义增改查 |
| CA-A101 | `cao workflow update` | src/cli_agent_orchestrator/cli/commands/workflow.py:432-491 | 留 | P1-005、P1-007 | workflow update 属于流程定义增改查 |
| CA-A102 | `cao workflow validate` | src/cli_agent_orchestrator/cli/commands/workflow.py:492-577 | 留 | P1-005、P1-009 | workflow validate 同时对应 YAML 语法校验 |
| CA-A103 | `cao workflow list` | src/cli_agent_orchestrator/cli/commands/workflow.py:578-607 | 留 | P1-005 | workflow 命令族对应规格 P1-005 |
| CA-A104 | `cao workflow get` | src/cli_agent_orchestrator/cli/commands/workflow.py:608-659 | 留 | P1-005、P1-007 | workflow get 属于流程定义查看 |
| CA-A105 | `cao workflow approve` | src/cli_agent_orchestrator/cli/commands/workflow.py:660-724 | 留 | P1-005、P0-030 | workflow approve 即审批门放行动作 |
| CA-A106 | `cao workflow delete` | src/cli_agent_orchestrator/cli/commands/workflow.py:725-852 | 留 | P1-005 | workflow 命令族对应规格 P1-005 |
| CA-A107 | `cao workflow upgrade` | src/cli_agent_orchestrator/cli/commands/workflow.py:853-1180 | 未处置 | — | 流程 spec 格式升级命令，与 HTTP 升级接口同类，规格表未收 |
| CA-A108 | `cao workflow run` | src/cli_agent_orchestrator/cli/commands/workflow.py:1181-1365 | 留 | P1-005、P0-028 | workflow run 对应按定义跑流程 |
| CA-A109 | `cao workflow status` | src/cli_agent_orchestrator/cli/commands/workflow.py:1366-1404 | 留 | P1-005、P0-029 | workflow status 对应流程进度持久化 |
| CA-A110 | `cao workflow runs` | src/cli_agent_orchestrator/cli/commands/workflow.py:1405-1455 | 留 | P1-005、P0-029 | workflow runs 对应流程运行记录 |
| CA-A111 | `cao workflow wait` | src/cli_agent_orchestrator/cli/commands/workflow.py:1456-1484 | 留 | P1-005 | workflow 命令族对应规格 P1-005 |
| CA-A112 | `cao workflow result` | src/cli_agent_orchestrator/cli/commands/workflow.py:1485-1517 | 留 | P1-005、P0-029 | workflow result 对应运行结果读取 |
| CA-A113 | `cao workflow resume` | src/cli_agent_orchestrator/cli/commands/workflow.py:1518-1625 | 留 | P1-005、P0-031 | workflow resume 对应中断后续跑 |
| CA-A114 | `cao workflow step` | src/cli_agent_orchestrator/cli/commands/workflow.py:1626-1718 | 留 | P1-005 | workflow 命令族对应规格 P1-005 |
| CA-A115 | `cao workflow cancel` | src/cli_agent_orchestrator/cli/commands/workflow.py:1719-1965 | 留 | P1-005 | workflow cancel 属流程运行控制 |
| CA-A116 | `cao workflow events` | src/cli_agent_orchestrator/cli/commands/workflow.py:1966-2090 | 留 | P1-005、P0-032 | workflow events 对应按顺序号读流程事件 |
| CA-B01 | `handoff` | src/cli_agent_orchestrator/mcp_server/server.py:289-430 | 留 | P0-051 | 与 P0-051 借鉴位同文件同行段（src/cli_agent_orchestrator/mcp_server/server.py:289） |
| CA-B02 | `assign` | src/cli_agent_orchestrator/mcp_server/server.py:614-700 | 留 | P0-052 | 与 P0-052 借鉴位同文件同行段（src/cli_agent_orchestrator/mcp_server/server.py:614） |
| CA-B03 | `assign_elastic` | src/cli_agent_orchestrator/mcp_server/server.py:763-911 | 砍 | 集群与远程执行 | assign_elastic 是弹性 worker 扩容，属集群能力 |
| CA-B04 | `send_message` | src/cli_agent_orchestrator/mcp_server/server.py:915-981 | 留 | P0-053 | 与 P0-053 借鉴位同文件同行段（src/cli_agent_orchestrator/mcp_server/server.py:915） |
| CA-B05 | `complete_assignment` | src/cli_agent_orchestrator/mcp_server/server.py:985-1035 | 留 | P0-053 | complete_assignment 即上报完成，落在 P0-053 |
| CA-B06 | `emit_ui` | src/cli_agent_orchestrator/mcp_server/server.py:1039-1084 | 砍 | CAO 全部界面 | emit_ui 是生成式界面输出 |
| CA-B07 | `answer_user_prompt` | src/cli_agent_orchestrator/mcp_server/server.py:1088-1102 | 留 | P1-003 | answer_user_prompt 对应终端提问应答 |
| CA-B08 | `load_skill` | src/cli_agent_orchestrator/mcp_server/server.py:1105-1110 | 留 | P0-079 | 与 P0-079 借鉴位同文件同行段（src/cli_agent_orchestrator/mcp_server/server.py:1105） |
| CA-B09 | `delete_terminal` | src/cli_agent_orchestrator/mcp_server/server.py:1114-1175 | 留 | P0-037 | delete_terminal 对应终端原子删除 |
| CA-B10 | `get_handoff_result` | src/cli_agent_orchestrator/mcp_server/server.py:1179-1269 | 留 | P0-054 | get_handoff_result 对应取回交接结果 |
| CA-B11 | `list_siblings` | src/cli_agent_orchestrator/mcp_server/server.py:1397-1451 | 留 | P0-054 | list_siblings 对应看同组终端 |
| CA-B12 | `update_metadata` | src/cli_agent_orchestrator/mcp_server/server.py:1455-1481 | 留 | P0-054 | update_metadata 对应给终端改备注 |
| CA-B13 | `find_profiles` | src/cli_agent_orchestrator/mcp_server/server.py:1490-1524 | 留 | P1-061 | find_profiles 是配置档检索 |
| CA-B14 | `memory_store` | src/cli_agent_orchestrator/mcp_server/server.py:1923-2018 | 砍 | CAO 记忆系统 | 记忆存取 MCP 工具属上游记忆系统 |
| CA-B15 | `memory_recall` | src/cli_agent_orchestrator/mcp_server/server.py:2022-2114 | 砍 | CAO 记忆系统 | 记忆存取 MCP 工具属上游记忆系统 |
| CA-B16 | `memory_related` | src/cli_agent_orchestrator/mcp_server/server.py:2118-2171 | 砍 | CAO 记忆系统 | 记忆存取 MCP 工具属上游记忆系统 |
| CA-B17 | `memory_forget` | src/cli_agent_orchestrator/mcp_server/server.py:2238-2288 | 砍 | CAO 记忆系统 | 记忆存取 MCP 工具属上游记忆系统 |
| CA-B18 | `report_outcome` | src/cli_agent_orchestrator/mcp_server/server.py:2371-2459 | 砍 | 决策平台与自动选模型 | outcome/lesson 工具属已砍的自学习模块 |
| CA-B19 | `list_outcomes` | src/cli_agent_orchestrator/mcp_server/server.py:2463-2517 | 砍 | 决策平台与自动选模型 | outcome/lesson 工具属已砍的自学习模块 |
| CA-B20 | `store_lesson` | src/cli_agent_orchestrator/mcp_server/server.py:2521-2612 | 砍 | 决策平台与自动选模型 | outcome/lesson 工具属已砍的自学习模块 |
| CA-B21 | `workflow_return` | src/cli_agent_orchestrator/mcp_server/server.py:2616-2679 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B22 | `workflow_run` | src/cli_agent_orchestrator/mcp_server/server.py:2698-2792 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B23 | `workflow_resume` | src/cli_agent_orchestrator/mcp_server/server.py:2796-2890 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B24 | `workflow_cancel` | src/cli_agent_orchestrator/mcp_server/server.py:2894-2921 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B25 | `workflow_start` | src/cli_agent_orchestrator/mcp_server/server.py:2934-3015 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B26 | `workflow_plan_approval` | src/cli_agent_orchestrator/mcp_server/server.py:3019-3078 | 留 | P1-006、P0-030 | workflow_plan_approval 即审批门 |
| CA-B27 | `workflow_status` | src/cli_agent_orchestrator/mcp_server/server.py:3082-3113 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B28 | `workflow_result` | src/cli_agent_orchestrator/mcp_server/server.py:3117-3158 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B29 | `workflow_list` | src/cli_agent_orchestrator/mcp_server/server.py:3162-3192 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B30 | `workflow_wait` | src/cli_agent_orchestrator/mcp_server/server.py:3196-3271 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B31 | `workflow_events` | src/cli_agent_orchestrator/mcp_server/server.py:3308-3489 | 留 | P1-006 | MCP 流程工具族对应规格 P1-006 |
| CA-B32 | `workflow_create` | src/cli_agent_orchestrator/mcp_server/server.py:3597-3636 | 留 | P1-007 | 与 P1-007 借鉴位同文件同行段（src/cli_agent_orchestrator/mcp_server/server.py:3597） |
| CA-B33 | `workflow_update` | src/cli_agent_orchestrator/mcp_server/server.py:3640-3690 | 留 | P1-007 | 与 P1-007 借鉴位同一文件（src/cli_agent_orchestrator/mcp_server/server.py:3597） |
| CA-B34 | `workflow_get` | src/cli_agent_orchestrator/mcp_server/server.py:3694-3729 | 留 | P1-007 | 与 P1-007 借鉴位同一文件（src/cli_agent_orchestrator/mcp_server/server.py:3597） |
| CA-B35 | `workflow_validate` | src/cli_agent_orchestrator/mcp_server/server.py:3733-3767 | 留 | P1-007 | 与 P1-007 借鉴位同一文件（src/cli_agent_orchestrator/mcp_server/server.py:3597） |
| CA-B36 | `render_dashboard` | src/cli_agent_orchestrator/mcp_server/app_tools.py:634-637 | 砍 | CAO 全部界面 | app_tools.py 是 MCP Apps 界面工具族 |
| CA-B37 | `render_agent_view` | src/cli_agent_orchestrator/mcp_server/app_tools.py:639-642 | 砍 | CAO 全部界面 | app_tools.py 是 MCP Apps 界面工具族 |
| CA-B38 | `cao_fetch_history` | src/cli_agent_orchestrator/mcp_server/app_tools.py:644-648 | 砍 | CAO 全部界面 | app_tools.py 是 MCP Apps 界面工具族 |
| CA-B39 | `subscribe_events` | src/cli_agent_orchestrator/mcp_server/app_tools.py:650-653 | 砍 | CAO 全部界面 | app_tools.py 是 MCP Apps 界面工具族 |
| CA-B40 | `render_graph_view` | src/cli_agent_orchestrator/mcp_server/app_tools.py:655-659 | 砍 | CAO 全部界面 | app_tools.py 是 MCP Apps 界面工具族 |
| CA-B41 | `submit_command` | src/cli_agent_orchestrator/mcp_server/app_tools.py:661-664 | 砍 | CAO 全部界面 | app_tools.py 是 MCP Apps 界面工具族 |
| CA-B42 | `list_profiles` | src/cli_agent_orchestrator/ops_mcp_server/server.py:400-417 | 留 | P1-025 | 与 P1-025 借鉴位同文件同行段（src/cli_agent_orchestrator/ops_mcp_server/server.py:400） |
| CA-B43 | `get_profile_details` | src/cli_agent_orchestrator/ops_mcp_server/server.py:421-444 | 留 | P1-025 | 与 P1-025 借鉴位同一文件（src/cli_agent_orchestrator/ops_mcp_server/server.py:400） |
| CA-B44 | `install_profile` | src/cli_agent_orchestrator/ops_mcp_server/server.py:448-509 | 留 | P1-025 | 与 P1-025 借鉴位同一文件（src/cli_agent_orchestrator/ops_mcp_server/server.py:400） |
| CA-B45 | `launch_session` | src/cli_agent_orchestrator/ops_mcp_server/server.py:513-598 | 留 | P0-055 | 与 P0-055 借鉴位同文件同行段（src/cli_agent_orchestrator/ops_mcp_server/server.py:513） |
| CA-B46 | `send_session_message` | src/cli_agent_orchestrator/ops_mcp_server/server.py:602-631 | 留 | P0-053 | send_session_message 是给终端发消息 |
| CA-B47 | `read_session_output` | src/cli_agent_orchestrator/ops_mcp_server/server.py:718-771 | 留 | P0-055 | 与 P0-055 借鉴位同一文件（src/cli_agent_orchestrator/ops_mcp_server/server.py:513） |
| CA-B48 | `get_terminal_status` | src/cli_agent_orchestrator/ops_mcp_server/server.py:775-801 | 留 | P0-055 | 与 P0-055 借鉴位同一文件（src/cli_agent_orchestrator/ops_mcp_server/server.py:513） |
| CA-B49 | `get_terminal_output` | src/cli_agent_orchestrator/ops_mcp_server/server.py:805-852 | 留 | P0-055 | 与 P0-055 借鉴位同一文件（src/cli_agent_orchestrator/ops_mcp_server/server.py:513） |
| CA-B50 | `list_sessions` | src/cli_agent_orchestrator/ops_mcp_server/server.py:856-870 | 留 | P0-055 | 与 P0-055 借鉴位同一文件（src/cli_agent_orchestrator/ops_mcp_server/server.py:513） |
| CA-B51 | `get_session_info` | src/cli_agent_orchestrator/ops_mcp_server/server.py:874-897 | 留 | P0-055 | 与 P0-055 借鉴位同一文件（src/cli_agent_orchestrator/ops_mcp_server/server.py:513） |
| CA-B52 | `shutdown_session` | src/cli_agent_orchestrator/ops_mcp_server/server.py:901-945 | 留 | P0-055 | 与 P0-055 借鉴位同一文件（src/cli_agent_orchestrator/ops_mcp_server/server.py:513） |
| CA-B53 | `decisions_status` | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:23-28 | 砍 | 决策平台与自动选模型 | decisions 工具属已砍的决策平台 |
| CA-B54 | `decisions_off` | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:29-37 | 砍 | 决策平台与自动选模型 | decisions 工具属已砍的决策平台 |
| CA-B55 | `decisions_set_point` | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:38-50 | 砍 | 决策平台与自动选模型 | decisions 工具属已砍的决策平台 |
| CA-B56 | `decisions_set_tier` | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:51-55 | 砍 | 决策平台与自动选模型 | decisions 工具属已砍的决策平台 |
| CA-B57 | `decisions_set_exclusions` | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:56-62 | 砍 | 决策平台与自动选模型 | decisions 工具属已砍的决策平台 |
| CA-B58 | `decisions_list` | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:63-69 | 砍 | 决策平台与自动选模型 | decisions 工具属已砍的决策平台 |
| CA-B59 | `decisions_purge` | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:70-76 | 砍 | 决策平台与自动选模型 | decisions 工具属已砍的决策平台 |
| CA-C01 | GET /.well-known/oauth-protected-resource | src/cli_agent_orchestrator/api/main.py:2344-2376 | 待定 | D-05 | OAuth 资源发现，属对外身份鉴权范畴 |
| CA-C02 | GET /health | src/cli_agent_orchestrator/api/main.py:2379-2434 | 留 | P0-056 | 与 P0-056 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:2344） |
| CA-C03 | GET /events | src/cli_agent_orchestrator/api/main.py:2498-2524 | 留 | P0-056 | GET /events 即全局事件推送 |
| CA-C04 | GET /events/history | src/cli_agent_orchestrator/api/main.py:2527-2564 | 留 | P0-034 | 事件历史回放，落在事件流可回放 |
| CA-C05 | GET /agui/v1/stream | src/cli_agent_orchestrator/api/main.py:2793-3103 | 砍 | CAO 全部界面 | AG-UI 路由是上游前端协议 |
| CA-C06 | POST /agui/v1/stream | src/cli_agent_orchestrator/api/main.py:3121-3251 | 砍 | CAO 全部界面 | AG-UI 路由是上游前端协议 |
| CA-C07 | POST /agui/v1/emit_ui | src/cli_agent_orchestrator/api/main.py:3324-3374 | 砍 | CAO 全部界面 | AG-UI 路由是上游前端协议 |
| CA-C08 | POST /agui/v1/interrupts/{interrupt_id}/resume | src/cli_agent_orchestrator/api/main.py:3395-3469 | 砍 | CAO 全部界面 | AG-UI 路由是上游前端协议 |
| CA-C09 | POST /agui/v1/run | src/cli_agent_orchestrator/api/main.py:3477-3590 | 砍 | CAO 全部界面 | AG-UI 路由是上游前端协议 |
| CA-C10 | GET /agui/v1/capabilities | src/cli_agent_orchestrator/api/main.py:3598-3617 | 砍 | CAO 全部界面 | AG-UI 路由是上游前端协议 |
| CA-C11 | POST /ephemeral-agents | src/cli_agent_orchestrator/api/main.py:3642-3669 | 未处置 | — | 临时 agent 的创建接口，规格表与砍类别均无对应项 |
| CA-C12 | POST /ephemeral-agents/{name}/claim | src/cli_agent_orchestrator/api/main.py:3672-3696 | 未处置 | — | 临时 agent 认领接口，无对应规格与砍类别 |
| CA-C13 | GET /agents/profiles | src/cli_agent_orchestrator/api/main.py:3699-3712 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C14 | GET /agents/profiles/search | src/cli_agent_orchestrator/api/main.py:3741-3763 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C15 | GET /agents/profiles/templates | src/cli_agent_orchestrator/api/main.py:3766-3783 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C16 | GET /agents/profiles/templates/{category}/{name}/schema | src/cli_agent_orchestrator/api/main.py:3786-3815 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C17 | POST /agents/profiles/templates/validate | src/cli_agent_orchestrator/api/main.py:3818-3837 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C18 | POST /agents/profiles/templates/preview | src/cli_agent_orchestrator/api/main.py:3840-3860 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C19 | POST /agents/profiles/validate | src/cli_agent_orchestrator/api/main.py:3863-3903 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C20 | GET /agents/profiles/schema | src/cli_agent_orchestrator/api/main.py:3906-3917 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C21 | GET /agents/profiles/{name} | src/cli_agent_orchestrator/api/main.py:4019-4038 | 待定 | D-02 | 配置档 HTTP 读接口属 D-02 待定范围 |
| CA-C22 | POST /agents/profiles/install | src/cli_agent_orchestrator/api/main.py:4041-4074 | 留 | P0-102 | 安装配置档接口，D-02 明确保留安装 |
| CA-C23 | POST /agents/profiles | src/cli_agent_orchestrator/api/main.py:4077-4108 | 待定 | D-02 | 配置档 HTTP 增改删接口属 D-02 待定范围 |
| CA-C24 | PUT /agents/profiles/{name} | src/cli_agent_orchestrator/api/main.py:4111-4141 | 待定 | D-02 | 配置档 HTTP 增改删接口属 D-02 待定范围 |
| CA-C25 | DELETE /agents/profiles/{name} | src/cli_agent_orchestrator/api/main.py:4144-4179 | 待定 | D-02 | 配置档 HTTP 增改删接口属 D-02 待定范围 |
| CA-C26 | GET /agents/profiles/{name}/source | src/cli_agent_orchestrator/api/main.py:4182-4218 | 待定 | D-02 | 配置档 HTTP 增改删接口属 D-02 待定范围 |
| CA-C27 | GET /agents/providers | src/cli_agent_orchestrator/api/main.py:4221-4247 | 留 | P0-022 | providers 列表即各家助手可用状态 |
| CA-C28 | GET /settings/agent-dirs | src/cli_agent_orchestrator/api/main.py:4250-4269 | 留 | P1-062 | 与 P1-062 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:4250） |
| CA-C29 | GET /fs/dirs | src/cli_agent_orchestrator/api/main.py:4272-4331 | 未处置 | — | 本地文件浏览接口，规格表与砍类别均无对应项 |
| CA-C30 | GET /settings/memory | src/cli_agent_orchestrator/api/main.py:4378-4397 | 砍 | CAO 记忆系统 | 记忆开关设置属上游记忆系统 |
| CA-C31 | POST /settings/agent-dirs | src/cli_agent_orchestrator/api/main.py:4400-4430 | 留 | P1-062 | 与 P1-062 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:4250） |
| CA-C32 | GET /settings/skill-dirs | src/cli_agent_orchestrator/api/main.py:4433-4441 | 留 | P1-043 | 技能目录设置，属技能包加载面 |
| CA-C33 | POST /settings/skill-dirs | src/cli_agent_orchestrator/api/main.py:4448-4467 | 留 | P1-043 | 技能目录设置，属技能包加载面 |
| CA-C34 | GET /skills/{name} | src/cli_agent_orchestrator/api/main.py:4470-4499 | 留 | P1-079 | 按名取技能正文，与 P0-079 同一能力 |
| CA-C35 | GET /plugins | src/cli_agent_orchestrator/api/main.py:4584-4627 | 留 | P1-042 | 事件插件的注册、校验与卸载接口 |
| CA-C36 | POST /plugins | src/cli_agent_orchestrator/api/main.py:4630-4675 | 留 | P1-042 | 事件插件的注册、校验与卸载接口 |
| CA-C37 | POST /plugins/validate | src/cli_agent_orchestrator/api/main.py:4678-4706 | 留 | P1-042 | 事件插件的注册、校验与卸载接口 |
| CA-C38 | DELETE /plugins/{name} | src/cli_agent_orchestrator/api/main.py:4709-4748 | 留 | P1-042 | 事件插件的注册、校验与卸载接口 |
| CA-C39 | POST /sessions | src/cli_agent_orchestrator/api/main.py:4883-5195 | 留 | P0-011 | 与 P0-011 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:4883） |
| CA-C40 | GET /sessions | src/cli_agent_orchestrator/api/main.py:5198-5208 | 留 | P0-011 | 与 P0-011 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:4883） |
| CA-C41 | POST /sessions/{session_name}/label | src/cli_agent_orchestrator/api/main.py:5225-5276 | 留 | P0-011 | 与 P0-011 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:4883） |
| CA-C42 | GET /sessions/{session_name} | src/cli_agent_orchestrator/api/main.py:5293-5323 | 留 | P0-011 | 与 P0-011 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:4883） |
| CA-C43 | DELETE /sessions/{session_name} | src/cli_agent_orchestrator/api/main.py:5326-5372 | 留 | P0-011 | 与 P0-011 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:4883） |
| CA-C44 | POST /sessions/{session_name}/terminals | src/cli_agent_orchestrator/api/main.py:5375-5653 | 留 | P0-012 | 与 P0-012 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:5375） |
| CA-C45 | POST /sessions/{session_name}/terminals:operator | src/cli_agent_orchestrator/api/main.py:5656-5793 | 留 | P0-012 | 与 P0-012 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:5375） |
| CA-C46 | GET /sessions/{session_name}/terminals | src/cli_agent_orchestrator/api/main.py:5796-5832 | 留 | P0-012 | 与 P0-012 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:5375） |
| CA-C47 | GET /terminals/{terminal_id} | src/cli_agent_orchestrator/api/main.py:5835-5856 | 留 | P0-013 | 与 P0-013 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:5835） |
| CA-C48 | PATCH /terminals/{terminal_id}/group | src/cli_agent_orchestrator/api/main.py:5859-5888 | 未处置 | — | 终端分组概念，规格表与砍类别均无对应项 |
| CA-C49 | PATCH /terminals/{terminal_id}/description | src/cli_agent_orchestrator/api/main.py:5891-5905 | 未处置 | — | 终端描述字段，规格表与砍类别均无对应项 |
| CA-C50 | PATCH /terminals/{terminal_id}/metadata | src/cli_agent_orchestrator/api/main.py:5908-5938 | 留 | P0-054 | 终端元数据即改备注 |
| CA-C51 | GET /terminals/{terminal_id}/siblings | src/cli_agent_orchestrator/api/main.py:5941-6007 | 留 | P0-054 | 同组终端列表 |
| CA-C52 | GET /terminals/{terminal_id}/memory-context | src/cli_agent_orchestrator/api/main.py:6010-6034 | 留 | P1-003 | 与 P1-003 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:6010） |
| CA-C53 | GET /terminals/{terminal_id}/working-directory | src/cli_agent_orchestrator/api/main.py:6037-6052 | 未处置 | — | 终端工作目录查询，无对应规格与砍类别 |
| CA-C54 | GET /terminals/{terminal_id}/answer-options | src/cli_agent_orchestrator/api/main.py:6099-6122 | 留 | P1-003 | 终端提问的可选项与作答接口 |
| CA-C55 | POST /terminals/{terminal_id}/answer | src/cli_agent_orchestrator/api/main.py:6125-6236 | 留 | P1-003 | 终端提问的可选项与作答接口 |
| CA-C56 | POST /terminals/{terminal_id}/input | src/cli_agent_orchestrator/api/main.py:6239-6311 | 留 | P0-013 | 终端输入即打字干预 |
| CA-C57 | POST /terminals/{terminal_id}/key | src/cli_agent_orchestrator/api/main.py:6314-6345 | 留 | P0-013 | 按键注入属终端实时通道的输入侧 |
| CA-C58 | GET /terminals/{terminal_id}/output | src/cli_agent_orchestrator/api/main.py:6348-6373 | 留 | P0-013 | 终端输出读取 |
| CA-C59 | GET /terminals/{terminal_id}/output/range | src/cli_agent_orchestrator/api/main.py:6376-6418 | 留 | P0-013 | 终端输出读取 |
| CA-C60 | POST /terminals/{terminal_id}/exit | src/cli_agent_orchestrator/api/main.py:6421-6443 | 未处置 | — | 直接结束 provider 进程，规格表与砍类别均无对应项 |
| CA-C61 | POST /terminals/run-step | src/cli_agent_orchestrator/api/main.py:6508-7151 | 留 | P0-028 | run-step 是单步受控执行原语 |
| CA-C62 | POST /workflows/validate | src/cli_agent_orchestrator/api/main.py:7188-7339 | 留 | P1-008 | 与 P1-008 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C63 | GET /workflows | src/cli_agent_orchestrator/api/main.py:7342-7354 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C64 | GET /workflows/runs | src/cli_agent_orchestrator/api/main.py:7370-7414 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C65 | GET /workflows/{name} | src/cli_agent_orchestrator/api/main.py:7417-7451 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C66 | POST /workflows | src/cli_agent_orchestrator/api/main.py:7454-7515 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C67 | PUT /workflows/{name} | src/cli_agent_orchestrator/api/main.py:7518-7589 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C68 | DELETE /workflows/{name} | src/cli_agent_orchestrator/api/main.py:7592-7620 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C69 | POST /workflows/runs/{run_id}/steps/{step_id}/output | src/cli_agent_orchestrator/api/main.py:7623-7655 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C70 | POST /workflows/plans/approve | src/cli_agent_orchestrator/api/main.py:7887-7960 | 留 | P0-030、P1-008 | 流程计划审批接口，同时是审批门与流程运行接口 |
| CA-C71 | GET /workflows/runs/{run_id}/plan | src/cli_agent_orchestrator/api/main.py:7963-8003 | 留 | P0-030、P1-008 | 流程计划审批接口，同时是审批门与流程运行接口 |
| CA-C72 | POST /workflows/runs | src/cli_agent_orchestrator/api/main.py:8100-8223 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C73 | POST /workflows/runs:submit | src/cli_agent_orchestrator/api/main.py:8226-8573 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C74 | GET /workflows/runs/{run_id} | src/cli_agent_orchestrator/api/main.py:8576-8750 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C75 | GET /workflows/runs/{run_id}/steps/{step_id}/screen | src/cli_agent_orchestrator/api/main.py:8791-8838 | 未处置 | — | 运行步骤的终端屏幕视图，无对应规格与砍类别 |
| CA-C76 | GET /workflows/runs/{run_id}/steps/{step_id}/transcript | src/cli_agent_orchestrator/api/main.py:8841-8887 | 留 | P0-034 | 步骤 transcript 属可回放证据链 |
| CA-C77 | GET /workflows/runs/{run_id}/events | src/cli_agent_orchestrator/api/main.py:9137-9255 | 留 | P0-032 | 流程运行事件读取，与 P0-032 同类 |
| CA-C78 | GET /workflows/runs/{run_id}/compare | src/cli_agent_orchestrator/api/main.py:9346-9441 | 未处置 | — | 运行间对比接口，无对应规格与砍类别 |
| CA-C79 | GET /workflows/runs/{run_id}/diagnostics | src/cli_agent_orchestrator/api/main.py:9444-9567 | 未处置 | — | 排障包接口，无对应规格与砍类别 |
| CA-C80 | DELETE /workflows/runs/{run_id} | src/cli_agent_orchestrator/api/main.py:9570-9631 | 留 | P1-016 | 删除运行记录属数据清理与保留策略 |
| CA-C81 | GET /workflows/runs/{run_id}/result | src/cli_agent_orchestrator/api/main.py:9883-9972 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C82 | GET /workflows/runs/{run_id}/artifacts | src/cli_agent_orchestrator/api/main.py:10037-10068 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C83 | GET /workflows/runs/{run_id}/artifacts/{input_name} | src/cli_agent_orchestrator/api/main.py:10071-10141 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C84 | POST /workflows/runs/{run_id}/cancel | src/cli_agent_orchestrator/api/main.py:10144-10213 | 留 | P1-008 | 与 P1-008 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:7188） |
| CA-C85 | POST /workflows/runs/{run_id}/resume | src/cli_agent_orchestrator/api/main.py:10216-10354 | 留 | P0-031、P1-008 | resume 对应中断续跑 |
| CA-C86 | POST /workflows/runs/{run_id}/steps/{step_id}:replay | src/cli_agent_orchestrator/api/main.py:10357-10411 | 留 | P0-031 | 单步重放对应规格 P0-031 |
| CA-C87 | GET /workflows/{name}/upgrade | src/cli_agent_orchestrator/api/main.py:10459-10484 | 未处置 | — | 流程格式升级接口，无对应规格与砍类别 |
| CA-C88 | POST /workflows/{name}/upgrade | src/cli_agent_orchestrator/api/main.py:10487-10531 | 未处置 | — | 流程格式升级接口，无对应规格与砍类别 |
| CA-C89 | GET /graph/{provider} | src/cli_agent_orchestrator/api/main.py:10534-10587 | 未处置 | — | 知识图谱接口，规格表未收图谱能力 |
| CA-C90 | POST /graph/{provider}/export | src/cli_agent_orchestrator/api/main.py:10590-10652 | 未处置 | — | 知识图谱接口，规格表未收图谱能力 |
| CA-C91 | GET /handoff-results/{job_id} | src/cli_agent_orchestrator/api/main.py:10655-10710 | 留 | P0-057 | 与 P0-057 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:10655） |
| CA-C92 | DELETE /terminals/{terminal_id} | src/cli_agent_orchestrator/api/main.py:10713-10781 | 留 | P0-037 | 终端删除接口，与 P0-037 同类 |
| CA-C93 | POST /terminals/{receiver_id}/inbox/messages | src/cli_agent_orchestrator/api/main.py:10784-10928 | 留 | P0-058、P0-017 | 收件箱消息投递与读取接口 |
| CA-C94 | GET /terminals/{terminal_id}/inbox/messages | src/cli_agent_orchestrator/api/main.py:10942-11023 | 留 | P0-058、P0-017 | 收件箱消息投递与读取接口 |
| CA-C95 | WS /terminals/{terminal_id}/ws | src/cli_agent_orchestrator/api/main.py:11179-11595 | 留 | P0-013 | 与 P0-013 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:5835） |
| CA-C96 | GET /flows | src/cli_agent_orchestrator/api/main.py:11601-11612 | 留 | P0-113 | 与 P0-113 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:11601） |
| CA-C97 | GET /flows/{name} | src/cli_agent_orchestrator/api/main.py:11615-11629 | 留 | P0-113 | 与 P0-113 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:11601） |
| CA-C98 | POST /flows/validate | src/cli_agent_orchestrator/api/main.py:11632-11644 | 留 | P0-113 | 与 P0-113 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:11601） |
| CA-C99 | POST /flows | src/cli_agent_orchestrator/api/main.py:11647-11701 | 留 | P0-113 | 与 P0-113 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:11601） |
| CA-C100 | PUT /flows/{name} | src/cli_agent_orchestrator/api/main.py:11704-11726 | 留 | P0-113 | 与 P0-113 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:11601） |
| CA-C101 | DELETE /flows/{name} | src/cli_agent_orchestrator/api/main.py:11729-11744 | 留 | P0-113 | 与 P0-113 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:11601） |
| CA-C102 | POST /flows/{name}/enable | src/cli_agent_orchestrator/api/main.py:11747-11762 | 留 | P0-113 | 与 P0-113 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:11601） |
| CA-C103 | POST /flows/{name}/disable | src/cli_agent_orchestrator/api/main.py:11765-11780 | 留 | P0-113 | 与 P0-113 借鉴位同一文件（src/cli_agent_orchestrator/api/main.py:11601） |
| CA-C104 | POST /flows/{name}/run | src/cli_agent_orchestrator/api/main.py:11783-11798 | 留 | P0-113、P0-114 | 手动触发一次定时流程 |
| CA-C105 | POST /internal/memory/store | src/cli_agent_orchestrator/api/main.py:11906-11936 | 砍 | 集群与远程执行 | internal 记忆接口是跨节点用的 |
| CA-C106 | POST /internal/memory/recall | src/cli_agent_orchestrator/api/main.py:11939-11961 | 砍 | 集群与远程执行 | internal 记忆接口是跨节点用的 |
| CA-C107 | POST /internal/memory/related | src/cli_agent_orchestrator/api/main.py:11964-12013 | 砍 | 集群与远程执行 | internal 记忆接口是跨节点用的 |
| CA-C108 | POST /internal/memory/restore | src/cli_agent_orchestrator/api/main.py:12016-12042 | 砍 | 集群与远程执行 | internal 记忆接口是跨节点用的 |
| CA-C109 | POST /internal/memory/forget | src/cli_agent_orchestrator/api/main.py:12045-12059 | 砍 | 集群与远程执行 | internal 记忆接口是跨节点用的 |
| CA-C110 | POST /internal/memory/context | src/cli_agent_orchestrator/api/main.py:12062-12073 | 砍 | 集群与远程执行 | internal 记忆接口是跨节点用的 |
| CA-C111 | GET /memory/vault/status | src/cli_agent_orchestrator/api/main.py:12134-12168 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C112 | GET /memory | src/cli_agent_orchestrator/api/main.py:12171-12205 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C113 | GET /memory/export | src/cli_agent_orchestrator/api/main.py:12208-12284 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C114 | GET /memory/relationships | src/cli_agent_orchestrator/api/main.py:12327-12355 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C115 | POST /memory/relationships | src/cli_agent_orchestrator/api/main.py:12358-12383 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C116 | PATCH /memory/relationships/{relationship_id} | src/cli_agent_orchestrator/api/main.py:12386-12408 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C117 | POST /memory/relationships/{relationship_id}/promote | src/cli_agent_orchestrator/api/main.py:12411-12424 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C118 | POST /memory/relationships/{relationship_id}/reject | src/cli_agent_orchestrator/api/main.py:12427-12438 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C119 | DELETE /memory/relationships/{relationship_id} | src/cli_agent_orchestrator/api/main.py:12441-12463 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C120 | GET /memory/{key} | src/cli_agent_orchestrator/api/main.py:12466-12500 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C121 | DELETE /memory/{key} | src/cli_agent_orchestrator/api/main.py:12503-12545 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C122 | DELETE /memory | src/cli_agent_orchestrator/api/main.py:12548-12598 | 砍 | CAO 记忆系统 | 记忆读写与关系接口属上游记忆系统 |
| CA-C123 | POST /outcomes | src/cli_agent_orchestrator/api/main.py:12652-12704 | 砍 | 决策平台与自动选模型 | outcome/lesson 接口属已砍的自学习模块 |
| CA-C124 | POST /lessons | src/cli_agent_orchestrator/api/main.py:12781-12899 | 砍 | 决策平台与自动选模型 | outcome/lesson 接口属已砍的自学习模块 |
| CA-C125 | GET /outcomes | src/cli_agent_orchestrator/api/main.py:12902-12920 | 砍 | 决策平台与自动选模型 | outcome/lesson 接口属已砍的自学习模块 |
| CA-C126 | GET /fleet/status | src/cli_agent_orchestrator/api/main.py:12923-12967 | 砍 | 集群与远程执行 | fleet 接口面向集群 |
| CA-C127 | GET /fleet/workers | src/cli_agent_orchestrator/api/main.py:13000-13030 | 砍 | 集群与远程执行 | fleet 接口面向集群 |
| CA-C128 | GET /fleet/workers/{worker_id} | src/cli_agent_orchestrator/api/main.py:13033-13101 | 砍 | 集群与远程执行 | fleet 接口面向集群 |
| CA-D01 | `kiro_cli`（Kiro CLI，默认） | src/cli_agent_orchestrator/providers/kiro_cli.py:528-2218 | 砍 | 非 codex 的 provider | Kiro CLI 非 codex 宿主 |
| CA-D02 | `claude_code`（Claude Code） | src/cli_agent_orchestrator/providers/claude_code.py:533-2111 | 砍 | 非 codex 的 provider | Claude Code 非 codex 宿主 |
| CA-D03 | `codex`（Codex CLI） | src/cli_agent_orchestrator/providers/codex.py:1670-3485 | 留 | P0-021 | 与 P0-021 借鉴位同文件同行段（src/cli_agent_orchestrator/providers/codex.py:1670） |
| CA-D04 | `kimi_cli`（Kimi CLI） | src/cli_agent_orchestrator/providers/kimi_cli.py:778-3742 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D05 | `qwen_cli`（Qwen Code） | src/cli_agent_orchestrator/providers/qwen_cli.py:197-770 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D06 | `copilot_cli`（GitHub Copilot CLI） | src/cli_agent_orchestrator/providers/copilot_cli.py:105-927 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D07 | `opencode_cli`（OpenCode CLI） | src/cli_agent_orchestrator/providers/opencode_cli.py:81-696 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D08 | `hermes`（Hermes） | src/cli_agent_orchestrator/providers/hermes.py:110-347 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D09 | `cursor_cli`（Cursor CLI） | src/cli_agent_orchestrator/providers/cursor_cli.py:196-1159 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D10 | `antigravity_cli`（Antigravity CLI） | src/cli_agent_orchestrator/providers/antigravity_cli.py:243-1138 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D11 | `omp`（Oh My Pi CLI） | src/cli_agent_orchestrator/providers/omp.py:125-542 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D12 | `grok_cli`（Grok Build CLI） | src/cli_agent_orchestrator/providers/grok_cli.py:267-1541 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D13 | `mcode`（MiniMax Code） | src/cli_agent_orchestrator/providers/minimax_code.py:115-675 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D14 | `mock_cli`（测试设施，非公开 provider） | src/cli_agent_orchestrator/providers/mock_cli.py:55-156 | 砍 | 非 codex 的 provider | 非 codex 的 provider 适配 |
| CA-D15 | Provider 注册表与生命周期 | src/cli_agent_orchestrator/providers/manager.py:35-160 | 留 | P0-022 | 与 P0-022 借鉴位同文件同行段（src/cli_agent_orchestrator/providers/manager.py:35） |
| CA-D16 | Provider 基类契约 | src/cli_agent_orchestrator/providers/base.py:88-470 | 留 | P0-023 | 与 P0-023 借鉴位同文件同行段（src/cli_agent_orchestrator/providers/base.py:88） |
| CA-D17 | 模型档位（model tiers） | src/cli_agent_orchestrator/services/model_tiers.py:12-46 | 砍 | 决策平台与自动选模型 | 模型档位属自动选模型机制 |
| CA-D18 | Kiro 能力与版本准入 | src/cli_agent_orchestrator/providers/kiro_v3_schema.py:259-461 | 砍 | 非 codex 的 provider | Kiro 专属适配 |
| CA-D19 | Kiro 身份与启动 home | src/cli_agent_orchestrator/providers/kiro_launch_home.py:117-1121 | 砍 | 非 codex 的 provider | Kiro 专属适配 |
| CA-D20 | 工具权限映射 | src/cli_agent_orchestrator/utils/tool_mapping.py:1-260 | 留 | P0-024 | 与 P0-024 借鉴位同文件同行段（src/cli_agent_orchestrator/utils/tool_mapping.py:1） |
| CA-D21 | MCP 配置投递 | src/cli_agent_orchestrator/utils/mcp_resolution.py:1-300 | 留 | P0-025 | 与 P0-025 借鉴位同文件同行段（src/cli_agent_orchestrator/utils/mcp_resolution.py:1） |
| CA-E01 | `TerminalBackend` 抽象契约 | src/cli_agent_orchestrator/backends/base.py:88-596 | 留 | P0-014 | 与 P0-014 借鉴位同文件同行段（src/cli_agent_orchestrator/backends/base.py:88） |
| CA-E02 | `BackendFactory` 选择逻辑 | src/cli_agent_orchestrator/backends/factory.py:23-108 | 留 | P0-015 | 与 P0-015 借鉴位同文件同行段（src/cli_agent_orchestrator/backends/factory.py:23） |
| CA-E03 | 后端注册表（全局单例） | src/cli_agent_orchestrator/backends/registry.py:14-38 | 留 | P0-014 | 与 P0-014 借鉴位同文件同行段（src/cli_agent_orchestrator/backends/registry.py:14） |
| CA-E04 | tmux 后端（默认、稳定） | src/cli_agent_orchestrator/backends/tmux_backend.py:1-291 | 砍 | tmux 终端后端 | tmux 后端整族已砍 |
| CA-E05 | tmux spawn 模式 | src/cli_agent_orchestrator/backends/tmux_backend.py:33-67 | 砍 | tmux 终端后端 | tmux 后端整族已砍 |
| CA-E06 | tmux pane 布局 | src/cli_agent_orchestrator/clients/tmux.py:65-78 | 砍 | tmux 终端后端 | tmux 后端整族已砍 |
| CA-E07 | tmux 客户端 | src/cli_agent_orchestrator/clients/tmux.py:1-2100 | 砍 | tmux 终端后端 | tmux 后端整族已砍 |
| CA-E08 | herdr 后端（实验性） | src/cli_agent_orchestrator/backends/herdr_backend.py:187-1402 | 留 | P0-016 | 与 P0-016 借鉴位同文件同行段（src/cli_agent_orchestrator/backends/herdr_backend.py:187） |
| CA-E09 | herdr 收件箱服务 | src/cli_agent_orchestrator/services/herdr_inbox_service.py:1-900 | 留 | P0-017 | 与 P0-017 借鉴位同文件同行段（src/cli_agent_orchestrator/services/herdr_inbox_service.py:1） |
| CA-E10 | herdr inbox 注册表 | src/cli_agent_orchestrator/services/herdr_inbox_registry.py:1-400 | 留 | P0-017 | 与 P0-017 借鉴位同文件同行段（src/cli_agent_orchestrator/services/herdr_inbox_registry.py:1） |
| CA-E11 | herdr-app 后端（实验性） | src/cli_agent_orchestrator/backends/herdr_app_backend.py:133-821 | 砍 | herdr-app 后端 | herdr-app 后端整族已砍 |
| CA-E12 | herdr-app 布局同步 | src/cli_agent_orchestrator/backends/herdr_app_backend.py:354-474 | 砍 | herdr-app 后端 | herdr-app 后端整族已砍 |
| CA-E13 | herdr-app session 保护 | src/cli_agent_orchestrator/backends/factory.py:88-101 | 砍 | herdr-app 后端 | herdr-app 后端整族已砍 |
| CA-E14 | herdr Web 视图 | src/cli_agent_orchestrator/backends/herdr_web_view.py:101-688 | 砍 | herdr-app 后端 | herdr-app 后端整族已砍 |
| CA-E15 | 后端配置键 | src/cli_agent_orchestrator/backends/factory.py:47-101 | 留 | P0-015 | 与 P0-015 借鉴位同一文件（src/cli_agent_orchestrator/backends/factory.py:23） |
| CA-F01 | `cao_workflow.step()` | src/cao_workflow/__init__.py:148-205 | 留 | P1-013 | 脚本层流程编程接口 |
| CA-F02 | `cao_workflow.run_step()` | src/cao_workflow/__init__.py:208-274 | 留 | P1-013 | 脚本层流程编程接口 |
| CA-F03 | `StepHandle.replayed` | src/cao_workflow/__init__.py:100-140 | 留 | P1-013、P0-031 | StepHandle.replayed 是重放标记，落在重放规格 |
| CA-F04 | `cao_workflow.emit_output()` | src/cao_workflow/__init__.py:277-284 | 留 | P1-013 | 脚本层流程编程接口 |
| CA-F05 | `cao_workflow.get_inputs()` | src/cao_workflow/_inputs.py:1-37 | 留 | P1-013 | 脚本层流程编程接口 |
| CA-F06 | Shim 异常体系 | src/cao_workflow/exceptions.py:1-67 | 留 | P1-013 | 脚本层流程编程接口 |
| CA-F07 | Shim 身份栅栏 | src/cao_workflow/_identity.py:1-51 | 留 | P1-013 | 脚本层流程编程接口 |
| CA-F08 | YAML spec 模型与语法校验 | src/cli_agent_orchestrator/models/workflow.py:336-470 | 留 | P1-009 | 与 P1-009 借鉴位同文件同行段（src/cli_agent_orchestrator/models/workflow.py:336） |
| CA-F09 | YAML `mode: sequential` | src/cli_agent_orchestrator/models/workflow.py:349 | 留 | P1-009 | sequential 模式属 YAML spec 模型 |
| CA-F10 | YAML `mode: parallel` | src/cli_agent_orchestrator/models/workflow.py:100-102 | 未处置 | — | 上游标注为不做的保留构造，规格表未收 |
| CA-F11 | YAML `mode: pipeline` | src/cli_agent_orchestrator/models/workflow.py:101 | 未处置 | — | 上游标注为不做的保留构造，规格表未收 |
| CA-F12 | YAML `mode: loop` | src/cli_agent_orchestrator/models/workflow.py:102 | 未处置 | — | 上游标注为不做的保留构造，规格表未收 |
| CA-F13 | YAML step 字段 `when` | src/cli_agent_orchestrator/models/workflow.py:286-292 | 留 | P1-010 | when 条件属条件判断 |
| CA-F14 | YAML step 字段 `next` | src/cli_agent_orchestrator/models/workflow.py:259-267 | 留 | P1-010 | 与 P1-010 借鉴位同文件同行段（src/cli_agent_orchestrator/models/workflow.py:259） |
| CA-F15 | YAML step 字段 `until`/`max_iterations`/`on_stall`/`on_no_progress` | src/cli_agent_orchestrator/models/workflow.py:293-296 | 未处置 | — | 循环与停滞字段，上游标注不做 |
| CA-F16 | YAML step `call: handoff` | src/cli_agent_orchestrator/models/workflow.py:314-316 | 留 | P1-010 | call 字段是步骤调用形式 |
| CA-F17 | YAML step `call: assign`/`send_message` | src/cli_agent_orchestrator/models/workflow.py:314-316 | 未处置 | — | 上游标注 LoopX 不做的步骤形式 |
| CA-F18 | YAML step `on_failure`/`retries` | src/cli_agent_orchestrator/models/workflow.py:297-313 | 留 | P1-010 | 与 P1-010 借鉴位同一文件（src/cli_agent_orchestrator/models/workflow.py:259） |
| CA-F19 | YAML step `params` | src/cli_agent_orchestrator/models/workflow.py:317-320 | 留 | P1-010 | params 属参数上限与参数面 |
| CA-F20 | YAML step `output_schema` | src/cli_agent_orchestrator/models/workflow.py:285 | 留 | P1-010 | output_schema 属步骤定义 |
| CA-F21 | YAML spec 版本与升级 | src/cli_agent_orchestrator/models/workflow.py:198-214 | 未处置 | — | spec 版本与升级，规格表未收 |
| CA-F22 | spec 存储与受控写入 | src/cli_agent_orchestrator/services/workflow_spec_service.py:177-580 | 留 | P1-011 | 与 P1-011 借鉴位同文件同行段（src/cli_agent_orchestrator/services/workflow_spec_service.py:177） |
| CA-F23 | spec 索引 | src/cli_agent_orchestrator/services/workflow_spec_service.py:760-935 | 留 | P1-011 | 与 P1-011 借鉴位同一文件（src/cli_agent_orchestrator/services/workflow_spec_service.py:177） |
| CA-F24 | 运行时引擎 | src/cli_agent_orchestrator/services/workflow_service.py:1700-2100 | 留 | P0-028 | 与 P0-028 借鉴位同文件同行段（src/cli_agent_orchestrator/services/workflow_service.py:1700） |
| CA-F25 | 持久 journal | src/cli_agent_orchestrator/services/workflow_journal.py:1-1900 | 留 | P0-029 | 与 P0-029 借鉴位同文件同行段（src/cli_agent_orchestrator/services/workflow_journal.py:1） |
| CA-F26 | 审批门（plan approval） | src/cli_agent_orchestrator/services/approval_gate.py:1-600 | 留 | P0-030 | 与 P0-030 借鉴位同文件同行段（src/cli_agent_orchestrator/services/approval_gate.py:1） |
| CA-F27 | 续跑（resume） | src/cli_agent_orchestrator/services/workflow_service.py:1-800 | 留 | P0-031 | 与 P0-031 借鉴位同文件同行段（src/cli_agent_orchestrator/services/workflow_service.py:1） |
| CA-F28 | 重放（replay） | src/cli_agent_orchestrator/services/workflow_service.py:344-435 | 留 | P0-031 | 与 P0-031 借鉴位同一文件（src/cli_agent_orchestrator/services/workflow_service.py:1） |
| CA-F29 | 事件流（journal events） | src/cli_agent_orchestrator/services/workflow_journal.py:189-260 | 留 | P0-032 | 与 P0-032 借鉴位同文件同行段（src/cli_agent_orchestrator/services/workflow_journal.py:189） |
| CA-F30 | 保留期清理 | src/cli_agent_orchestrator/services/workflow_retention.py:1-309 | 留 | P1-016 | 流程保留期清理属数据保留策略 |
| CA-F31 | run 步骤视图 | src/cli_agent_orchestrator/services/workflow_step_view.py:1-269 | 留 | P1-012 | 步骤视图与执行清单 |
| CA-F32 | 执行清单冻结 | src/cli_agent_orchestrator/services/manifest_freeze.py:1-400 | 留 | P1-012 | 步骤视图与执行清单 |
| CA-F33 | 执行清单 | src/cli_agent_orchestrator/services/execution_manifest.py:1-400 | 留 | P1-012 | 步骤视图与执行清单 |
| CA-F34 | 脚本层订阅与回调 | src/cli_agent_orchestrator/services/delegation_callback_service.py:1-400 | 留 | P0-034 | 脚本层订阅与回调属事件订阅 |
| CA-G01 | 5 个 scope | src/cli_agent_orchestrator/models/memory.py:93-101 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G02 | 4 个 memory type | src/cli_agent_orchestrator/models/memory.py:103-110 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G03 | 标签体系 | src/cli_agent_orchestrator/models/memory.py:134 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G04 | `MemoryService` 核心服务 | src/cli_agent_orchestrator/services/memory_service.py:1-6401 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G05 | scope 与 scope_id 解析 | src/cli_agent_orchestrator/services/memory_service.py:688-816 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G06 | 跨 scope 写入授权表 | src/cli_agent_orchestrator/services/memory_scoring.py:57-77 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G07 | 三因子复合评分 | src/cli_agent_orchestrator/services/memory_scoring.py:74-110 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G08 | BM25 归一化 | src/cli_agent_orchestrator/services/memory_scoring.py:112-140 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G09 | 召回排序模式 | src/cli_agent_orchestrator/services/memory_scoring.py:35-42 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G10 | scope 优先级稳定排序 | src/cli_agent_orchestrator/services/memory_scoring.py:49-56 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G11 | `memory_store` MCP 工具 | src/cli_agent_orchestrator/mcp_server/server.py:1923-2018 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G12 | `memory_recall` MCP 工具 | src/cli_agent_orchestrator/mcp_server/server.py:2022-2114 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G13 | `memory_related` MCP 工具 | src/cli_agent_orchestrator/mcp_server/server.py:2118-2171 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G14 | `memory_forget` MCP 工具 | src/cli_agent_orchestrator/mcp_server/server.py:2238-2288 | 砍 | CAO 记忆系统 | 记忆数据模型、评分与存取 MCP 工具整族已砍 |
| CA-G15 | 自动注入 | src/cli_agent_orchestrator/services/memory_service.py:5743-5764 | 留 | P0-047 | 与 P0-047 借鉴位同文件同行段（src/cli_agent_orchestrator/services/memory_service.py:5743） |
| CA-G16 | 精选记忆上下文 | src/cli_agent_orchestrator/services/memory_service.py:6226-6327 | 留 | P0-048 | 与 P0-048 借鉴位同文件同行段（src/cli_agent_orchestrator/services/memory_service.py:6226） |
| CA-G17 | 注入资格判定 | src/cli_agent_orchestrator/services/memory_eligibility.py:1-261 | 留 | P0-048 | 与 P0-048 借鉴位同文件同行段（src/cli_agent_orchestrator/services/memory_eligibility.py:1） |
| CA-G18 | `cao memory lint` 检测器 | src/cli_agent_orchestrator/services/memory_service.py:1-6401 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G19 | `cao memory heal` 修复器 | src/cli_agent_orchestrator/cli/commands/memory.py:1060-1219 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G20 | `cao memory compact` 压缩 | src/cli_agent_orchestrator/cli/commands/memory.py:1011-1059 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G21 | 记忆协调（reconcile） | src/cli_agent_orchestrator/services/memory_reconciliation.py:1-1939 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G22 | 归档导出（OKF） | src/cli_agent_orchestrator/services/memory_archive/okf.py:1-889 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G23 | 归档导入 | src/cli_agent_orchestrator/services/memory_archive/okf.py:1-889 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G24 | vault 绑定与围栏 | src/cli_agent_orchestrator/services/vault/binding.py:1-348 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G25 | vault 解析与读 | src/cli_agent_orchestrator/services/vault/parser.py:1-309 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G26 | vault 凭据扫描 | src/cli_agent_orchestrator/services/vault/scan.py:1-708 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G27 | vault 派生状态协调 | src/cli_agent_orchestrator/services/vault/reconcile.py:1-1980 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G28 | vault 写入与锁 | src/cli_agent_orchestrator/services/vault/writer.py:1-535 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G29 | vault 迁移 | src/cli_agent_orchestrator/services/vault/migrate.py:1-497 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G30 | vault 状态与配置 | src/cli_agent_orchestrator/services/vault/status.py:1-272 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G31 | 记忆关系图谱（边） | src/cli_agent_orchestrator/services/memory_relationship_service.py:1-1466 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G32 | 内容链接解析 | src/cli_agent_orchestrator/services/memory_content_links.py:1-115 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G33 | 知识图谱投影 | src/cli_agent_orchestrator/graph/providers/memory.py:84-360 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G34 | 图谱契约模型 | src/cli_agent_orchestrator/graph/models.py:18-102 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G35 | 图谱 provider/sink 注册表 | src/cli_agent_orchestrator/graph/providers/base.py:14-56 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G36 | 图谱缓存 | src/cli_agent_orchestrator/graph/cache.py:61-212 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G37 | 图谱导出 sink | src/cli_agent_orchestrator/graph/sinks/obsidian.py:1-200 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G38 | Web 图谱视图 | web/src/components/MemoryGraphView.tsx:1-400 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-G39 | 记忆审计日志 | src/cli_agent_orchestrator/services/audit_log.py:60-70 | 砍 | CAO 记忆系统 | 记忆自检、归档、vault、关系图谱整族已砍 |
| CA-H01 | React Web UI 骨架 | web/src/App.tsx:1-200 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H02 | Web UI 页签 | web/src/router.ts:10-40 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H03 | Home 仪表盘 | web/src/components/DashboardHome.tsx:1-300 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H04 | Agents 面板 | web/src/components/AgentPanel.tsx:1-400 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H05 | 终端 xterm 视图 | web/src/components/terminal/xtermSession.ts:1-400 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H06 | Profiles 面板 + 编辑器 | web/src/components/ProfilesPanel.tsx:1-400 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H07 | Memory 面板 + 图谱 | web/src/components/MemoryPanel.tsx:1-400 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H08 | Workflows 面板 | web/src/components/workflow/*.tsx（40+ 文件） | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H09 | Flows 面板 | web/src/components/FlowsPanel.tsx:1-300 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H10 | Settings 面板 | web/src/components/SettingsPanel.tsx:1-400 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H11 | Plugins 面板 | web/src/components/PluginsPanel.tsx:1-300 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H12 | Workspace 面板 | web/src/components/WorkspacePanel.tsx:1-300 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H13 | 移动端界面 | web/src/components/mobile/AgentDetail.tsx:1-300 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H14 | Inbox 面板 | web/src/components/InboxPanel.tsx:1-300 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H15 | Fleet 状态面板 | web/src/components/FleetStatusCard.tsx:1-200 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H16 | Web UI 前端测试 | web/src/test/（15+ 文件）、web/e2e/ | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H17 | Rust TUI `cao-tui` | tui/src/（12 文件）、tui/src/main.rs:1-438 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H18 | TUI 引导流程 | tui/src/guided_flow.rs:125-960 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H19 | TUI 主题与渲染 | tui/src/renderer.rs:1-8397、tui/src/theme.rs:1-608 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H20 | TUI 后端契约守卫 | tui/tests/no_backend_attach_call.rs:1-716 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H21 | AG-UI ambient 平面 | src/cli_agent_orchestrator/api/main.py:2793,3121 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H22 | AG-UI run 平面 | src/cli_agent_orchestrator/api/main.py:3477 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H23 | AG-UI capabilities | src/cli_agent_orchestrator/api/main.py:3598 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H24 | AG-UI 生成式 UI | src/cli_agent_orchestrator/api/main.py:3324 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H25 | AG-UI 中断与恢复 | src/cli_agent_orchestrator/api/main.py:3395 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H26 | AG-UI L2 构造库 | src/cli_agent_orchestrator/services/agui/（12 文件，4724 行） | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H27 | MCP Apps 视图（4 个） | cao_mcp_apps/src/agent/、dashboard/、event-stream/、graph/ | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H28 | MCP Apps 工具与资源 | src/cli_agent_orchestrator/mcp_server/app_tools.py:573-683 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H29 | MCP Apps 内建插件 | src/cli_agent_orchestrator/plugins/builtin/mcp_apps.py:1-77 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H30 | Ops MCP fleet 面板 | src/cli_agent_orchestrator/ops_mcp_server/server.py:400-945 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-H31 | 设计令牌 | design-tokens/tokens.json:1-400 | 砍 | CAO 全部界面 | 上游前端整族已砍，界面自研 |
| CA-I01 | Event Plugin 基类 | src/cli_agent_orchestrator/plugins/base.py:1-61 | 留 | P0-080 | 事件插件基类、事件与注册表属保留的插件钩子机制 |
| CA-I02 | 5 类插件事件 | src/cli_agent_orchestrator/plugins/events.py:14-81 | 留 | P0-080 | 事件插件基类、事件与注册表属保留的插件钩子机制 |
| CA-I03 | 插件注册表与分发 | src/cli_agent_orchestrator/plugins/registry.py:1-117 | 留 | P0-080 | 事件插件基类、事件与注册表属保留的插件钩子机制 |
| CA-I04 | 内建插件 `claude_code_memory` | src/cli_agent_orchestrator/plugins/builtin/claude_code_memory.py:1-358 | 留 | P0-080 | 内建事件插件，属保留的插件钩子机制 |
| CA-I05 | 内建插件 `codex_memory` | src/cli_agent_orchestrator/plugins/builtin/codex_memory.py:1-366 | 留 | P0-080 | 内建事件插件，属保留的插件钩子机制 |
| CA-I06 | 内建插件 `kiro_cli_memory` | src/cli_agent_orchestrator/plugins/builtin/kiro_cli_memory.py:1-296 | 留 | P0-080 | 内建事件插件，属保留的插件钩子机制 |
| CA-I07 | 内建插件 `event_log_publisher` | src/cli_agent_orchestrator/plugins/builtin/event_log_publisher.py:1-162 | 留 | P0-080 | 内建事件插件，属保留的插件钩子机制 |
| CA-I08 | 内建插件 `mcp_apps` | src/cli_agent_orchestrator/plugins/builtin/mcp_apps.py:1-77 | 砍 | CAO 全部界面 | mcp_apps 内建插件属上游界面体系 |
| CA-I09 | Agent Plugin 1.0.0 清单模型 | src/cli_agent_orchestrator/agent_plugins/models.py:1-393 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I10 | Agent Plugin 校验器 | src/cli_agent_orchestrator/agent_plugins/validation.py:1-979 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I11 | Agent Plugin 源解析 | src/cli_agent_orchestrator/agent_plugins/resolver.py:1-374 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I12 | Agent Plugin git 源 | src/cli_agent_orchestrator/agent_plugins/git_source.py:1-279 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I13 | Agent Plugin 安装器 | src/cli_agent_orchestrator/agent_plugins/installer.py:1-509 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I14 | Agent Plugin 存储 | src/cli_agent_orchestrator/agent_plugins/store.py:1-691 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I15 | Agent Plugin 路径围栏 | src/cli_agent_orchestrator/agent_plugins/containment.py:1-108 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I16 | Agent Plugin skill 投影 | src/cli_agent_orchestrator/agent_plugins/projection.py:1-1299 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I17 | Agent Plugin MCP 映射 | src/cli_agent_orchestrator/agent_plugins/mcp_mapping.py:1-1036 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I18 | Agent Plugin MCP 投递 | src/cli_agent_orchestrator/agent_plugins/mcp_delivery.py:1-573 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I19 | Agent Plugin 门控 | src/cli_agent_orchestrator/agent_plugins/gate.py:1-44 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I20 | CAO 自家 Agent Plugin 包（4 个） | agent-plugin/cao/plugin.json:1-40 等 4 处 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I21 | Claude Code 兼容 overlay | agent-plugin/cao/.claude-plugin/plugin.json:1-20 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I22 | Agent Plugin 生成与漂移守卫 | scripts/build_agent_plugin.py:1-400 | 砍 | Agent Plugin 市场 | Agent Plugin 市场整族已砍 |
| CA-I23 | Skills 加载器 | src/cli_agent_orchestrator/utils/skills.py:85-260 | 留 | P1-043 | 与 P1-043 借鉴位同文件同行段（src/cli_agent_orchestrator/utils/skills.py:85） |
| CA-I24 | 内建 Skill `cao-session-management` | src/cli_agent_orchestrator/skills/cao-session-management/SKILL.md:1-200 | 留 | P1-044 | 内建操作说明技能包，对应规格 P1-044 |
| CA-I25 | 内建 Skill `cao-agent-routing` | src/cli_agent_orchestrator/skills/cao-agent-routing/SKILL.md:1-200 | 留 | P1-044 | 内建操作说明技能包，对应规格 P1-044 |
| CA-I26 | 内建 Skill `cao-supervisor-protocols` | src/cli_agent_orchestrator/skills/cao-supervisor-protocols/SKILL.md:1-200 | 留 | P1-044 | 内建操作说明技能包，对应规格 P1-044 |
| CA-I27 | 内建 Skill `cao-worker-protocols` | src/cli_agent_orchestrator/skills/cao-worker-protocols/SKILL.md:1-200 | 留 | P1-044 | worker-protocols 同属操作说明技能包 |
| CA-I28 | 内建 Skill `cao-memory` | src/cli_agent_orchestrator/skills/cao-memory/SKILL.md:1-200 | 留 | P1-044 | 内建操作说明技能包，对应规格 P1-044 |
| CA-I29 | 内建 Skill `cao-workflow` | src/cli_agent_orchestrator/skills/cao-workflow/SKILL.md:1-200 | 留 | P1-044 | 内建操作说明技能包，对应规格 P1-044 |
| CA-I30 | 内建 Skill `cao-learning` | src/cli_agent_orchestrator/skills/cao-learning/SKILL.md:1-200 | 待定 | D-03 | 自学习技能包，对应待定项 D-03 |
| CA-I31 | 内建 Skill `cao-session-liveness` | src/cli_agent_orchestrator/skills/cao-session-liveness/SKILL.md:1-200 | 留 | P1-044 | 存活检查说明，与其它内建说明同族 |
| CA-I32 | 内建 Skill `cao-provider` | src/cli_agent_orchestrator/skills/cao-provider/SKILL.md:1-300 | 留 | P1-045 | provider、事件插件、贡献指南三类说明 |
| CA-I33 | 内建 Skill `cao-event-plugin` | src/cli_agent_orchestrator/skills/cao-event-plugin/SKILL.md:1-300 | 留 | P1-045 | provider、事件插件、贡献指南三类说明 |
| CA-I34 | 内建 Skill `cao-contributing` | src/cli_agent_orchestrator/skills/cao-contributing/SKILL.md:1-300 | 留 | P1-045 | provider、事件插件、贡献指南三类说明 |
| CA-I35 | 内建 Skill `cao-mcp-apps` | src/cli_agent_orchestrator/skills/cao-mcp-apps/SKILL.md:1-300 | 待定 | D-04 | MCP Apps、AG-UI 与插件创作审计说明，对应 D-04 |
| CA-I36 | 内建 Skill `mcp-apps-builder` | src/cli_agent_orchestrator/skills/mcp-apps-builder/SKILL.md:1-300 | 待定 | D-04 | MCP Apps、AG-UI 与插件创作审计说明，对应 D-04 |
| CA-I37 | 内建 Skill `agui-author` | src/cli_agent_orchestrator/skills/agui-author/SKILL.md:1-300 | 待定 | D-04 | MCP Apps、AG-UI 与插件创作审计说明，对应 D-04 |
| CA-I38 | 内建 Skill `cao-agent-plugin-creator` | src/cli_agent_orchestrator/skills/cao-agent-plugin-creator/SKILL.md:1-300 | 待定 | D-04 | MCP Apps、AG-UI 与插件创作审计说明，对应 D-04 |
| CA-I39 | 内建 Skill `cao-agent-plugin-audit` | src/cli_agent_orchestrator/skills/cao-agent-plugin-audit/SKILL.md:1-300 | 待定 | D-04 | MCP Apps、AG-UI 与插件创作审计说明，对应 D-04 |
| CA-J01 | 决策引擎 | src/cli_agent_orchestrator/decisions/engine.py:1-1440 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J02 | 决策点 `model.route` | src/cli_agent_orchestrator/decisions/types.py:1-166 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J03 | 决策点 `effort.route` | src/cli_agent_orchestrator/decisions/types.py:1-166 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J04 | 决策点 `provider.route` | src/cli_agent_orchestrator/decisions/types.py:1-166 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J05 | 任务特征点 | src/cli_agent_orchestrator/decisions/types.py:1-166 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J06 | 决策状态机 | src/cli_agent_orchestrator/decisions/settings.py:1-412 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J07 | 策略上限/下限 | src/cli_agent_orchestrator/decisions/policy.py:1-221 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J08 | 固定路由表 decider | src/cli_agent_orchestrator/decisions/fixed_table.py:1-35 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J09 | 模型目录（catalog） | src/cli_agent_orchestrator/decisions/catalog.py:1-385 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J10 | 模型匹配器 | src/cli_agent_orchestrator/decisions/match.py:1-285 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J11 | 目录哈希与密钥 | src/cli_agent_orchestrator/decisions/hashing.py:1-117 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J12 | 决策记录存储 | src/cli_agent_orchestrator/decisions/store.py:1-401 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J13 | 决策遥测 | src/cli_agent_orchestrator/decisions/telemetry.py:1-59 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J14 | Shadow runner | src/cli_agent_orchestrator/decisions/shadow.py:1-131 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J15 | 外部 decider 接入 | src/cli_agent_orchestrator/decisions/packages.py:1-76 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J16 | 决策出口（egress） | src/cli_agent_orchestrator/decisions/egress.py:1-120 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J17 | 决策注册表与目标 | src/cli_agent_orchestrator/decisions/registry.py:1-68 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J18 | 模型档位映射 | src/cli_agent_orchestrator/services/model_tiers.py:12-46 | 砍 | 决策平台与自动选模型 | 决策引擎与模型目录整族已砍 |
| CA-J19 | 定时 flow 服务 | src/cli_agent_orchestrator/services/flow_service.py:1-600 | 留 | P0-114 | 与 P0-114 借鉴位同文件同行段（src/cli_agent_orchestrator/services/flow_service.py:1） |
| CA-J20 | Flow 定义模型 | src/cli_agent_orchestrator/models/flow.py:1-200 | 留 | P0-113 | Flow 定义模型属定时任务定义 |
| CA-J21 | 调度 CLI | src/cli_agent_orchestrator/cli/commands/schedule.py:11-152 | 留 | P0-112 | 与 P0-112 借鉴位同文件同行段（src/cli_agent_orchestrator/cli/commands/schedule.py:11） |
| CA-J22 | 自学习 Phase 1：outcome 捕获 | src/cli_agent_orchestrator/services/outcome_service.py:50-200 | 砍 | 决策平台与自动选模型 | 自学习阶段一、二整族已砍 |
| CA-J23 | 自学习 Phase 1：lesson 存储 | src/cli_agent_orchestrator/services/outcome_service.py:1-50 | 砍 | 决策平台与自动选模型 | 自学习阶段一、二整族已砍 |
| CA-J24 | 自学习 Phase 2：指令提升 | src/cli_agent_orchestrator/services/learned_patterns.py:55-330 | 砍 | 决策平台与自动选模型 | 自学习阶段一、二整族已砍 |
| CA-J25 | 学习特性开关 | src/cli_agent_orchestrator/services/outcome_service.py:50-68 | 砍 | 决策平台与自动选模型 | 自学习阶段一、二整族已砍 |
| CA-K01 | Fleet 客户端 | src/cli_agent_orchestrator/utils/fleet.py:1-260 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K02 | Broker 请求错误 | src/cli_agent_orchestrator/utils/fleet.py:58-72 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K03 | `cao fleet status` | src/cli_agent_orchestrator/cli/commands/fleet.py:41-79 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K04 | `cao fleet shutdown` | src/cli_agent_orchestrator/cli/commands/fleet.py:80-155 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K05 | `cao worker list/status` | src/cli_agent_orchestrator/cli/commands/worker.py:56-149 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K06 | `cao worker send/attach` | src/cli_agent_orchestrator/cli/commands/worker.py:150-274 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K07 | `cao worker sessions/logs/release` | src/cli_agent_orchestrator/cli/commands/worker.py:194-309 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K08 | 弹性 worker 网关 | src/cli_agent_orchestrator/services/elastic_worker_gateway.py:1-22 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K09 | 弹性 worker 分配（`assign_elastic`） | src/cli_agent_orchestrator/mcp_server/server.py:763-911 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K10 | K8s broker 实现（示例） | examples/cao-clusters/kubernetes/eks/broker.py:1-600 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K11 | K8s 部署清单 | examples/cao-clusters/kubernetes/eks/（10 个 yaml） | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K12 | Remote CAO 注册表 | src/cli_agent_orchestrator/services/remote/registry.py:1-146 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K13 | Remote CAO 前置检查 | src/cli_agent_orchestrator/services/remote/checks.py:1-306 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K14 | Remote CAO 运行器 | src/cli_agent_orchestrator/services/remote/runner.py:1-53 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K15 | `cao remote add/list/remove/check` | src/cli_agent_orchestrator/cli/commands/remote.py:20-81 | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-K16 | 远程 CLI 文档与示例 | docs/remote-cli.md:1-400、examples/remote/ec2/ | 砍 | 集群与远程执行 | 集群与远程执行整族已砍 |
| CA-L01 | IdP 鉴权模式 | src/cli_agent_orchestrator/security/auth.py:85-260 | 待定 | D-05 | IdP 鉴权模式，对应待定项 D-05 |
| CA-L02 | 本地令牌模式 | src/cli_agent_orchestrator/security/auth.py:93-121 | 留 | P0-074 | 本机令牌是保留模式，落在令牌能力限定 |
| CA-L03 | 默认姿态 | docs/configuration.md:514-533 | 留 | P1-038 | 默认安全姿态属本地服务防越权访问 |
| CA-L04 | Scope 门 | src/cli_agent_orchestrator/security/auth.py:464-519 | 留 | P0-074 | scope 门即令牌能力分级 |
| CA-L05 | 本地令牌 scope 映射 | src/cli_agent_orchestrator/security/auth.py:356-430 | 留 | P0-074 | 与 P0-074 借鉴位同文件同行段（src/cli_agent_orchestrator/security/auth.py:356） |
| CA-L06 | JWKS 缓存 | src/cli_agent_orchestrator/security/auth.py:190-265 | 待定 | D-05 | JWKS 缓存是身份提供方配套件 |
| CA-L07 | 鉴权装饰器 | src/cli_agent_orchestrator/security/decorators.py:1-62 | 留 | P0-074 | 鉴权装饰器属令牌能力校验 |
| CA-L08 | MCP 工具白名单 | src/cli_agent_orchestrator/security/mcp_tool_gate.py:153-255 | 留 | P0-075 | MCP 工具白名单 |
| CA-L09 | 调用方绑定 | src/cli_agent_orchestrator/security/mcp_tool_gate.py:59-152 | 留 | P0-075 | 与 P0-075 借鉴位同文件同行段（src/cli_agent_orchestrator/security/mcp_tool_gate.py:59） |
| CA-L10 | 工具权限映射 | src/cli_agent_orchestrator/utils/tool_mapping.py:1-260 | 留 | P0-024 | 与 P0-024 借鉴位同文件同行段（src/cli_agent_orchestrator/utils/tool_mapping.py:1） |
| CA-L11 | Claude Code 强制移除工具 | src/cli_agent_orchestrator/utils/tool_mapping.py:165-218 | 砍 | 非 codex 的 provider | Claude Code 专属工具裁剪 |
| CA-L12 | 审计日志 | src/cli_agent_orchestrator/services/audit_log.py:138-470 | 留 | P1-036 | 与 P1-036 借鉴位同文件同行段（src/cli_agent_orchestrator/services/audit_log.py:138） |
| CA-L13 | 审计读取与清理 | src/cli_agent_orchestrator/services/audit_log.py:427-502 | 留 | P1-036 | 与 P1-036 借鉴位同一文件（src/cli_agent_orchestrator/services/audit_log.py:138） |
| CA-L14 | OpenTelemetry spans | src/cli_agent_orchestrator/telemetry/spans.py:1-79 | 留 | P1-037 | OpenTelemetry 追踪与指标 |
| CA-L15 | OpenTelemetry 初始化与 exporter | src/cli_agent_orchestrator/telemetry/otel.py:1-210 | 留 | P1-037 | OpenTelemetry 追踪与指标 |
| CA-L16 | OpenTelemetry metrics | src/cli_agent_orchestrator/telemetry/metrics.py:1-42 | 留 | P1-037 | OpenTelemetry 追踪与指标 |
| CA-L17 | 语义约定与上下文 | src/cli_agent_orchestrator/telemetry/semconv.py:1-34、telemetry/context.py:1-58 | 留 | P1-037 | OpenTelemetry 追踪与指标 |
| CA-L18 | DNS rebinding 防护 | src/cli_agent_orchestrator/api/main.py:2253-2260 | 留 | P1-038 | 与 P1-038 借鉴位同文件同行段（src/cli_agent_orchestrator/api/main.py:2253） |
| CA-L19 | WebSocket Origin 检查 | docs/configuration.md:501-514 | 留 | P1-038 | WebSocket 来源检查，与 P1-038 同类 |
| CA-L20 | secret 扫描（gitleaks） | .github/workflows/secret-scan.yml:1-130、.gitleaks.toml:1-120 | 留 | P1-051 | 密钥、依赖与危险动作扫描 |
| CA-L21 | secret 扫描脚本 | scripts/security-scan.sh:1-200 | 留 | P1-051 | 密钥、依赖与危险动作扫描 |
| CA-L22 | 依赖安全扫描 | .github/workflows/dependency-security.yml:1-200 | 留 | P1-051 | 密钥、依赖与危险动作扫描 |
| CA-L23 | 事件总线（进程内） | src/cli_agent_orchestrator/services/event_bus.py:41-200 | 留 | P0-034 | 与 P0-034 借鉴位同文件同行段（src/cli_agent_orchestrator/services/event_bus.py:41） |
| CA-L24 | SSE 总线 | src/cli_agent_orchestrator/services/sse_bus.py:50-300 | 留 | P0-056 | SSE 推送属全局事件推送 |
| CA-L25 | 事件日志（环形缓冲） | src/cli_agent_orchestrator/services/event_log_service.py:29-234 | 留 | P0-034 | 事件日志与原语归一化 |
| CA-L26 | 事件原语归一化 | src/cli_agent_orchestrator/services/event_primitives.py:22-120 | 留 | P0-034 | 事件日志与原语归一化 |
| CA-L27 | inbox 投递路径 1：立即投递 | src/cli_agent_orchestrator/services/inbox_service.py:1-1200 | 留 | P0-058 | 收件箱投递四条路径与重投保障 |
| CA-L28 | inbox 投递路径 2：状态事件 | src/cli_agent_orchestrator/services/inbox_service.py:1-1200 | 留 | P0-058 | 收件箱投递四条路径与重投保障 |
| CA-L29 | inbox 投递路径 3：OpenCode 轮询 | src/cli_agent_orchestrator/services/inbox_service.py:1016-1027 | 留 | P0-058 | 收件箱投递四条路径与重投保障 |
| CA-L30 | inbox 投递路径 4：协调扫描 | src/cli_agent_orchestrator/services/inbox_service.py:1030-1200 | 留 | P0-058 | 收件箱投递四条路径与重投保障 |
| CA-L31 | 收件箱并发控制 | docs/inbox-delivery.md:19-30 | 留 | P0-058 | 收件箱投递四条路径与重投保障 |
| CA-L32 | 提交确认与重投 | docs/inbox-delivery.md:32-80 | 留 | P0-058 | 收件箱投递四条路径与重投保障 |
| CA-L33 | 启停受保护提示 | docs/inbox-delivery.md:26-31 | 留 | P0-058 | 收件箱投递四条路径与重投保障 |
| CA-L34 | 审计脱敏 | src/cli_agent_orchestrator/services/audit_log.py:173-198 | 留 | P1-036 | 与 P1-036 借鉴位同一文件（src/cli_agent_orchestrator/services/audit_log.py:138） |
| CA-M01 | cao update 命令 | src/cli_agent_orchestrator/cli/commands/update.py:368-434 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M02 | uv 安装收据探测 | src/cli_agent_orchestrator/cli/commands/update.py:48-65 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M03 | 安装来源分类 | src/cli_agent_orchestrator/cli/commands/update.py:118-164 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M04 | git 源升级路径 | src/cli_agent_orchestrator/cli/commands/update.py:322-347 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M05 | registry 无约束升级 | src/cli_agent_orchestrator/cli/commands/update.py:341-347 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M06 | registry 有约束解钉 | src/cli_agent_orchestrator/cli/commands/update.py:166-244,332-347 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M07 | 本地安装的处理 | src/cli_agent_orchestrator/cli/commands/update.py:348-366,395-404 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M08 | uv 缺失时的报错 | src/cli_agent_orchestrator/cli/commands/update.py:381-386 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M09 | 命令回显与退出码处理 | src/cli_agent_orchestrator/cli/commands/update.py:406-432 | 留 | P1-063 | cao update 自升级整族，对应规格 P1-063 |
| CA-M10 | 四个 console script | pyproject.toml:132-136 | 留 | P0-103 | 与 P0-103 借鉴位同文件同行段（pyproject.toml:132） |
| CA-M11 | 构建后端与包清单 | pyproject.toml:154-160 | 砍 | 上游发布链路 | 打包与构建后端自己管 |
| CA-M12 | 可选依赖 agui | pyproject.toml:115-121 | 砍 | CAO 全部界面 | AG-UI 可选依赖属上游前端协议 |
| CA-M13 | 可选依赖 otel | pyproject.toml:122-130 | 留 | P1-037 | OTel 依赖属全链路追踪 |
| CA-M14 | cao.plugins 入口点 | pyproject.toml:138-143 | 留 | P0-080 | 插件入口点是事件插件机制的装载点 |
| CA-M15 | cao.deciders 入口点 | pyproject.toml:145-146 | 砍 | 决策平台与自动选模型 | deciders 入口点属已砍的决策平台 |
| CA-M16 | cao-server 启动参数 | src/cli_agent_orchestrator/api/main.py:13116-13145 | 留 | P0-103 | 服务启动参数属命令入口定义 |
| CA-M17 | Devcontainer feature | .devcontainer/features/cao/devcontainer-feature.json:1-36 | 砍 | 上游发布链路 | Devcontainer 属上游发布运维组 |
| CA-M18 | Devcontainer 安装脚本 | .devcontainer/features/cao/install.sh:1-222 | 砍 | 上游发布链路 | Devcontainer 属上游发布运维组 |
| CA-M19 | CI 主 workflow | .github/workflows/ci.yml:1-1751 | 留 | P1-050 | 与 P1-050 借鉴位同文件同行段（.github/workflows/ci.yml:1） |
| CA-M20 | CI 单元测试作业 | .github/workflows/ci.yml:55-167 | 留 | P1-050 | CI 单测与风格作业 |
| CA-M21 | CI Web UI 作业 | .github/workflows/ci.yml:168-266 | 留 | P1-050 | Web 前端自研后仍需对应的 CI 作业位 |
| CA-M22 | CI MCP Apps 作业 | .github/workflows/ci.yml:287-365 | 砍 | CAO 全部界面 | CI MCP Apps 作业属上游界面 |
| CA-M23 | CI 覆盖率棘轮作业 | .github/workflows/ci.yml:366-435 | 留 | P1-050 | CI 覆盖率、lint 与 TUI 矩阵作业 |
| CA-M24 | CI lint 作业 | .github/workflows/ci.yml:436-493 | 留 | P1-050 | CI 覆盖率、lint 与 TUI 矩阵作业 |
| CA-M25 | CI Rust TUI 矩阵作业 | .github/workflows/ci.yml:896-1122 | 砍 | CAO 全部界面 | CI Rust TUI 矩阵作业属上游终端界面 |
| CA-M26 | CI provider 专用作业 | .github/workflows/ci.yml:1245-1565 | 砍 | 非 codex 的 provider | CI provider 专用作业 |
| CA-M27 | CI 安全与依赖作业 | .github/workflows/ci.yml:1123-1244 | 留 | P1-051 | CI 安全与依赖作业 |
| CA-M28 | CI AG-UI 演示与录制作业 | .github/workflows/ci.yml:494-895 | 砍 | CAO 全部界面 | CI AG-UI 演示作业属上游界面 |
| CA-M29 | CI 变更路径门控 | .github/workflows/ci.yml:33-54,1633-1693 | 留 | P1-050 | CI 变更范围门控与聚合门 |
| CA-M30 | CI 聚合门 | .github/workflows/ci.yml:1694-1750 | 留 | P1-050 | CI 变更范围门控与聚合门 |
| CA-M31 | cargo-deny workflow | .github/workflows/cargo-deny.yml:1-107 | 砍 | CAO 全部界面 | cargo-deny 扫 Rust 依赖，随上游 Rust TUI 一起砍 |
| CA-M32 | CodeQL workflow | .github/workflows/codeql.yml:1-33 | 留 | P1-051 | 与 P1-051 借鉴位同文件同行段（.github/workflows/codeql.yml:1） |
| CA-M33 | Dependency Security workflow | .github/workflows/dependency-security.yml:1-86 | 留 | P1-051 | 依赖安全 workflow，与 P1-051 同类 |
| CA-M34 | Secret Scan workflow | .github/workflows/secret-scan.yml:1-130 | 留 | P1-051 | 密钥扫描 workflow，与 P1-051 同类 |
| CA-M35 | Actions Security workflow | .github/workflows/zizmor.yml:1-48 | 留 | P1-051 | Actions 安全扫描属危险动作扫描 |
| CA-M36 | Docs site workflow | .github/workflows/gh-pages.yml:1-98 | 砍 | 上游发布链路 | 文档站发布属上游发布链路 |
| CA-M37 | Nightly Python 3.14 workflow | .github/workflows/nightly-python-3-14.yml:1-67 | 留 | P1-050 | 夜间 Python 与随机顺序作业属 CI 主干 |
| CA-M38 | Nightly shuffled-order workflow | .github/workflows/nightly-shuffled-order.yml:1-57 | 留 | P1-050 | 夜间 Python 与随机顺序作业属 CI 主干 |
| CA-M39 | PR Review workflow | .github/workflows/pr-review.yml:1-759 | 未处置 | — | 上游 PR 评审机器人，规格表与砍类别均无对应项 |
| CA-M40 | Release workflow | .github/workflows/release.yml:1-173 | 砍 | 上游发布链路 | 发布与 PyPI 发布链路自己管 |
| CA-M41 | Publish to PyPI workflow | .github/workflows/publish-to-pypi.yml:1-672 | 砍 | 上游发布链路 | 发布与 PyPI 发布链路自己管 |
| CA-M42 | PyPI 冒烟测试作业 | .github/workflows/publish-to-pypi.yml:428-526 | 砍 | 上游发布链路 | 发布与 PyPI 发布链路自己管 |
| CA-M43 | agent-plugin 锁步重生成作业 | .github/workflows/publish-to-pypi.yml:591-640 | 砍 | Agent Plugin 市场 | agent-plugin 锁步发布属插件市场 |
| CA-M44 | 复合 GitHub Action | .github/actions/codeql/action.yml, .github/actions/dependency-security/action.yml, .github/actions/install-trivy/action.yml | 留 | P1-051 | 复合 Action 承载安全与依赖扫描 |
| CA-M45 | Dependabot 配置 | .github/dependabot.yml:1-91 | 留 | P1-051 | Dependabot 属依赖安全 |
| CA-M46 | gitleaks 配置与 pre-commit | .gitleaks.toml:1-76, .pre-commit-config.yaml:1-38 | 留 | P1-051 | gitleaks 与 pre-commit 属密钥泄露防护 |
| CA-M47 | 发布前置校验脚本 | scripts/release_preflight.py, scripts/bump_version.py, scripts/assert_release_version.py, scripts/assert_wheel_matrix.py, scripts/smoke_test_wheel.py | 砍 | 上游发布链路 | 发布前置校验属发布链路 |
| CA-M48 | 维护脚本集 | scripts/:1-28 | 留 | P1-064 | 维护脚本与 Makefile 目标 |
| CA-M49 | Makefile 维护目标 | Makefile:7-100 | 留 | P1-064 | 维护脚本与 Makefile 目标 |
| CA-M50 | agent-plugin 包生成器 | scripts/build_agent_plugin.py:1-1389 | 砍 | Agent Plugin 市场 | agent-plugin 生成与测试属插件市场 |
| CA-M51 | agent-plugin 四个包 | agent-plugin/cao/plugin.json, agent-plugin/cao-contributor/plugin.json, agent-plugin/cao-agent-plugin-lifecycle/plugin.json, agent-plugin/cao-ag-ui-builder/plugin.json | 砍 | Agent Plugin 市场 | agent-plugin 生成与测试属插件市场 |
| CA-M52 | 插件锁步测试 | test/test_agent_plugin_release_lockstep.py:1-60 | 砍 | Agent Plugin 市场 | agent-plugin 生成与测试属插件市场 |
| CA-M53 | 插件 pin 有界性测试 | test/test_agent_plugin_pin_boundedness.py:1-60 | 砍 | Agent Plugin 市场 | agent-plugin 生成与测试属插件市场 |
| CA-M54 | 测试目录 test/services | test/services/:1-269 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M55 | 测试目录 test/api | test/api/:1-113 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M56 | 测试目录 test/providers | test/providers/:1-75 | 砍 | 非 codex 的 provider | provider 专属测试目录 |
| CA-M57 | 测试目录 test/agent_plugins | test/agent_plugins/:1-57 | 砍 | Agent Plugin 市场 | agent_plugins 测试目录属插件市场 |
| CA-M58 | 测试目录 test/cli | test/cli/:1-53 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M59 | 测试目录 test/mcp_server | test/mcp_server/:1-46 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M60 | 测试目录 test/utils | test/utils/:1-44 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M61 | 测试目录 test/decisions | test/decisions/:1-31 | 砍 | 决策平台与自动选模型 | decisions 测试目录属已砍的决策平台 |
| CA-M62 | 测试目录 test/clients | test/clients/:1-26 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M63 | 测试目录 test/examples | test/examples/:1-20 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M64 | 测试目录 test/e2e | test/e2e/:1-19 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M65 | 测试目录 test/backends | test/backends/:1-15 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M66 | 测试目录 test/security | test/security/:1-14 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M67 | 测试目录 test/models | test/models/:1-14 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M68 | 测试目录 test/graph | test/graph/:1-14 | 未处置 | — | 图谱测试目录，对应能力未收 |
| CA-M69 | 测试目录 test/fixtures | test/fixtures/:1-14 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M70 | 测试目录 test/plugins | test/plugins/:1-13 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M71 | 测试目录 test/scripts | test/scripts/:1-10 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M72 | 其余测试子目录 | test/_support/:1, test/cao_workflow/:1, test/telemetry/:1, test/ops_mcp_server/:1, test/ext_apps/:1, test/memory_eval/:1, test/support/:1 | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M73 | 根级测试文件 | test/test_*.py（72 个） | 留 | P0-082 | 测试目录属分层测试框架 |
| CA-M74 | feature-map 文档现状 | docs/feature-map/README.md:1-89 | 未处置 | — | 上游 feature-map 文档结构，规格表未收该文档结构 |
| CA-M75 | feature-map 各领域文件 | docs/feature-map/backends.md:1-176, docs/feature-map/providers.md:1-229, docs/feature-map/server-and-health.md:1-134, docs/feature-map/web-ui-tui-and-ag-ui.md:1-63 | 未处置 | — | 上游 feature-map 文档结构，规格表未收该文档结构 |
| CA-M76 | feature-map 更新规约 | docs/feature-map/README.md:50-58 | 未处置 | — | 上游 feature-map 文档结构，规格表未收该文档结构 |
| CA-M77 | Docusaurus 文档站 | docusaurus/:1-50 | 未处置 | — | Docusaurus 文档站，无对应规格与砍类别 |
| CA-M78 | vendor 与 skills/vendor | skills/vendor/ext-apps/README.md:1-40, scripts/vendor_ext_apps_skills.py:1-100 | 未处置 | — | vendor 机制，无对应规格与砍类别 |
| CA-M79 | 设计令牌 | design-tokens/tokens.json:1-48, design-tokens/gen.mjs:1-277 | 砍 | CAO 全部界面 | 设计令牌属上游前端 |
| CA-M80 | AG-UI 轨迹发布门 | examples/ag-ui/cao-dojo/trace/cao-dojo-trace.ndjson:1-23 | 砍 | CAO 全部界面 | AG-UI 轨迹发布门属上游前端协议 |
| CA-N01 | CAO_HOME_DIR 根目录 | src/cli_agent_orchestrator/constants.py:143-165 | 留 | P0-104 | 状态根目录与环境变量覆盖 |
| CA-N02 | CAO_HOME_DIR 环境变量覆盖 | src/cli_agent_orchestrator/constants.py:153-158 | 留 | P0-104 | 状态根目录与环境变量覆盖 |
| CA-N03 | .env 管理文件 | src/cli_agent_orchestrator/constants.py:170 | 留 | P0-104 | 状态根目录与环境变量覆盖 |
| CA-N04 | settings.json 统一配置 | src/cli_agent_orchestrator/services/settings_service.py:15 | 留 | P0-105 | 与 P0-105 借鉴位同文件同行段（src/cli_agent_orchestrator/services/settings_service.py:15） |
| CA-N05 | config.json 遗留文件 | src/cli_agent_orchestrator/services/config_service.py:188-420 | 留 | P0-105 | 旧版 config.json 属旧格式迁移 |
| CA-N06 | db/ 目录与 SQLite 主库 | src/cli_agent_orchestrator/constants.py:173,512 | 留 | P0-035、P0-033 | db 目录与 SQLite 主库，既是目录布局也是单一状态库 |
| CA-N07 | logs/ 与 logs/terminal/ | src/cli_agent_orchestrator/constants.py:176-179 | 留 | P0-035 | 数据库、日志、管道、锁目录布局 |
| CA-N08 | fifos/ 命名管道目录 | src/cli_agent_orchestrator/constants.py:181-183 | 留 | P0-035 | 数据库、日志、管道、锁目录布局 |
| CA-N09 | locks/ 旁路锁目录 | src/cli_agent_orchestrator/constants.py:192-196 | 留 | P0-035 | 数据库、日志、管道、锁目录布局 |
| CA-N10 | server.lock 服务独占锁 | src/cli_agent_orchestrator/utils/server_lock.py:57,176 | 留 | P0-035 | 数据库、日志、管道、锁目录布局 |
| CA-N11 | agent-context/ | src/cli_agent_orchestrator/constants.py:451 | 留 | P0-035 | agent 目录布局 |
| CA-N12 | agent-store/ | src/cli_agent_orchestrator/constants.py:454 | 留 | P0-035 | agent 目录布局 |
| CA-N13 | skills/ | src/cli_agent_orchestrator/constants.py:457 | 留 | P1-043 | 技能目录是技能包加载面的落点 |
| CA-N14 | agent-plugins/ | src/cli_agent_orchestrator/constants.py:467 | 砍 | Agent Plugin 市场 | agent-plugin 目录属插件市场 |
| CA-N15 | agent-plugin-data/ | src/cli_agent_orchestrator/constants.py:473 | 砍 | Agent Plugin 市场 | agent-plugin 目录属插件市场 |
| CA-N16 | graph-exports/ | src/cli_agent_orchestrator/constants.py:483-502 | 未处置 | — | 图谱导出目录，对应能力未收 |
| CA-N17 | memory/ 记忆库目录 | src/cli_agent_orchestrator/constants.py:890 | 砍 | CAO 记忆系统 | 记忆库目录属上游记忆系统 |
| CA-N18 | workflows/ 规格目录 | src/cli_agent_orchestrator/constants.py:1117 | 留 | P0-115 | 与 P0-115 借鉴位同文件同行段（src/cli_agent_orchestrator/constants.py:1117） |
| CA-N19 | flows/ 定时流程目录 | src/cli_agent_orchestrator/api/main.py:11665 | 留 | P0-115 | 定时流程目录与流程定义目录同属一条规格 |
| CA-N20 | decisions.halt 熔断文件 | src/cli_agent_orchestrator/decisions/egress.py:16 | 砍 | 决策平台与自动选模型 | 决策熔断与出口锁属已砍的决策平台 |
| CA-N21 | decisions-egress.lock | src/cli_agent_orchestrator/decisions/egress.py:17 | 砍 | 决策平台与自动选模型 | 决策熔断与出口锁属已砍的决策平台 |
| CA-N22 | remote/ 远端节点注册表 | src/cli_agent_orchestrator/services/remote/registry.py:54 | 砍 | 集群与远程执行 | 远端节点注册表属集群远程 |
| CA-N23 | providers/ provider 私有 HOME | src/cli_agent_orchestrator/providers/kimi_cli.py:1194 | 砍 | 非 codex 的 provider | provider 私有 HOME |
| CA-N24 | ephemeral/ 临时 agent 目录 | src/cli_agent_orchestrator/services/ephemeral_service.py:66 | 未处置 | — | 临时 agent 目录，规格表与砍类别均无对应项 |
| CA-N25 | tmp/ 临时文件目录 | src/cli_agent_orchestrator/providers/codex.py:1786 | 未处置 | — | provider 内部临时目录，无对应规格 |
| CA-N26 | grok/ Grok 专属状态目录 | src/cli_agent_orchestrator/providers/grok_cli.py:401 | 砍 | 非 codex 的 provider | Grok 专属状态目录 |
| CA-N27 | workflow-script-scratch/ | src/cli_agent_orchestrator/constants.py:1325 | 未处置 | — | 流程脚本沙箱目录，规格表未收 |
| CA-N28 | 表 session_incarnations | src/cli_agent_orchestrator/clients/database.py:109-121 | 留 | P0-033 | 会话身份表属单一状态库 |
| CA-N29 | 表 ephemeral_agents | src/cli_agent_orchestrator/clients/database.py:123-145 | 未处置 | — | 临时 agent 表，规格表与砍类别均无对应项 |
| CA-N30 | 表 terminals | src/cli_agent_orchestrator/clients/database.py:197-325 | 留 | P0-033 | 与 P0-033 借鉴位同一文件（src/cli_agent_orchestrator/clients/database.py:109） |
| CA-N31 | 表 kept_terminals | src/cli_agent_orchestrator/clients/database.py:326-354 | 留 | P1-002 | 保留终端表是终端找回的存储基础 |
| CA-N32 | 表 inbox | src/cli_agent_orchestrator/clients/database.py:385-401 | 留 | P0-033、P0-017 | 收件箱表既是状态库也是收件箱归属 |
| CA-N33 | 表 delegation_edges | src/cli_agent_orchestrator/clients/database.py:403-419 | 留 | P0-033 | 委派关系表属单一状态库 |
| CA-N34 | 表 decision_records | src/cli_agent_orchestrator/clients/database.py:421-521 | 留 | P0-041 | 决策记录表，对应证据与结果分离存储 |
| CA-N35 | 表 launch_records | src/cli_agent_orchestrator/clients/database.py:522-565 | 留 | P0-033 | 与 P0-033 借鉴位同一文件（src/cli_agent_orchestrator/clients/database.py:109） |
| CA-N36 | 表 launch_status_events | src/cli_agent_orchestrator/clients/database.py:566-590 | 留 | P0-034 | 启动状态事件表属事件流 |
| CA-N37 | 表 memory_metadata | src/cli_agent_orchestrator/clients/database.py:920-988 | 砍 | CAO 记忆系统 | 记忆与 vault 相关表属上游记忆系统 |
| CA-N38 | 表 vault_note | src/cli_agent_orchestrator/clients/database.py:989-1020 | 砍 | CAO 记忆系统 | 记忆与 vault 相关表属上游记忆系统 |
| CA-N39 | 表 vault_exclusion | src/cli_agent_orchestrator/clients/database.py:1021-1041 | 砍 | CAO 记忆系统 | 记忆与 vault 相关表属上游记忆系统 |
| CA-N40 | 表 vault_migration_receipt | src/cli_agent_orchestrator/clients/database.py:1042-1066 | 砍 | CAO 记忆系统 | 记忆与 vault 相关表属上游记忆系统 |
| CA-N41 | 表 vault_finding | src/cli_agent_orchestrator/clients/database.py:1067-1081 | 砍 | CAO 记忆系统 | 记忆与 vault 相关表属上游记忆系统 |
| CA-N42 | 表 vault_note_alias | src/cli_agent_orchestrator/clients/database.py:1082-1095 | 砍 | CAO 记忆系统 | 记忆与 vault 相关表属上游记忆系统 |
| CA-N43 | 表 vault_recall_counter | src/cli_agent_orchestrator/clients/database.py:1096-1108 | 砍 | CAO 记忆系统 | 记忆与 vault 相关表属上游记忆系统 |
| CA-N44 | 表 memory_relationships | src/cli_agent_orchestrator/clients/database.py:1121-1195 | 砍 | CAO 记忆系统 | 记忆与 vault 相关表属上游记忆系统 |
| CA-N45 | 表 project_aliases | src/cli_agent_orchestrator/clients/database.py:1196-1215 | 留 | P0-033、P0-042 | 项目别名表属状态库与项目注册 |
| CA-N46 | 表 workflow_outcomes | src/cli_agent_orchestrator/clients/database.py:1216-1238 | 砍 | 决策平台与自动选模型 | workflow_outcomes 属已砍的自学习闭环 |
| CA-N47 | 表 flows | src/cli_agent_orchestrator/clients/database.py:1239-1254 | 留 | P0-116 | 与 P0-116 借鉴位同文件同行段（src/cli_agent_orchestrator/clients/database.py:1239） |
| CA-N48 | 表 handoff_results | src/cli_agent_orchestrator/clients/database.py:1255-1291 | 留 | P0-116 | 与 P0-116 借鉴位同一文件（src/cli_agent_orchestrator/clients/database.py:1239） |
| CA-N49 | 表 idempotency_keys | src/cli_agent_orchestrator/clients/database.py:1292-1330 | 留 | P0-116 | 与 P0-116 借鉴位同一文件（src/cli_agent_orchestrator/clients/database.py:1239） |
| CA-N50 | 表 workflow_index | src/cli_agent_orchestrator/clients/database.py:2335-2356 | 留 | P1-011 | 流程索引属流程定义索引 |
| CA-N51 | 表 workflow_run | src/cli_agent_orchestrator/clients/database.py:2406-2517 | 留 | P0-029、P0-033 | 运行表既是流程进度持久化也是状态库 |
| CA-N52 | 表 workflow_run_step | src/cli_agent_orchestrator/clients/database.py:2518-2574 | 留 | P0-029 | 每步运行记录表，与 P0-029 同类 |
| CA-N53 | 表 workflow_run_event | src/cli_agent_orchestrator/clients/database.py:2612-2650 | 留 | P0-034 | 运行事件表属事件流 |
| CA-N54 | 表 workflow_run_seq | src/cli_agent_orchestrator/clients/database.py:2661-2680 | 留 | P0-032 | 事件序号表对应按顺序号读事件 |
| CA-N55 | 表 workflow_plan_approval | src/cli_agent_orchestrator/clients/database.py:1945-1960 | 留 | P0-030 | 审批计划表属审批门 |
| CA-N56 | 数据库迁移器集合 | src/cli_agent_orchestrator/clients/database.py:1438-2700 | 留 | P0-036 | 与 P0-036 借鉴位同文件同行段（src/cli_agent_orchestrator/clients/database.py:1438） |
| CA-N57 | 会话创建流程 | src/cli_agent_orchestrator/services/session_service.py:76-195 | 留 | P0-011 | 会话创建、列举与前缀删除保护 |
| CA-N58 | 会话列举与前缀过滤 | src/cli_agent_orchestrator/services/session_service.py:305-343 | 留 | P0-011 | 会话创建、列举与前缀删除保护 |
| CA-N59 | 会话删除的前缀保护 | src/cli_agent_orchestrator/services/session_service.py:677-690 | 留 | P0-011 | 会话创建、列举与前缀删除保护 |
| CA-N60 | 终端创建与幂等 | src/cli_agent_orchestrator/services/terminal_service.py:2031-2400 | 留 | P0-037 | 终端创建幂等、原子删除与状态取值 |
| CA-N61 | 终端行删除的原子化 | src/cli_agent_orchestrator/services/terminal_service.py:7545-7724 | 留 | P0-037 | 终端创建幂等、原子删除与状态取值 |
| CA-N62 | 终端状态枚举 | src/cli_agent_orchestrator/models/terminal.py:14-23 | 留 | P0-037 | 终端创建幂等、原子删除与状态取值 |
| CA-N63 | 状态监控器与滚动缓冲 | src/cli_agent_orchestrator/services/status_monitor.py:46-2001 | 留 | P0-019 | 与 P0-019 借鉴位同文件同行段（src/cli_agent_orchestrator/services/status_monitor.py:46） |
| CA-N64 | 数据保留与清理 | src/cli_agent_orchestrator/services/cleanup_service.py:83-233 | 留 | P1-016 | 数据保留与清理策略 |
| CA-N65 | 年龄不是死亡 | src/cli_agent_orchestrator/services/cleanup_service.py:31-82,120-135 | 留 | P1-016 | 数据保留与清理策略 |
| CA-N66 | 延迟初始化墓碑保留 | src/cli_agent_orchestrator/services/cleanup_service.py:100-118 | 未处置 | — | 延迟初始化墓碑保留，规格表未收 |
| CA-N67 | 保留已完成子终端机制 | src/cli_agent_orchestrator/services/keep_service.py:177-292 | 留 | P1-002 | 保留终端与回收窗口属终端找回机制 |
| CA-N68 | 保留窗口回收器 | src/cli_agent_orchestrator/services/keep_service.py:49-51,375-425 | 留 | P1-002 | 保留终端与回收窗口属终端找回机制 |
| CA-N69 | 记忆过期清理 | src/cli_agent_orchestrator/services/cleanup_service.py:234-350 | 砍 | CAO 记忆系统 | 记忆过期清理属上游记忆系统 |
| CA-N70 | 项目身份解析 | src/cli_agent_orchestrator/services/memory_service.py:715-755 | 留 | P0-042 | 项目身份解析对应项目注册表 |
| CA-N71 | 五种记忆 scope | src/cli_agent_orchestrator/models/memory.py:94,131 | 砍 | CAO 记忆系统 | 记忆 scope 属上游记忆系统 |

## 2. 统计

### 2.1 按处置分组

| 处置 | 条数 | 占比 |
|---|---|---|
| 留 | 357 | 50.4% |
| 砍 | 294 | 41.5% |
| 待定 | 23 | 3.2% |
| 未处置 | 34 | 4.8% |
| **合计** | **708** | 100% |

### 2.2 未处置清单（34 条，需用户决策）

| 上游ID | 上游功能名 | 上游路径:行号 | 说明 |
|---|---|---|---|
| CA-A107 | `cao workflow upgrade` | src/cli_agent_orchestrator/cli/commands/workflow.py:853-1180 | 流程 spec 格式升级命令，与 HTTP 升级接口同类，规格表未收 |
| CA-C11 | POST /ephemeral-agents | src/cli_agent_orchestrator/api/main.py:3642-3669 | 临时 agent 的创建接口，规格表与砍类别均无对应项 |
| CA-C12 | POST /ephemeral-agents/{name}/claim | src/cli_agent_orchestrator/api/main.py:3672-3696 | 临时 agent 认领接口，无对应规格与砍类别 |
| CA-C29 | GET /fs/dirs | src/cli_agent_orchestrator/api/main.py:4272-4331 | 本地文件浏览接口，规格表与砍类别均无对应项 |
| CA-C48 | PATCH /terminals/{terminal_id}/group | src/cli_agent_orchestrator/api/main.py:5859-5888 | 终端分组概念，规格表与砍类别均无对应项 |
| CA-C49 | PATCH /terminals/{terminal_id}/description | src/cli_agent_orchestrator/api/main.py:5891-5905 | 终端描述字段，规格表与砍类别均无对应项 |
| CA-C53 | GET /terminals/{terminal_id}/working-directory | src/cli_agent_orchestrator/api/main.py:6037-6052 | 终端工作目录查询，无对应规格与砍类别 |
| CA-C60 | POST /terminals/{terminal_id}/exit | src/cli_agent_orchestrator/api/main.py:6421-6443 | 直接结束 provider 进程，规格表与砍类别均无对应项 |
| CA-C75 | GET /workflows/runs/{run_id}/steps/{step_id}/screen | src/cli_agent_orchestrator/api/main.py:8791-8838 | 运行步骤的终端屏幕视图，无对应规格与砍类别 |
| CA-C78 | GET /workflows/runs/{run_id}/compare | src/cli_agent_orchestrator/api/main.py:9346-9441 | 运行间对比接口，无对应规格与砍类别 |
| CA-C79 | GET /workflows/runs/{run_id}/diagnostics | src/cli_agent_orchestrator/api/main.py:9444-9567 | 排障包接口，无对应规格与砍类别 |
| CA-C87 | GET /workflows/{name}/upgrade | src/cli_agent_orchestrator/api/main.py:10459-10484 | 流程格式升级接口，无对应规格与砍类别 |
| CA-C88 | POST /workflows/{name}/upgrade | src/cli_agent_orchestrator/api/main.py:10487-10531 | 流程格式升级接口，无对应规格与砍类别 |
| CA-C89 | GET /graph/{provider} | src/cli_agent_orchestrator/api/main.py:10534-10587 | 知识图谱接口，规格表未收图谱能力 |
| CA-C90 | POST /graph/{provider}/export | src/cli_agent_orchestrator/api/main.py:10590-10652 | 知识图谱接口，规格表未收图谱能力 |
| CA-F10 | YAML `mode: parallel` | src/cli_agent_orchestrator/models/workflow.py:100-102 | 上游标注为不做的保留构造，规格表未收 |
| CA-F11 | YAML `mode: pipeline` | src/cli_agent_orchestrator/models/workflow.py:101 | 上游标注为不做的保留构造，规格表未收 |
| CA-F12 | YAML `mode: loop` | src/cli_agent_orchestrator/models/workflow.py:102 | 上游标注为不做的保留构造，规格表未收 |
| CA-F15 | YAML step 字段 `until`/`max_iterations`/`on_stall`/`on_no_progress` | src/cli_agent_orchestrator/models/workflow.py:293-296 | 循环与停滞字段，上游标注不做 |
| CA-F17 | YAML step `call: assign`/`send_message` | src/cli_agent_orchestrator/models/workflow.py:314-316 | 上游标注 LoopX 不做的步骤形式 |
| CA-F21 | YAML spec 版本与升级 | src/cli_agent_orchestrator/models/workflow.py:198-214 | spec 版本与升级，规格表未收 |
| CA-M39 | PR Review workflow | .github/workflows/pr-review.yml:1-759 | 上游 PR 评审机器人，规格表与砍类别均无对应项 |
| CA-M68 | 测试目录 test/graph | test/graph/:1-14 | 图谱测试目录，对应能力未收 |
| CA-M74 | feature-map 文档现状 | docs/feature-map/README.md:1-89 | 上游 feature-map 文档结构，规格表未收该文档结构 |
| CA-M75 | feature-map 各领域文件 | docs/feature-map/backends.md:1-176, docs/feature-map/providers.md:1-229, docs/feature-map/server-and-health.md:1-134, docs/feature-map/web-ui-tui-and-ag-ui.md:1-63 | 上游 feature-map 文档结构，规格表未收该文档结构 |
| CA-M76 | feature-map 更新规约 | docs/feature-map/README.md:50-58 | 上游 feature-map 文档结构，规格表未收该文档结构 |
| CA-M77 | Docusaurus 文档站 | docusaurus/:1-50 | Docusaurus 文档站，无对应规格与砍类别 |
| CA-M78 | vendor 与 skills/vendor | skills/vendor/ext-apps/README.md:1-40, scripts/vendor_ext_apps_skills.py:1-100 | vendor 机制，无对应规格与砍类别 |
| CA-N16 | graph-exports/ | src/cli_agent_orchestrator/constants.py:483-502 | 图谱导出目录，对应能力未收 |
| CA-N24 | ephemeral/ 临时 agent 目录 | src/cli_agent_orchestrator/services/ephemeral_service.py:66 | 临时 agent 目录，规格表与砍类别均无对应项 |
| CA-N25 | tmp/ 临时文件目录 | src/cli_agent_orchestrator/providers/codex.py:1786 | provider 内部临时目录，无对应规格 |
| CA-N27 | workflow-script-scratch/ | src/cli_agent_orchestrator/constants.py:1325 | 流程脚本沙箱目录，规格表未收 |
| CA-N29 | 表 ephemeral_agents | src/cli_agent_orchestrator/clients/database.py:123-145 | 临时 agent 表，规格表与砍类别均无对应项 |
| CA-N66 | 延迟初始化墓碑保留 | src/cli_agent_orchestrator/services/cleanup_service.py:100-118 | 延迟初始化墓碑保留，规格表未收 |

### 2.3 规格条目反向覆盖条数

| 规格编号 | 覆盖上游条数 | 上游ID |
|---|---|---|
| P0-001 | 3 | CA-A03、CA-A04、CA-A05 |
| P0-002 | 4 | CA-A06、CA-A07、CA-A08、CA-A09 |
| P0-003 | 0 | — |
| P0-004 | 0 | — |
| P0-005 | 0 | — |
| P0-006 | 0 | — |
| P0-007 | 0 | — |
| P0-008 | 0 | — |
| P0-009 | 0 | — |
| P0-010 | 1 | CA-A36 |
| P0-011 | 14 | CA-A33、CA-A79、CA-A80、CA-A81、CA-A82、CA-A83、CA-C39、CA-C40、CA-C41、CA-C42、CA-C43、CA-N57、CA-N58、CA-N59 |
| P0-012 | 3 | CA-C44、CA-C45、CA-C46 |
| P0-013 | 6 | CA-C47、CA-C56、CA-C57、CA-C58、CA-C59、CA-C95 |
| P0-014 | 2 | CA-E01、CA-E03 |
| P0-015 | 2 | CA-E02、CA-E15 |
| P0-016 | 1 | CA-E08 |
| P0-017 | 5 | CA-C93、CA-C94、CA-E09、CA-E10、CA-N32 |
| P0-018 | 0 | — |
| P0-019 | 1 | CA-N63 |
| P0-020 | 0 | — |
| P0-021 | 1 | CA-D03 |
| P0-022 | 2 | CA-C27、CA-D15 |
| P0-023 | 1 | CA-D16 |
| P0-024 | 2 | CA-D20、CA-L10 |
| P0-025 | 1 | CA-D21 |
| P0-026 | 0 | — |
| P0-027 | 0 | — |
| P0-028 | 3 | CA-A108、CA-C61、CA-F24 |
| P0-029 | 6 | CA-A109、CA-A110、CA-A112、CA-F25、CA-N51、CA-N52 |
| P0-030 | 6 | CA-A105、CA-B26、CA-C70、CA-C71、CA-F26、CA-N55 |
| P0-031 | 6 | CA-A113、CA-C85、CA-C86、CA-F03、CA-F27、CA-F28 |
| P0-032 | 4 | CA-A116、CA-C77、CA-F29、CA-N54 |
| P0-033 | 8 | CA-N06、CA-N28、CA-N30、CA-N32、CA-N33、CA-N35、CA-N45、CA-N51 |
| P0-034 | 8 | CA-C04、CA-C76、CA-F34、CA-L23、CA-L25、CA-L26、CA-N36、CA-N53 |
| P0-035 | 7 | CA-N06、CA-N07、CA-N08、CA-N09、CA-N10、CA-N11、CA-N12 |
| P0-036 | 1 | CA-N56 |
| P0-037 | 5 | CA-B09、CA-C92、CA-N60、CA-N61、CA-N62 |
| P0-038 | 0 | — |
| P0-039 | 0 | — |
| P0-040 | 0 | — |
| P0-041 | 1 | CA-N34 |
| P0-042 | 2 | CA-N45、CA-N70 |
| P0-043 | 0 | — |
| P0-044 | 0 | — |
| P0-045 | 0 | — |
| P0-046 | 0 | — |
| P0-047 | 1 | CA-G15 |
| P0-048 | 2 | CA-G16、CA-G17 |
| P0-049 | 0 | — |
| P0-050 | 1 | CA-A37 |
| P0-051 | 1 | CA-B01 |
| P0-052 | 1 | CA-B02 |
| P0-053 | 3 | CA-B04、CA-B05、CA-B46 |
| P0-054 | 5 | CA-B10、CA-B11、CA-B12、CA-C50、CA-C51 |
| P0-055 | 7 | CA-B45、CA-B47、CA-B48、CA-B49、CA-B50、CA-B51、CA-B52 |
| P0-056 | 3 | CA-C02、CA-C03、CA-L24 |
| P0-057 | 1 | CA-C91 |
| P0-058 | 9 | CA-C93、CA-C94、CA-L27、CA-L28、CA-L29、CA-L30、CA-L31、CA-L32、CA-L33 |
| P0-059 | 0 | — |
| P0-060 | 0 | — |
| P0-061 | 0 | — |
| P0-062 | 0 | — |
| P0-063 | 0 | — |
| P0-064 | 0 | — |
| P0-065 | 0 | — |
| P0-066 | 0 | — |
| P0-067 | 0 | — |
| P0-068 | 0 | — |
| P0-069 | 0 | — |
| P0-070 | 0 | — |
| P0-071 | 0 | — |
| P0-072 | 0 | — |
| P0-073 | 0 | — |
| P0-074 | 4 | CA-L02、CA-L04、CA-L05、CA-L07 |
| P0-075 | 2 | CA-L08、CA-L09 |
| P0-076 | 0 | — |
| P0-077 | 0 | — |
| P0-078 | 0 | — |
| P0-079 | 1 | CA-B08 |
| P0-080 | 8 | CA-I01、CA-I02、CA-I03、CA-I04、CA-I05、CA-I06、CA-I07、CA-M14 |
| P0-081 | 0 | — |
| P0-082 | 16 | CA-M54、CA-M55、CA-M58、CA-M59、CA-M60、CA-M62、CA-M63、CA-M64、CA-M65、CA-M66、CA-M67、CA-M69、CA-M70、CA-M71、CA-M72、CA-M73 |
| P0-083 | 0 | — |
| P0-084 | 0 | — |
| P0-085 | 0 | — |
| P0-086 | 0 | — |
| P0-087 | 0 | — |
| P0-088 | 0 | — |
| P0-089 | 0 | — |
| P0-090 | 0 | — |
| P0-091 | 0 | — |
| P0-092 | 0 | — |
| P0-093 | 0 | — |
| P0-094 | 0 | — |
| P0-095 | 0 | — |
| P0-096 | 0 | — |
| P0-097 | 0 | — |
| P0-098 | 0 | — |
| P0-099 | 2 | CA-A01、CA-A02 |
| P0-100 | 5 | CA-A10、CA-A11、CA-A12、CA-A13、CA-A14 |
| P0-101 | 1 | CA-A34 |
| P0-102 | 2 | CA-A35、CA-C22 |
| P0-103 | 2 | CA-M10、CA-M16 |
| P0-104 | 3 | CA-N01、CA-N02、CA-N03 |
| P0-105 | 2 | CA-N04、CA-N05 |
| P0-106 | 0 | — |
| P0-107 | 0 | — |
| P0-108 | 0 | — |
| P0-109 | 0 | — |
| P0-110 | 0 | — |
| P0-111 | 0 | — |
| P0-112 | 6 | CA-A32、CA-A75、CA-A76、CA-A77、CA-A78、CA-J21 |
| P0-113 | 10 | CA-C96、CA-C97、CA-C98、CA-C99、CA-C100、CA-C101、CA-C102、CA-C103、CA-C104、CA-J20 |
| P0-114 | 2 | CA-C104、CA-J19 |
| P0-115 | 2 | CA-N18、CA-N19 |
| P0-116 | 3 | CA-N47、CA-N48、CA-N49 |
| P1-001 | 0 | — |
| P1-002 | 4 | CA-A88、CA-N31、CA-N67、CA-N68 |
| P1-003 | 4 | CA-B07、CA-C52、CA-C54、CA-C55 |
| P1-004 | 0 | — |
| P1-005 | 17 | CA-A99、CA-A100、CA-A101、CA-A102、CA-A103、CA-A104、CA-A105、CA-A106、CA-A108、CA-A109、CA-A110、CA-A111、CA-A112、CA-A113、CA-A114、CA-A115、CA-A116 |
| P1-006 | 11 | CA-B21、CA-B22、CA-B23、CA-B24、CA-B25、CA-B26、CA-B27、CA-B28、CA-B29、CA-B30、CA-B31 |
| P1-007 | 7 | CA-A100、CA-A101、CA-A104、CA-B32、CA-B33、CA-B34、CA-B35 |
| P1-008 | 18 | CA-C62、CA-C63、CA-C64、CA-C65、CA-C66、CA-C67、CA-C68、CA-C69、CA-C70、CA-C71、CA-C72、CA-C73、CA-C74、CA-C81、CA-C82、CA-C83、CA-C84、CA-C85 |
| P1-009 | 3 | CA-A102、CA-F08、CA-F09 |
| P1-010 | 6 | CA-F13、CA-F14、CA-F16、CA-F18、CA-F19、CA-F20 |
| P1-011 | 3 | CA-F22、CA-F23、CA-N50 |
| P1-012 | 3 | CA-F31、CA-F32、CA-F33 |
| P1-013 | 7 | CA-F01、CA-F02、CA-F03、CA-F04、CA-F05、CA-F06、CA-F07 |
| P1-014 | 0 | — |
| P1-015 | 0 | — |
| P1-016 | 4 | CA-C80、CA-F30、CA-N64、CA-N65 |
| P1-017 | 0 | — |
| P1-018 | 0 | — |
| P1-019 | 0 | — |
| P1-020 | 0 | — |
| P1-021 | 0 | — |
| P1-022 | 0 | — |
| P1-023 | 0 | — |
| P1-024 | 0 | — |
| P1-025 | 3 | CA-B42、CA-B43、CA-B44 |
| P1-026 | 0 | — |
| P1-027 | 0 | — |
| P1-028 | 0 | — |
| P1-029 | 0 | — |
| P1-030 | 0 | — |
| P1-031 | 0 | — |
| P1-032 | 0 | — |
| P1-033 | 0 | — |
| P1-034 | 0 | — |
| P1-035 | 0 | — |
| P1-036 | 3 | CA-L12、CA-L13、CA-L34 |
| P1-037 | 5 | CA-L14、CA-L15、CA-L16、CA-L17、CA-M13 |
| P1-038 | 3 | CA-L03、CA-L18、CA-L19 |
| P1-039 | 0 | — |
| P1-040 | 0 | — |
| P1-041 | 4 | CA-A84、CA-A85、CA-A86、CA-A87 |
| P1-042 | 4 | CA-C35、CA-C36、CA-C37、CA-C38 |
| P1-043 | 4 | CA-C32、CA-C33、CA-I23、CA-N13 |
| P1-044 | 7 | CA-I24、CA-I25、CA-I26、CA-I27、CA-I28、CA-I29、CA-I31 |
| P1-045 | 3 | CA-I32、CA-I33、CA-I34 |
| P1-046 | 0 | — |
| P1-047 | 0 | — |
| P1-048 | 0 | — |
| P1-049 | 0 | — |
| P1-050 | 9 | CA-M19、CA-M20、CA-M21、CA-M23、CA-M24、CA-M29、CA-M30、CA-M37、CA-M38 |
| P1-051 | 11 | CA-L20、CA-L21、CA-L22、CA-M27、CA-M32、CA-M33、CA-M34、CA-M35、CA-M44、CA-M45、CA-M46 |
| P1-052 | 0 | — |
| P1-053 | 0 | — |
| P1-054 | 0 | — |
| P1-055 | 0 | — |
| P1-056 | 0 | — |
| P1-057 | 0 | — |
| P1-058 | 0 | — |
| P1-059 | 0 | — |
| P1-060 | 2 | CA-A27、CA-A28 |
| P1-061 | 9 | CA-A62、CA-A63、CA-A64、CA-A65、CA-A66、CA-A67、CA-A68、CA-A69、CA-B13 |
| P1-062 | 2 | CA-C28、CA-C31 |
| P1-063 | 10 | CA-A90、CA-M01、CA-M02、CA-M03、CA-M04、CA-M05、CA-M06、CA-M07、CA-M08、CA-M09 |
| P1-064 | 2 | CA-M48、CA-M49 |
| P1-065 | 0 | — |

未被任何上游条目命中的规格条目：97 条。

### 2.4 砍类别分布

| 砍掉的类别 | 条数 |
|---|---|
| CAO 记忆系统 | 82 |
| 决策平台与自动选模型 | 53 |
| CAO 全部界面 | 53 |
| 集群与远程执行 | 43 |
| Agent Plugin 市场 | 27 |
| 非 codex 的 provider | 20 |
| 上游发布链路 | 8 |
| tmux 终端后端 | 4 |
| herdr-app 后端 | 4 |

## 3. 口径说明

1. **判定优先级**：先看能否对上规格表「借鉴自」列的 CAO 源码位置（同一文件、同一行段算直接命中），对不上再按功能语义、域、规模档、验收方式判断；对不上的不硬凑，统一进「未处置」。
2. **砍类别条数与台账不一致是正常的**：台账的条数按 CAO 模块内编号枚举（如「CAO 记忆系统 36 条」只数 G01–G14、G18–G39），而同一能力在 CLI、HTTP、数据表里还有对应条目（`cao memory` 子命令、`/memory/*` 路由、`memory_*` 数据表）。本次按能力归属统一归到同一类别，所以每个类别的条数都比台账大。
3. **D-02 与 P1-061 的分工**：D-02 只覆盖 HTTP 侧的配置档路由（`/agents/profiles/*`）；CLI 侧 `cao profile` 命令族按规格表归 P1-061。两者边界是否合并，需要用户拍板时一并定。
4. **H01–H31 整族砍，但自研界面规格仍在**：P0-067~P0-073、P1-031~P1-035 是自研 Web 界面条目，它们的「借鉴自」虽然指向 CAO 的 `web/src/`，但上游前端本身仍按「CAO 全部界面」砍掉，不影响规格表里的留。
5. **两处上游行号与规格表引用对不上，已按语义归位**：P0-054 的借鉴行 `mcp_server/server.py:1114` 实际指向 `delete_terminal`，而 P0-054 的白话说明是「取回交接结果、看同组终端、改备注」，对应的是 B10、B11、B12，B09 删除终端另归 P0-037；P0-056 的借鉴行 `api/main.py:2344` 实际指向 OAuth 发现路由，而 P0-056 的白话说明是「健康检查与全局事件推送」，对应 C02、C03。
6. **待定项的落点**：D-01→A39，D-02→C13–C21 与 C23–C26，D-03→I30，D-04→I35–I39，D-05→C01、L01、L06。D-06~D-08 来自 LoopX 侧，在 CAO 上游没有对应条目。
