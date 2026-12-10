"""命令行端到端：跑完验收，库里的 features 表状态即时变化（P0-098）。

集成层：真 SQLite 临时库 + 真命令 + 真 Typer 客户端。
"""

from __future__ import annotations

import sqlite3
import sys

import pytest
from typer.testing import CliRunner

from museloop.cli.verify import app as verify_app
from museloop.verify.store import FeatureStore

runner = CliRunner()


@pytest.fixture()
def 环境(tmp_path):
    登记目录 = tmp_path / "features"
    登记目录.mkdir()
    (登记目录 / "P0-095.yaml").write_text(
        "编号: P0-095\n"
        "需求: 功能注册表\n"
        "验收命令: '{python} -c pass'\n"
        "批次: 第一批\n"
        "依赖: []\n",
        encoding="utf-8",
    )
    (登记目录 / "P0-096.yaml").write_text(
        "编号: P0-096\n"
        "需求: 验收命令约定\n"
        "验收命令: '{python} -c \"import sys; sys.exit(3)\"'\n"
        "批次: 第一批\n"
        "依赖: []\n",
        encoding="utf-8",
    )
    库路径 = tmp_path / "museloop.db"
    from museloop.adapters.db.schema import create_schema

    连接 = sqlite3.connect(库路径)
    连接.row_factory = sqlite3.Row
    create_schema(连接)
    连接.close()
    return 登记目录, 库路径


def test_跑一条功能状态写回库(环境):
    登记目录, 库路径 = 环境

    结果 = runner.invoke(
        verify_app,
        ["feature", "P0-095", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )

    assert 结果.exit_code == 0
    连接 = sqlite3.connect(库路径)
    连接.row_factory = sqlite3.Row
    行 = FeatureStore(连接).get_by_code("P0-095")
    assert 行["status"] == "通过"
    assert 行["last_exit_code"] == 0
    连接.close()


def test_跑完全部每条都有状态(环境):
    登记目录, 库路径 = 环境

    结果 = runner.invoke(
        verify_app,
        ["all", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )

    assert 结果.exit_code != 0
    连接 = sqlite3.connect(库路径)
    连接.row_factory = sqlite3.Row
    store = FeatureStore(连接)
    统计 = store.counts()
    assert 统计["总数"] == 2
    assert 统计["通过"] == 1
    assert 统计["失败"] == 1
    连接.close()


def test_跑完后查状态能读到刚跑的结果(环境):
    登记目录, 库路径 = 环境

    runner.invoke(
        verify_app,
        ["all", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )
    结果 = runner.invoke(
        verify_app,
        ["status", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )

    assert 结果.exit_code == 0
    assert "通过" in 结果.output
    assert "失败" in 结果.output


def test_功能总览页要读的表里字段齐全(环境):
    登记目录, 库路径 = 环境

    runner.invoke(
        verify_app,
        ["feature", "P0-095", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )

    连接 = sqlite3.connect(库路径)
    连接.row_factory = sqlite3.Row
    行 = FeatureStore(连接).get_by_code("P0-095")
    for 字段 in ("feature_code", "requirement", "acceptance_command", "status", "last_run_at"):
        assert 字段 in 行.keys()
    连接.close()


def test_功能列表列出库里的通过状态(环境):
    """接口表 1.14：功能列表要带通过状态，状态从库里读。"""
    from museloop.cli.feature import app as feature_app

    登记目录, 库路径 = 环境

    runner.invoke(
        verify_app,
        ["feature", "P0-095", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )
    结果 = runner.invoke(
        feature_app,
        ["list", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )

    assert 结果.exit_code == 0
    assert "通过" in 结果.output


def test_功能列表能按库里的状态筛(环境):
    """筛状态要按库里的状态筛，不是按登记目录里的默认值。"""
    from museloop.cli.feature import app as feature_app

    登记目录, 库路径 = 环境

    runner.invoke(
        verify_app,
        ["feature", "P0-095", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )
    结果 = runner.invoke(
        feature_app,
        ["list", "--状态", "通过", "--登记目录", str(登记目录), "--库路径", str(库路径)],
    )

    assert 结果.exit_code == 0
    assert "P0-095" in 结果.output
    assert "P0-096" not in 结果.output
