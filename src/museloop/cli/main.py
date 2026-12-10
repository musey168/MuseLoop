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


# ---------------------------------------------------------------------------
# 中文帮助与中文错误信息（P0-066）

# Typer 与 Click 默认的英文提示（`Usage:`、`Options`、`Error:`）在这里统一改成中文。
# T04 的子命令组直接复用 `ChineseGroup`，用法一致。

from typer import rich_utils
from typer.core import TyperGroup

# Typer 自带一份 Click 的副本（typer._click），异常类型与 click.exceptions 不是同一批，
# 所以判断要认 Typer 那份。
_no_subcommand_error = getattr(typer._click.exceptions, "NoArgsIsHelpError", None)

rich_utils.ARGUMENTS_PANEL_TITLE = "参数"
rich_utils.OPTIONS_PANEL_TITLE = "选项"
rich_utils.COMMANDS_PANEL_TITLE = "命令"
rich_utils.ERRORS_PANEL_TITLE = "错误"
rich_utils.RICH_HELP = "试试 [blue]'{command_path} {help_option}'[/] 看帮助。"

HELP_OPTION_HELP = "打印这个帮助信息并退出。"

# Click 内置的英文提示，按「英文原文 → 中文」对照。
_ENGLISH_HINTS = {
    "No such option": "没有这个选项",
    "No such command": "没有这个命令",
    "Missing argument": "少了参数",
    "Missing option": "少了选项",
    "Option": "选项",
    "Command": "命令",
    "Argument": "参数",
    "Invalid value": "取值不合法",
    "is not a valid value for": "不是合法取值：",
    "Error": "错误",
    "(Possible options:": "（可能是这些：",
    "Did you mean": "你是不是想用",
}


def _translate(message: str) -> str:
    """把 Click 内置的英文提示翻成中文。"""
    for english, chinese in _ENGLISH_HINTS.items():
        message = message.replace(english, chinese)
    message = message.replace("'", "「", 1)
    message = message.replace("'", "」", 1)
    return message


def chinese_error_format(error: click.ClickException) -> None:
    """把 Click 的错误信息改成中文。"""
    if _no_subcommand_error is not None and isinstance(error, _no_subcommand_error):
        # 没给子命令时 Click 用异常带帮助文本，这里当作正常用法：只打帮助，不报错。
        click.echo(error.format_message())
        error.exit_code = 0
        return
    if isinstance(error, click.UsageError) and error.ctx is not None:
        click.echo(error.ctx.get_usage(), err=True)
        if error.ctx.command.get_help_option(error.ctx) is not None:
            option_name = max(error.ctx.command.get_help_option_names(error.ctx), key=len)
            click.echo(f"试试 '{error.ctx.command_path} {option_name}' 看帮助。", err=True)
    click.echo(f"错误：{_translate(error.format_message())}", err=True)


def take_over_error_output() -> None:
    """把 Typer 的富文本错误面板换成中文输出。

    Typer 自己吞掉 Click 的 `show()`，直接调 `rich_utils.rich_format_error`，
    所以只能在这里接管。
    """
    rich_utils.rich_format_error = chinese_error_format


class ChineseGroup(TyperGroup):
    """命令组：用法行与帮助选项都说中文。"""

    def get_help_option(self, ctx: click.Context):
        option = super().get_help_option(ctx)
        if option is not None:
            option.help = HELP_OPTION_HELP
        return option

    def format_usage(self, ctx: click.Context, formatter: click.HelpFormatter) -> None:
        formatter.write_usage(
            ctx.command_path, " ".join(self.collect_usage_pieces(ctx)), prefix="用法："
        )


class ChineseCommand(typer.core.TyperCommand):
    """单个命令：用法行与帮助选项都说中文。"""

    def get_help_option(self, ctx: click.Context):
        option = super().get_help_option(ctx)
        if option is not None:
            option.help = HELP_OPTION_HELP
        return option

    def format_usage(self, ctx: click.Context, formatter: click.HelpFormatter) -> None:
        formatter.write_usage(
            ctx.command_path, " ".join(self.collect_usage_pieces(ctx)), prefix="用法："
        )


