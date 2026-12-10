"""功能注册表命令（P0-095）。

独立模块，给 T03 的 ``cli/main.py`` 用 ``add_typer()`` 挂上去用：

    from museloop.cli.feature import app
    app.add_typer(feature_app, name="feature")

命令表见 ``docs/规格-接口.md`` 1.14：

* ``museloop feature list``            列出功能注册表
* ``museloop feature add <编号>``      登记一条功能，必须同时给验收命令
"""

from __future__ import annotations

import sqlite3
from contextlib import contextmanager
from pathlib import Path

import typer

from museloop.verify.context import DEFAULT_REGISTRY_DIR
from museloop.verify.generator import render_entry
from museloop.verify.registry import (
    CODE_RE,
    RegistryError,
    load_registry,
)

app = typer.Typer(
    help="功能注册表：一条功能 = 需求 + 验收命令 + 状态",
    no_args_is_help=True,
)


@contextmanager
def _打开库(库路径: Path):
    """开了状态库才读得到运行状态，没给库路径就只按登记目录列。"""
    if 库路径 is None or not Path(库路径).is_file():
        yield None
        return

    try:
        from museloop.adapters.db.connection import open_db

        连接 = open_db(Path(库路径))
    except ModuleNotFoundError:
        连接 = sqlite3.connect(str(库路径), isolation_level=None)
        连接.row_factory = sqlite3.Row
    try:
        yield 连接
    finally:
        连接.close()


@app.command("list")
def 列功能(
    状态: str = typer.Option(None, "--状态", help="只列某个状态：未跑 / 通过 / 失败"),
    登记目录: Path = typer.Option(DEFAULT_REGISTRY_DIR, "--登记目录", help="功能注册表目录"),
    库路径: Path = typer.Option(None, "--库路径", help="状态库路径，给了就带上运行状态"),
) -> None:
    """列出功能注册表：需求、验收命令、通过状态。"""
    try:
        登记项 = load_registry(登记目录)
    except RegistryError as 错:
        typer.secho("读不了：{}".format(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    if not 登记项:
        typer.secho("还没有登记任何功能", fg=typer.colors.YELLOW)
        return

    with _打开库(库路径) as 连接:
        状态表 = {}
        if 连接 is not None:
            for 行 in 连接.execute("SELECT feature_code, status FROM features"):
                状态表[行["feature_code"]] = 行["status"]

    for 项 in 登记项:
        当前状态 = 状态表.get(项.code, 项.status)
        if 状态 and 当前状态 != 状态:
            continue
        颜色 = {
            "通过": typer.colors.GREEN,
            "失败": typer.colors.RED,
        }.get(当前状态, typer.colors.YELLOW)
        typer.secho("{}  {}".format(项.code, 当前状态), fg=颜色, bold=True)
        typer.echo("    需求：{}".format(项.requirement))
        typer.echo("    验收命令：{}".format(项.acceptance_command))
        typer.echo("    批次：{}".format(项.batch))


@app.command("add")
def 登记功能(
    编号: str = typer.Argument(..., help="功能编号，形如 P0-095"),
    需求: str = typer.Option(None, "--需求", help="需求描述"),
    验收命令: str = typer.Option(None, "--验收命令", help="验收命令，退出码就是结论"),
    批次: str = typer.Option("第一批", "--批次", help="第一批 / 第二批"),
    依赖: list[str] = typer.Option(None, "--依赖", help="前置功能编号，可给多次"),
    登记目录: Path = typer.Option(DEFAULT_REGISTRY_DIR, "--登记目录", help="功能注册表目录"),
) -> None:
    """登记一条功能。必须同时给验收命令，缺失则失败。"""
    if not 需求 or not 需求.strip():
        typer.secho("登记项缺需求", fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)
    if not 验收命令 or not 验收命令.strip():
        typer.secho(
            "登记项缺验收命令：新增功能必须同时登记验收命令",
            fg=typer.colors.RED,
            err=True,
        )
        raise typer.Exit(code=1)
    if not CODE_RE.match(编号):
        typer.secho("编号不合法：{}：编号要形如 P0-095".format(编号), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)
    if 批次 not in ("第一批", "第二批"):
        typer.secho("批次不合法：{}：批次只能是 第一批 或 第二批".format(批次), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    登记目录 = Path(登记目录)
    登记目录.mkdir(parents=True, exist_ok=True)
    路径 = 登记目录 / "{}.yaml".format(编号)
    if 路径.exists():
        typer.secho("功能 {} 已经登记过了".format(编号), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    路径.write_text(
        render_entry(
            code=编号,
            requirement=需求.strip(),
            acceptance_command=验收命令.strip(),
            batch=批次,
            dependencies=list(依赖 or []),
        ),
        encoding="utf-8",
    )
    typer.secho("已登记 {}：{}".format(编号, 验收命令.strip()), fg=typer.colors.GREEN)


@app.command("check")
def 检查功能(
    登记目录: Path = typer.Option(DEFAULT_REGISTRY_DIR, "--登记目录", help="功能注册表目录"),
) -> None:
    """检查登记项是否合规。缺验收命令等不合规的登记项一条条报出来。"""
    from museloop.verify.check import 检查登记项

    try:
        问题表 = 检查登记项(登记目录)
    except RegistryError as 错:
        typer.secho("读不了：{}".format(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    if not 问题表:
        typer.secho("登记项全部合规", fg=typer.colors.GREEN)
        return

    typer.secho("有 {} 条登记项不合规：".format(len(问题表)), fg=typer.colors.RED, bold=True)
    for 项 in 问题表:
        typer.secho("  {}".format(项), fg=typer.colors.RED)
    raise typer.Exit(code=1)


if __name__ == "__main__":
    app()
