"""中文帮助与中文错误信息（P0-066）。

Typer 与 Click 默认的英文提示（`Usage:`、`Options`、`Error:`）在这里统一改成中文。
"""

from __future__ import annotations

import click
import typer
from typer import rich_utils
from typer.core import TyperGroup

# Typer 自带一份 Click 的副本（typer._click），异常类型与 click.exceptions 不是同一批，
# 所以判断要认 Typer 那份。
_无子命令异常 = getattr(typer._click.exceptions, "NoArgsIsHelpError", None)

rich_utils.ARGUMENTS_PANEL_TITLE = "参数"
rich_utils.OPTIONS_PANEL_TITLE = "选项"
rich_utils.COMMANDS_PANEL_TITLE = "命令"
rich_utils.ERRORS_PANEL_TITLE = "错误"
rich_utils.RICH_HELP = "试试 [blue]'{command_path} {help_option}'[/] 看帮助。"

帮助说明 = "打印这个帮助信息并退出。"


# Click 内置的英文提示，按「英文原文 → 中文」对照。
_英文提示 = {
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


def _译错误文案(文案: str) -> str:
    """把 Click 内置的英文提示翻成中文。"""
    for 英文, 中文 in _英文提示.items():
        文案 = 文案.replace(英文, 中文)
    文案 = 文案.replace("'", "「", 1)
    文案 = 文案.replace("'", "」", 1)
    return 文案


def 中文错误格式(错误: click.ClickException) -> None:
    """把 Click 的错误信息改成中文。"""
    if _无子命令异常 is not None and isinstance(错误, _无子命令异常):
        # 没给子命令时 Click 用异常带帮助文本，这里当作正常用法：只打帮助，不报错。
        click.echo(错误.format_message())
        错误.exit_code = 0
        return
    if isinstance(错误, click.UsageError) and 错误.ctx is not None:
        click.echo(错误.ctx.get_usage(), err=True)
        if 错误.ctx.command.get_help_option(错误.ctx) is not None:
            选项名 = max(错误.ctx.command.get_help_option_names(错误.ctx), key=len)
            click.echo(f"试试 '{错误.ctx.command_path} {选项名}' 看帮助。", err=True)
    click.echo(f"错误：{_译错误文案(错误.format_message())}", err=True)


def 接管错误输出() -> None:
    """把 Typer 的富文本错误面板换成中文输出。

    Typer 自己吞掉 Click 的 `show()`，直接调 `rich_utils.rich_format_error`，
    所以只能在这里接管。
    """
    rich_utils.rich_format_error = 中文错误格式


class 中文组(TyperGroup):
    """命令组：用法行与帮助选项都说中文。"""

    def get_help_option(self, ctx: click.Context):
        选项 = super().get_help_option(ctx)
        if 选项 is not None:
            选项.help = 帮助说明
        return 选项

    def format_usage(self, ctx: click.Context, formatter: click.HelpFormatter) -> None:
        formatter.write_usage(
            ctx.command_path, " ".join(self.collect_usage_pieces(ctx)), prefix="用法："
        )


class 中文档(typer.core.TyperCommand):
    """单个命令：用法行与帮助选项都说中文。"""

    def get_help_option(self, ctx: click.Context):
        选项 = super().get_help_option(ctx)
        if 选项 is not None:
            选项.help = 帮助说明
        return 选项

    def format_usage(self, ctx: click.Context, formatter: click.HelpFormatter) -> None:
        formatter.write_usage(
            ctx.command_path, " ".join(self.collect_usage_pieces(ctx)), prefix="用法："
        )


def 中文错误信息(错误: click.ClickException) -> None:
    """把 Click 的错误信息改成中文。

    Typer 自带的富文本错误面板会把英文原文原样吐出来，这里绕开它，
    统一走这段中文输出。
    """
    中文错误格式(错误)
