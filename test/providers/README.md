# Provider 测试

本目录存放各 provider 实现的测试套件。

## Provider 列表

### Kiro CLI Provider（默认）
Kiro CLI 集成（`kiro_cli`）的测试 —— 默认 provider。

## 测试结构

```
test/providers/
├── test_kiro_cli_unit.py       # Kiro CLI 单元测试（快，mock 掉）—— 默认 provider
├── test_claude_code_unit.py    # Claude Code 单元测试（快，mock 掉）
├── test_codex_provider_unit.py # Codex CLI 单元测试（快，mock 掉）
├── test_antigravity_cli_unit.py # Antigravity CLI 单元测试（快，mock 掉）
├── test_kimi_cli_unit.py       # Kimi CLI 单元测试（快，mock 掉）
├── test_copilot_cli_unit.py    # Copilot CLI 单元测试（快，mock 掉）
├── test_cursor_cli_unit.py     # Cursor CLI 单元测试（快，mock 掉）
├── test_opencode_cli_unit.py   # OpenCode CLI 单元测试（快，mock 掉）
├── test_omp_unit.py            # Oh My Pi provider 单元测试（快，mock 掉）
├── test_base_provider.py       # provider 抽象接口测试
├── test_tmux_working_directory.py # TmuxClient 工作目录测试
├── test_kiro_cli_integration.py # Kiro CLI 集成测试（慢，真的跑 Kiro CLI）
├── fixtures/                    # 测试夹具文件
│   ├── kiro_cli_*.txt          # Kiro CLI 夹具（默认 provider）
│   ├── codex_*.txt             # Codex CLI 夹具
│   ├── omp_*.txt               # OMP 17.2.10 采集的夹具
│   └── ...                      # 各 provider 的夹具
└── README.md
```

## 测试覆盖

### 集成测试（`test_kiro_cli_integration.py`）

集成测试用真实的 Kiro CLI 二进制对着 tmux 跑：

1. **真实 Kiro CLI 操作**
   - 初始化流程
   - 简单查询执行
   - 状态识别
   - 退出命令
   - 不同智能体配置档

2. **交接场景**
   - 交接过程中的状态流转
   - 消息完整性校验

3. **错误处理**
   - 非法会话处理
   - 会话不存在时的状态

**要求：**
- 必须装好 Kiro CLI（`kiro` 命令可用）
- Kiro CLI 必须已完成认证（已配置 museloop 凭据）
- 必须装 tmux 3.3+

## 跑测试

### 跑全部单元测试（推荐）
```bash
uv run pytest test/providers/test_kiro_cli_unit.py -v
```

### 跑单元测试并出覆盖率
```bash
uv run pytest test/providers/test_kiro_cli_unit.py --cov=src/museloop/providers/kiro_cli.py --cov-report=term-missing -v
```

### 跑集成测试（需要 Kiro CLI）
```bash
uv run pytest test/providers/test_kiro_cli_integration.py -v
```

### 跑全部测试
```bash
uv run pytest test/providers/ -v
```

### 按 marker 跑测试
```bash
# 只跑集成测试
uv run pytest test/providers/ -m integration -v

# 跳过集成测试（只跑单元测试）
uv run pytest test/providers/ -m "not integration" -v

# 只跑慢测试
uv run pytest test/providers/ -m slow -v
```

### 跑指定测试类
```bash
uv run pytest test/providers/test_kiro_cli_unit.py::TestKiroCliProviderStatusDetection -v
```

### 跑指定测试
```bash
uv run pytest test/providers/test_kiro_cli_unit.py::TestKiroCliProviderStatusDetection::test_get_status_idle -v
```

## 测试夹具

测试夹具是带正常 ANSI 转义序列的真实 Kiro CLI 终端输出。

### 夹具内容

- **kiro_cli_idle_output.txt** —— 只有提示符、还没有回复
- **kiro_cli_completed_output.txt** —— 带绿色箭头的完整回复
- **kiro_cli_processing_output.txt** —— 处理中的部分输出
- **kiro_cli_permission_output.txt** —— 权限请求提示
- **kiro_cli_error_output.txt** —— 错误消息输出
- **kiro_cli_complex_response.txt** —— 含代码块的多行回复
- **kiro_cli_handoff_successful.txt** —— 智能体之间交接成功
- **kiro_cli_handoff_error.txt** —— 交接失败并带错误消息
- **kiro_cli_handoff_with_permission.txt** —— 需要用户授权的交接

