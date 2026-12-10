"""命令行：verify 与 feature 两个模块的行为。

用 Typer 的测试客户端跑（Typer 自带 click.testing.CliRunner）。
命令真跑，不写桩后端。
"""

from __future__ import annotations

import pytest
from typer.testing import CliRunner

from museloop.cli.feature import app as feature_app
from museloop.cli.verify import app as verify_app

runner = CliRunner()


@pytest.fixture()
def 登记目录(tmp_path):
    目录 = tmp_path / "features"
    目录.mkdir()
    (目录 / "P0-095.yaml").write_text(
        "编号: P0-095\n"
        "需求: 功能注册表\n"
        "验收命令: '{python} -c pass'\n"
        "批次: 第一批\n"
        "依赖: []\n",
        encoding="utf-8",
    )
    (目录 / "P0-096.yaml").write_text(
        "编号: P0-096\n"
        "需求: 验收命令约定\n"
        "验收命令: '{python} -c \"import sys; sys.exit(1)\"}'\n"
        "批次: 第一批\n"
        "依赖: []\n",
        encoding="utf-8",
    )
    return 目录


def test_跑一条功能通过时退出码为零(登记目录):
    结果 = runner.invoke(
        verify_app,
        ["feature", "P0-095", "--登记目录", str(登记目录)],
    )

    assert 结果.exit_code == 0
    assert "通过" in 结果.output


def test_跑一条功能失败时退出码非零且显示原因(登记目录):
    结果 = runner.invoke(
        verify_app,
        ["feature", "P0-096", "--登记目录", str(登记目录)],
    )

    assert 结果.exit_code != 0
    assert "失败" in 结果.output


def test_跑一条没登记的功能报错(登记目录):
    结果 = runner.invoke(
        verify_app,
        ["feature", "P0-999", "--登记目录", str(登记目录)],
    )

    assert 结果.exit_code != 0
    assert "P0-999" in 结果.output


def test_跑全部输出通过与失败清单(登记目录):
    结果 = runner.invoke(verify_app, ["all", "--登记目录", str(登记目录)])

    assert 结果.exit_code != 0
    assert "P0-095" in 结果.output
    assert "P0-096" in 结果.output
    assert "通过" in 结果.output
    assert "失败" in 结果.output


def test_全部通过时退出码为零(tmp_path):
    目录 = tmp_path / "features"
    目录.mkdir()
    (目录 / "P0-095.yaml").write_text(
        "编号: P0-095\n"
        "需求: 功能注册表\n"
        "验收命令: '{python} -c pass'\n"
        "批次: 第一批\n"
        "依赖: []\n",
        encoding="utf-8",
    )

    结果 = runner.invoke(verify_app, ["all", "--登记目录", str(目录)])

    assert 结果.exit_code == 0


def test_查状态列出每条功能(登记目录):
    结果 = runner.invoke(verify_app, ["status", "--登记目录", str(登记目录)])

    assert 结果.exit_code == 0
    assert "P0-095" in 结果.output
    assert "P0-096" in 结果.output
    assert "未跑" in 结果.output


def test_查一条功能的状态(登记目录):
    结果 = runner.invoke(
        verify_app,
        ["status", "P0-095", "--登记目录", str(登记目录)],
    )

    assert 结果.exit_code == 0
    assert "P0-095" in 结果.output


def test_验证树能打印(登记目录, tmp_path):
    契约目录 = tmp_path / "contract"
    契约目录.mkdir()
    (契约目录 / "herdr.yaml").write_text(
        "依赖: herdr-core\n契约:\n  - 键: 起会话\n", encoding="utf-8"
    )

    结果 = runner.invoke(
        verify_app,
        ["tree", "--登记目录", str(登记目录), "--契约目录", str(契约目录)],
    )

    assert 结果.exit_code == 0
    assert "herdr-core" in 结果.output


def test_功能列表列出登记项(登记目录):
    结果 = runner.invoke(feature_app, ["list", "--登记目录", str(登记目录)])

    assert 结果.exit_code == 0
    assert "P0-095" in 结果.output
    assert "功能注册表" in 结果.output


def test_功能列表能按状态筛(登记目录):
    结果 = runner.invoke(
        feature_app,
        ["list", "--状态", "未跑", "--登记目录", str(登记目录)],
    )

    assert 结果.exit_code == 0
    assert "P0-095" in 结果.output


def test_登记功能缺验收命令会失败(登记目录):
    结果 = runner.invoke(
        feature_app,
        [
            "add",
            "P0-100",
            "--需求",
            "新功能",
            "--登记目录",
            str(登记目录),
        ],
    )

    assert 结果.exit_code != 0
    assert "验收命令" in 结果.output


def test_登记功能成功会写文件(登记目录):
    结果 = runner.invoke(
        feature_app,
        [
            "add",
            "P0-100",
            "--需求",
            "新功能",
            "--验收命令",
            "museloop verify feature P0-100",
            "--登记目录",
            str(登记目录),
        ],
    )

    assert 结果.exit_code == 0
    文本 = (登记目录 / "P0-100.yaml").read_text(encoding="utf-8")
    assert "编号: P0-100" in 文本
    assert "验收命令: museloop verify feature P0-100" in 文本


def test_检查登记项全合规时退出码为零(登记目录):
    结果 = runner.invoke(
        feature_app,
        ["check", "--登记目录", str(登记目录)],
    )

    assert 结果.exit_code == 0
    assert "合规" in 结果.output


def test_检查出缺验收命令时退出码非零(tmp_path):
    目录 = tmp_path / "features"
    目录.mkdir()
    (目录 / "P0-096.yaml").write_text(
        "编号: P0-096\n需求: 缺了验收命令\n批次: 第一批\n依赖: []\n",
        encoding="utf-8",
    )

    结果 = runner.invoke(
        feature_app,
        ["check", "--登记目录", str(目录)],
    )

    assert 结果.exit_code != 0
    assert "P0-096" in 结果.output
    assert "验收命令" in 结果.output
