"""`museloop agent` 子命令（P0-026、P0-027、P0-068）。

独立模块，给 T03 的 ``cli/main.py`` 用 ``add_typer()`` 挂上去用：

    from museloop.cli.agent import app as agent_app
    app.add_typer(agent_app, name="agent")

命令表见 ``docs/规格-接口.md`` 1.12：

* ``museloop agent register <智能体名>``  注册智能体并绑定宿主会话
* ``museloop agent list``                 列出智能体
* ``museloop agent show <智能体号>``      查智能体状态、模型、耗时
* ``museloop agent hosts``                列出全部宿主类型
* ``museloop agent resolve <输入>``       解析宿主类型，歧义被拒

智能体状态落在单一 SQLite 库（ADR-0003），库路径由 ``--库路径`` 给，
没给就用环境变量 ``MUSELOOP_HOME`` 指向的状态根下的 ``db/museloop.db``。
"""

from __future__ import annotations

import json
import os
from pathlib import Path

import typer

from museloop.adapters.codex.agent import (
    智能体已存在,
    智能体未知,
    绑定冲突,
    宿主类型目录,
    开智能体目录,
)
from museloop.adapters.codex.agent import 解析宿主类型 as _解析宿主类型
from museloop.adapters.codex.codex import CodexProvider
from museloop.adapters.codex.contract import (
    ProviderRegistry,
    宿主类型未知,
    宿主类型歧义,
)

app = typer.Typer(help="智能体登记与绑定", no_args_is_help=True)

默认库名 = "db/museloop.db"


def 建登记簿() -> ProviderRegistry:
    """登记簿：只接 Codex 一个 provider，多宿主扩展点留着。"""
    登记簿 = ProviderRegistry()
    登记簿.register(CodexProvider(), 别名=("codex-cli", "codex_cli"))
    return 登记簿


def 取库路径(库路径: Path | None) -> Path:
    """定出状态库位置。

    优先级：``--库路径`` > 环境变量 ``MUSELOOP_HOME`` 下的默认库 > ``~/.museloop``。
    """
    if 库路径 is not None:
        return Path(库路径).expanduser().absolute()
    根 = os.environ.get("MUSELOOP_HOME")
    if 根:
        return Path(根).expanduser().absolute() / 默认库名
    return Path.home() / ".museloop" / 默认库名


def _开目录(库路径: Path | None) -> "智能体目录":
    """开智能体目录，并把登记簿带上（宿主类型解析要用）。"""
    from museloop.adapters.codex.agent import 智能体目录

    return 开智能体目录(取库路径(库路径), 建登记簿())


def _输出(数据: object, 格式: str, 文本: str) -> None:
    """按格式打印：json 走结构化，其余走文本。"""
    if 格式 == "json":
        typer.echo(json.dumps(数据, ensure_ascii=False, indent=2))
        return
    for 行 in 文本.splitlines():
        typer.echo(行)


@app.command("register")
def 登记智能体(
    智能体名: str = typer.Argument(..., help="智能体名，全局唯一"),
    宿主: str = typer.Option("codex", "--宿主", help="宿主类型"),
    会话: str = typer.Option(..., "--会话", help="宿主会话号"),
    模型: str = typer.Option("", "--模型", help="编程助手自己报的模型名，只做展示"),
    库路径: Path = typer.Option(None, "--库路径", help="状态库路径"),
) -> None:
    """注册智能体并绑定宿主会话（P0-026）。"""
    目录 = _开目录(库路径)
    try:
        条目 = 目录.登记(智能体名, 宿主, 会话, 模型=模型 or None)
    except 智能体已存在 as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)
    except 绑定冲突 as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)
    except (宿主类型未知, 宿主类型歧义) as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    typer.secho(
        "已登记智能体 {}（{}），宿主 {}，会话 {}".format(
            条目.名字, 条目.编号, 条目.宿主类型, 条目.会话号
        ),
        fg=typer.colors.GREEN,
    )


@app.command("list")
def 列出智能体(
    格式: str = typer.Option("text", "--格式", help="输出格式：text 或 json"),
    库路径: Path = typer.Option(None, "--库路径", help="状态库路径"),
) -> None:
    """列出智能体（P0-068）。"""
    目录 = _开目录(库路径)
    清单 = [
        {
            "编号": 条目.编号,
            "名字": 条目.名字,
            "宿主类型": 条目.宿主类型,
            "会话号": 条目.会话号,
            "状态": 条目.状态,
            "模型": 条目.模型,
        }
        for 条目 in 目录.列出()
    ]
    文本 = "\n".join(
        "{}（{}）宿主 {} 状态 {} 会话 {}".format(
            项["名字"],
            项["编号"],
            项["宿主类型"],
            项["状态"],
            项["会话号"],
        )
        for 项 in 清单
    )
    _输出(清单, 格式, 文本)


@app.command("show")
def 查智能体(
    智能体号: str = typer.Argument(..., help="智能体编号或名字"),
    格式: str = typer.Option("text", "--格式", help="输出格式：text 或 json"),
    库路径: Path = typer.Option(None, "--库路径", help="状态库路径"),
) -> None:
    """查智能体状态、模型、耗时、所属任务（P0-068）。"""
    目录 = _开目录(库路径)
    try:
        条目 = 目录.取(智能体号)
    except 智能体未知:
        try:
            条目 = 目录.按名字取(智能体号)
        except 智能体未知 as 错:
            typer.secho(str(错), fg=typer.colors.RED, err=True)
            raise typer.Exit(code=1)

    数据 = {
        "编号": 条目.编号,
        "名字": 条目.名字,
        "宿主类型": 条目.宿主类型,
        "会话号": 条目.会话号,
        "状态": 条目.状态,
        "模型": 条目.模型,
        "创建时间": 条目.创建时间,
        "更新时间": 条目.更新时间,
    }
    文本 = "\n".join(
        "{}：{}".format(键, 值 if 值 is not None else "未知") for 键, 值 in 数据.items()
    )
    _输出(数据, 格式, 文本)


@app.command("hosts")
def 列宿主类型(
    格式: str = typer.Option("text", "--格式", help="输出格式：text 或 json"),
) -> None:
    """列出全部宿主类型（P0-027）。"""
    清单 = [
        {
            "标识": 项.标识,
            "名称": 项.名称,
            "说明": 项.说明,
            "可登记": 项.可登记,
        }
        for 项 in 宿主类型目录(建登记簿())
    ]
    文本 = "\n".join(
        "{}：{} —— {}".format(项["标识"], 项["名称"], 项["说明"]) for 项 in 清单
    )
    _输出(清单, 格式, 文本)


@app.command("resolve")
def 解析宿主类型(
    输入: str = typer.Argument(..., help="宿主类型输入"),
    格式: str = typer.Option("text", "--格式", help="输出格式：text 或 json"),
) -> None:
    """解析宿主类型；歧义输入被拒（P0-027）。"""
    try:
        结果 = _解析宿主类型(输入, 建登记簿())
    except 宿主类型歧义 as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)
    except 宿主类型未知 as 错:
        typer.secho(str(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    _输出({"宿主类型": 结果}, 格式, 结果)
