"""表结构照规格建：逐列逐索引比对 ``docs/规格-数据表.md``。

改 ``schema.py`` 就得同步改规格文档，这份测试是那道闸。
"""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from museloop.adapters.db.schema import INDEX_NAMES, TABLE_NAMES

DOC_PATH = Path(__file__).resolve().parents[2] / "docs/规格-数据表.md"
HEAD_RE = re.compile(r"^### (\w+)\s*$")


def _parse_spec() -> dict[str, dict]:
    """从规格文档里解析出表名、列与索引。"""
    tables: dict[str, dict] = {}
    current: dict | None = None
    for line in DOC_PATH.read_text(encoding="utf-8").splitlines():
        match = HEAD_RE.match(line)
        if match:
            current = {"columns": [], "indexes": []}
            tables[match.group(1)] = current
            continue
        if current is None or not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) == 5 and cells[1] in ("TEXT", "INTEGER", "REAL") and cells[2] in ("是", "否"):
            current["columns"].append({"name": cells[0], "type": cells[1], "nullable": cells[2] == "是"})
        elif len(cells) == 4 and cells[1] and cells[2] in ("是", "否"):
            columns = [c.strip() for c in cells[1].strip("()").split(",")]
            current["indexes"].append({"name": cells[0], "columns": columns, "unique": cells[2] == "是"})
    return tables


# ``schema_version`` 是升级器自己用的表，文档第 8 章有定义，但不计入 46 张业务表。
迁移器自有表 = {"schema_version"}

# 规格末尾「迁移顺序建议」点名要建、但没写进各表索引表的索引。
# 最终结构里有它们，v2 迁移脚本建出来。
MIGRATION_ADDED_INDEXES = {
    "events": [("idx_events_project", ["project_id", "seq"], False)],
}


def _with_migration_indexes(spec: dict[str, dict]) -> dict[str, dict]:
    for table_name, extra in MIGRATION_ADDED_INDEXES.items():
        for name, columns, unique in extra:
            spec[table_name]["indexes"].append(
                {"name": name, "columns": columns, "unique": unique}
            )
    return spec


SPEC = {
    name: table
    for name, table in _with_migration_indexes(_parse_spec()).items()
    if name not in 迁移器自有表
}


def test_规格里有四十六张表() -> None:
    assert len(SPEC) == 46


def test_建出来的表与规格一一对应(conn) -> None:
    actual = {
        row["name"]
        for row in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")
        if not row["name"].startswith("sqlite_")
    }
    assert actual - 迁移器自有表 == set(SPEC)
    assert set(TABLE_NAMES) == set(SPEC)


@pytest.mark.parametrize("table_name", sorted(SPEC))
def test_每张表的列与规格一致(conn, table_name: str) -> None:
    actual = {row["name"]: row for row in conn.execute("PRAGMA table_info({})".format(table_name))}
    expected = {col["name"]: col for col in SPEC[table_name]["columns"]}
    assert set(actual) == set(expected), "表 {} 的列与规格不一致".format(table_name)
    for name, spec_col in expected.items():
        assert actual[name]["type"].upper() == spec_col["type"], "列 {} 的类型不对".format(name)
        assert bool(actual[name]["notnull"]) == (not spec_col["nullable"]), \
            "列 {} 的可空性不对".format(name)


@pytest.mark.parametrize("table_name", sorted(SPEC))
def test_每张表的索引与规格一致(conn, table_name: str) -> None:
    actual = {
        row["name"]: row
        for row in conn.execute("PRAGMA index_list({})".format(table_name))
        if not row["name"].startswith("sqlite_")
    }
    expected = {idx["name"]: idx for idx in SPEC[table_name]["indexes"]}
    assert set(actual) == set(expected), "表 {} 的索引与规格不一致".format(table_name)
    for name, spec_idx in expected.items():
        assert bool(actual[name]["unique"]) == spec_idx["unique"], \
            "索引 {} 的唯一性不对".format(name)
        columns = [
            row["name"]
            for row in conn.execute("PRAGMA index_info({})".format(name))
        ]
        assert columns == spec_idx["columns"], "索引 {} 的列不对".format(name)


def test_索引清单与规格一致() -> None:
    expected = {
        idx["name"]
        for table in SPEC.values()
        for idx in table["indexes"]
    }
    assert set(INDEX_NAMES) == expected
    assert len(INDEX_NAMES) == 81


def test_不建外键约束(conn) -> None:
    for table_name in SPEC:
        rows = conn.execute("PRAGMA foreign_key_list({})".format(table_name)).fetchall()
        assert not rows, "表 {} 不该有外键约束".format(table_name)


def test_不建记忆表(conn) -> None:
    actual = {
        row["name"]
        for row in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")
    }
    assert not any("memory" in name or "记忆" in name for name in actual)
