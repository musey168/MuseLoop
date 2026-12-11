"""CLI Agent Orchestrator 的终端命令。"""

import json
import os

import click

from museloop.backends.registry import get_backend
from museloop.constants import API_BASE_URL, TERMINAL_LOG_DIR
from museloop.utils import api_http
from museloop.utils.terminal import sync_backend_from_server


@click.group()
def terminal():
    """管理 MUSELOOP 终端。

    需要 museloop-server 正在运行。

    \b
    示例：
      museloop terminal restore 1a2b3c4d
    """


@terminal.command("restore")
@click.argument("terminal_id")
def restore(terminal_id: str):
    """用快照恢复一个已删除的终端。

    在原会话里按原工作目录开一个普通 shell 窗口，并把保存的回滚历史载入该面板。
    原会话必须仍然存在。

    需要 museloop-server 正在运行。
    """
    snapshot_path = TERMINAL_LOG_DIR / f"{terminal_id}.snapshot.json"
    scrollback_path = TERMINAL_LOG_DIR / f"{terminal_id}.scrollback"

    if not snapshot_path.exists():
        raise click.ClickException(f"终端 {terminal_id} 没有快照")

    try:
        snapshot = json.loads(snapshot_path.read_text(encoding="utf-8"))
    except Exception as e:
        raise click.ClickException(f"读取快照失败：{e}")

    session_name = snapshot["session_name"]
    working_directory = snapshot.get("working_directory")
    original_window = snapshot.get("window_name", terminal_id)

    # 校验会话仍然存在
    try:
        response = api_http.get(f"{API_BASE_URL}/sessions/{session_name}")
        if response.status_code == 404:
            raise click.ClickException(f"会话 '{session_name}' 已不存在，无法恢复。")
        response.raise_for_status()
    except api_http.exceptions.ConnectionError:
        raise click.ClickException("连接 museloop-server 失败")

    # 在已有会话里开一个普通窗口（不带智能体）
    # 把回滚历史文件当作初始命令：cat 先把它打印出来，随后 exec 用用户的登录 shell
    # 替换 cat（tmux-resurrect 的做法）。
    window_name = f"restored-{original_window}"
    login_shell = os.environ.get("SHELL", "bash")

    if scrollback_path.exists():
        window_shell = f"cat '{scrollback_path}'; exec {login_shell} -l"
    else:
        window_shell = f"exec {login_shell} -l"

    try:
        sync_backend_from_server()
        get_backend().create_window(
            session_name,
            window_name,
            terminal_id,
            working_directory,
            window_shell=window_shell,
        )
    except Exception as e:
        raise click.ClickException(f"创建窗口失败：{e}")

    click.echo(f"已把终端 {terminal_id} 恢复为会话 '{session_name}' 里的窗口 '{window_name}'")
    click.echo(f"原智能体：{snapshot.get('agent_profile', '无')} | 原窗口：{original_window}")
    if working_directory:
        click.echo(f"工作目录：{working_directory}")