# ---------------------------------------------------------------------------
# 根命令

OutputOption = Annotated[
    str,
    typer.Option(
        "--输出",
        metavar="json|text",
        help="输出格式，默认 text",
    ),
]


@dataclass
class GlobalOptions:
    """全局选项的取值。"""

    registry: Path | None
    runtime_root: Path
    output_format: str


def build_app() -> typer.Typer:
    """建 Typer 根命令。"""
    app = typer.Typer(
        cls=ChineseGroup,
        name="museloop",
        help="museloop：本地优先的智能体控制面。把活派给终端里的编程助手，收回结果，汇总成可验收的证据。",
        no_args_is_help=True,
        add_completion=False,
        context_settings={"help_option_names": ["--帮助", "--help"]},
    )

    @app.callback(invoke_without_command=True)
    def root(
        ctx: typer.Context,
        registry: Annotated[
            Path | None,
            typer.Option("--注册表", metavar="路径", help="注册表文件位置，默认在状态根目录下"),
        ] = None,
        runtime_root: Annotated[
            Path | None,
            typer.Option("--运行时根", metavar="路径", help="状态根目录，可用环境变量 MUSELOOP_HOME 覆盖"),
        ] = None,
        output_format: OutputOption = "text",
        version: Annotated[
            bool,
            typer.Option("--version", "--版本", is_eager=True, help="打印版本号"),
        ] = False,
    ) -> None:
        """根命令：只解析全局选项，具体活儿交给子命令。"""
        if version:
            typer.echo(f"museloop {__version__}")
            raise typer.Exit()
        if output_format not in {"text", "json"}:
            raise typer.BadParameter("输出格式只能是 json 或 text", param_hint="--输出")
        from museloop.paths import resolve_registry, resolve_state_root

        root_dir = resolve_state_root(runtime_root)
        ctx.obj = GlobalOptions(
            registry=resolve_registry(registry, state_root=root_dir),
            runtime_root=root_dir,
            output_format=output_format,
        )
        if ctx.invoked_subcommand is None:
            typer.echo(ctx.get_help())

    @app.command("版本", help="打印版本号")
    def version_command() -> None:
        typer.echo(f"museloop {__version__}")

    @app.command("init", help="初始化本地状态库与全部目录")
    def init(
        ctx: typer.Context,
        directory: Annotated[
            Path | None,
            typer.Option("--目录", metavar="路径", help="状态根目录，默认用全局选项或环境变量"),
        ] = None,
    ) -> None:
        from museloop.cli.admin import run_init

        run_init(ctx.obj, directory)

    @app.command("install", help="按名称或路径安装一个配置档")
    def install(
        ctx: typer.Context,
        name_or_path: Annotated[
            str, typer.Argument(metavar="<名称或路径>", help="配置档名称或路径")
        ],
        force: Annotated[bool, typer.Option("--强制", help="已安装过就覆盖")] = False,
    ) -> None:
        from museloop.cli.admin import run_install

        run_install(ctx.obj, name_or_path, force=force)

    profile_app = typer.Typer(cls=ChineseGroup, help="配置档：安装、列表", no_args_is_help=True)
    app.add_typer(profile_app, name="profile")

    @profile_app.command("list", help="列出已安装配置档")
    def list_profiles(ctx: typer.Context) -> None:
        from museloop.cli.config import run_list_profiles

        run_list_profiles(ctx.obj)

    env_app = typer.Typer(cls=ChineseGroup, help="交给编程助手的环境变量", no_args_is_help=True)
    app.add_typer(env_app, name="env")

    @env_app.command("set", help="写入一个环境变量")
    def set_env(
        ctx: typer.Context,
        key: Annotated[str, typer.Argument(metavar="<键>", help="环境变量名")],
        value: Annotated[str, typer.Argument(metavar="<值>", help="环境变量的值")],
    ) -> None:
        from museloop.cli.config import run_set_env

        run_set_env(ctx.obj, key, value)

    @env_app.command("list", help="列出环境变量")
    def list_env(ctx: typer.Context) -> None:
        from museloop.cli.config import run_list_env

        run_list_env(ctx.obj)

    @env_app.command("unset", help="删除一个环境变量")
    def unset_env(
        ctx: typer.Context,
        key: Annotated[str, typer.Argument(metavar="<键>", help="环境变量名")],
    ) -> None:
        from museloop.cli.config import run_unset_env

        run_unset_env(ctx.obj, key)

    config_app = typer.Typer(cls=ChineseGroup, help="读写本地配置", no_args_is_help=True)
    app.add_typer(config_app, name="config")

    @config_app.command("list", help="列出全部配置项及当前值")
    def list_config(ctx: typer.Context) -> None:
        from museloop.cli.config import run_list_config

        run_list_config(ctx.obj)

    @config_app.command("get", help="读一项配置")
    def get_config(
        ctx: typer.Context,
        key: Annotated[str, typer.Argument(metavar="<键>", help="配置项名")],
    ) -> None:
        from museloop.cli.config import run_get_config

        run_get_config(ctx.obj, key)

    @config_app.command("set", help="改一项配置，改完重启仍生效")
    def set_config(
        ctx: typer.Context,
        key: Annotated[str, typer.Argument(metavar="<键>", help="配置项名")],
        value: Annotated[str, typer.Argument(metavar="<值>", help="配置项的新值")],
    ) -> None:
        from museloop.cli.config import run_set_config

        run_set_config(ctx.obj, key, value)

    @config_app.command("path", help="打印配置与状态根目录的实际位置")
    def config_path(ctx: typer.Context) -> None:
        from museloop.cli.config import run_config_path

        run_config_path(ctx.obj)

    @config_app.command("migrate", help="旧格式配置文件迁移到新格式")
    def migrate_config(ctx: typer.Context) -> None:
        from museloop.cli.config import run_migrate_config

        run_migrate_config(ctx.obj)

    @app.command("serve", help="启动常驻状态服务")
    def serve(
        ctx: typer.Context,
        port: Annotated[int | None, typer.Option("--端口", metavar="n", help="监听端口")] = None,
        host: Annotated[str | None, typer.Option("--主机", metavar="地址", help="监听地址")] = None,
    ) -> None:
        from museloop.cli.admin import run_serve

        run_serve(ctx.obj, port=port, host=host)

    _mount_extra_commands(app)
    return app


def _mount_extra_commands(app: typer.Typer) -> None:
    """挂载别的票交来的子命令。

    别的票在自己的文件域里建 Typer 应用，在这里挂到根命令上。
    没装或没挂上就跳过，不影响根命令本身。
    """
    for module_name, command_name in (
        ("museloop.cli.feature", "feature"),
        ("museloop.cli.verify", "verify"),
        ("museloop.cli.provider", "provider"),
        ("museloop.cli.agent", "agent"),
    ):
        try:
            module = __import__(module_name, fromlist=["app"])
        except ImportError:
            continue
        sub_app = getattr(module, "app", None)
        if isinstance(sub_app, typer.Typer):
            app.add_typer(sub_app, name=command_name)


app = build_app()

def main() -> None:
    """命令行入口。"""
    take_over_error_output()
    try:
        app(standalone_mode=True)
    except KeyboardInterrupt:
        typer.echo("已中断。", err=True)
        sys.exit(130)


def emit(options: GlobalOptions | None, data: Any, text: str) -> None:
    """按输出格式打印结果。"""
    if options is not None and options.output_format == "json":
        typer.echo(json.dumps(data, ensure_ascii=False, indent=2))
    else:
        typer.echo(text)
