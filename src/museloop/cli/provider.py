"""`museloop provider` 子命令（P0-022 ~ P0-025、P1-004）。

独立模块，给 T03 的 ``cli/main.py`` 用 ``add_typer()`` 挂上去用：

    from museloop.cli.provider import app as provider_app
    app.add_typer(provider_app, name="provider")

命令表见 ``docs/规格-接口.md`` 1.12：

* ``museloop provider list``         列出编程助手、二进制与是否已安装
* ``museloop provider capabilities`` 查工具在该助手上的落地方式
* ``museloop provider allow``        限定该助手能调哪些工具
* ``museloop provider contract``     打印所有助手共同遵守的行为契约
"""

from __future__ import annotations

import json

import typer

from museloop.adapters.codex.codex import CodexProvider, Codex失败
from museloop.adapters.codex.contract import (
    ProviderRegistry,
    宿主类型未知,
    契约条款表,
)

app = typer.Typer(help="编程助手登记与能力", no_args_is_help=True)

# 查落地方式时演示用的工具名
_示例工具 = ("shell_tool", "web_search", "view_image", "mcp__probe__probe_echo")


def 建登记簿() -> ProviderRegistry:
    """登记簿：只接 Codex 一个 provider，多宿主扩展点留着。"""
    登记簿 = ProviderRegistry()
    登记簿.register(CodexProvider(), 别名=("codex-cli", "codex_cli"))
    return 登记簿


def _输出(数据: object, 格式: str, 文本: str) -> None:
    """按格式打印：json 走结构化，其余走文本。"""
    if 格式 == "json":
        typer.echo(json.dumps(数据, ensure_ascii=False, indent=2))
        return
    for 行 in 文本.splitlines():
        typer.echo(行)


@app.command("list")
def 列出编程助手(
    格式: str = typer.Option("text", "--格式", help="输出格式：text 或 json"),
) -> None:
    """列出编程助手、二进制与是否已安装（P0-022）。"""
    清单 = []
    for 信息 in 建登记簿().列出():
        清单.append(
            {
                "名称": 信息.名称,
                "二进制": 信息.二进制,
                "是否已安装": 信息.是否已安装,
                "版本": 信息.版本,
            }
        )
    文本 = "\n".join(
        "{}（{}）{} {}".format(
            项["名称"],
            项["二进制"],
            "已安装" if 项["是否已安装"] else "未安装",
            项["版本"] or "版本未知",
        )
        for 项 in 清单
    )
    _输出(清单, 格式, 文本)


@app.command("contract")
def 打印契约(
    格式: str = typer.Option("text", "--格式", help="输出格式：text 或 json"),
) -> None:
    """打印所有编程助手共同遵守的行为契约（P0-023）。"""
    条款 = [{"条款": 名, "说明": 说明} for 名, 说明 in 契约条款表()]
    文本 = "\n".join("{}：{}".format(项["条款"], 项["说明"]) for 项 in 条款)
    _输出(条款, 格式, 文本)


@app.command("capabilities")
def 查能力(
    编程助手: str = typer.Argument("codex", help="编程助手名称或宿主类型"),
    格式: str = typer.Option("text", "--格式", help="输出格式：text 或 json"),
) -> None:
    """查允许用哪些工具在该助手上的落地方式（P0-024、P1-004）。"""
    登记簿 = 建登记簿()
    try:
        提供者 = 登记簿.取(编程助手)
    except 宿主类型未知 as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    落地 = []
    for 工具名 in _示例工具:
        for 允许 in (True, False):
            一项 = 提供者.工具落地(工具名, 允许)
            落地.append(
                {
                    "工具": 一项.工具,
                    "助手": 一项.助手,
                    "允许": 一项.允许,
                    "落地方式": 一项.落地方式,
                    "可落地": 一项.可落地,
                }
            )
    能力 = 提供者.能力探测()
    数据 = {
        "编程助手": 提供者.宿主类型(),
        "工具落地": 落地,
        "能力": 能力.能力,
    }
    行 = ["编程助手：{}".format(数据["编程助手"])]
    for 一项 in 落地:
        行.append(
            "  {} {} → {}".format(
                "允许" if 一项["允许"] else "拒绝",
                一项["工具"],
                一项["落地方式"],
            )
        )
    for 名, 有无 in 能力.能力.items():
        行.append("  能力 {}：{}".format(名, "有" if 有无 else "无"))
    _输出(数据, 格式, "\n".join(行))


@app.command("allow")
def 允许工具(
    编程助手: str = typer.Argument("codex", help="编程助手名称或宿主类型"),
    工具: str = typer.Argument(..., help="工具名，如 shell_tool、web_search"),
    拒绝: bool = typer.Option(False, "--拒绝", help="把这工具放进拒绝名单"),
) -> None:
    """限定该编程助手能调哪些工具（P0-024、P0-075）。"""
    登记簿 = 建登记簿()
    try:
        提供者 = 登记簿.取(编程助手)
    except 宿主类型未知 as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    落地 = 提供者.工具落地(工具, not 拒绝)
    typer.echo("{}：{}".format(落地.工具, "允许" if 落地.允许 else "拒绝"))
    typer.echo("落地方式：{}".format(落地.落地方式))
    if not 落地.可落地:
        typer.secho(
            "这项工具在 Codex 侧没有开关，关不掉",
            fg=typer.colors.YELLOW,
            err=True,
        )
        raise typer.Exit(code=1)


@app.command("mcp")
def 投递MCP(
    编程助手: str = typer.Argument("codex", help="编程助手名称或宿主类型"),
    服务名: str = typer.Argument(..., help="MCP 服务名，只能用 ASCII 字母数字下划线连字符"),
    命令: list[str] = typer.Option([], "--命令", help="stdio 服务的命令与参数，可重复"),
    地址: str = typer.Option("", "--地址", help="HTTP 服务的地址"),
) -> None:
    """把编排用的 MCP 配置投递进编程助手（P0-025）。"""
    登记簿 = 建登记簿()
    try:
        提供者 = 登记簿.取(编程助手)
    except 宿主类型未知 as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    try:
        投递 = 提供者.投递MCP(
            服务名,
            命令=tuple(命令) or (),
            地址=地址 or None,
        )
    except (Codex失败, ValueError) as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    typer.echo("服务名：{}".format(投递.服务名))
    typer.echo("落地方式：{}".format(投递.落地方式))


@app.command("onboard")
def 激活包(
    编程助手: str = typer.Argument("codex", help="编程助手名称或宿主类型"),
    工作目录: str = typer.Option(".", "--工作目录", help="会话的工作目录"),
) -> None:
    """生成宿主激活包：命令行保持可见，不切后台（P0-021、P0-027）。"""
    登记簿 = 建登记簿()
    try:
        提供者 = 登记簿.取(编程助手)
    except 宿主类型未知 as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    包 = 提供者.生成激活包(工作目录)
    typer.echo("命令：" + " ".join(包.命令))
    typer.echo("工作目录：{}".format(包.工作目录))
    typer.echo("命令行保持可见：{}".format("是" if 包.可见 else "否"))
    if 包.安装引导:
        typer.echo("安装引导：{}".format(包.安装引导))
