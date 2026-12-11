"""CLI Agent Orchestrator 的关闭命令。"""

import click

from museloop.constants import API_BASE_URL
from museloop.utils import api_http


def _list_sessions():
    try:
        response = api_http.get(f"{API_BASE_URL}/sessions")
        response.raise_for_status()
        return response.json()
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"连接 museloop-server 失败：{e}")


def _delete_session(name):
    try:
        response = api_http.delete(f"{API_BASE_URL}/sessions/{name}")
        if response.status_code == 404:
            click.echo(f"会话 '{name}' 已被移除", err=True)
            return False
        if response.status_code == 409:
            raise click.ClickException(
                f"会话 '{name}' 的清理还没完成；等残留的 Grok 进程退出后重试关闭"
            )
        response.raise_for_status()
        try:
            payload = response.json()
        except ValueError:
            payload = {}
        if isinstance(payload, dict) and (payload.get("success") is False or payload.get("errors")):
            raise click.ClickException(
                f"会话 '{name}' 的清理还没完成；等残留的 Grok 进程退出后重试关闭"
            )
        return True
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"连接 museloop-server 失败：{e}")


@click.command()
@click.option("--all", "shutdown_all", is_flag=True, help="关闭所有 museloop 会话")
@click.option("--session", help="关闭指定的会话")
def shutdown(shutdown_all, session):
    """关闭会话并清理终端记录。

    立即执行，没有确认提示。

    需要 museloop-server 正在运行。
    """

    if not shutdown_all and not session:
        raise click.ClickException("必须指定 --all 或 --session")

    if shutdown_all and session:
        raise click.ClickException("--all 与 --session 不能同时使用")

    if shutdown_all:
        sessions = _list_sessions()
        sessions_to_shutdown = [s["name"] for s in sessions]
    else:
        sessions_to_shutdown = [session]

    if not sessions_to_shutdown:
        click.echo("没有找到可关闭的 museloop 会话")
        return

    for session_name in sessions_to_shutdown:
        try:
            if _delete_session(session_name):
                click.echo(f"✓ 已关闭会话 '{session_name}'")
        except click.ClickException as e:
            if not shutdown_all:
                raise
            click.echo(f"错误：{e.format_message()}", err=True)
