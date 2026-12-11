# museloop 测试套件

本目录存放 museloop 的单元测试和集成测试。

## 前置准备

### 必需依赖

用 pip 安装所需依赖：

```bash
pip install pytest pytest-cov pytest-asyncio
```

或者装上全部开发依赖：

```bash
pip install -e ".[dev]"
```

### 安装本包

跑测试前，用可编辑模式装上本包：

```bash
cd museloop
pip install -e .
```

## 跑测试

### 跑全部测试

```bash
pytest test/
```

### 跑测试并输出详细日志

```bash
pytest test/ -v
```

### 跑测试并出覆盖率报告

```bash
pytest test/ --cov=src --cov-report=term-missing
```

### 跑指定测试文件

```bash
pytest test/providers/test_kiro_cli_unit.py -v
```

### 跑指定测试类

```bash
pytest test/providers/test_kiro_cli_unit.py::TestKiroCliProvider -v
```

### 跑指定测试方法

```bash
pytest test/providers/test_kiro_cli_unit.py::TestKiroCliProvider::test_init -v
```

### 跳过集成测试

集成测试要求本机装有对应的 CLI 工具。要跳过：

```bash
pytest test/ -v --ignore=test/providers/test_kiro_cli_integration.py
```

## 测试组织

```
test/
├── README.md                 # 本文件
├── api/                      # 接口测试
│   ├── test_inbox_messages.py
│   └── test_terminals.py
├── cli/                      # CLI 命令测试
│   ├── test_main.py
│   └── commands/
│       ├── test_flow.py
│       ├── test_init.py
│       ├── test_install.py
│       ├── test_launch.py
│       └── test_shutdown.py
├── clients/                  # 客户端测试
│   ├── test_database.py
│   └── test_tmux_send_keys.py
├── e2e/                      # 端到端测试（需要 museloop 服务在跑）
│   ├── conftest.py
│   ├── test_assign.py
│   ├── test_handoff.py
│   ├── test_send_message.py
│   └── test_supervisor_orchestration.py
├── mcp_server/               # MCP 服务测试
│   ├── test_handoff.py
│   ├── test_models.py
│   └── test_utils.py
├── models/                   # 模型测试
│   └── test_session.py
├── providers/                # provider 测试
│   ├── test_base_provider.py
│   ├── test_claude_code_unit.py
│   ├── test_codex_provider_unit.py
│   ├── test_antigravity_cli_unit.py
│   ├── test_kimi_cli_unit.py
│   ├── test_copilot_cli_unit.py
│   ├── test_kiro_cli_unit.py
│   ├── test_omp_unit.py
│   ├── test_provider_manager_unit.py
│   └── test_cursor_cli_unit.py
├── services/                 # 服务测试
│   ├── test_cleanup_service.py
│   ├── test_flow_service.py
│   ├── test_inbox_service.py
│   ├── test_session_service.py
│   └── test_terminal_service_full.py
└── utils/                    # 工具测试
    ├── test_agent_profiles.py
    ├── test_logging.py
    ├── test_template.py
    └── test_terminal.py
```

## 覆盖率目标

项目对核心模块的目标是 >90% 测试覆盖率。

### 当前覆盖情况（511 个测试通过）

**覆盖率 100% 的模块：**
- `cli/commands/` —— 全部 CLI 命令（flow、init、install、launch、shutdown）
- `constants.py` —— 配置常量
- `mcp_server/models.py`、`mcp_server/utils.py` —— MCP 模型和工具
- `models/` —— 全部 Pydantic 模型
- `providers/` —— 全部 provider 实现（claude_code、codex、antigravity_cli、kiro_cli、kimi_cli、copilot_cli、opencode_cli、omp、cursor_cli）
- `services/inbox_service.py`、`services/session_service.py` —— 核心服务
- `utils/` —— 全部工具模块（agent_profiles、logging、template、terminal）

**覆盖率 90%+ 的模块：**
- `cli/main.py`（93%）—— CLI 主入口
- `providers/manager.py`（96%）—— provider 管理器
- `services/terminal_service.py`（95%）—— 终端服务

### 覆盖率有限但有正当理由的文件

有些文件因为自身性质，测试覆盖有限：

| 模块 | 覆盖率 | 原因 |
|------|-------|------|
| **mcp_server/server.py** | 0% | 需要 MCP 协议运行环境。MCP 服务是独立进程，通过 MCP 协议通信。测试需要把整层 MCP 通信都 mock 掉，放在与真实 MCP 客户端的集成测试里做更合适。 |
| **clients/tmux.py** | ~30% | 要完整覆盖需要真实 tmux 会话。核心的 `send_keys` 行为（字面量模式、分块）已由 `test_tmux_send_keys.py` 做单元测试。建会话、抓历史这类操作用集成测试覆盖更合适。 |
| **api/main.py** | 44% | FastAPI 接口需要用 TestClient 和事件循环搭异步测试环境。接口同时碰数据库、tmux 会话和 provider，放在端到端集成测试里测更合适。 |
| **services/cleanup_service.py** | 20% | 后台清理服务跑在独立线程里，监控并清理过期会话。要测清理逻辑需要真实进程和真实会话状态。 |
| **services/flow_service.py** | 25% | 流程编排服务，管理复杂的多步智能体交互。需要复杂运行时状态，包括活跃会话、消息队列和 provider 实例。 |
| **clients/database.py** | 80% | 数据库操作有些边界情况（事务回滚、并发访问），不接真实数据库就很难测。核心 CRUD 都已覆盖。 |
| **providers/base.py** | 81% | 抽象基类，抽象方法必须由子类实现，抽象方法本身没法直接测。所有具体实现都是 100%。 |

## 写新测试

### 测试文件命名

- 单元测试：`test_<module_name>.py` 或 `test_<module_name>_unit.py`
- 集成测试：`test_<module_name>_integration.py`

### 测试类命名

```python
class TestClassName:
    """ClassName 的测试。"""

    def test_method_name(self):
        """测试某个具体方法或行为。"""
        pass
```

### 用 mock

多数单元测试用 mock 把被测代码隔离出来：

```python
from unittest.mock import MagicMock, patch

@patch("museloop.providers.kiro_cli.TmuxClient")
def test_with_mock(self, mock_tmux):
    mock_tmux_instance = MagicMock()
    mock_tmux.return_value = mock_tmux_instance
    # ... 测试代码
```

## 排查

### ModuleNotFoundError

看到 `ModuleNotFoundError: No module named 'museloop'`：

```bash
pip install -e .
```

### 找不到 pytest-cov

```bash
pip install pytest-cov
```

### provider 集成测试失败

集成测试要求对应的 provider CLI 工具已安装并完成认证。CLI 不可用时这些测试失败是预期的。
跳过方式（以 Kiro CLI 为例）：

```bash
pytest test/ --ignore=test/providers/test_kiro_cli_integration.py
```