## CI/CD 集成

项目有多个 GitHub Actions 工作流，在 PR 和推送时运行：

### 综合工作流（`ci.yml`）
跑 `test/` 下的**全部测试**（不含 provider 集成测试），另加安全扫描：
- **单元测试**：Python 3.11、3.12 矩阵，带覆盖率
- **代码质量**：black、isort、mypy
- **安全扫描**：Trivy 漏洞扫描（CRITICAL/HIGH）
- **依赖审查**：PR 上的许可证和漏洞检查

### 各 provider 专属的 CI 任务（按路径触发）
`ci.yml` 里每个 provider 都有测试和 lint 任务，对应文件有改动时触发：

| CI 任务 | 测试 | 触发路径 |
|---|---|---|
| `provider-antigravity` | `test_antigravity_cli_*.py` | `providers/antigravity_cli.py`、`test/providers/test_antigravity_cli_*.py` |
| `provider-codex` | `test_codex_*.py` | `providers/codex.py`、`test/providers/test_codex_*.py` |
| `provider-claude` | `test_claude_code_*.py` | `providers/claude_code.py`、`test/providers/test_claude_code_*.py` |
| `provider-kiro` | `test_kiro_cli_*.py` | `providers/kiro_cli.py`、`test/providers/test_kiro_cli_*.py` |

每个任务都含单元测试（Python 3.11/3.12）和会拦住合并的 black/isort 检查；mypy 只作参考。

## 写新测试

### 单元测试模板

```python
@patch("museloop.providers.kiro_cli.tmux_client")
def test_new_feature(self, mock_tmux):
    """测试说明。"""
    # 准备 mock
    mock_tmux.get_history.return_value = "test output"

    # 建 provider
    provider = KiroCliProvider("test1234", "test-session", "window-0", "developer")

    # 执行测试
    result = provider.some_method()

    # 断言
    assert result == expected_value
```

### 集成测试模板

```python
def test_new_integration(self, kiro_cli_available, test_session_name, cleanup_session):
    """测试说明。"""
    # 建会话
    tmux_client.create_session(test_session_name, detached=True)
    window_name = "window-0"

    try:
        # 测试逻辑
        provider = KiroCliProvider("test1234", test_session_name, window_name, "developer")
        # ... 执行测试操作

        assert result == expected
    finally:
        # 清理
        tmux_client.kill_session(test_session_name)
```

## 排查

### 单元测试报导入错误
```bash
# 同步依赖（会装上全部必需依赖，含开发依赖）
uv sync
```

### 集成测试被跳过
- 确认 Kiro CLI 已安装：`which kiro`
- 确认 Kiro CLI 已完成认证（已配置 museloop 凭据）
- 确认 tmux 已安装：`which tmux`

### 覆盖率不到 100%
带缺失行报告跑一次：
```bash
uv run pytest test/providers/test_kiro_cli_unit.py --cov=src/museloop/providers/kiro_cli.py --cov-report=term-missing
```

## 维护

### Kiro CLI 输出格式变了

1. 更新 `fixtures/` 下相关的夹具文件
2. 跑测试验证：`uv run pytest test/providers/test_kiro_cli_unit.py -v`
3. 行为有变时同步更新集成测试

### 加新的 Kiro CLI 功能

1. 先补单元测试（TDD）
2. 在 `kiro_cli.py` 里实现
3. 补一个端到端验证的集成测试
4. 在本 README 里补上新测试的信息

## 交接测试

### 先理解下标问题

Kiro CLI provider 用下标提取法解析终端输出。测交接场景时必须先搞清这一点：

**它怎么工作：**
1. 正则在**带** ANSI 码的原始字符串里找出匹配位置（下标）
2. 用下标截取子串：`script_output[start_pos:end_pos]`
3. ANSI 码在**截取之后**才清理

**为什么重要：**
- 先剥 ANSI 码再找下标会让位置错乱
- 现在的实现是先找下标、再清理，顺序是对的
- 测试会验证这个行为在交接场景下仍然正确

### 交接测试覆盖

**单元测试（8 个）：**
- 交接成功的状态识别
- 交接成功的消息提取
- 交接失败的错误识别
- 交接失败的消息提取
- 带权限提示的交接
- 多行交接消息的保留
- 下标完整性校验
- ANSI 码清理校验

**集成测试（2 个）：**
- 真实交接过程的状态流转监控
- 实际执行交接时的消息完整性

### 跑交接测试

