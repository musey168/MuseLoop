"""目录与偏好设置读写（P1-062）。

设置落 `settings` 表，作用域分全局、项目、会话三档。
改完再读，值必须一致。
"""

from __future__ import annotations

import json
import sqlite3

from museloop.domain.ids import new_id
from museloop.domain.time import now_ms

ALLOWED_SCOPES = ("全局", "项目", "会话")


class SettingsError(Exception):
    """设置不合法。"""


def write_setting(
    conn: sqlite3.Connection,
    key: str,
    value: str,
    *,
    scope: str = "全局",
    scope_id: str | None = None,
    value_type: str = "文本",
) -> None:
    """写一项设置。同作用域同键覆盖旧值。"""
    if scope not in ALLOWED_SCOPES:
        raise SettingsError(f"作用域只能是：{'、'.join(ALLOWED_SCOPES)}")
    timestamp = now_ms()
    # scope_id 为 NULL 时 SQLite 的唯一索引不判冲突，upsert 会变成重复插入，
    # 所以先改后插。
    changed = conn.execute(
        """
        UPDATE settings SET value = ?, value_type = ?, source = '文件', updated_at = ?
        WHERE scope = ? AND scope_id IS ? AND key = ?
        """,
        (value, value_type, timestamp, scope, scope_id, key),
    )
    if changed.rowcount == 0:
        conn.execute(
            """
            INSERT INTO settings (id, scope, scope_id, key, value, value_type, is_secret,
                                  source, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, 0, '文件', ?, ?)
            """,
            (new_id(), scope, scope_id, key, value, value_type, timestamp, timestamp),
        )
    conn.commit()


def read_setting(
    conn: sqlite3.Connection,
    key: str,
    *,
    scope: str = "全局",
    scope_id: str | None = None,
    default: str | None = None,
) -> str | None:
    """读一项设置。"""
    row = conn.execute(
        "SELECT value FROM settings WHERE scope = ? AND scope_id IS ? AND key = ?",
        (scope, scope_id, key),
    ).fetchone()
    if row is None:
        return default
    return row[0]


def list_settings(
    conn: sqlite3.Connection,
    *,
    scope: str | None = None,
) -> list[dict]:
    """列出设置。"""
    if scope is None:
        rows = conn.execute(
            "SELECT scope, scope_id, key, value, value_type FROM settings ORDER BY scope, key"
        ).fetchall()
    else:
        rows = conn.execute(
            "SELECT scope, scope_id, key, value, value_type FROM settings"
            " WHERE scope = ? ORDER BY key",
            (scope,),
        ).fetchall()
    return [
        {
            "作用域": row[0],
            "作用域id": row[1],
            "键": row[2],
            "值": row[3],
            "值类型": row[4],
        }
        for row in rows
    ]


def delete_setting(
    conn: sqlite3.Connection,
    key: str,
    *,
    scope: str = "全局",
    scope_id: str | None = None,
) -> bool:
    """删一项设置。返回是否真删掉了。"""
    cursor = conn.execute(
        "DELETE FROM settings WHERE scope = ? AND scope_id IS ? AND key = ?",
        (scope, scope_id, key),
    )
    conn.commit()
    return cursor.rowcount > 0


def write_preferences(conn: sqlite3.Connection, preferences: dict) -> None:
    """整体写偏好设置。"""
    write_setting(conn, "偏好", json.dumps(preferences, ensure_ascii=False), value_type="JSON")


def read_preferences(conn: sqlite3.Connection) -> dict:
    """整体读偏好设置。"""
    raw = read_setting(conn, "偏好", default="{}")
    try:
        data = json.loads(raw or "{}")
    except json.JSONDecodeError:
        return {}
    return data if isinstance(data, dict) else {}
