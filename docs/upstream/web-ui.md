# Web 界面

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 自带一个 Web 仪表盘，可以在浏览器里管理智能体、终端和流程。

![museloop Web UI](https://github.com/user-attachments/assets/e7db9261-62b1-4422-b9f5-6fe5f65bdea4)

## 什么时候需要 Node.js

预构建的 Web 界面被打包在 museloop 的 wheel 里（位于 `src/museloop/web_ui/`），所以普通的
`uv tool install` 就自带了全部所需。**使用 Web 界面不需要 Node.js，也不需要
`npm install`。**

只有在你想做下面这些事时，才需要 Node.js 22.22.2 或更高版本：

- 运行前端开发服务器以获得热重载开发（下面的方案 A），或
- 从源码重新构建产物。

只有命中上面之一才装 Node：

```bash
# macOS (Homebrew)
brew install node

# Ubuntu/Debian
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo bash -
sudo apt-get install -y nodejs

# Amazon Linux 2023 / Fedora
sudo dnf install nodejs22

# Verify
node --version   # 22.22.2 or higher
```

## 启动 Web 界面

### 方案 A：开发模式（热重载，两个终端）

```bash
# Terminal 1 — start the backend server
museloop-server

# Terminal 2 — start the frontend dev server
cd web/
npm install        # First time only
npm run dev        # Starts on http://localhost:5173
```

在浏览器里打开 http://localhost:5173。

### 方案 B：生产模式（单服务器，不需要 Vite）

构建好的 Web 界面被打包进 museloop 的 wheel，所以普通的 `uv tool install` 就自带了全部
所需。直接启动服务器即可：

```bash
museloop-server
```

在浏览器里打开 http://localhost:9889。

要从源码重新构建前端：

```bash
cd web/
npm install && npm run build   # Outputs to src/museloop/web_ui/
uv tool install . --reinstall
```

> **自定义主机/端口：** `museloop-server --host 0.0.0.0 --port 9889` 会把服务器暴露到
> 网络上。这么做之前请先阅读
> [网络配置与 PTY WebSocket 注意事项](configuration.md#网络network仅环境变量)。

## 访问远程机器

如果你把 museloop 跑在远程主机上（比如开发桌面机），用 SSH 转发端口：

```bash
# Dev mode (proxy both frontend and backend)
ssh -L 5173:localhost:5173 -L 9889:localhost:9889 your-remote-host

# Production mode (backend serves UI directly)
ssh -L 9889:localhost:9889 your-remote-host
```

然后在本地浏览器里打开同样的地址（localhost:5173 或 localhost:9889）。

## 功能

管理会话、派生智能体、浏览、安装（按名称、https:// URL 或本地 `.md` 文件）以及编写
智能体配置（从模板或从零创建、编辑、克隆、删除——每次写入前都有服务端校验）、创建定时
流程、配置智能体目录、与实时终端交互——全部在浏览器里完成。包含实时状态徽标、用于
智能体之间通信的收件箱、输出查看器和 provider 自动探测。

### 编辑智能体描述

在 Home 或 Agents 页面，用智能体描述旁边的铅笔图标进行编辑。
选 Save 或按 Enter 保存；选 Cancel 或按 Escape 丢弃草稿。保存空值或纯空白值会清空描述。
描述在刷新后依然保留。轮询更新和临时读取失败会保住已打开的草稿；删除选中的会话时，
当下一次轮询返回 `404` 会关闭它的详情面板。

编辑器会把行分隔符归一化为空格、去掉 C0/C1 控制字符（包括夹在中间的制表符），并在校验
64 个 Unicode 码点上限之前去掉首尾空白。编辑过长会显示错误并保留草稿。
创建默认值、清空和重试行为见[终端描述 API 契约](api.md#terminal-描述)。

### Workflows

Workflows 标签页列出已保存的 workflow。选一个就能校验它、运行它，并跟踪它的运行记录。
新建 workflow 会打开 workflow 构建器，它用来一步步搭出一个 YAML workflow：给每一步挑一个
智能体配置，填好该配置声明的参数，再写提示词。YAML workflow 还有 Edit 和 Delete。
CLI 和 MCP 工具只能写 Python workflow，所以构建器和 HTTP 路由是写 YAML 的唯一途径。见
[museloop Workflows](workflows.md)。

一步也可以声明自己返回什么。它的 Answer format 列出这一步返回的各个名字，每个名字带一个
类型：文本、整数、或 true / false。文本或整数的名字可以列出它的允许取值，用逗号分隔。
构建器会把这个列表写成这一步的 `output_schema`，所有名字都是必填，并展示一个示例答案，
比如 `{"verdict": "pass"}`。museloop 会要求智能体通过 `workflow_return` 工具按这个格式
返回答案。智能体的配置必须声明 `museloop-mcp-server`，该 server 提供这个工具。

第一步之后的每一步都有 Run this step，取值是 Always 或 Only if。选 Only if，构建器会
按步骤分组列出前面各步返回的每个名字，比如 `check › verdict`。然后选择怎么比较它、以及
比较的值。每个名字都提供 is 和 is not。整数名字还提供 is more than、is at least、
is less than 和 is at most。文本名字还提供 contains 和 does not contain，且匹配时忽略
大小写。带允许取值的名字会把这些取值列成清单，true / false 名字同样如此。构建器把所选
内容写成这一步的 `when`，
流程预览会把这一步的连线画成虚线，并在下面标出条件，比如 "if check.verdict is pass"。
重命名某一步或它的一个名字，会同步更新读取它的那些条件。见
[YAML 步骤字段：`when`](workflows.md#yaml-步骤字段when)。

每一步还有 Then，用来决定这一步之后运行往哪走。Go to a step 指向本步之后的某一步。
End the run 在这一步之后结束本次运行。Decide 把这一步变成一个判定：每个分支挑一个由
本步或更早步骤返回的名字、一个比较方式和一个值，以及条件成立时运行要走向的那一步。第一个
成立的分支获胜，所以顺序有意义。加 Otherwise 来兜住其他所有答案。除非某个分支覆盖了
一个名字的全部允许取值，否则判定必须带 Otherwise；而当某个分支读取了一个可能被跳过的
步骤时，判定总是需要 Otherwise。带 Only if 的步骤不能是判定。构建器把 Then 写成这一步的
`next`，流程预览把判定画成一个菱形，每个分支一条线。新步骤加在最后一个之后，而最后一个
原本就指向它。重命名某一步会更新所有指向它的 `next`。移除某一步时，原本指向它的步骤会
改为指向它原先指向的那一步。如果被移除的那一步是判定，这些步骤会要求你指定一个新目标。
见[规格格式版本](workflows.md#规格格式版本)。

要克隆一个已有 workflow，在 New workflow 顶部的 Clone from 里选它。只有存有 YAML
workflow 时才会出现 Clone from，它会按名字列出这些 YAML workflow。表单会用你选中的那个
workflow 的描述、输入和步骤填充自己，名字可以随便取，比如 `nightly-check-copy`，保存后
会新建一个 workflow，原来的保持不变。表单里已经有内容时，构建器会在替换之前先问一声。

表单旁边的 YAML 跟随表单变化，你也可以直接编辑它，在 New workflow 和 Edit 里都可以。
一旦手工改过 YAML，表单和流程预览就会暂停，Validate 和 Save 会按写下的 YAML 处理，
包括注释。Discard YAML edits 把表单还回来。Save 总是先在服务端校验 YAML，校验失败
就什么都不保存。

构建器顶部有一条说明，讲 YAML workflow 能做什么、不能做什么。它按顺序执行一串步骤，
一次一个。每一步都说明运行之后往哪走：到下面某一步、进入某条路径之间的判定、或者到
运行结束。某一步只有在更早步骤的答案匹配某个值时才运行。它不能循环、不能并行跑步骤、
不能基于多于一个比较做判定，也不能运行 `assign` 和 `send_message` 步骤。
这些请写 Python workflow。`assign` 和 `send_message` 你仍然可以选、可以保存。步骤编辑器
会把它们标为「尚未实现」，保存后的提示会说明在它们被实现之前运行会被拒绝，运行路由也
会拒绝它们。

构建器只会打开那种它能原样存回去而不丢数据的 YAML workflow。对其他 workflow，它会显示
文件路径以及阻碍编辑的字段。当 `output_schema` 是一个最多 32 个属性、全部必填、每个属性
为 `string`、`integer` 或 `boolean`、并可选带 `enum` 的对象时，它会作为这一步的 Answer
format 打开。当 `when` 是语法接受的单个比较时，它会作为这一步的 Run this step 打开。
其他形状都会阻止编辑，`engine` 和循环相关字段同样如此。请改用文本编辑器编辑该文件。
Workflows 标签页每次列出时都会重新读取 workflow 文件，所以重新打开标签页就能看到改动，
并用 Validate 检查它。

步骤编辑器会在参数值以空格开头或结尾时给出警告，比如 "This value starts with a space."。
它不会裁剪这个值，也不会阻止保存，因为那个空格可能正是你要的。

编辑一个已经有运行记录的 workflow 时，构建器会说明改动只对新的运行生效。已经开始的
运行（包括你恢复的那些）保持它们启动时的版本。恢复读取的是随运行一起保存的 workflow
副本，而不是文件。

#### 跟踪一次运行

Workflows 标签页打开时是它的首页视图。左栏是 workflow 库，你工作时它一直留在屏幕上：
New workflow、Upgrade all、一个搜索框（匹配名字和描述）、若干筛选项（All、Last run
failed、Needs upgrade、YAML 和 Python）、每个已保存的 workflow 及其上次运行时间和那次
运行的结局，还有 "Approve a plan id"。使用较旧规格格式的 workflow 会带上 Needs upgrade
徽标。已经不再保存的 workflow 的运行记录，或者从文件路径运行的记录，会出现在列表末尾的
Other runs 下。

选一个 workflow 会在右侧打开它。它的页头显示描述、YAML workflow 的 Edit 和 Delete，
以及一张小小的流程图。图是根据每一步的 `next` 画出来的：一步指向下一步、结束运行，或
构成一个判定。判定画成一个菱形，每个分支一条带标签的线，终止的路径画一条边指向
"Run ends" 标记。需要升级的 workflow 会显示一个禁用的 Run 按钮、原因以及 Upgrade 按钮；
Upgrade 对话框展示升级前后的文件并保存新格式。Upgrade all 会先给一步确认。它列出每个
文件、升级会丢弃哪些键以及文件里是否有注释（重写不会保留注释）。在你确认之前不会写入
任何东西，Cancel 也不会写。结果里再列出每个文件以及从中移除的键。点击流程图或按 F
可以打开完整流程。图下面的 Open flow 按钮作用相同。在完整流程里，What if 让你为条件
读取的每个字段挑一个值，并显示哪些步骤会运行；Run history 会点亮最近 5 次运行中某一次
走过的路径。对整数字段，What if 会在每个比较的两侧各给一个数字，比如 `items > 1` 会给
出 1 和 2。因为条件为假而被跳过的步骤仍留在点亮的路径上，因为运行会穿过它继续走向
它的 `next`。提示词读取了被跳过步骤答案的步骤也一样会被跳过。悬停某一步可以看它的
智能体、条件、提示词和参数，点击则让那张卡片保持打开。拖拽平移、滚轮缩放，Fit
则显示全部。在它下面是运行表单（输入、可选的 run id、Run workflow、Validate 和 View
spec）、来自其运行记录的四个数字（上次运行、运行次数、完成次数、典型耗时），以及最近
5 次运行。"Show all" 列出其余的。页面读取所有 workflow 最新的 500 次运行。超出时，这些
数字只统计这些运行：Runs 会显示一个「+」，比如 "120+"，而其中没有运行的 workflow 会说
"No recent runs" 而不是 "Never run"。每一行运行记录显示该次运行的状态、一段简短的 run
id、运行开始时间、运行了多久以及进展到哪一步，比如三步中的第二步会显示 "2 of 3"。
选中一次运行会打开它的运行页。从运行表单启动的运行也会打开运行页。

运行页填满标签栏下方的窗口。它左上角的 Workflows 按钮回到首页视图。旁边是 workflow
的名字和运行的状态。运行进行中时，状态图标会旋转并显示已经跑了多久，旁边提示 Live 或
Reconnecting。已结束的运行会显示 "Completed in 1 min 12 s"、Failed 或 Cancelled。右侧
在运行期间是 Cancel，对失败或已取消的运行是 Resume，还有 More，里面有 Export
diagnostics、Compare runs 和 Delete run。当 Resume 需要一次新的审批时（因为 workflow 在
方案被批准之后又变了），栏下方会出现一个提示，提供 Approve & resume。失败的运行也会在
那里显示失败详情：最后一步、失败的那次尝试、错误类型和终端。

左栏按运行顺序列出各步骤，以及运行进行到哪一步，比如 "Steps · 2 of 3"。它们之间的分隔
线在已完成的步骤下方是绿色，在正在运行的步骤下方是蓝色。每一步显示它的状态、名字、
耗时，以及它的智能体和 provider。已完成的步骤显示答案的前两行。正在运行的步骤会旋转
并计时，比如 "0:48"，还会显示第几次尝试，比如 "Attempt 1 of 2"，以及它的参数名。还没
开始的步骤会说明它在等哪一步，或者在它带 `when` 条件时显示 "Runs only if" 和该条件。
因条件而被跳过的步骤会说明这一点并给出条件，而已完成的运行会把它计入 "Steps · 3 of 3"。
因为提示词用到了被跳过步骤的答案而被跳过的步骤则会说明这一点。失败的步骤显示它的错误
类型和错误的第一行。如果你的系统要求减少动效，图标会保持静止，文字仍然说明每个步骤在
做什么。运行结束后，最后一个节点 Result 显示运行结果、报告文件和运行对比。在步骤下方
是运行开始时间、运行时长、run id 和它的 tier。

右侧控制台显示选中的步骤。运行进行中时，"Follow the running step" 是打开的：控制台
显示正在运行的步骤，并在下一步开始时切过去。选中别的步骤会关掉 Follow，再打开又会回到
正在运行的那一步。已结束的运行会打开失败的那一步，或者最后一个有答案的步骤。控制台
有四个标签页，Copy 复制你当前所在标签页的文字：

- **Terminal** 以纯文本显示该步骤的终端。步骤运行时，标签页显示 "Live"，每秒刷新
  一次，并说明它上次更新是几秒之前。浏览器标签页被隐藏时它会暂停。它是屏幕的只读抓取，
  标着 "Watch only"，所以你没法往智能体的终端里打字，也没法调整它的尺寸。视图保持在
  最新输出处，并显示 "Following the output"。当你往上滚去阅读时，它会停在你所在的位置，
  并提供 "Jump to latest"。步骤结束后，标签页改为显示该步骤保存下来的 transcript。
  museloop 在终端关闭时保存 transcript，并在 14 天（`RETENTION_DAYS`）后随终端的其他
  文件一起删除。超时或崩溃的步骤会保留终端，所以在那之前标签页会把它的屏幕显示为
  "Terminal still open"。既没有 transcript 也没有开着的终端时，标签页显示 "No
  transcript was saved for this step."。
- **Output** 显示该步骤的答案：结构化输出（如果步骤有的话）会以美化格式展示，否则显示
  智能体的最终答案。会有一个徽标说明答案是否被截断或是否做过脱敏。正在运行的步骤显示
  "Still running"。两者都没有的已完成步骤，比如来自较老 museloop 版本的运行中的步骤，
  会显示 "No answer was recorded"。
- **Params** 显示该步骤的参数，以及它的智能体、provider 和调用类型。它们来自当前的
  workflow 文件，所以运行开始后被改过的文件会显示新值，标签页也会说明这一点。
- **Events** 用朴素标签列出该步骤的事件。

正在运行的步骤默认打开 Terminal 标签页，已完成的步骤打开 Output 标签页。Result 节点
以同样方式显示最后一次答案：最后一个有输出的步骤的输出，并带上该步骤的名字，所以还没
跑到最后一步就停下的运行，仍然能看到各步骤说了什么。

控制台下方那一行显示运行最近的三个事件。"All N events" 会在右侧面板里打开完整时间线，
选中那三个事件之一会打开对应事件。时间线按顺序列出运行的事件。每一行显示本地时间、
所属步骤和一个朴素标签，比如 "Attempt 2 failed (timeout)" 或 "Step completed in 29 s"。
只有记录了结果的事件才带结果徽标。运行进行中时，选中项会跟着最新事件走，直到你手动
选了别的。Latest 会跳回最新事件并继续跟随。时间线下方的面板通过同一个实时视图和
transcript 显示所选事件的步骤，并在事件属于整个运行而非某个步骤时说明这一点。当日志
声明有事件缺失时，控制台下方那一行会说明有多少处缺口，时间线上也会逐个标出。

## 相关文档

- [web/README.md](../web/README.md)——前端架构与组件细节
- [docs/configuration.md](configuration.md)——智能体目录配置
- [docs/control-planes.md](control-planes.md)——Web 界面与 `museloop session`、`museloop-ops-mcp` 的分工
- [docs/kiro-crew.md](kiro-crew.md)——museloop Shelf，Kiro Crew 仪表盘里的一个会话页
