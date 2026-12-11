# 工作目录支持

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 支持为智能体交接/委派操作指定工作目录。

## 配置

在 MCP 工具里开启工作目录参数：

```bash
export MUSELOOP_ENABLE_WORKING_DIRECTORY=true
```

## 行为

- **关闭时（默认）**：工作目录参数对工具不可见，智能体从主管的当前目录启动
- **开启时**：工具暴露 `working_directory` 参数，允许显式指定目录
- **默认目录**：主管智能体的当前工作目录（`cwd`）

## 通过 HTTP 接收操作者输入的路径

`POST /sessions`、`POST /sessions/{session_name}/terminals` 及其操作者形式
`POST /sessions/{session_name}/terminals:operator` 会在 `working_directory`
到达 tmux 之前先做归一化，所以从 WSL 上的浏览器粘贴过来的路径也能按原样生效：

| 输入 | 实际使用 |
|------|------|
| `"C:\Users\me\proj"`（资源管理器「复制为路径」） | `/mnt/c/Users/me/proj` |
| `C:/Users/me/proj` | `/mnt/c/Users/me/proj` |
| `~/proj` | `/home/me/proj` |
| `/home/me/scratch/../proj` | `/home/me/proj`（`scratch` 永远不会被创建） |
| `/home/me/new-proj`（不存在） | `400`，除非请求带上 `create_working_directory=true`（见下文） |

相对路径、指向不存在的用户的 `~user`、已存在但不是目录的东西（文件、FIFO、socket
或设备）、未挂载在 `/mnt` 下的 Windows 盘符、`..` 会跳出该盘符的 Windows 路径、
以及超过文件系统 255 字节上限的目录名，都会以 `400` 拒绝，并给出用大白话写的
`detail`。

### 创建不存在的目录

默认情况下，`working_directory` 不存在会得到 `400`：目录必须已经存在，这是所有调用方
一直以来的行为。

想要创建的请求要自己说明——在上面三条创建路径中的任意一条上加
`create_working_directory=true` 查询参数。谁会传这个参数：

| 调用方 | 是否传 | 目录不存在时的含义 |
|--------|----------|--------------------------------|
| 仪表盘的启动表单和「Add Agent」按钮 | 会传，只要操作者填了路径 | 操作者选了一个还不存在的文件夹，把它创建出来 |
| MCP 的 `handoff` 与 `assign` 工具 | **不传** | 文档里写的「必须已存在」式拒绝：一个智能体能读懂并纠正的 `400` |
| 其他 HTTP 客户端 | 只在明确要求时才传 | 默认必须已存在，除非主动选择加入 |

这个划分是刻意为之，不是疏忽。否则一个智能体在允许的父目录下把带拼写错误的路径
发过来，就会凭空生成一棵空目录树、在里面启动一个 worker，然后报告成功；快速失败
能把同样的拼写错误变成一个可纠正的错误。而操作者在文件夹输入框里打字是在提出请求，
不是在犯错。

当请求确实选择加入时，不存在的目录仍要按本页其余部分同一套路径策略来判断——最近的
已存在祖先不能是被封禁的系统目录，所以 `/tmp/new-proj` 和 `/etc/new-proj` 都会被
拒绝——并且只在会话或终端真正创建的那一刻才创建，且是在所有可能拒绝该请求的检查
之后（名称校验、会话重复、会话不存在、终端数量上限、委派上限）：被拒绝的请求不会
留下任何痕迹。创建受深度上限约束；而操作系统无法创建的目录（父级是个文件、无法
穿越、只读文件系统）返回 `400`，不是 `500`。

## 用法示例

在 `MUSELOOP_ENABLE_WORKING_DIRECTORY=true` 下：

```python
# Handoff to agent in specific package directory
result = await handoff(
    agent_profile="developer",
    message="Fix the bug in UserService.java",
    working_directory="/workspace/src/MyPackage"
)

# Assign task with specific working directory
result = await assign(
    agent_profile="reviewer",
    message="Review the changes in the authentication module",
    working_directory="/workspace/src/AuthModule"
)
```

## 路径校验与安全

所有工作目录路径在使用前都会做规范化与校验。路径通过 `os.path.realpath` 解析，
以归一化符号链接和 `..` 序列。

### 允许的目录

- 用户的家目录及其任意子目录（`~/projects/foo`）
- 外部卷和挂载点（例如 `/Volumes/workplace/project`）
- 自定义路径，例如 `/opt/projects`、NFS 挂载、公司开发桌面
- 任何**不是**被封禁系统路径的真实目录（见下文）

### 被封禁（不安全）的目录

两条规则，作用于符号链接和 `..` 解析之后的路径：

- **整棵子树。** 这些路径之下任意深度的东西都不接受：
  `/etc`、`/proc`、`/sys`、`/dev`、`/boot`、`/root`、`/bin`、`/sbin`、
  `/usr/bin`、`/usr/sbin`、`/lib`、`/lib64`、`/usr/lib`、`/usr/lib64`、
  `/var/spool/cron`，以及在 macOS 上的 `/private/etc`。`/usr/lib*` 这几条在
  usr-merged 的 Linux 上很关键，因为那里 `/lib` 会解析到 `/usr/lib`。`/root`
  被整棵封掉是因为它的 dotfile（`.ssh/authorized_keys`、`.bashrc`）是任何能访问
  以 root 身份运行的 museloop-server API 的人的持久化后门；这种部署会把项目放在
  别处（`/workspace`、`/srv`）。有一条例外：`/dev/shm` 这个 tmpfs 临时区仍然允许。
- **只禁根目录本身。** 这些目录作为目录本身会被拒绝，但它们的子目录仍然允许，
  因为项目和临时目录本来就该住在那里：`/`、`/tmp`、`/var`，以及 macOS 上的
  `/private/var` 和 `/private/tmp`。

### 符号链接处理

符号链接在校验时会被解析。指向被封禁系统路径的符号链接（例如 `~/escape` ->
`/etc`）在解析后被拒绝。

## 为什么默认关闭？

当 `working_directory` 参数对智能体可见时，它们可能凭空臆造或错误推断目录路径，
而不是使用默认值（当前工作目录）。默认关闭可以避免这种行为出现在不需要显式控制
目录的用户身上。如果你的工作流确实需要把任务委派到特定目录，就开启这个特性，
并在智能体指令里给出明确的路径。