```bash
# 跑全部交接单元测试
uv run pytest test/providers/test_kiro_cli_unit.py::TestKiroCliProviderHandoffScenarios -v

# 跑交接集成测试
uv run pytest test/providers/test_kiro_cli_integration.py::TestKiroCliProviderHandoffIntegration -v

# 跑单个交接测试
uv run pytest test/providers/test_kiro_cli_unit.py::TestKiroCliProviderHandoffScenarios::test_handoff_indices_not_corrupted -v
```

## Claude Code Provider 测试

### 测试覆盖（`test_claude_code_unit.py`）

**33 个测试，覆盖：**

1. **初始化（7 个）**
   - 初始化成功（带 `wait_for_shell` 断言）
   - shell 超时处理
   - Claude Code 超时处理
   - 带智能体配置档初始化
   - 非法智能体配置档的错误处理
   - MCP 服务配置
   - 命令校验（`claude` 发给了 tmux）

2. **状态识别（10 个）**
   - 旧的 `>` 提示符下的 IDLE 状态
   - 新的 `❯` 提示符下的 IDLE 状态
   - 带 ANSI 码的终端输出下的 IDLE 状态
   - COMPLETED 状态（两种提示符都覆盖）
   - PROCESSING 状态
   - WAITING_USER_ANSWER 状态
   - ERROR 状态（空输出、无法识别的输出）
   - 带 `tail_lines` 参数的状态识别

3. **消息提取（5 个）**
   - 提取成功
   - 无匹配模式的错误
   - 空回复的错误
   - 多条回复（取最后一条）
   - 分隔符处理

4. **杂项（5 个）**
   - 退出命令、用于日志的空闲模式、清理
   - 构造 claude 命令（无配置档、带系统提示词）

5. **信任提示处理（6 个）**
   - 识别信任提示并自动确认（回车）
   - Claude 启动时没有信任提示（欢迎横幅）就提前返回
   - 提示和横幅都没出现时的超时处理
   - 空输出后紧跟信任提示的识别
   - 信任提示在 `get_status()` 里不被误判成 `WAITING_USER_ANSWER`
   - `initialize()` 与信任提示确认流程的集成

**覆盖率：** claude_code.py 的 100%

### 跑 Claude Code 测试

```bash
# 跑全部 Claude Code 单元测试
uv run pytest test/providers/test_claude_code_unit.py -v

# 带覆盖率
uv run pytest test/providers/test_claude_code_unit.py --cov=src/museloop/providers/claude_code.py --cov-report=term-missing -v

# 跑指定测试类
uv run pytest test/providers/test_claude_code_unit.py::TestClaudeCodeProviderInitialization -v
```

## Codex CLI Provider 测试

### 测试覆盖（`test_codex_provider_unit.py`）

**56 个测试，覆盖：**

1. **初始化（3 个）**
   - 初始化成功（预热 `echo ready` + 带 `--no-alt-screen --disable shell_snapshot` 的 codex）
   - shell 超时处理
   - Codex 超时处理

2. **命令构造（10 个）**
   - 不带智能体配置档的基础命令
   - 带智能体配置档的命令（注入 developer_instructions）
   - 系统提示词里的双引号转义
   - 面向 TOML/tmux 的换行转义
   - 通过 `-c mcp_servers.<name>.<field>` 注入 MCP 服务配置
   - 带环境变量的 MCP 服务
   - 系统提示词为空时的处理
   - 系统提示词为 None 时的处理
   - 智能体配置档加载失败（ProviderError）
   - 带智能体配置档的 initialize() 端到端

3. **状态识别 —— 标签格式（14 个）**
   - IDLE、COMPLETED、PROCESSING、WAITING_USER_ANSWER、ERROR 状态
   - 空输出处理
   - tail_lines 参数
   - 回滚区里的旧提示符（取底部 N 行）
   - 助手提到 error/approval 字样（不算误报）
   - 带状态栏的 TUI 输出（空闲和完成）
   - 信任提示识别

4. **状态识别 —— 项目符号格式（7 个）**
   - 用户输入 `›` 之后带 `•` 回复的 COMPLETED
   - 只有部分 `•` 输出（没有空闲提示符）的 PROCESSING
   - 用户发消息后没有 `•` 回复的 IDLE
   - `•` 回复里的代码块
   - 错误识别不被项目符号模式掩盖
   - 多轮 `•` 对话
   - 带 `•` 项目符号格式的 TUI 状态栏

