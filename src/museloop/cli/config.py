"""配置、配置档与环境变量的命令行实现（P0-100、P0-102、P0-104、P0-105、
P0-108、P0-110、P1-060、P1-061、P1-062）。
"""

from __future__ import annotations

import json

import typer

from museloop.adapters.config.env import (
    删环境变量,
    读环境变量,
    设环境变量,
    环境变量错误,
)
from museloop.adapters.config.profiles import 列配置档
from museloop.adapters.config.store import (
    配置存储,
    迁移旧配置,
    配置可用性,
    配置错误,
)
from museloop.paths import 取状态路径, 解析投递账本目录


def 执行列配置(选项) -> None:
    """列出全部配置项及当前值。"""
    路径 = 取状态路径(选项.运行时根)
    条目 = 配置可用性(路径)
    if 选项.输出格式 == "json":
        typer.echo(
            json.dumps(
                [{"键": 键, "值": 值, "说明": 说明} for 键, 值, 说明 in 条目],
                ensure_ascii=False,
                indent=2,
            )
        )
        return
    宽 = max((len(键) for 键, _, _ in 条目), default=0)
    for 键, 值, 说明 in 条目:
        typer.echo(f"{键.ljust(宽)}  {值}  {说明}")


def 执行读配置(选项, 键: str) -> None:
    """读一项配置。"""
    路径 = 取状态路径(选项.运行时根)
    存储 = 配置存储(路径)
    try:
        值 = 存储.取值(键)
    except 配置错误 as 错:
        typer.echo(f"错误：{错}", err=True)
        raise typer.Exit(code=1) from 错
    if 选项.输出格式 == "json":
        typer.echo(json.dumps({"键": 键, "值": 值}, ensure_ascii=False, indent=2))
    else:
        typer.echo(值)


def 执行改配置(选项, 键: str, 值: str) -> None:
    """改一项配置。"""
    路径 = 取状态路径(选项.运行时根)
    存储 = 配置存储(路径)
    try:
        存储.设值(键, 值)
    except 配置错误 as 错:
        typer.echo(f"错误：{错}", err=True)
        raise typer.Exit(code=1) from 错
    typer.echo(f"已改「{键}」为：{值}")


def 执行配置路径(选项) -> None:
    """打印配置与状态根目录的实际位置。"""
    路径 = 取状态路径(选项.运行时根)
    try:
        账本目录 = 解析投递账本目录(状态根=路径.根目录)
    except Exception as 错:
        账本目录 = f"不可用：{错}"
    数据 = {
        "状态根目录": str(路径.根目录),
        "配置文件": str(路径.配置文件),
        "状态库": str(路径.数据库),
        "注册表文件": str(选项.注册表) if 选项.注册表 else str(路径.注册表文件),
        "投递账本目录": str(账本目录),
        "环境变量文件": str(路径.环境变量文件),
    }
    if 选项.输出格式 == "json":
        typer.echo(json.dumps(数据, ensure_ascii=False, indent=2))
        return
    for 键, 值 in 数据.items():
        typer.echo(f"{键}：{值}")


def 执行迁移配置(选项) -> None:
    """旧格式配置文件迁移到新格式。"""
    路径 = 取状态路径(选项.运行时根)
    已迁移, 说明 = 迁移旧配置(路径)
    for 一条 in 说明:
        typer.echo(一条)
    if not 已迁移:
        raise typer.Exit(code=1)


def 执行列配置档(选项) -> None:
    """列出已安装配置档。"""
    路径 = 取状态路径(选项.运行时根)
    配置档列表 = 列配置档(路径)
    if 选项.输出格式 == "json":
        typer.echo(
            json.dumps(
                [
                    {
                        "名字": 档.名字,
                        "分类": 档.分类,
                        "版本": 档.版本,
                        "来源": 档.来源,
                        "路径": 档.路径,
                        "可用": 档.可用,
                        "非法字段": list(档.非法字段),
                    }
                    for 档 in 配置档列表
                ],
                ensure_ascii=False,
                indent=2,
            )
        )
        return
    if not 配置档列表:
        typer.echo("还没装任何配置档。")
        return
    for 档 in 配置档列表:
        typer.echo(f"{档.名字}  {档.版本}  {档.分类}  {'可用' if 档.可用 else '不可用'}")
        for 问题 in 档.非法字段:
            typer.echo(f"  非法字段：{问题}")


def 执行设环境变量(选项, 键: str, 值: str) -> None:
    """写入一个交给编程助手的环境变量。"""
    路径 = 取状态根与目录(选项)
    try:
        设环境变量(路径, 键, 值)
    except 环境变量错误 as 错:
        typer.echo(f"错误：{错}", err=True)
        raise typer.Exit(code=1) from 错
    typer.echo(f"已写入环境变量 {键}={值}")


def 执行列环境变量(选项) -> None:
    """列出交给编程助手的环境变量。"""
    路径 = 取状态根与目录(选项)
    变量 = 读环境变量(路径)
    if 选项.输出格式 == "json":
        typer.echo(json.dumps(变量, ensure_ascii=False, indent=2))
        return
    if not 变量:
        typer.echo("还没有托管任何环境变量。")
        return
    for 键 in sorted(变量):
        typer.echo(f"{键}={变量[键]}")


def 执行删环境变量(选项, 键: str) -> None:
    """删除一个环境变量。"""
    路径 = 取状态根与目录(选项)
    if not 删环境变量(路径, 键):
        typer.echo(f"错误：没有这个环境变量：{键}", err=True)
        raise typer.Exit(code=1)
    typer.echo(f"已删除环境变量 {键}")


def 取状态根与目录(选项):
    """取状态根目录下的路径对象。"""
    return 取状态路径(选项.运行时根)
