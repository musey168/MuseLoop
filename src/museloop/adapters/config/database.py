"""状态库建库（P0-101）。

只负责把 46 张表建出来；结构升级由 `adapters/db/` 的迁移器管。
标准库 `sqlite3`，WAL 模式，不用 ORM。
"""

from __future__ import annotations

import sqlite3

from museloop.adapters.config.schema import 建表语句
from museloop.paths import 状态路径


def 建库(路径: 状态路径) -> sqlite3.Connection:
    """建库并返回连接。库已存在时不重建，只补跑缺表。"""
    文件 = 路径.数据库
    文件.parent.mkdir(parents=True, exist_ok=True)
    库 = sqlite3.connect(文件)
    库.execute("PRAGMA journal_mode = WAL")
    库.execute("PRAGMA foreign_keys = OFF")
    库.executescript(建表语句)
    库.commit()
    return 库


def 打开库(路径: 状态路径) -> sqlite3.Connection:
    """打开已有状态库。库不存在直接报错。"""
    if not 路径.数据库.exists():
        raise FileNotFoundError(f"状态库不存在：{路径.数据库}，先跑 museloop init")
    库 = sqlite3.connect(路径.数据库)
    库.execute("PRAGMA journal_mode = WAL")
    return 库


def 全部表名(库: sqlite3.Connection) -> list[str]:
    """列出库里已有的表。"""
    行列表 = 库.execute(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        " ORDER BY name"
    ).fetchall()
    return [行[0] for 行 in 行列表]