5. **消息提取 —— 标签格式（4 个）**
   - 提取成功、复杂消息、缺标记、空回复

6. **消息提取 —— 项目符号格式（5 个）**
   - 单行 `•` 回复
   - 多行 `•` 回复（保留所有项目符号）
   - `•` 回复里的代码块
   - 多轮提取（只取最后一条回复）
   - 末尾没有空闲提示符时的提取

7. **杂项（5 个）**
   - 退出命令、用于日志的空闲模式、清理、末尾没有提示符时的提取

8. **信任提示处理（4 个）**
   - 识别信任提示并自动确认
   - 不需要信任提示（欢迎横幅）
   - 信任提示算作 WAITING_USER_ANSWER 状态
   - 信任提示与 initialize() 流程

**覆盖率：** codex.py 的 96%

### 跑 Codex 测试

```bash
# 跑全部 Codex CLI 单元测试
uv run pytest test/providers/test_codex_provider_unit.py -v

# 带覆盖率
uv run pytest test/providers/test_codex_provider_unit.py --cov=src/museloop/providers/codex.py --cov-report=term-missing -v

# 跑指定测试类
uv run pytest test/providers/test_codex_provider_unit.py::TestCodexBuildCommand -v
```

## Kiro CLI Provider 测试

### 跑 Kiro CLI 测试

```bash
# 跑全部 Kiro CLI 单元测试
uv run pytest test/providers/test_kiro_cli_unit.py -v

# 带覆盖率
uv run pytest test/providers/test_kiro_cli_unit.py --cov=src/museloop/providers/kiro_cli.py --cov-report=term-missing -v

# 跑指定测试类
uv run pytest test/providers/test_kiro_cli_unit.py::TestKiroCliProviderStatusDetection -v
```

注意：Kiro CLI 的单元测试用自己的采集夹具（`kiro_cli_*.txt`），下标提取的思路见
[交接测试](#交接测试)。

### 关键测试校验点

1. **下标完整性**：校验 ANSI 码不会破坏基于位置的提取
2. **消息完整性**：确保多行交接消息被完整捕获
3. **状态流转**：监控交接期间的状态变化（IDLE → PROCESSING → COMPLETED）
4. **错误处理**：覆盖交接失败的场景
5. **权限提示**：覆盖需要用户授权的交接

## TmuxClient send_keys 测试

`TmuxClient.send_keys` 方法的单元测试在 `test/clients/test_tmux_send_keys.py`。

**8 个测试，覆盖：**

1. **字面量模式（3 个）**
   - 文本分块使用 `literal=True`（避免 tmux 解释按键）
   - 最后的 `C-m`（回车）不按字面量发送
   - 带单引号的命令走字面量模式（原来的 bug 就是这个）

2. **分块（2 个）**
   - 长命令拆成多块
   - 短命令保持一整块

3. **正确性（1 个）**
   - 所有分块拼回原命令

4. **错误处理（2 个）**
   - 找不到会话
   - 找不到窗口

### 跑 TmuxClient 测试

```bash
uv run pytest test/clients/test_tmux_send_keys.py -v
```

## launch 命令测试

`launch` CLI 命令的单元测试在 `test/cli/commands/test_launch.py`。

**10 个测试，覆盖：**

1. **核心功能（4 个）**
   - 工作目录带进 API 参数
   - 自定义会话名
   - 无头模式（不 attach tmux）
   - 非法 provider 报错

2. **错误处理（2 个）**
   - RequestException（服务连不上）
   - 通用异常

3. **工作区访问确认（4 个）**
   - `claude_code` provider 会弹确认并被接受
   - 拒绝确认则取消启动
   - `--yolo` 跳过确认
   - 默认 provider（`kiro_cli`）同样要弹确认

**覆盖率：** launch.py 的 100%

### 跑 launch 测试

```bash
uv run pytest test/cli/commands/test_launch.py -v
```

## 测试质量指标

- **provider 单元测试数：** 约 200（覆盖所有 provider）
- **CLI 命令测试数：** 约 10
- **客户端单元测试数：** 约 20
- **集成测试数：** 9
- **测试总数：** 511
- **覆盖率：** 整体 84%；所有 provider 模块和 launch.py 都在 96%-100%
- **执行时间：** 单元测试 <5s，集成测试 <90s
- **测试类别：** 12 类（初始化、标签格式状态、项目符号格式状态、标签格式提取、项目符号格式提取、命令构造、模式、提示、交接、边界情况、tmux send_keys、工作区确认）
