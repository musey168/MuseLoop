"""初始化、安装与服务启动（P0-101、P0-102、P0-103、P0-035）。

`init` 建出目录布局与状态库；`install` 装配置档；`serve` 起常驻状态服务，
启动时拿服务独占锁，第二个进程会被挡住。
"""

from __future__ import annotations

import socket

import typer

from museloop.adapters.config.profiles import (
    ProfileError,
    install_builtin_profile,
    install_profile,
)
from museloop.adapters.db.connection import open_db
from museloop.adapters.db.locking import FileLock
from museloop.adapters.db.migrator import migrate
from museloop.domain.errors import LockUnavailable
from museloop.paths import state_paths


def run_init(options, directory=None) -> None:
    """初始化本地状态库与全部目录。"""
    paths = state_paths(directory or options.runtime_root)
    paths.ensure_dirs()
    conn = open_db(paths.database)
    try:
        migrate(conn, paths.database)
        table_count = len(_table_names(conn))
    finally:
        conn.close()
    typer.echo(f"状态根目录：{paths.root}")
    typer.echo(f"状态库：{paths.database}（{table_count} 张表）")


def run_install(options, name_or_path: str, *, force: bool = False) -> None:
    """按名称或路径安装一个配置档。"""
    paths = state_paths(options.runtime_root)
    paths.ensure_dirs()
    try:
        if name_or_path.endswith(".json") or "/" in name_or_path:
            profile = install_profile(paths, name_or_path, force=force)
        else:
            profile = install_builtin_profile(paths, name_or_path)
    except ProfileError as exc:
        typer.echo(f"错误：{exc}", err=True)
        raise typer.Exit(code=1) from exc
    typer.echo(f"已安装配置档「{profile.name}」：{profile.path}")
    if profile.invalid_fields:
        for problem in profile.invalid_fields:
            typer.echo(f"非法字段：{problem}", err=True)
        raise typer.Exit(code=1)


def run_serve(options, *, port: int | None = None, host: str | None = None) -> None:
    """启动常驻状态服务。

    服务进程先拿独占锁，同一状态根已经有服务在跑就被挡住。
    """
    from museloop.adapters.config.store import ConfigStore

    paths = state_paths(options.runtime_root)
    paths.ensure_dirs()
    store = ConfigStore(paths)
    listen_host = host or store.get("服务主机")
    listen_port = port if port is not None else int(store.get("服务端口"))
    backend = store.get("终端后端")

    lock = FileLock(paths.server_lock_file)
    try:
        lock.acquire()
    except LockUnavailable as exc:
        typer.echo(f"错误：{exc}", err=True)
        raise typer.Exit(code=1) from exc
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
            listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            try:
                listener.bind((listen_host, listen_port))
            except OSError as exc:
                typer.echo(
                    f"错误：端口 {listen_host}:{listen_port} 占用或不可用（{exc}）", err=True
                )
                raise typer.Exit(code=1) from exc
            listener.listen()
            typer.echo(f"状态服务已启动：http://{listen_host}:{listen_port}")
            typer.echo(f"终端后端：{backend}")
            typer.echo("按 Ctrl+C 停止。")
            wait_for_stop()
    finally:
        lock.release()


def wait_for_stop() -> None:
    """阻塞到用户按 Ctrl+C。"""
    import signal

    def on_terminate(_signum, _frame):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, on_terminate)
    while True:
        signal.pause()


def _table_names(conn) -> list[str]:
    """列出库里已有的业务表（不含升级器自有的 ``schema_version``）。"""
    rows = conn.execute(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        " ORDER BY name"
    ).fetchall()
    return [row[0] for row in rows if row[0] != "schema_version"]
