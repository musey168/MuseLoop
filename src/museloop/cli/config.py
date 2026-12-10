"""配置、配置档与环境变量的命令行实现（P0-100、P0-102、P0-104、P0-105、
P0-108、P0-110、P1-060、P1-061、P1-062）。
"""

from __future__ import annotations

import json

import typer

from museloop.adapters.config.env import (
    EnvError,
    read_env,
    set_env,
    unset_env,
)
from museloop.adapters.config.profiles import list_profiles
from museloop.adapters.config.store import (
    ConfigError,
    ConfigStore,
    config_availability,
    migrate_legacy_config,
)
from museloop.paths import resolve_journal_dir, state_paths


def run_list_config(options) -> None:
    """列出全部配置项及当前值。"""
    paths = state_paths(options.runtime_root)
    entries = config_availability(paths)
    if options.output_format == "json":
        typer.echo(
            json.dumps(
                [{"键": key, "值": value, "说明": desc} for key, value, desc in entries],
                ensure_ascii=False,
                indent=2,
            )
        )
        return
    width = max((len(key) for key, _, _ in entries), default=0)
    for key, value, desc in entries:
        typer.echo(f"{key.ljust(width)}  {value}  {desc}")


def run_get_config(options, key: str) -> None:
    """读一项配置。"""
    paths = state_paths(options.runtime_root)
    store = ConfigStore(paths)
    try:
        value = store.get(key)
    except ConfigError as exc:
        typer.echo(f"错误：{exc}", err=True)
        raise typer.Exit(code=1) from exc
    if options.output_format == "json":
        typer.echo(json.dumps({"键": key, "值": value}, ensure_ascii=False, indent=2))
    else:
        typer.echo(value)


def run_set_config(options, key: str, value: str) -> None:
    """改一项配置。"""
    paths = state_paths(options.runtime_root)
    store = ConfigStore(paths)
    try:
        store.set(key, value)
    except ConfigError as exc:
        typer.echo(f"错误：{exc}", err=True)
        raise typer.Exit(code=1) from exc
    typer.echo(f"已改「{key}」为：{value}")


def run_config_path(options) -> None:
    """打印配置与状态根目录的实际位置。"""
    paths = state_paths(options.runtime_root)
    try:
        journal_dir = resolve_journal_dir(state_root=paths.root)
    except Exception as exc:
        journal_dir = f"不可用：{exc}"
    data = {
        "状态根目录": str(paths.root),
        "配置文件": str(paths.settings_file),
        "状态库": str(paths.database),
        "注册表文件": str(options.registry) if options.registry else str(paths.registry_file),
        "投递账本目录": str(journal_dir),
        "环境变量文件": str(paths.env_file),
    }
    if options.output_format == "json":
        typer.echo(json.dumps(data, ensure_ascii=False, indent=2))
        return
    for key, value in data.items():
        typer.echo(f"{key}：{value}")


def run_migrate_config(options) -> None:
    """旧格式配置文件迁移到新格式。"""
    paths = state_paths(options.runtime_root)
    migrated, notes = migrate_legacy_config(paths)
    for note in notes:
        typer.echo(note)
    if not migrated:
        raise typer.Exit(code=1)


def run_list_profiles(options) -> None:
    """列出已安装配置档。"""
    paths = state_paths(options.runtime_root)
    profiles = list_profiles(paths)
    if options.output_format == "json":
        typer.echo(
            json.dumps(
                [
                    {
                        "名字": p.name,
                        "分类": p.category,
                        "版本": p.version,
                        "来源": p.source,
                        "路径": p.path,
                        "可用": p.available,
                        "非法字段": list(p.invalid_fields),
                    }
                    for p in profiles
                ],
                ensure_ascii=False,
                indent=2,
            )
        )
        return
    if not profiles:
        typer.echo("还没装任何配置档。")
        return
    for p in profiles:
        typer.echo(f"{p.name}  {p.version}  {p.category}  {'可用' if p.available else '不可用'}")
        for problem in p.invalid_fields:
            typer.echo(f"  非法字段：{problem}")


def run_set_env(options, key: str, value: str) -> None:
    """写入一个交给编程助手的环境变量。"""
    paths = state_paths(options.runtime_root)
    try:
        set_env(paths, key, value)
    except EnvError as exc:
        typer.echo(f"错误：{exc}", err=True)
        raise typer.Exit(code=1) from exc
    typer.echo(f"已写入环境变量 {key}={value}")


def run_list_env(options) -> None:
    """列出交给编程助手的环境变量。"""
    paths = state_paths(options.runtime_root)
    variables = read_env(paths)
    if options.output_format == "json":
        typer.echo(json.dumps(variables, ensure_ascii=False, indent=2))
        return
    if not variables:
        typer.echo("还没有托管任何环境变量。")
        return
    for key in sorted(variables):
        typer.echo(f"{key}={variables[key]}")


def run_unset_env(options, key: str) -> None:
    """删除一个交给编程助手的环境变量。"""
    paths = state_paths(options.runtime_root)
    if not unset_env(paths, key):
        typer.echo(f"错误：没有这个环境变量：{key}", err=True)
        raise typer.Exit(code=1)
    typer.echo(f"已删除环境变量 {key}")
