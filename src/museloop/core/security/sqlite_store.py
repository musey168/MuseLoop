"""安全相关的 SQLite 存取。

表结构逐字照 ``docs/规格-数据表.md``（tokens / audit_logs / metrics / settings /
agent_capabilities）。

分层上 SQLite 写入的正规位置是 ``adapters/db``（归 T02），那层落定后本类挪过去
（连同 ``context.py`` 里的组装入口一起搬），对外接口不变。
本类先按同样的表结构直连真库，让测试能打真身（ADR-0001）。
"""

from __future__ import annotations

import json
import sqlite3
import threading
from pathlib import Path
from typing import Any

from museloop.core.security.repositories import (
    AuditRecord,
    MetricSample,
    TokenRecord,
)
from museloop.domain.ids import new_id
from museloop.domain.time import now_ms


class SqliteSecurityStore:
    """令牌、审计、指标、设置、工具白名单的真库存取。"""

    def __init__(self, conn: sqlite3.Connection | Path) -> None:
        """传连接就固定用它；传库文件路径就按线程各开一个连接。

        FastAPI 的同步依赖跑在线程池里，SQLite 连接不能跨线程用，
        所以 API 那边按路径开，单元测试直接传连接。
        """
        if isinstance(conn, (str, Path)):
            self._路径 = Path(conn)
            self._固定连接: sqlite3.Connection | None = None
            self._本地 = threading.local()
        else:
            self._路径 = None
            self._固定连接 = conn
            self._本地 = threading.local()

    @property
    def conn(self) -> sqlite3.Connection:
        """当前线程可用的连接。"""
        if self._固定连接 is not None:
            return self._固定连接
        现有 = getattr(self._本地, "连接", None)
        if 现有 is None:
            现有 = sqlite3.connect(
                self._路径, isolation_level=None, check_same_thread=False
            )
            现有.row_factory = sqlite3.Row
            现有.execute("PRAGMA journal_mode=WAL")
            现有.execute("PRAGMA busy_timeout=5000")
            self._本地.连接 = 现有
        return 现有

    def 关闭(self) -> None:
        """关掉本线程开的连接。"""
        现有 = getattr(self._本地, "连接", None)
        if 现有 is not None:
            现有.close()
            self._本地.连接 = None

    # --- 令牌 ---

    def insert_token(self, record: TokenRecord) -> None:
        """写入一条令牌。"""
        self.conn.execute(
            "INSERT INTO tokens (id, name, token_hash, scopes, status, expires_at,"
            " created_at, updated_at, last_used_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                record.id,
                record.name,
                record.token_hash,
                json.dumps(list(record.scopes), ensure_ascii=False),
                record.status,
                record.expires_at,
                record.created_at,
                record.updated_at,
                record.last_used_at,
            ),
        )

    def get_token_by_hash(self, token_hash: str) -> TokenRecord | None:
        """按散列查令牌。"""
        row = self.conn.execute(
            "SELECT * FROM tokens WHERE token_hash = ?", (token_hash,)
        ).fetchone()
        return _令牌还原(row) if row else None

    def get_token_by_name(self, name: str) -> TokenRecord | None:
        """按名字查令牌。"""
        row = self.conn.execute(
            "SELECT * FROM tokens WHERE name = ?", (name,)
        ).fetchone()
        return _令牌还原(row) if row else None

    def list_tokens(self) -> list[TokenRecord]:
        """列出全部令牌，按创建时间排。"""
        rows = self.conn.execute(
            "SELECT * FROM tokens ORDER BY created_at, id"
        ).fetchall()
        return [_令牌还原(row) for row in rows]

    def touch_token_used(self, token_id: str, used_at: int) -> None:
        """记一次使用时间。"""
        self.conn.execute(
            "UPDATE tokens SET last_used_at = ? WHERE id = ?", (used_at, token_id)
        )

    def set_token_status(self, token_id: str, status: str, updated_at: int) -> None:
        """改令牌状态。"""
        self.conn.execute(
            "UPDATE tokens SET status = ?, updated_at = ? WHERE id = ?",
            (status, updated_at, token_id),
        )

    # --- 审计 ---

    def append_audit(self, record: AuditRecord) -> None:
        """追加一条审计记录。"""
        self.conn.execute(
            "INSERT INTO audit_logs (id, actor, action, resource_type, resource_id,"
            " detail, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
            (
                record.id,
                record.actor,
                record.action,
                record.resource_type,
                record.resource_id,
                record.detail,
                record.created_at,
            ),
        )

    def query_audit(
        self,
        actor: str | None = None,
        resource_type: str | None = None,
        resource_id: str | None = None,
        limit: int = 100,
    ) -> list[AuditRecord]:
        """查审计记录，按时间倒序。"""
        条件 = []
        参数: list[Any] = []
        if actor is not None:
            条件.append("actor = ?")
            参数.append(actor)
        if resource_type is not None:
            条件.append("resource_type = ?")
            参数.append(resource_type)
        if resource_id is not None:
            条件.append("resource_id = ?")
            参数.append(resource_id)
        where = " WHERE " + " AND ".join(条件) if 条件 else ""
        参数.append(limit)
        rows = self.conn.execute(
            "SELECT * FROM audit_logs{} ORDER BY created_at DESC, id DESC LIMIT ?".format(
                where
            ),
            参数,
        ).fetchall()
        return [_审计还原(row) for row in rows]

    def clear_audit(self) -> int:
        """清空审计记录，返回清掉的条数。"""
        笔数 = int(self.conn.execute("SELECT COUNT(*) FROM audit_logs").fetchone()[0])
        self.conn.execute("DELETE FROM audit_logs")
        return 笔数

    # --- 指标 ---

    def record_metric(self, sample: MetricSample) -> None:
        """写入一条指标采样。"""
        self.conn.execute(
            "INSERT INTO metrics (id, name, scope_type, scope_id, value, unit,"
            " window, recorded_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            (
                sample.id,
                sample.name,
                sample.scope_type,
                sample.scope_id,
                sample.value,
                sample.unit,
                sample.window,
                sample.recorded_at,
            ),
        )

    def query_metrics(
        self,
        name: str | None = None,
        scope_type: str | None = None,
        scope_id: str | None = None,
        limit: int = 100,
    ) -> list[MetricSample]:
        """查指标采样，按时间倒序。"""
        条件 = []
        参数: list[Any] = []
        if name is not None:
            条件.append("name = ?")
            参数.append(name)
        if scope_type is not None:
            条件.append("scope_type = ?")
            参数.append(scope_type)
        if scope_id is not None:
            条件.append("scope_id = ?")
            参数.append(scope_id)
        where = " WHERE " + " AND ".join(条件) if 条件 else ""
        参数.append(limit)
        rows = self.conn.execute(
            "SELECT rowid AS 写入序, * FROM metrics{} ORDER BY recorded_at DESC,"
            " rowid DESC LIMIT ?".format(
                where
            ),
            参数,
        ).fetchall()
        return [_指标还原(row) for row in rows]

    # --- 设置 ---

    def get_setting(
        self, key: str, scope: str = "全局", scope_id: str | None = None
    ) -> str | None:
        """读一个设置项的值。"""
        row = self.conn.execute(
            "SELECT value FROM settings WHERE scope = ? AND scope_id IS ? AND key = ?",
            (scope, scope_id, key),
        ).fetchone()
        return row["value"] if row else None

    def set_setting(
        self,
        key: str,
        value: str,
        value_type: str = "文本",
        scope: str = "全局",
        scope_id: str | None = None,
        source: str = "界面",
    ) -> None:
        """写一个设置项。"""
        stamp = now_ms()
        # scope_id 为 NULL 时 SQLite 的唯一索引不判冲突，upsert 会变成重复插入，
        # 所以先改后插。
        已改 = self.conn.execute(
            "UPDATE settings SET value = ?, value_type = ?, source = ?,"
            " updated_at = ? WHERE scope = ? AND scope_id IS ? AND key = ?",
            (value, value_type, source, stamp, scope, scope_id, key),
        )
        if 已改.rowcount == 0:
            self.conn.execute(
                "INSERT INTO settings (id, scope, scope_id, key, value, value_type,"
                " is_secret, source, created_at, updated_at)"
                " VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?)",
                (
                    new_id(),
                    scope,
                    scope_id,
                    key,
                    value,
                    value_type,
                    source,
                    stamp,
                    stamp,
                ),
            )

    # --- 工具白名单 ---

    def set_tool_allowlist(self, agent_id: str, tools: list[str]) -> None:
        """给编程助手设工具白名单，存成一条 ``工具.白名单`` 能力。"""
        stamp = now_ms()
        值 = json.dumps(tools, ensure_ascii=False)
        已改 = self.conn.execute(
            "UPDATE agent_capabilities SET value = ?, source = '校正',"
            " observed_at = ?, updated_at = ?"
            " WHERE agent_id = ? AND capability = '工具.白名单'",
            (值, stamp, stamp, agent_id),
        )
        if 已改.rowcount == 0:
            self.conn.execute(
                "INSERT INTO agent_capabilities (id, agent_id, capability, value,"
                " source, observed_at, created_at, updated_at)"
                " VALUES (?, ?, '工具.白名单', ?, '校正', ?, ?, ?)",
                (new_id(), agent_id, 值, stamp, stamp, stamp),
            )

    def allowed_tools(self, agent_id: str) -> list[str]:
        """读编程助手的工具白名单。"""
        row = self.conn.execute(
            "SELECT value FROM agent_capabilities WHERE agent_id = ?"
            " AND capability = '工具.白名单'",
            (agent_id,),
        ).fetchone()
        if row is None or row["value"] is None:
            return []
        try:
            值 = json.loads(row["value"])
        except (TypeError, ValueError):
            return []
        return [str(item) for item in 值] if isinstance(值, list) else []

    def record_capability(
        self, agent_id: str, capability: str, value: str | None = None
    ) -> None:
        """记一条能力。"""
        stamp = now_ms()
        已改 = self.conn.execute(
            "UPDATE agent_capabilities SET value = ?, source = '校正',"
            " observed_at = ?, updated_at = ?"
            " WHERE agent_id = ? AND capability = ?",
            (value, stamp, stamp, agent_id, capability),
        )
        if 已改.rowcount == 0:
            self.conn.execute(
                "INSERT INTO agent_capabilities (id, agent_id, capability, value,"
                " source, observed_at, created_at, updated_at)"
                " VALUES (?, ?, ?, ?, '校正', ?, ?, ?)",
                (new_id(), agent_id, capability, value, stamp, stamp, stamp),
            )


def _令牌还原(row: Any) -> TokenRecord:
    """从库里的一行还原令牌记录。"""
    try:
        scopes = tuple(json.loads(row["scopes"]))
    except (TypeError, ValueError):
        scopes = ()
    return TokenRecord(
        id=row["id"],
        name=row["name"],
        token_hash=row["token_hash"],
        scopes=scopes,
        status=row["status"],
        expires_at=row["expires_at"],
        created_at=row["created_at"],
        updated_at=row["updated_at"],
        last_used_at=row["last_used_at"],
    )


def _审计还原(row: Any) -> AuditRecord:
    """从库里的一行还原审计记录。"""
    return AuditRecord(
        id=row["id"],
        actor=row["actor"],
        action=row["action"],
        resource_type=row["resource_type"],
        resource_id=row["resource_id"],
        detail=row["detail"],
        created_at=row["created_at"],
    )


def _指标还原(row: Any) -> MetricSample:
    """从库里的一行还原指标采样。"""
    return MetricSample(
        id=row["id"],
        name=row["name"],
        scope_type=row["scope_type"],
        scope_id=row["scope_id"],
        value=row["value"],
        unit=row["unit"],
        window=row["window"],
        recorded_at=row["recorded_at"],
        写入序=row["写入序"],
    )

