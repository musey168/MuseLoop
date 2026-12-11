"""MCP server command for CLI Agent Orchestrator CLI."""

import click

from museloop.mcp_server.server import main as run_mcp_server


@click.command(name="mcp-server")
def mcp_server():
    """Start the MUSELOOP MCP server.

    Requires a running museloop-server.
    """
    click.echo("Starting MUSELOOP MCP server...")
    run_mcp_server()
