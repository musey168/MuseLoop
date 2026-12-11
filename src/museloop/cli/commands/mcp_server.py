"""CLI Agent Orchestrator 的 MCP 服务命令。"""

import click

from museloop.mcp_server.server import main as run_mcp_server


@click.command(name="mcp-server")
def mcp_server():
    """启动 MUSELOOP MCP 服务。

    需要 museloop-server 正在运行。
    """
    click.echo("正在启动 MUSELOOP MCP 服务……")
    run_mcp_server()
