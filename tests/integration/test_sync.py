"""登记目录同步进 features 表：跑完状态即时变化（P0-098）。

集成层：真 SQLite 临时库。
"""

from __future__ import annotations

import sqlite3

import pytest

from museloop.verify.registry import FeatureEntry
from museloop.verify.store import FeatureStore


@pytest.fixture()
def 库(tmp_path):
    from museloop.adapters.db.schema import create_schema

    conn = sqlite3.connect(tmp_path / "museloop.db")
    conn.row_factory = sqlite3.Row
    create_schema(conn)
    try:
        yield conn
    finally:
        conn.close()


def 条目(code: str) -> FeatureEntry:
    return FeatureEntry(
        code=code,
        requirement="需求 {}".format(code),
        acceptance_command="museloop verify feature {}".format(code),
        batch="第一批",
        dependencies=(),
    )


def test_同步把登记目录写进features表(库):
    store = FeatureStore(库)

    结果 = store.sync_registry([条目("P0-095"), 条目("P0-096")])

    assert 结果["新增"] == 2
    assert 结果["更新"] == 0
    assert len(store.list()) == 2


def test_同步是幂等的(库):
    store = FeatureStore(库)

    store.sync_registry([条目("P0-095")])
    结果 = store.sync_registry([条目("P0-095")])

    assert 结果["新增"] == 0
    assert 结果["更新"] == 0
    assert len(store.list()) == 1


def test_需求变了要更新但不动状态(库):
    store = FeatureStore(库)
    store.sync_registry([条目("P0-095")])
    store.write_back_run(feature_code="P0-095", status="通过", exit_code=0, duration_ms=1)

    改了 = FeatureEntry(
        code="P0-095",
        requirement="新的需求描述",
        acceptance_command="museloop verify feature P0-095",
        batch="第一批",
        dependencies=(),
    )
    结果 = store.sync_registry([改了])

    assert 结果["更新"] == 1
    行 = store.get_by_code("P0-095")
    assert 行["requirement"] == "新的需求描述"
    assert 行["status"] == "通过"


def test_同步不删库里多出来的(库):
    store = FeatureStore(库)
    store.sync_registry([条目("P0-095")])

    store.sync_registry([条目("P0-095"), 条目("P0-096")])

    assert len(store.list()) == 2
