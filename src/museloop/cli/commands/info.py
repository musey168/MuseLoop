"""CLI Agent Orchestrator 的信息命令。"""

import os
import subprocess
from typing import Optional

import click

from museloop.clients.tmux import WEB_VIEW_OWNER_OPTION, web_view_owner
from museloop.constants import (
    DATABASE_FILE,
    SERVER_HOST,
    SERVER_PORT,
    SESSION_PREFIX,
)
from museloop.utils import api_http


def _read_view_owner(view_name: str) -> Optional[str]:
    """根据 owner 标记反查某个浏览器视图会话属于哪个智能体会话。"""
    try:
        result = subprocess.run(
            ["tmux", "show-options", "-v", "-t", f"={view_name}", WEB_VIEW_OWNER_OPTION],
            capture_output=True,
            text=True,
            check=True,
        )
    except (subprocess.CalledProcessError, FileNotFoundError):
        return None
    return result.stdout.strip() or None


@click.command()
def info():
    """显示当前会话的信息。"""
    try:
        # 显示数据库路径
        click.echo(f"数据库路径：{DATABASE_FILE}")

        # 尝试取当前会话名：
        # 1. 先看 MUSELOOP_SESSION_NAME 环境变量（herdr 后端会设置）
        # 2. 再退回 tmux display-message（tmux 后端可用）
        session_name = os.environ.get("MUSELOOP_SESSION_NAME")

        if not session_name:
            try:
                result = subprocess.run(
                    ["tmux", "display-message", "-p", "#S"],
                    capture_output=True,
                    text=True,
                    check=True,
                )
                session_name = result.stdout.strip()
            except (subprocess.CalledProcessError, FileNotFoundError):
                pass
            # 有浏览器终端正在展示这个智能体时，'#S' 可能给出它的私有视图会话
            # （caoweb-*），那个会话链接的是智能体的窗口。
            session_name = web_view_owner(session_name, _read_view_owner)

        if session_name and session_name.startswith(SESSION_PREFIX):
            try:
                # 调接口取会话详情
                url = f"http://{SERVER_HOST}:{SERVER_PORT}/sessions/{session_name}"
                response = api_http.get(url)

                if response.status_code == 200:
                    data = response.json()
                    terminals = data.get("terminals", [])
                    click.echo(f"会话 ID：{session_name}")
                    click.echo(f"活跃终端数：{len(terminals)}")
                else:
                    click.echo(f"会话 ID：{session_name}（警告：MUSELOOP 服务里找不到该会话）")
            except api_http.exceptions.RequestException:
                click.echo(f"会话 ID：{session_name}（警告：连不上 MUSELOOP 服务）")
        else:
            click.echo("当前不在任何 MUSELOOP 会话中。")

    except Exception as e:
        raise click.ClickException(str(e))
