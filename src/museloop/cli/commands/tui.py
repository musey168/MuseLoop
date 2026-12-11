"""`museloop tui` —— TUI 已移除，本项目只提供 Web 界面。

保留这个命令条目只是为了在有人敲 `museloop tui` 时给出明确提示，而不是报「未知命令」。
"""

import click



@click.command(name="tui")
def tui():
    """【已移除】本项目不提供终端界面（TUI）。"""
    raise click.ClickException("TUI 已移除：museloop 只提供 Web 界面，请启动服务后在浏览器里操作。")
