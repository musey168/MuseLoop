"""验收服务连真 SQLite 跑一遍：跑完状态真的写回库（P0-098）。

集成层：真 SQLite 临时库。跑的命令也是真的（真 python 进程）。
"""

from __future__ import annotations

import sqlite3
import sys

import pytest

from museloop.verify.registry import FeatureEntry
from museloop.verify.service import VerifyService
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


def 登记(store, code, command):
    store.register(
        code=code,
        title=code,
        domain="验收与工程化",
        batch="第一批",
        requirement="需求 {}".format(code),
        acceptance_command=command,
    )
    return FeatureEntry(
        code=code,
        requirement="需求 {}".format(code),
        acceptance_command=command,
        batch="第一批",
        dependencies=(),
    )


def test_跑完验收状态写回库并能读回(库):
    store = FeatureStore(库)
    条目 = 登记(store, "P0-095", f'{sys.executable} -c "pass"')
    service = VerifyService(registry=[条目], store=store)

    service.run_feature("P0-095")

    行 = store.get_by_code("P0-095")
    assert 行["status"] == "通过"
    assert 行["last_exit_code"] == 0
    assert 行["last_run_at"] is not None


def test_失败的验收把失败原因写回库(库):
    store = FeatureStore(库)
    条目 = 登记(
        store,
        "P0-096",
        f'{sys.executable} -c "import sys; print(\'原因在这\'); sys.exit(2)"',
    )
    service = VerifyService(registry=[条目], store=store)

    service.run_feature("P0-096")

    行 = store.get_by_code("P0-096")
    assert 行["status"] == "失败"
    assert 行["last_exit_code"] == 2
    记录 = store.runs("P0-096")
    assert "原因在这" in (记录[0]["stdout_digest"] or "")


def test_跑完全部后库里有每条的状态(库):
    store = FeatureStore(库)
    条目表 = [
        登记(store, "P0-095", f'{sys.executable} -c "pass"'),
        登记(store, "P0-096", f'{sys.executable} -c "import sys; sys.exit(1)"'),
    ]
    service = VerifyService(registry=条目表, store=store)

    汇总 = service.run_all()

    assert 汇总.total == 2
    assert 汇总.passed == 1
    assert 汇总.failed == 1
    统计 = store.counts()
    assert 统计["通过"] == 1
    assert 统计["失败"] == 1


def test_状态表从库里读出来(库):
    store = FeatureStore(库)
    条目 = 登记(store, "P0-095", f'{sys.executable} -c "pass"')
    service = VerifyService(registry=[条目], store=store)

    service.run_feature("P0-095")
    状态表 = service.status()

    assert 状态表[0].status == "通过"
    assert 状态表[0].exit_code == 0


def test_每次运行留一条运行记录(库):
    store = FeatureStore(库)
    条目 = 登记(store, "P0-095", f'{sys.executable} -c "pass"')
    service = VerifyService(registry=[条目], store=store)

    service.run_feature("P0-095")
    service.run_feature("P0-095")

    assert len(store.runs("P0-095")) == 2
