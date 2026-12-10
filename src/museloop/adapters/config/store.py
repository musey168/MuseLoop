"""配置读写与旧格式迁移（P0-100、P0-105）。

配置存在状态根目录下的 `settings.json`，改完重启仍生效 —— 每次读都从磁盘读，
不缓存在内存里。
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from museloop.adapters.config.catalog import 查配置项, 全部配置项
from museloop.paths import 状态路径

配置文件版本 = 1


class 配置错误(Exception):
    """配置不合法。"""


class 配置存储:
    """统一配置文件的读写与校验。"""

    def __init__(self, 路径: 状态路径) -> None:
        self.路径 = 路径

    @property
    def 配置文件(self) -> Path:
        return self.路径.配置文件

    def 读(self) -> dict[str, Any]:
        """读出配置。文件不存在时返回空配置。"""
        文件 = self.配置文件
        if not 文件.exists():
            return {}
        try:
            原始 = 文件.read_text(encoding="utf-8")
        except OSError as 错:
            raise 配置错误(f"配置文件读不出来：{文件}（{错}）") from 错
        if not 原始.strip():
            return {}
        try:
            数据 = json.loads(原始)
        except json.JSONDecodeError as 错:
            raise 配置错误(f"配置文件不是合法 JSON：{文件}（{错}）") from 错
        if not isinstance(数据, dict):
            raise 配置错误(f"配置文件顶层必须是对象：{文件}")
        return 数据

    def 写(self, 配置: dict[str, Any]) -> None:
        """写出配置，原子替换，避免半截文件。"""
        self.校验(配置)
        文件 = self.配置文件
        文件.parent.mkdir(parents=True, exist_ok=True)
        临时 = 文件.with_suffix(文件.suffix + ".tmp")
        临时.write_text(
            json.dumps(配置, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
        临时.replace(文件)

    def 取值(self, 键: str, 缺省: str | None = None) -> str:
        """读一项配置的值。没设过就给目录里的默认值。"""
        配置 = self.读()
        if 键 in 配置:
            return str(配置[键])
        if 缺省 is not None:
            return 缺省
        项 = 查配置项(键)
        if 项 is None:
            raise 配置错误(f"没有这一项配置：{键}")
        return 项.默认值

    def 设值(self, 键: str, 值: str) -> None:
        """改一项配置。改完重启仍生效，因为每次都从磁盘读。"""
        if 查配置项(键) is None:
            raise 配置错误(f"没有这一项配置：{键}")
        配置 = self.读()
        配置[键] = 值
        self.写(配置)

    def 校验(self, 配置: dict[str, Any]) -> list[str]:
        """校验配置。返回全部问题，通过时返回空列表。"""
        问题: list[str] = []
        for 键, 值 in 配置.items():
            项 = 查配置项(键)
            if 项 is None:
                问题.append(f"未知配置项：{键}")
                continue
            问题.extend(_校验取值(项.类型, 键, 值))
        return 问题


def _校验取值(类型: str, 键: str, 值: Any) -> list[str]:
    """按配置类型校验一个值。"""
    问题: list[str] = []
    if 类型 == "数值":
        try:
            int(值)
        except (TypeError, ValueError):
            问题.append(f"配置项「{键}」要是数值，现在是：{值}")
    elif 类型 == "布尔":
        if str(值).strip().lower() not in {"true", "false", "1", "0", "是", "否"}:
            问题.append(f"配置项「{键}」要是布尔值（true/false），现在是：{值}")
    elif 类型 == "JSON":
        try:
            json.loads(值) if isinstance(值, str) else json.dumps(值)
        except (TypeError, ValueError):
            问题.append(f"配置项「{键}」要是合法 JSON，现在是：{值}")
    elif 类型 == "路径":
        if 值 and not str(值).startswith("/"):
            问题.append(f"配置项「{键}」要是绝对路径，现在是：{值}")
    return 问题


def 读配置(路径: 状态路径) -> dict[str, Any]:
    """读出配置。"""
    return 配置存储(路径).读()


def 写配置(路径: 状态路径, 配置: dict[str, Any]) -> None:
    """写出配置。"""
    配置存储(路径).写(配置)


def 迁移旧配置(路径: 状态路径) -> tuple[bool, list[str]]:
    """把旧格式配置文件迁移进统一配置文件。

    旧文件 `config.json` 迁移后保留在原地，不删。
    返回 `(是否迁移了, 说明)`。
    """
    旧文件 = 路径.旧配置文件
    if not 旧文件.exists():
        return False, []
    try:
        原始 = json.loads(旧文件.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as 错:
        return False, [f"旧配置文件读不出来：{旧文件}（{错}）"]
    if not isinstance(原始, dict):
        return False, [f"旧配置文件顶层必须是对象：{旧文件}"]

    存储 = 配置存储(路径)
    现有 = 存储.读()
    新增: dict[str, Any] = {}
    for 旧键, 旧值 in 原始.items():
        键 = _旧键映射(旧键)
        if 查配置项(键) is None:
            continue
        if 键 not in 现有:
            新增[键] = 旧值
    if not 新增:
        return False, ["旧配置文件里没有可迁移的配置项"]
    现有.update(新增)
    问题 = 存储.校验(现有)
    if 问题:
        return False, [f"迁移中止：{问题[0]}"]
    存储.写(现有)
    return True, [f"已从 {旧文件} 迁移 {len(新增)} 项配置到 {存储.配置文件}"]


# 旧格式的键名 → 统一配置项的键名。
_旧键映射表 = {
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


def _旧键映射(旧键: str) -> str:
    """旧键名换成统一键名；认不出来的原样返回。"""
    return _旧键映射表.get(旧键, 旧键)


def 配置可用性(路径: 状态路径) -> list[tuple[str, str, str]]:
    """列目录里每一项配置：键、当前值、可用性说明。"""
    存储 = 配置存储(路径)
    配置 = 存储.读()
    结果: list[tuple[str, str, str]] = []
    for 项 in 全部配置项():
        值 = str(配置.get(项.键, 项.默认值))
        问题 = _校验取值(项.类型, 项.键, 值)
        if 问题:
            说明 = f"不可用：{问题[0]}"
        elif not 项.可用:
            说明 = f"不可用：{项.不可用原因}"
        else:
            说明 = "可用"
        结果.append((项.键, 值, 说明))
    return 结果
