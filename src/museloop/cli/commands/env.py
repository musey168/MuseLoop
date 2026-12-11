"""CLI Agent Orchestrator 的环境变量管理命令。"""

import click

from museloop.constants import MUSELOOP_ENV_FILE
from museloop.utils.env import (
    list_env_vars,
    load_env_vars,
    set_env_var,
    unset_env_var,
)


@click.group(name="env", invoke_without_command=True)
@click.pass_context
def env(ctx: click.Context) -> None:
    """管理 MUSELOOP 环境变量。"""
    if ctx.invoked_subcommand is None:
        click.echo(ctx.get_help())


@env.command("set")
@click.argument("key")
@click.argument("value")
def env_set(key: str, value: str) -> None:
    """设置一个受管的环境变量。"""
    set_env_var(key, value)
    click.echo(f"✓ 已设置 {key}（写入 {MUSELOOP_ENV_FILE}）")


@env.command("get")
@click.argument("key")
def env_get(key: str) -> None:
    """读取一个受管的环境变量。"""
    value = load_env_vars().get(key)
    if value is None:
        click.echo(f"错误：环境变量 '{key}' 不存在。", err=True)
        raise click.exceptions.Exit(1)

    click.echo(value)


@env.command("list")
def env_list() -> None:
    """列出受管的环境变量。"""
    env_vars = list_env_vars()
    if not env_vars:
        click.echo(f"{MUSELOOP_ENV_FILE} 中还没有设置任何环境变量")
        return

    for key, value in env_vars.items():
        click.echo(f"{key}={value}")


@env.command("unset")
@click.argument("key")
def env_unset(key: str) -> None:
    """取消一个受管的环境变量。"""
    unset_env_var(key)
    click.echo(f"✓ 已取消 {key}（{MUSELOOP_ENV_FILE}）")
