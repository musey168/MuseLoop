"""初始化、安装与服务启动（P0-101、P0-102、P0-103、P0-035）。

`init` 建出目录布局与状态库；`install` 装配置档；`serve` 起常驻状态服务，
启动时拿服务独占锁，第二个进程会被挡住。
"""

from __future__ import annotations

import typer

from museloop.adapters.config.database import 建库, 全部表名
from museloop.adapters.config.lock import 服务独占锁, 锁已被占用
from museloop.adapters.config.profiles import 装配置档, 装内置配置档, 配置档错误
from museloop.paths import 取状态路径


def 执行初始化(选项, 目录=None) -> None:
    """初始化本地状态库与全部目录。"""
    路径 = 取状态路径(目录 or 选项.运行时根)
    路径.建目录()
    库 = 建库(路径)
    try:
        表数量 = len(全部表名(库))
    finally:
        库.close()
    typer.echo(f"状态根目录：{路径.根目录}")
    typer.echo(f"状态库：{路径.数据库}（{表数量} 张表）")


def 执行安装(选项, 名称或路径: str, *, 强制: bool = False) -> None:
    """按名称或路径安装一个配置档。"""
    路径 = 取状态路径(选项.运行时根)
    路径.建目录()
    try:
        if 名称或路径.endswith(".json") or "/" in 名称或路径:
            配置档 = 装配置档(路径, 名称或路径, 强制=强制)
        else:
            配置档 = 装内置配置档(路径, 名称或路径)
    except 配置档错误 as 错:
        typer.echo(f"错误：{错}", err=True)
        raise typer.Exit(code=1) from 错
    typer.echo(f"已安装配置档「{配置档.名字}」：{配置档.路径}")
    if 配置档.非法字段:
        for 问题 in 配置档.非法字段:
            typer.echo(f"非法字段：{问题}", err=True)
        raise typer.Exit(code=1)


def 执行服务(选项, *, 端口: int | None = None, 主机: str | None = None) -> None:
    """启动常驻状态服务。

    服务进程先拿独占锁，同一状态根已经有服务在跑就被挡住。
    """
    from museloop.adapters.config.store import 配置存储

    路径 = 取状态路径(选项.运行时根)
    路径.建目录()
    存储 = 配置存储(路径)
    听主机 = 主机 or 存储.取值("服务主机")
    听端口 = 端口 if 端口 is not None else int(存储.取值("服务端口"))

    锁 = 服务独占锁(路径.服务锁文件)
    try:
        锁.获取()
    except 锁已被占用 as 错:
        typer.echo(f"错误：{错}", err=True)
        raise typer.Exit(code=1) from 错
    try:
        typer.echo(f"状态服务已启动：http://{听主机}:{听端口}")
        typer.echo("按 Ctrl+C 停止。")
        等停止()
    finally:
        锁.释放()


def 等停止() -> None:
    """阻塞到用户按 Ctrl+C。"""
    import signal

    def 收到终止(_号, _帧):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, 收到终止)
    while True:
        signal.pause()
