"""验收状态回写：跑完把结果写回 ``features`` 表（P0-098）。

集成层：真 SQLite 临时库 + 真迁移器，不写桩后端。
"""

from __future__ import annotations

import sqlite3

import pytest

from museloop.verify.store import FeatureStore


@pytest.fixture()
def 库(tmp_path):
    """真 SQLite 临时库，表结构按规格建。"""
    from museloop.adapters.db.schema import create_schema

    conn = sqlite3.connect(tmp_path / "museloop.db")
    conn.row_factory = sqlite3.Row
    create_schema(conn)
    try:
        yield conn
    finally:
        conn.close()


def test_登记一条功能后能按编号读回(库):
    store = FeatureStore(库)

    store.register(
        code="P0-095",
        title="功能注册表",
        domain="验收与工程化",
        batch="第一批",
        requirement="功能注册表：一条功能 = 需求 + 验收命令 + 状态",
        acceptance_command="museloop verify feature P0-095",
    )

    条目 = store.get_by_code("P0-095")
    assert 条目 is not None
    assert 条目["title"] == "功能注册表"
    assert 条目["status"] == "未跑"
    assert 条目["last_exit_code"] is None


def test_登记缺验收命令会被拒(库):
    store = FeatureStore(库)

    with pytest.raises(ValueError) as failure:
        store.register(
            code="P0-095",
            title="功能注册表",
            domain="验收与工程化",
            batch="第一批",
            requirement="功能注册表",
            acceptance_command="",
        )

    assert "验收命令" in str(failure.value)


def test_跑完把状态回写为通过(库):
    store = FeatureStore(库)
    store.register(
        code="P0-095",
        title="功能注册表",
        domain="验收与工程化",
        batch="第一批",
        requirement="功能注册表",
        acceptance_command="museloop verify feature P0-095",
    )

    store.write_back_run(
        feature_code="P0-095",
        status="通过",
        exit_code=0,
        stdout_digest="跑完了",
        stderr_digest=None,
        duration_ms=12,
    )

    条目 = store.get_by_code("P0-095")
    assert 条目["status"] == "通过"
    assert 条目["last_exit_code"] == 0
    assert 条目["last_run_at"] is not None
    assert 条目["last_run_id"] is not None


def test_跑完把状态回写为失败(库):
    store = FeatureStore(库)
    store.register(
        code="P0-096",
        title="验收命令约定",
        domain="验收与工程化",
        batch="第一批",
        requirement="验收命令约定",
        acceptance_command="museloop verify feature P0-096",
    )

    store.write_back_run(
        feature_code="P0-096",
        status="失败",
        exit_code=2,
        stdout_digest="",
        stderr_digest="原因在这",
        duration_ms=30,
    )

    条目 = store.get_by_code("P0-096")
    assert 条目["status"] == "失败"
    assert 条目["last_exit_code"] == 2


def test_每次验收留一条运行记录(库):
    store = FeatureStore(库)
    store.register(
        code="P0-095",
        title="功能注册表",
        domain="验收与工程化",
        batch="第一批",
        requirement="功能注册表",
        acceptance_command="museloop verify feature P0-095",
    )

    store.write_back_run(feature_code="P0-095", status="通过", exit_code=0, duration_ms=1)
    store.write_back_run(feature_code="P0-095", status="失败", exit_code=1, duration_ms=1)

    记录 = store.runs("P0-095")
    assert len(记录) == 2
    assert 记录[0]["status"] == "失败"


def test_状态回写后能按状态筛出功能总览(库):
    store = FeatureStore(库)
    for 编号 in ("P0-095", "P0-096"):
        store.register(
            code=编号,
            title=编号,
            domain="验收与工程化",
            batch="第一批",
            requirement=编号,
            acceptance_command="museloop verify feature {}".format(编号),
        )

    store.write_back_run(feature_code="P0-095", status="通过", exit_code=0, duration_ms=1)

    通过的 = store.list(status="通过")
    assert [项["feature_code"] for 项 in 通过的] == ["P0-095"]
    assert len(store.list()) == 2


def test_统计出各状态条数(库):
    store = FeatureStore(库)
    for 编号 in ("P0-095", "P0-096", "P0-097"):
        store.register(
            code=编号,
            title=编号,
            domain="验收与工程化",
            batch="第一批",
            requirement=编号,
            acceptance_command="museloop verify feature {}".format(编号),
        )
    store.write_back_run(feature_code="P0-095", status="通过", exit_code=0, duration_ms=1)
    store.write_back_run(feature_code="P0-096", status="失败", exit_code=1, duration_ms=1)

    统计 = store.counts()

    assert 统计["总数"] == 3
    assert 统计["通过"] == 1
    assert 统计["失败"] == 1
    assert 统计["未跑"] == 1


def test_编号不存在时回写会报错(库):
    store = FeatureStore(库)

    with pytest.raises(LookupError) as failure:
        store.write_back_run(feature_code="P0-999", status="通过", exit_code=0, duration_ms=1)

    assert "P0-999" in str(failure.value)


def test_重复登记同一个编号会报错(库):
    store = FeatureStore(库)
    store.register(
        code="P0-095",
        title="功能注册表",
        domain="验收与工程化",
        batch="第一批",
        requirement="功能注册表",
        acceptance_command="museloop verify feature P0-095",
    )

    with pytest.raises(ValueError) as failure:
        store.register(
            code="P0-095",
            title="再来一次",
            domain="验收与工程化",
            batch="第一批",
            requirement="功能注册表",
            acceptance_command="museloop verify feature P0-095",
        )

    assert "P0-095" in str(failure.value)
