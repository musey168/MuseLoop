"""实验性的只读远程 MUSELOOP 前置条件检查。"""

from __future__ import annotations

import json

import click

from museloop.services.remote.checks import check_box, check_json
from museloop.services.remote.registry import (
    RemoteBox,
    RemoteConfigError,
    list_boxes,
    load,
    remove,
    save,
)


@click.group()
def remote() -> None:
    """注册并检查实验性的远程 MUSELOOP 机器。"""


@remote.command("add")
@click.argument("box")
@click.option("--instance-id", required=True)
@click.option("--region", required=True)
@click.option("--profile", required=True)
@click.option("--mode", type=click.Choice(["herdr", "tmux"]), default="herdr", show_default=True)
@click.option("--user")
def add(box: str, instance_id: str, region: str, profile: str, mode: str, user: str | None) -> None:
    """在本地注册一台远程 MUSELOOP 机器。"""
    try:
        remote_box = RemoteBox(box, instance_id, region, profile, mode, user or "")
        save(remote_box)
    except RemoteConfigError as exc:
        raise click.UsageError(str(exc)) from exc
    click.echo(f"已添加远程机器 '{remote_box.name}'。")


@remote.command("list")
def list_cmd() -> None:
    """列出本地已注册的远程 MUSELOOP 机器。"""
    boxes = list_boxes()
    if not boxes:
        click.echo("还没有注册任何远程机器。")
        return
    for box in boxes:
        click.echo(
            f"{box.name}\t{box.instance_id}\t{box.region}\t{box.aws_profile}\t{box.mode}\t{box.user}"
        )


@remote.command("remove")
@click.argument("box")
def remove_cmd(box: str) -> None:
    """删除本地的远程 MUSELOOP 机器注册。"""
    try:
        remove(box)
    except RemoteConfigError as exc:
        raise click.UsageError(str(exc)) from exc
    click.echo(f"已删除远程机器 '{box}'。")


@remote.command("check")
@click.argument("box")
@click.option("--json", "as_json", is_flag=True, help="以机器可读的 JSON 输出检查结果。")
def check_cmd(box: str, as_json: bool) -> None:
    """只读的前置条件检查，不会改动本机或远程机器。"""
    try:
        checks = check_box(load(box))
    except RemoteConfigError as exc:
        raise click.UsageError(str(exc)) from exc
    if as_json:
        click.echo(json.dumps(check_json(checks), sort_keys=True))
    else:
        for result in checks:
            click.echo(result.rendered())
    if any(result.status == "FIX" for result in checks):
        raise click.exceptions.Exit(1)
