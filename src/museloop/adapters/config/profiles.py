"""配置档的安装与列表（P0-102、P1-061）。

按 D-02 收窄：只做安装与列表。增删改查、校验、模板全不做。
"""

from __future__ import annotations

import hashlib
import json
import sqlite3
from dataclasses import dataclass
from pathlib import Path

from museloop.paths import 状态路径


class 配置档错误(Exception):
    """配置档装不了或读不出来。"""


@dataclass(frozen=True)
class 配置档:
    """一个已安装的配置档。"""

    名字: str
    分类: str
    版本: str
    来源: str
    路径: str
    校验和: str
    清单: dict
    非法字段: tuple[str, ...]

    @property
    def 可用(self) -> bool:
        return not self.非法字段


def 装配置档(
    路径: 状态路径,
    来源: str,
    *,
    强制: bool = False,
) -> 配置档:
    """按路径装一个配置档。"""
    源 = Path(来源).expanduser()
    if not 源.is_absolute():
        raise 配置档错误(f"配置档路径必须是绝对路径：{来源}")
    if not 源.is_file():
        raise 配置档错误(f"找不到配置档文件：{来源}")
    原文 = 源.read_bytes()
    try:
        清单 = json.loads(原文.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as 错:
        raise 配置档错误(f"配置档不是合法 JSON：{来源}（{错}）") from 错
    if not isinstance(清单, dict):
        raise 配置档错误(f"配置档顶层必须是对象：{来源}")

    名字 = str(清单.get("name") or 源.stem)
    校验和 = hashlib.sha256(原文).hexdigest()
    非法字段 = _查非法字段(清单)

    落盘 = 路径.配置档目录 / f"{名字}.json"
    if 落盘.exists() and not 强制:
        已装校验和 = hashlib.sha256(落盘.read_bytes()).hexdigest()
        if 已装校验和 != 校验和:
            raise 配置档错误(f"配置档「{名字}」已安装且内容不同，要覆盖请加 --强制")
    路径.配置档目录.mkdir(parents=True, exist_ok=True)
    落盘.write_bytes(原文)

    return 配置档(
        名字=名字,
        分类=str(清单.get("category") or ""),
        版本=str(清单.get("version") or "1"),
        来源="路径",
        路径=str(落盘),
        校验和=校验和,
        清单=清单,
        非法字段=非法字段,
    )


def 装内置配置档(路径: 状态路径, 名字: str) -> 配置档:
    """按名称装一个内置配置档。"""
    内置目录 = 路径.配置档目录 / "内置"
    源 = 内置目录 / f"{名字}.json"
    if not 源.is_file():
        raise 配置档错误(f"没有名为「{名字}」的内置配置档")
    return 装配置档(路径, str(源))


def 列配置档(路径: 状态路径) -> list[配置档]:
    """列出全部已安装配置档。"""
    目录 = 路径.配置档目录
    if not 目录.is_dir():
        return []
    结果: list[配置档] = []
    for 文件 in sorted(目录.glob("*.json")):
        try:
            原文 = 文件.read_bytes()
            清单 = json.loads(原文.decode("utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            结果.append(
                配置档(
                    名字=文件.stem,
                    分类="",
                    版本="",
                    来源="路径",
                    路径=str(文件),
                    校验和="",
                    清单={},
                    非法字段=("文件读不出来",),
                )
            )
            continue
        结果.append(
            配置档(
                名字=str(清单.get("name") or 文件.stem),
                分类=str(清单.get("category") or ""),
                版本=str(清单.get("version") or "1"),
                来源="路径",
                路径=str(文件),
                校验和=hashlib.sha256(原文).hexdigest(),
                清单=清单 if isinstance(清单, dict) else {},
                非法字段=_查非法字段(清单) if isinstance(清单, dict) else ("顶层不是对象",),
            )
        )
    return 结果


_必填字段 = ("name", "version")
_已知字段 = frozenset(
    {"name", "version", "category", "provider", "description", "settings", "commands"}
)


def _查非法字段(清单: dict) -> tuple[str, ...]:
    """找出配置档里的非法字段。"""
    问题: list[str] = []
    for 字段 in _必填字段:
        if 字段 not in 清单:
            问题.append(f"缺必填字段「{字段}」")
    for 字段 in 清单:
        if 字段 not in _已知字段:
            问题.append(f"未知字段「{字段}」")
    return tuple(问题)
