"""登记项检查：新增功能必须同时登记验收命令，缺失则检查失败（P0-095）。

「检查」是一条独立的动作：扫全登记目录，把不合规的登记项一条条报出来。
"""

from __future__ import annotations

import pytest

from museloop.verify.check import 检查登记项, 登记项问题
from museloop.verify.registry import RegistryError


def 写(directory, name, 正文):
    路径 = directory / name
    路径.write_text(正文, encoding="utf-8")
    return 路径


def test_登记项齐全时没有问题(tmp_path):
    写(
        tmp_path,
        "P0-095.yaml",
        "编号: P0-095\n"
        "需求: 功能注册表\n"
        "验收命令: museloop verify feature P0-095\n"
        "批次: 第一批\n"
        "依赖: []\n",
    )

    问题 = 检查登记项(tmp_path)

    assert 问题 == []


def test_缺验收命令报出问题(tmp_path):
    写(
        tmp_path,
        "P0-096.yaml",
        "编号: P0-096\n需求: 缺了验收命令\n批次: 第一批\n依赖: []\n",
    )

    问题 = 检查登记项(tmp_path)

    assert len(问题) == 1
    assert "P0-096" in 问题[0].说明
    assert "验收命令" in 问题[0].说明


def test_多个问题都报出来(tmp_path):
    写(tmp_path, "P0-096.yaml", "编号: P0-096\n需求: 缺了\n批次: 第一批\n依赖: []\n")
    写(
        tmp_path,
        "P0-097.yaml",
        "编号: P0-097\n"
        "需求: 批次不对\n"
        "验收命令: museloop verify feature P0-097\n"
        "批次: 第三批\n"
        "依赖: []\n",
    )

    问题 = 检查登记项(tmp_path)

    assert len(问题) == 2
    assert {项.编号 for 项 in 问题} == {"P0-096", "P0-097"}


def test_问题带编号能定位到文件(tmp_path):
    写(tmp_path, "P0-096.yaml", "编号: P0-096\n需求: 缺了\n批次: 第一批\n依赖: []\n")

    问题 = 检查登记项(tmp_path)

    assert 问题[0].编号 == "P0-096"
    assert 问题[0].文件名 == "P0-096.yaml"


def test_登记目录不存在时报中文错(tmp_path):
    with pytest.raises(RegistryError):
        检查登记项(tmp_path / "不存在")


def test_问题对象能直接读成中文():
    项 = 登记项问题(编号="P0-096", 文件名="P0-096.yaml", 说明="缺验收命令")

    assert "P0-096" in str(项)
    assert "缺验收命令" in str(项)
