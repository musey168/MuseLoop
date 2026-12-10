"""验收状态回写：跑完把结果写回 ``features`` 表（P0-098）。

Web 的功能总览页直接读这张表，所以这里写的状态就是页面看到的状态。

建表语句归 T02（``src/museloop/adapters/db/``），本层只管读写这两张表。
库连接由调用方传入（``open_db(path) -> Connection``），本层不自己算路径。
"""

from __future__ import annotations

import sqlite3
import time

# 状态取值，与规格表 ``features.status`` 一致
STATUSES = ("未跑", "通过", "失败")


def _now_ms() -> int:
    """当前时刻的 UTC 毫秒整数。"""
    return time.time_ns() // 1_000_000


def _new_id() -> str:
    """生成一个实体标识符：UUID4 十六进制短串。"""
    import uuid

    return uuid.uuid4().hex


class FeatureStore:
    """``features`` 与 ``verification_runs`` 两张表的读写。"""

    def __init__(self, conn: sqlite3.Connection) -> None:
        self.conn = conn

    def register(
        self,
        code: str,
        title: str,
        domain: str,
        batch: str,
        requirement: str,
        acceptance_command: str,
    ) -> str:
        """登记一条功能。新增功能必须同时登记验收命令，缺失则拒绝。

        返回功能 id。
        """
        if not acceptance_command or not acceptance_command.strip():
            raise ValueError("功能 {} 缺验收命令：新增功能必须同时登记验收命令".format(code))

        现在 = _now_ms()
        功能id = _new_id()
        try:
            self.conn.execute(
                "INSERT INTO features ("
                "  id, feature_code, title, domain, batch, requirement,"
                "  acceptance_command, status, created_at, updated_at"
                ") VALUES (?, ?, ?, ?, ?, ?, ?, '未跑', ?, ?)",
                (
                    功能id,
                    code,
                    title,
                    domain,
                    batch,
                    requirement,
                    acceptance_command.strip(),
                    现在,
                    现在,
                ),
            )
        except sqlite3.IntegrityError as err:
            raise ValueError("功能 {} 已经登记过了".format(code)) from err
        return 功能id

    def get_by_code(self, code: str) -> sqlite3.Row | None:
        """按编号取一条功能。"""
        cur = self.conn.execute(
            "SELECT * FROM features WHERE feature_code = ?", (code,)
        )
        return cur.fetchone()

    def list(self, status: str | None = None) -> list[sqlite3.Row]:
        """列出功能总览。给了状态就只列该状态的。"""
        if status:
            cur = self.conn.execute(
                "SELECT * FROM features WHERE status = ? ORDER BY feature_code",
                (status,),
            )
        else:
            cur = self.conn.execute("SELECT * FROM features ORDER BY feature_code")
        return cur.fetchall()

    def counts(self) -> dict[str, int]:
        """统计各状态的条数，功能总览页的概览条用它。"""
        总数 = self.conn.execute("SELECT COUNT(*) FROM features").fetchone()[0]
        统计 = {"总数": 总数, "通过": 0, "失败": 0, "未跑": 0}
        for 行 in self.conn.execute(
            "SELECT status, COUNT(*) AS n FROM features GROUP BY status"
        ):
            统计[行["status"]] = 行["n"]
        return 统计

    def write_back_run(
        self,
        feature_code: str,
        status: str,
        exit_code: int,
        stdout_digest: str | None = None,
        stderr_digest: str | None = None,
        duration_ms: int = 0,
        commit_ref: str | None = None,
        gate_result: str | None = None,
    ) -> str:
        """跑完验收把结果写回：状态、最近退出码、最近运行时间。

        同时在 ``verification_runs`` 留一条运行记录。
        返回运行 id。
        """
        if status not in ("通过", "失败"):
            raise ValueError("验收运行状态只能是 通过 或 失败，收到的是 {}".format(status))

        功能 = self.get_by_code(feature_code)
        if 功能 is None:
            raise LookupError("功能 {} 没登记过".format(feature_code))

        现在 = _now_ms()
        运行id = _new_id()
        self.conn.execute(
            "INSERT INTO verification_runs ("
            "  id, feature_id, status, exit_code, stdout_digest, stderr_digest,"
            "  duration_ms, gate_result, commit_ref, started_at, ended_at"
            ") VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                运行id,
                功能["id"],
                status,
                exit_code,
                stdout_digest,
                stderr_digest,
                duration_ms,
                gate_result,
                commit_ref,
                现在,
                现在,
            ),
        )
        self.conn.execute(
            "UPDATE features SET status = ?, last_run_id = ?, last_exit_code = ?,"
            " last_run_at = ?, updated_at = ? WHERE id = ?",
            (status, 运行id, exit_code, 现在, 现在, 功能["id"]),
        )
        return 运行id

    def sync_registry(self, entries, domains: dict[str, str] | None = None) -> dict[str, int]:
        """把登记目录同步进 ``features`` 表。

        新增缺的、刷新改了的，状态与运行记录一律不动。
        ``domains`` 给功能所属域，登记项里没有这个字段，从规格表取。
        返回新增与更新的条数。
        """
        domains = domains or {}
        现在 = _now_ms()
        新增 = 0
        更新 = 0
        for entry in entries:
            域 = domains.get(entry.code, entry.domain)
            现有 = self.get_by_code(entry.code)
            if 现有 is None:
                self.register(
                    code=entry.code,
                    title=entry.title,
                    domain=域,
                    batch=entry.batch,
                    requirement=entry.requirement,
                    acceptance_command=entry.acceptance_command,
                )
                新增 += 1
                continue

            变了 = (
                现有["requirement"] != entry.requirement
                or 现有["acceptance_command"] != entry.acceptance_command
                or 现有["title"] != entry.title
                or 现有["domain"] != 域
                or 现有["batch"] != entry.batch
            )
            if 变了:
                self.conn.execute(
                    "UPDATE features SET title = ?, domain = ?, batch = ?, requirement = ?,"
                    " acceptance_command = ?, updated_at = ? WHERE id = ?",
                    (
                        entry.title,
                        域,
                        entry.batch,
                        entry.requirement,
                        entry.acceptance_command,
                        现在,
                        现有["id"],
                    ),
                )
                更新 += 1
        return {"新增": 新增, "更新": 更新}

    def runs(self, feature_code: str) -> list[sqlite3.Row]:
        """某条功能的历次验收运行，最近的在前。"""
        功能 = self.get_by_code(feature_code)
        if 功能 is None:
            raise LookupError("功能 {} 没登记过".format(feature_code))
        cur = self.conn.execute(
            "SELECT * FROM verification_runs WHERE feature_id = ?"
            " ORDER BY started_at DESC, rowid DESC",
            (功能["id"],),
        )
        return cur.fetchall()

    def recent_runs(self, limit: int = 20) -> list[sqlite3.Row]:
        """最近几次验收运行，带上功能编号。"""
        cur = self.conn.execute(
            "SELECT r.*, f.feature_code AS feature_code FROM verification_runs r"
            " LEFT JOIN features f ON f.id = r.feature_id"
            " ORDER BY r.started_at DESC, r.rowid DESC LIMIT ?",
            (limit,),
        )
        return cur.fetchall()
