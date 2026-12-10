"""结构升级器（P0-036）。

``schema_version`` 表记当前版本号，``migrations/`` 下按 ``NNN_说明.sql`` 顺序编号，
启动时自动补跑未执行的脚本。

规矩（``docs/规格-数据表.md`` 末尾「SQLite 的坑」）：
1. 迁移脚本必须幂等，跑两遍不报错
2. 迁移前先备份 ``museloop.db.bak``，失败就回滚到备份，不留半截库
3. WAL 下迁移在事务里跑，迁移期间不开其它连接
"""

from __future__ import annotations

import re
import sqlite3
from pathlib import Path

from museloop.domain.errors import MigrationError
from museloop.domain.time import now_ms

MIGRATIONS_DIR = Path(__file__).parent / "migrations"
SCHEMA_VERSION_TABLE = "schema_version"
SCRIPT_NAME_RE = re.compile(r"^(\d{3})_(.+)\.sql$")

# 当前结构版本号：migrations/ 下序号最大的脚本
CURRENT_VERSION = 6

# 迁移前备份的文件名
BACKUP_FILENAME = "museloop.db.bak"

# 脚本里 ``ALTER TABLE x ADD COLUMN y`` 的形状
_ADD_COLUMN_RE = re.compile(
    r"ALTER\s+TABLE\s+(\w+)\s+ADD\s+COLUMN\s+(\w+)", re.IGNORECASE
)


def _scripts() -> list[tuple[int, str, Path]]:
    """列出迁移脚本，按版本号排序。"""
    found: list[tuple[int, str, Path]] = []
    for path in sorted(MIGRATIONS_DIR.glob("*.sql")):
        match = SCRIPT_NAME_RE.match(path.name)
        if not match:
            raise MigrationError("迁移脚本名不合法：{}".format(path.name))
        found.append((int(match.group(1)), match.group(2), path))
    return sorted(found, key=lambda item: item[0])


def _ensure_version_table(conn: sqlite3.Connection) -> None:
    """建 ``schema_version`` 表。"""
    conn.execute(
        "CREATE TABLE IF NOT EXISTS {} ("
        "  version INTEGER NOT NULL PRIMARY KEY,"
        "  applied_at INTEGER NOT NULL"
        ")".format(SCHEMA_VERSION_TABLE)
    )


def current_version(conn: sqlite3.Connection) -> int:
    """当前库的结构版本号。没有 ``schema_version`` 表时算 0。"""
    exists = conn.execute(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (SCHEMA_VERSION_TABLE,)
    ).fetchone()
    if not exists:
        return 0
    row = conn.execute("SELECT MAX(version) FROM {}".format(SCHEMA_VERSION_TABLE)).fetchone()
    return int(row[0]) if row and row[0] is not None else 0


def _column_exists(conn: sqlite3.Connection, table: str, column: str) -> bool:
    """列是否已经存在。"""
    rows = conn.execute("PRAGMA table_info({})".format(table)).fetchall()
    return any(row["name"] == column for row in rows)


def _strip_comments(script_text: str) -> str:
    """去掉注释，留下可执行的 SQL。

    要处理的两种注释：整行 ``--`` 与行尾 ``--``。
    字符串字面量里的内容不动（脚本里没有，但别写死在实现里）。
    """
    out: list[str] = []
    for raw_line in script_text.splitlines():
        line: list[str] = []
        in_string = False
        index = 0
        while index < len(raw_line):
            char = raw_line[index]
            if char == "'":
                in_string = not in_string
                line.append(char)
            elif not in_string and raw_line.startswith("--", index):
                break
            else:
                line.append(char)
            index += 1
        out.append("".join(line))
    return "\n".join(out)


def _split_statements(script_text: str) -> list[str]:
    """把脚本切成一条条语句。

    自己切而不是用 ``executescript``：后者会隐式提交事务，
    迁移要求的「在事务里跑」就破了。
    """
    statements: list[str] = []
    buffer: list[str] = []
    for line in _strip_comments(script_text).splitlines():
        if not line.strip():
            continue
        buffer.append(line)
        if sqlite3.complete_statement("\n".join(buffer)):
            statements.append("\n".join(buffer).strip())
            buffer = []
    tail = "\n".join(buffer).strip()
    if tail:
        statements.append(tail)
    return statements


def _apply_script(conn: sqlite3.Connection, script: Path, version: int) -> None:
    """跑一个迁移脚本，幂等。

    已经加过的列直接跳过，让脚本本身保持简单直白。
    """
    text = script.read_text(encoding="utf-8")
    for statement in _split_statements(text):
        match = _ADD_COLUMN_RE.search(statement)
        if match and _column_exists(conn, match.group(1), match.group(2)):
            continue
        conn.execute(statement)
    conn.execute(
        "INSERT OR REPLACE INTO {} (version, applied_at) VALUES (?, ?)".format(
            SCHEMA_VERSION_TABLE
        ),
        (version, now_ms()),
    )


def db_path(conn: sqlite3.Connection) -> Path | None:
    """连接指向的库文件路径。内存库返回 None。"""
    row = conn.execute("PRAGMA database_list").fetchone()
    if row is None or not row[2]:
        return None
    return Path(row[2])


def _backup(conn: sqlite3.Connection, path: Path) -> Path:
    """备份当前库到 ``museloop.db.bak``。"""
    backup_file = path.parent / BACKUP_FILENAME
    target = sqlite3.connect(backup_file)
    try:
        conn.backup(target)
    finally:
        target.close()
    return backup_file


def _restore(conn: sqlite3.Connection, backup_file: Path) -> None:
    """把备份还原回主库。"""
    source = sqlite3.connect(backup_file)
    try:
        source.backup(conn)
    finally:
        source.close()


def migrate(conn: sqlite3.Connection, path: Path | None = None) -> int:
    """把库升到最新结构，返回升到的版本号。

    没有待跑脚本时什么都不做（连备份都不做）。有脚本时先备份，
    在事务里跑；跑失败就回滚到备份，不留半截库。

    ``path`` 不传就从连接自己取库文件路径。
    """
    _ensure_version_table(conn)
    version = current_version(conn)
    pending = [(v, name, p) for v, name, p in _scripts() if v > version]
    if not pending:
        return version

    target_path = path or db_path(conn)
    backup_file = None
    if target_path is not None:
        backup_file = _backup(conn, target_path)

    try:
        for script_version, _name, script in pending:
            conn.execute("BEGIN")
            try:
                _apply_script(conn, script, script_version)
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
    except Exception as exc:
        if backup_file is not None:
            _restore(conn, backup_file)
        raise MigrationError("结构升级失败，已回滚到备份：{}".format(exc)) from exc

    return current_version(conn)


def applied_versions(conn: sqlite3.Connection) -> list[int]:
    """已执行过的迁移版本号。"""
    _ensure_version_table(conn)
    rows = conn.execute(
        "SELECT version FROM {} ORDER BY version".format(SCHEMA_VERSION_TABLE)
    ).fetchall()
    return [int(row["version"]) for row in rows]
