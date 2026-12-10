"""登记项生成：规格表的留项集合 == features/ 下的编号集合。

规格 6.1 要求「登记项与规格表一一对应」，这条靠脚本保证，不靠人手维护。
"""

from __future__ import annotations

import pytest

from museloop.verify.generator import (
    GeneratorError,
    check_registry_matches_spec,
    generate_registry,
    render_entry,
)

规格样例 = """# 规格

| 编号 | 域 | 白话说明 | 来源 | 上游条目 | 借鉴自(上游:行) | 规模 | 验收方式 | 你的选择 |
|---|---|---|---|---|---|---|---|---|
| P0-001 | 派工与协作 | 把任务派给新终端 | CAO | CA-A03 | CAO x.py:1 | XL | 派工后终端被创建 | 留 |
| P0-002 | 派工与协作 | 查终端状态 | CAO | CA-A06 | CAO x.py:2 | S | 四条命令都能落到终端 | 留 |
| P1-002 | 定时任务 | 砍掉的那条 | 自研 | — | — | M | 无 | 砍 |
"""


def test_生成的登记项字段齐全(tmp_path):
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"

    条数 = generate_registry(规格, 目录)

    assert 条数 == 2
    文本 = (目录 / "P0-001.yaml").read_text(encoding="utf-8")
    assert "编号: P0-001" in 文本
    assert "验收命令:" in 文本
    assert "批次: 第一批" in 文本
    assert "依赖: []" in 文本


def test_生成的登记项能被读回来(tmp_path):
    from museloop.verify.registry import load_registry

    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"

    generate_registry(规格, 目录)
    登记项 = load_registry(目录)

    assert [项.code for 项 in 登记项] == ["P0-001", "P0-002"]


def test_砍掉的条目不生成登记项(tmp_path):
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"

    generate_registry(规格, 目录)

    assert not (目录 / "P1-002.yaml").exists()


def test_不覆盖已有的登记项(tmp_path):
    from museloop.verify.registry import load_registry

    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"
    目录.mkdir()
    (目录 / "P0-001.yaml").write_text(
        "编号: P0-001\n"
        "需求: 我自己写的需求\n"
        "验收命令: museloop verify feature P0-001\n"
        "批次: 第一批\n"
        "依赖: []\n",
        encoding="utf-8",
    )

    generate_registry(规格, 目录)

    登记项 = load_registry(目录)
    assert 登记项[0].requirement == "我自己写的需求"


def test_登记项与规格一一对应时校验通过(tmp_path):
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"
    generate_registry(规格, 目录)

    差异 = check_registry_matches_spec(规格, 目录)

    assert 差异 == []


def test_登记项少了要报出来(tmp_path):
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"
    generate_registry(规格, 目录)
    (目录 / "P0-002.yaml").unlink()

    差异 = check_registry_matches_spec(规格, 目录)

    assert 差异
    assert any("P0-002" in 项 for 项 in 差异)


def test_登记项多了要报出来(tmp_path):
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"
    generate_registry(规格, 目录)
    (目录 / "P0-999.yaml").write_text(
        "编号: P0-999\n"
        "需求: 多出来的\n"
        "验收命令: museloop verify feature P0-999\n"
        "批次: 第一批\n"
        "依赖: []\n",
        encoding="utf-8",
    )

    差异 = check_registry_matches_spec(规格, 目录)

    assert any("P0-999" in 项 for 项 in 差异)


def test_渲染出的登记项是合法yaml(tmp_path):
    import yaml

    文本 = render_entry(
        code="P0-095",
        requirement="功能注册表：一条功能 = 需求 + 验收命令 + 状态",
        acceptance_command="museloop verify feature P0-095",
        batch="第一批",
        dependencies=["P0-001"],
    )

    内容 = yaml.safe_load(文本)
    assert 内容["编号"] == "P0-095"
    assert 内容["依赖"] == ["P0-001"]


def test_规格表读不出来时生成器报错(tmp_path):
    with pytest.raises(GeneratorError) as failure:
        generate_registry(tmp_path / "没有.md", tmp_path / "features")

    assert "规格" in str(failure.value)
