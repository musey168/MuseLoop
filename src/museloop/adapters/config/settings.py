"""目录与偏好设置读写（P1-062）。

设置落 `settings` 表，作用域分全局、项目、会话三档。
改完再读，值必须一致。
"""

from __future__ import annotations

import json
import sqlite3
import time
import uuid

允许作用域 = ("全局", "项目", "会话")


class 设置错误(Exception):
    """设置不合法。"""


def _新id() -> str:
    return uuid.uuid4().hex


def _现在() -> int:
    return int(time.time() * 1000)


def 写设置(
    库: sqlite3.Connection,
    键: str,
    值: str,
    *,
    作用域: str = "全局",
    作用域id: str | None = None,
    值类型: str = "文本",
) -> None:
    """写一项设置。同作用域同键覆盖旧值。"""
    if 作用域 not in 允许作用域:
        raise 设置错误(f"作用域只能是：{'、'.join(允许作用域)}")
    现在 = _现在()
    库.execute(
        """
        INSERT INTO settings (id, scope, scope_id, key, value, value_type, is_secret,
                              source, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, 0, '文件', ?, ?)
        ON CONFLICT(scope, scope_id, key) DO UPDATE SET
            value = excluded.value,
            value_type = excluded.value_type,
            updated_at = excluded.updated_at
        """,
        (_新id(), 作用域, 作用域id, 键, 值, 值类型, 现在, 现在),
    )
    库.commit()


def 读设置(
    库: sqlite3.Connection,
    键: str,
    *,
    作用域: str = "全局",
    作用域id: str | None = None,
    缺省: str | None = None,
) -> str | None:
    """读一项设置。"""
    行 = 库.execute(
        "SELECT value FROM settings WHERE scope = ? AND scope_id IS ? AND key = ?",
        (作用域, 作用域id, 键),
    ).fetchone()
    if 行 is None:
        return 缺省
    return 行[0]


def 列设置(
    库: sqlite3.Connection,
    *,
    作用域: str | None = None,
) -> list[dict]:
    """列出设置。"""
    if 作用域 is None:
        行列表 = 库.execute(
            "SELECT scope, scope_id, key, value, value_type FROM settings ORDER BY scope, key"
        ).fetchall()
    else:
        行列表 = 库.execute(
            "SELECT scope, scope_id, key, value, value_type FROM settings"
            " WHERE scope = ? ORDER BY key",
            (作用域,),
        ).fetchall()
    return [
        {
            "作用域": 行[0],
            "作用域id": 行[1],
            "键": 行[2],
            "值": 行[3],
            "值类型": 行[4],
        }
        for 行 in 行列表
    ]


def 删设置(
    库: sqlite3.Connection,
    键: str,
    *,
    作用域: str = "全局",
    作用域id: str | None = None,
) -> bool:
    """删一项设置。返回是否真删掉了。"""
    游标 = 库.execute(
        "DELETE FROM settings WHERE scope = ? AND scope_id IS ? AND key = ?",
        (作用域, 作用域id, 键),
    )
    库.commit()
    return 游标.rowcount > 0


def 写偏好(库: sqlite3.Connection, 偏好: dict) -> None:
    """整体写偏好设置。"""
    写设置(库, "偏好", json.dumps(偏好, ensure_ascii=False), 值类型="JSON")


def 读偏好(库: sqlite3.Connection) -> dict:
    """整体读偏好设置。"""
    原文 = 读设置(库, "偏好", 缺省="{}")
    try:
        数据 = json.loads(原文 or "{}")
    except json.JSONDecodeError:
        return {}
    return 数据 if isinstance(数据, dict) else {}
