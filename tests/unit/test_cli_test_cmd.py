"""测试主工作流的命令行入口：分片跑 pytest 并出产物（P0-091）。"""

from __future__ import annotations

import json

import pytest
from typer.testing import CliRunner

from museloop.cli.verify import app as verify_app
from museloop.verify.shards import ARTIFACT_NAME

runner = CliRunner()


@pytest.fixture()
def 小项目(tmp_path):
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


def test_测试命令按分片跑并出产物(小项目, tmp_path):
    产物目录 = tmp_path / "artifacts"

    结果 = runner.invoke(
        verify_app,
        ["test", "--项目根", str(小项目), "--产物目录", str(产物目录)],
    )

    assert 结果.exit_code != 0
    assert "unit" in 结果.output
    assert "integration" in 结果.output


def test_测试命令写出失败上下文产物(小项目, tmp_path):
    产物目录 = tmp_path / "artifacts"

    runner.invoke(
        verify_app,
        ["test", "--项目根", str(小项目), "--产物目录", str(产物目录)],
    )

    产物 = 产物目录 / ARTIFACT_NAME
    assert 产物.exists()
    数据 = json.loads(产物.read_text(encoding="utf-8"))
    assert {项["分片"] for 项 in 数据} == {"unit", "integration"}


def test_测试命令全绿时退出码为零(小项目, tmp_path):
    (小项目 / "tests" / "integration" / "test_bad.py").write_text(
        "def test_也绿():\n    assert True\n", encoding="utf-8"
    )

    结果 = runner.invoke(
        verify_app,
        ["test", "--项目根", str(小项目), "--产物目录", str(tmp_path / "artifacts")],
    )

    assert 结果.exit_code == 0
