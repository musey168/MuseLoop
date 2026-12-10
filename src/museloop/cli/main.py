"""Typer 根命令与全局选项（P0-065）。

全局选项：`--注册表`、`--运行时根`、`--输出`。
后续子命令都挂在这棵命令树上，别的票在自己的文件域里加文件即可。
"""

from __future__ import annotations

import json
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Annotated, Any

import click
import typer

from museloop import __version__
from museloop.cli.帮助 import 中文档, 中文组, 接管错误输出

输出格式选项 = Annotated[
    str,
    typer.Option(
        "--输出",
        metavar="json|text",
        help="输出格式，默认 text",
    ),
]


@dataclass
class 全局选项:
    """全局选项的取值。"""

    注册表: Path | None
    运行时根: Path
    输出格式: str


def 建应用() -> typer.Typer:
    """建 Typer 根命令。"""
    应用 = typer.Typer(
        cls=中文组,
        name="museloop",
        help="museloop：本地优先的智能体控制面。把活派给终端里的编程助手，收回结果，汇总成可验收的证据。",
        no_args_is_help=True,
        add_completion=False,
        context_settings={"help_option_names": ["--帮助", "--help"]},
    )

    @应用.callback(invoke_without_command=True)
    def 根命令(
        ctx: typer.Context,
        注册表: Annotated[
            Path | None,
            typer.Option("--注册表", metavar="路径", help="注册表文件位置，默认在状态根目录下"),
        ] = None,
        运行时根: Annotated[
            Path | None,
            typer.Option("--运行时根", metavar="路径", help="状态根目录，可用环境变量 MUSELOOP_HOME 覆盖"),
        ] = None,
        输出格式: 输出格式选项 = "text",
        版本: Annotated[
            bool,
            typer.Option("--version", "--版本", is_eager=True, help="打印版本号"),
        ] = False,
    ) -> None:
        """根命令：只解析全局选项，具体活儿交给子命令。"""
        if 版本:
            typer.echo(f"museloop {__version__}")
            raise typer.Exit()
        if 输出格式 not in {"text", "json"}:
            raise typer.BadParameter("输出格式只能是 json 或 text", param_hint="--输出")
        from museloop.paths import 解析注册表, 解析状态根

        根 = 解析状态根(运行时根)
        ctx.obj = 全局选项(
            注册表=解析注册表(注册表, 状态根=根),
            运行时根=根,
            输出格式=输出格式,
        )
        if ctx.invoked_subcommand is None:
            typer.echo(ctx.get_help())

    @应用.command("版本", help="打印版本号")
    def 版本命令() -> None:
        typer.echo(f"museloop {__version__}")

    @应用.command("init", help="初始化本地状态库与全部目录")
    def 初始化(
        ctx: typer.Context,
        目录: Annotated[
            Path | None,
            typer.Option("--目录", metavar="路径", help="状态根目录，默认用全局选项或环境变量"),
        ] = None,
    ) -> None:
        from museloop.cli.admin import 执行初始化

        执行初始化(ctx.obj, 目录)

    @应用.command("install", help="按名称或路径安装一个配置档")
    def 安装(
        ctx: typer.Context,
        名称或路径: Annotated[str, typer.Argument(help="配置档名称或路径")],
        强制: Annotated[bool, typer.Option("--强制", help="已安装过就覆盖")] = False,
    ) -> None:
        from museloop.cli.admin import 执行安装

        执行安装(ctx.obj, 名称或路径, 强制=强制)

    配置档应用 = typer.Typer(cls=中文组, help="配置档：安装、列表", no_args_is_help=True)
    应用.add_typer(配置档应用, name="profile")

    @配置档应用.command("list", help="列出已安装配置档")
    def 列配置档(ctx: typer.Context) -> None:
        from museloop.cli.config import 执行列配置档

        执行列配置档(ctx.obj)

    环境变量应用 = typer.Typer(cls=中文组, help="交给编程助手的环境变量", no_args_is_help=True)
    应用.add_typer(环境变量应用, name="env")

    @环境变量应用.command("set", help="写入一个环境变量")
    def 设环境变量(
        ctx: typer.Context,
        键: Annotated[str, typer.Argument(help="环境变量名")],
        值: Annotated[str, typer.Argument(help="环境变量的值")],
    ) -> None:
        from museloop.cli.config import 执行设环境变量

        执行设环境变量(ctx.obj, 键, 值)

    @环境变量应用.command("list", help="列出环境变量")
    def 列环境变量(ctx: typer.Context) -> None:
        from museloop.cli.config import 执行列环境变量

        执行列环境变量(ctx.obj)

    @环境变量应用.command("unset", help="删除一个环境变量")
    def 删环境变量(
        ctx: typer.Context,
        键: Annotated[str, typer.Argument(help="环境变量名")],
    ) -> None:
        from museloop.cli.config import 执行删环境变量

        执行删环境变量(ctx.obj, 键)

    配置应用 = typer.Typer(cls=中文组, help="读写本地配置", no_args_is_help=True)
    应用.add_typer(配置应用, name="config")

    @配置应用.command("list", help="列出全部配置项及当前值")
    def 列配置(ctx: typer.Context) -> None:
        from museloop.cli.config import 执行列配置

        执行列配置(ctx.obj)

    @配置应用.command("get", help="读一项配置")
    def 读配置(
        ctx: typer.Context,
        键: Annotated[str, typer.Argument(help="配置项名")],
    ) -> None:
        from museloop.cli.config import 执行读配置

        执行读配置(ctx.obj, 键)

    @配置应用.command("set", help="改一项配置，改完重启仍生效")
    def 改配置(
        ctx: typer.Context,
        键: Annotated[str, typer.Argument(help="配置项名")],
        值: Annotated[str, typer.Argument(help="配置项的新值")],
    ) -> None:
        from museloop.cli.config import 执行改配置

        执行改配置(ctx.obj, 键, 值)

    @配置应用.command("path", help="打印配置与状态根目录的实际位置")
    def 配置路径(ctx: typer.Context) -> None:
        from museloop.cli.config import 执行配置路径

        执行配置路径(ctx.obj)

    @配置应用.command("migrate", help="旧格式配置文件迁移到新格式")
    def 迁移配置(ctx: typer.Context) -> None:
        from museloop.cli.config import 执行迁移配置

        执行迁移配置(ctx.obj)

    @应用.command("serve", help="启动常驻状态服务")
    def 服务(
        ctx: typer.Context,
        端口: Annotated[int | None, typer.Option("--端口", metavar="n", help="监听端口")] = None,
        主机: Annotated[str | None, typer.Option("--主机", metavar="地址", help="监听地址")] = None,
    ) -> None:
        from museloop.cli.admin import 执行服务

        执行服务(ctx.obj, 端口=端口, 主机=主机)

    return 应用


应用 = 建应用()


def 运行() -> None:
    """命令行入口。"""
    接管错误输出()
    try:
        应用(standalone_mode=True)
    except KeyboardInterrupt:
        typer.echo("已中断。", err=True)
        sys.exit(130)


def 输出(选项: 全局选项 | None, 数据: Any, 文本: str) -> None:
    """按输出格式打印结果。"""
    if 选项 is not None and 选项.输出格式 == "json":
        typer.echo(json.dumps(数据, ensure_ascii=False, indent=2))
    else:
        typer.echo(文本)
