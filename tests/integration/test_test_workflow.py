"""Python 测试主工作流：分片真跑一遍，产物齐全（P0-091）。

集成层：真 pytest 子进程，真文件系统产物。不写桩。
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from museloop.verify.shards import ARTIFACT_NAME, build_shards
from museloop.verify.workflow import TestWorkflow


@pytest.fixture()
def 小项目(tmp_path):
    """一个最小 pytest 项目：两片，一片绿一片红。"""
    根 = tmp_path / "proj"
    (根 / "tests" / "unit").mkdir(parents=True)
    (根 / "tests" / "integration").mkdir(parents=True)
    (根 / "src" / "museloop").mkdir(parents=True)
    (根 / "src" / "museloop" / "算术.py").write_text(
        "def 加(a, b):\n    return a + b\n", encoding="utf-8"
    )
    (根 / "tests" / "unit" / "test_good.py").write_text(
        "def test_绿():\n    assert True\n", encoding="utf-8"
    )
    (根 / "tests" / "integration" / "test_bad.py").write_text(
        "def test_红():\n    assert 1 == 2\n", encoding="utf-8"
    )
    return 根


def test_按目录分片跑完(小项目):
    workflow = TestWorkflow(project_root=小项目)

    结果 = workflow.run()

    assert {片.name for 片 in 结果} == {"unit", "integration"}


def test_绿的片给出零退出码(小项目):
    workflow = TestWorkflow(project_root=小项目)

    结果 = workflow.run()

    绿片 = [片 for 片 in 结果 if 片.name == "unit"][0]
    assert 绿片.exit_code == 0


def test_红的片给出非零退出码并抓出失败用例(小项目):
    workflow = TestWorkflow(project_root=小项目)

    结果 = workflow.run()

    红片 = [片 for 片 in 结果 if 片.name == "integration"][0]
    assert 红片.exit_code != 0
    assert any("test_红" in 用例 for 用例 in 红片.failed_tests)


def test_跑完写出失败上下文产物(小项目, tmp_path):
    产物目录 = tmp_path / "artifacts"
    workflow = TestWorkflow(project_root=小项目, output_dir=产物目录)

    workflow.run()

    产物 = 产物目录 / ARTIFACT_NAME
    assert 产物.exists()
    数据 = json.loads(产物.read_text(encoding="utf-8"))
    assert len(数据) == 2
    分片名 = {项["分片"] for 项 in 数据}
    assert 分片名 == {"unit", "integration"}


def test_失败上下文里有失败用例与输出(小项目, tmp_path):
    产物目录 = tmp_path / "artifacts"
    workflow = TestWorkflow(project_root=小项目, output_dir=产物目录)

    workflow.run()

    数据 = json.loads((产物目录 / ARTIFACT_NAME).read_text(encoding="utf-8"))
    红片 = [项 for 项 in 数据 if 项["分片"] == "integration"][0]
    assert 红片["退出码"] != 0
    assert 红片["失败用例"]


def test_全绿时整体算通过(小项目, tmp_path):
    (小项目 / "tests" / "integration" / "test_bad.py").write_text(
        "def test_也绿():\n    assert True\n", encoding="utf-8"
    )
    workflow = TestWorkflow(project_root=小项目, output_dir=tmp_path / "artifacts")

    结果 = workflow.run()

    assert all(片.exit_code == 0 for 片 in 结果)


def test_跑完产出覆盖率(小项目, tmp_path):
    workflow = TestWorkflow(project_root=小项目, output_dir=tmp_path / "artifacts")

    结果 = workflow.run()

    绿片 = [片 for 片 in 结果 if 片.name == "unit"][0]
    assert 绿片.coverage is not None


def test_没有测试时给出空结果(小项目):
    for 文件 in (小项目 / "tests").rglob("test_*.py"):
        文件.unlink()
    workflow = TestWorkflow(project_root=小项目)

    assert workflow.run() == []


def test_本仓库按目录分层跑通并出覆盖率(tmp_path):
    """P0-082：pytest 能按目录分层跑通并产出覆盖率。

    跑本仓库真的 tests/unit，不拿迷你样例糊弄。
    集成层不真跑 —— 那会再次收集到本文件，pytest 套 pytest 没完没了。
    """
    仓库根 = Path(__file__).resolve().parents[2]

    workflow = TestWorkflow(
        project_root=仓库根,
        output_dir=tmp_path / "artifacts",
        分片白名单=["unit"],
    )
    结果 = workflow.run()

    assert [片.name for 片 in 结果] == ["unit"]
    assert 结果[0].exit_code == 0, "单元层没跑通"
    assert 结果[0].coverage is not None, "单元层没出覆盖率"


def test_本仓库的测试文件按层分好片():
    """P0-082：本仓库的测试目录按层分片，集成层单独成片。"""
    仓库根 = Path(__file__).resolve().parents[2]

    测试文件 = sorted(
        str(路径.relative_to(仓库根))
        for 路径 in (仓库根 / "tests").rglob("test_*.py")
    )
    分片 = build_shards(测试文件)

    名字表 = {片.name for 片 in 分片}
    assert "unit" in 名字表
    assert "integration" in 名字表


def test_本仓库跑完写出失败上下文产物(tmp_path):
    """P0-091：本仓库跑完产物齐全。"""
    仓库根 = Path(__file__).resolve().parents[2]
    产物目录 = tmp_path / "artifacts"

    workflow = TestWorkflow(
        project_root=仓库根,
        output_dir=产物目录,
        分片白名单=["unit"],
    )
    workflow.run()

    产物 = 产物目录 / ARTIFACT_NAME
    assert 产物.exists()
    数据 = json.loads(产物.read_text(encoding="utf-8"))
    assert {项["分片"] for 项 in 数据} == {"unit"}
    for 项 in 数据:
        assert 项["退出码"] == 0
        assert 项["结论"] == "通过"
