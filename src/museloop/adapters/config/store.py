"""配置读写与旧格式迁移（P0-100、P0-105）。

配置存在状态根目录下的 `settings.json`，改完重启仍生效 —— 每次读都从磁盘读，
不缓存在内存里。
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from museloop.adapters.config.catalog import all_config_items, find_config_item
from museloop.paths import StatePaths

SETTINGS_VERSION = 1


class ConfigError(Exception):
    """配置不合法。"""


class ConfigStore:
    """统一配置文件的读写与校验。"""

    def __init__(self, paths: StatePaths) -> None:
        self.paths = paths

    @property
    def settings_file(self) -> Path:
        return self.paths.settings_file

    def read(self) -> dict[str, Any]:
        """读出配置。文件不存在时返回空配置。"""
        file = self.settings_file
        if not file.exists():
            return {}
        try:
            raw = file.read_text(encoding="utf-8")
        except OSError as exc:
            raise ConfigError(f"配置文件读不出来：{file}（{exc}）") from exc
        if not raw.strip():
            return {}
        try:
            data = json.loads(raw)
        except json.JSONDecodeError as exc:
            raise ConfigError(f"配置文件不是合法 JSON：{file}（{exc}）") from exc
        if not isinstance(data, dict):
            raise ConfigError(f"配置文件顶层必须是对象：{file}")
        return data

    def write(self, config: dict[str, Any]) -> None:
        """写出配置，原子替换，避免半截文件。"""
        problems = self.validate(config)
        if problems:
            raise ConfigError(f"配置不合法：{problems[0]}")
        file = self.settings_file
        file.parent.mkdir(parents=True, exist_ok=True)
        temp = file.with_suffix(file.suffix + ".tmp")
        temp.write_text(
            json.dumps(config, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
        temp.replace(file)

    def get(self, key: str, default: str | None = None) -> str:
        """读一项配置的值。没设过就给目录里的默认值。"""
        config = self.read()
        if key in config:
            return str(config[key])
        if default is not None:
            return default
        item = find_config_item(key)
        if item is None:
            raise ConfigError(f"没有这一项配置：{key}")
        return item.default

    def set(self, key: str, value: str) -> None:
        """改一项配置。改完重启仍生效，因为每次都从磁盘读。"""
        if find_config_item(key) is None:
            raise ConfigError(f"没有这一项配置：{key}")
        config = self.read()
        config[key] = value
        self.write(config)

    def validate(self, config: dict[str, Any]) -> list[str]:
        """校验配置。返回全部问题，通过时返回空列表。"""
        problems: list[str] = []
        for key, value in config.items():
            item = find_config_item(key)
            if item is None:
                problems.append(f"未知配置项：{key}")
                continue
            problems.extend(_validate_value(item.type, key, value))
        return problems


def _validate_value(kind: str, key: str, value: Any) -> list[str]:
    """按配置类型校验一个值。"""
    problems: list[str] = []
    if kind == "数值":
        try:
            int(value)
        except (TypeError, ValueError):
            problems.append(f"配置项「{key}」要是数值，现在是：{value}")
    elif kind == "布尔":
        if str(value).strip().lower() not in {"true", "false", "1", "0", "是", "否"}:
            problems.append(f"配置项「{key}」要是布尔值（true/false），现在是：{value}")
    elif kind == "JSON":
        try:
            json.loads(value) if isinstance(value, str) else json.dumps(value)
        except (TypeError, ValueError):
            problems.append(f"配置项「{key}」要是合法 JSON，现在是：{value}")
    elif kind == "路径":
        if value and not str(value).startswith("/"):
            problems.append(f"配置项「{key}」要是绝对路径，现在是：{value}")
    return problems


def read_config(paths: StatePaths) -> dict[str, Any]:
    """读出配置。"""
    return ConfigStore(paths).read()


def write_config(paths: StatePaths, config: dict[str, Any]) -> None:
    """写出配置。"""
    ConfigStore(paths).write(config)


def migrate_legacy_config(paths: StatePaths) -> tuple[bool, list[str]]:
    """把旧格式配置文件迁移进统一配置文件。

    旧文件 `config.json` 迁移后保留在原地，不删。
    返回 `(是否迁移了, 说明)`。
    """
    legacy_file = paths.legacy_settings_file
    if not legacy_file.exists():
        return False, []
    try:
        raw = json.loads(legacy_file.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return False, [f"旧配置文件读不出来：{legacy_file}（{exc}）"]
    if not isinstance(raw, dict):
        return False, [f"旧配置文件顶层必须是对象：{legacy_file}"]

    store = ConfigStore(paths)
    current = store.read()
    migrated: dict[str, Any] = {}
    for old_key, old_value in raw.items():
        key = _LEGACY_KEY_MAP.get(old_key, old_key)
        if find_config_item(key) is None:
            continue
        if key not in current:
            migrated[key] = old_value
    if not migrated:
        return False, ["旧配置文件里没有可迁移的配置项"]
    current.update(migrated)
    problems = store.validate(current)
    if problems:
        return False, [f"迁移中止：{problems[0]}"]
    store.write(current)
    return True, [f"已从 {legacy_file} 迁移 {len(migrated)} 项配置到 {store.settings_file}"]


# 旧格式的键名 → 统一配置项的键名。
_LEGACY_KEY_MAP = {
    "host": "服务主机",
    "port": "服务端口",
    "backend": "终端后端",
    "provider": "编程助手",
    "terminal_backend": "终端后端",
    "agent_dirs": "技能目录",
    "output_format": "输出格式",
    "delivery_journal_dir": "投递账本目录",
    "runtime_root": "状态根目录",
    "registry": "注册表文件",
}


def config_availability(paths: StatePaths) -> list[tuple[str, str, str]]:
    """列目录里每一项配置：键、当前值、可用性说明。"""
    store = ConfigStore(paths)
    config = store.read()
    result: list[tuple[str, str, str]] = []
    for item in all_config_items():
        value = str(config.get(item.key, item.default))
        problems = _validate_value(item.type, item.key, value)
        if problems:
            description = f"不可用：{problems[0]}"
        elif not item.available:
            description = f"不可用：{item.unavailable_reason}"
        else:
            description = "可用"
        result.append((item.key, value, description))
    return result
