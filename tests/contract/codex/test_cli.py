"""P0-022 ~ P0-027：命令行层的挂载与可用性。

真挂载、真跑 Typer 命令、真 SQLite 库，不用桩后端。
"""

from __future__ import annotations

import json

import pytest
import typer
from typer.testing import CliRunner

from museloop.cli.agent import app as agent_app
from museloop.cli.provider import app as provider_app

pytestmark = pytest.mark.contract


@pytest.fixture
def 根命令() -> typer.Typer:
    """挂上 provider 与 agent 的根命令（与 T03 的挂载方式一致）。"""
    根 = typer.Typer()
    根.add_typer(provider_app, name="provider")
    根.add_typer(agent_app, name="agent")
    return 根


@pytest.fixture
def 跑命令(根命令):
    跑手 = CliRunner()

    def _跑(*参数: str):
        return 跑手.invoke(根命令, list(参数))

    return _跑


# --- P0-022：命令行能列出编程助手 ---


def test_P0_022_命令行列出编程助手(跑命令):
    结果 = 跑命令("provider", "list", "--格式", "json")
    assert 结果.exit_code == 0
    清单 = json.loads(结果.stdout)
    assert 清单[0]["二进制"] == "codex"
    assert 清单[0]["是否已安装"] is True


# --- P0-023：命令行能打印行为契约 ---


def test_P0_023_命令行打印契约(跑命令):
    结果 = 跑命令("provider", "contract", "--格式", "json")
    assert 结果.exit_code == 0
    条款 = [项["条款"] for 项 in json.loads(结果.stdout)]
    assert "工具落地" in 条款
    assert "投递MCP" in 条款


# --- P0-024：命令行能查到工具落地方式 ---


def test_P0_024_命令行查工具落地方式(跑命令):
    结果 = 跑命令("provider", "capabilities", "codex", "--格式", "json")
    assert 结果.exit_code == 0
    数据 = json.loads(结果.stdout)
    落地 = {项["工具"]: 项 for 项 in 数据["工具落地"]}
    assert 落地["shell_tool"]["落地方式"]
    assert 数据["能力"]["非交互执行"] is True


def test_P0_024_关不掉的工具命令行照实说(跑命令):
    """关不掉的工具，命令行不能假装关上了。"""
    结果 = 跑命令("provider", "allow", "codex", "apply_patch", "--拒绝")
    assert 结果.exit_code == 1
    assert "没有开关" in 结果.output


# --- P0-025：命令行能把 MCP 配置投递出去 ---


def test_P0_025_命令行投递mcp(跑命令):
    结果 = 跑命令(
        "provider", "mcp", "codex", "probe",
        "--命令", "/bin/echo",
        "--命令", "hi",
    )
    assert 结果.exit_code == 0
    assert "mcp_servers.probe.command=/bin/echo" in 结果.output


def test_P0_025_命令行投递mcp拒非法服务名(跑命令):
    结果 = 跑命令("provider", "mcp", "codex", "探针", "--命令", "/bin/echo")
    assert 结果.exit_code == 1
    assert "ASCII" in 结果.output


# --- P0-026：命令行能注册智能体并按会话号解析 ---


def test_P0_026_命令行注册智能体(跑命令, tmp_path):
    库 = str(tmp_path / "museloop.db")
    结果 = 跑命令(
        "agent", "register", "审阅员",
        "--宿主", "codex",
        "--会话", "sid-001",
        "--库路径", 库,
    )
    assert 结果.exit_code == 0, 结果.output
    assert "已登记智能体 审阅员" in 结果.output

    列出 = 跑命令("agent", "list", "--库路径", 库, "--格式", "json")
    assert 列出.exit_code == 0
    清单 = json.loads(列出.stdout)
    assert 清单[0]["名字"] == "审阅员"
    assert 清单[0]["会话号"] == "sid-001"


def test_P0_026_命令行注册重名被拒(跑命令, tmp_path):
    库 = str(tmp_path / "museloop.db")
    参数 = (
        "agent", "register", "审阅员",
        "--宿主", "codex",
        "--会话", "sid-001",
        "--库路径", 库,
    )
    assert 跑命令(*参数).exit_code == 0
    重来 = 跑命令(*参数)
    assert 重来.exit_code == 1
    assert "已存在" in 重来.output


# --- P0-027：命令行能列宿主类型、解析宿主类型 ---


def test_P0_027_命令行列出宿主类型(跑命令):
    结果 = 跑命令("agent", "hosts", "--格式", "json")
    assert 结果.exit_code == 0
    标识 = [项["标识"] for 项 in json.loads(结果.stdout)]
    assert "codex" in 标识
    assert "manual" in 标识
    assert "other-agent" in 标识


def test_P0_027_命令行解析宿主类型(跑命令):
    结果 = 跑命令("agent", "resolve", "cod", "--格式", "json")
    assert 结果.exit_code == 0
    assert json.loads(结果.stdout)["宿主类型"] == "codex"


def test_P0_027_命令行解析未知宿主类型被拒(跑命令):
    结果 = 跑命令("agent", "resolve", "压根没有的助手")
    assert 结果.exit_code == 1
    assert "未知宿主类型" in 结果.output


# --- P0-021：命令行生成的激活包可跑 ---


def test_P0_021_命令行生成激活包(跑命令, tmp_path):
    结果 = 跑命令("provider", "onboard", "codex", "--工作目录", str(tmp_path))
    assert 结果.exit_code == 0
    assert "codex --no-daemon --no-alt-screen" in 结果.output
    assert "命令行保持可见：是" in 结果.output


def test_P0_021_已装codex时不给安装引导(跑命令, tmp_path):
    """本机装了 codex，就不该再教人怎么装。"""
    from museloop.adapters.codex.codex import CodexProvider

    激活包 = CodexProvider().生成激活包(str(tmp_path))
    assert 激活包.安装引导 == ""


def test_P0_021_没装codex时给安装引导(tmp_path):
    """没装时给装法。"""
    from museloop.adapters.codex.codex import CodexProvider

    激活包 = CodexProvider(二进制="压根没装-codex").生成激活包(str(tmp_path))
    assert "brew install codex" in 激活包.安装引导

