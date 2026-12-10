"""连接与 WAL。

标准库 ``sqlite3``，WAL 模式，单一真相库（ADR-0003）。不引 ORM。
"""

from __future__ import annotations

import sqlite3
from pathlib import Path

DB_FILENAME = "museloop.db"
BACKUP_FILENAME = "museloop.db.bak"


def open_db(path: Path) -> sqlite3.Connection:
    """打开（或新建）状态库，打开 WAL 模式。

    路径由调用方给（``paths.py`` 归 T03 管）。父目录不存在就建出来。
    """
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, isolation_level=None)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA foreign_keys=OFF")
    conn.execute("PRAGMA synchronous=NORMAL")
    conn.execute("PRAGMA busy_timeout=5000")
    return conn


def backup_path(path: Path) -> Path:
    """备份文件路径：同目录下的 ``museloop.db.bak``。"""
    return Path(path).parent / BACKUP_FILENAME
