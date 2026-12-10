"""规格表是唯一功能基准：留项集合要从这里读出来。

纯逻辑：解析 ``docs/功能规格-P0.md`` 的表格。
"""

from __future__ import annotations

import pytest

from museloop.verify.spec import (
    SpecError,
    load_spec,
    retained_codes,
)

样例表格 = """# 规格

## 2. 第一批 P0（必须做）

| 编号 | 域 | 白话说明 | 来源 | 上游条目 | 借鉴自(上游:行) | 规模 | 验收方式 | 你的选择 |
|---|---|---|---|---|---|---|---|---|
| P0-001 | 派工与协作 | 把任务派给新终端 | CAO | CA-A03 | CAO x.py:1 | XL | 派工后终端被创建 | 留 |
| P0-002 | 派工与协作 | 查终端状态 | CAO | CA-A06 | CAO x.py:2 | S | 四条命令都能落到终端 | 留 |

## 3. 第二批 P1（后做）

| 编号 | 域 | 白话说明 | 来源 | 上游条目 | 借鉴自(上游:行) | 规模 | 验收方式 | 你的选择 |
|---|---|---|---|---|---|---|---|---|
| P1-001 | 定时任务 | 到点自动触发 | 自研 | — | — | M | 到点能触发 | 留 |
| P1-002 | 定时任务 | 砍掉的那条 | 自研 | — | — | M | 无 | 砍 |
"""


def test_读得出留项编号(tmp_path):
    路径 = tmp_path / "功能规格.md"
    路径.write_text(样例表格, encoding="utf-8")

    assert retained_codes(路径) == ["P0-001", "P0-002", "P1-001"]


def test_砍掉的条目不算留项(tmp_path):
    路径 = tmp_path / "功能规格.md"
    路径.write_text(样例表格, encoding="utf-8")

    规格表 = load_spec(路径)

    assert 规格表["P1-002"].retained is False
    assert "P1-002" not in retained_codes(路径)


def test_读得出域功能名与批次(tmp_path):
    路径 = tmp_path / "功能规格.md"
    路径.write_text(样例表格, encoding="utf-8")

    条目 = load_spec(路径)["P0-001"]

    assert 条目.domain == "派工与协作"
    assert 条目.title == "把任务派给新终端"
    assert 条目.batch == "第一批"
    assert 条目.acceptance == "派工后终端被创建"


def test_第二批标成第二批(tmp_path):
    路径 = tmp_path / "功能规格.md"
    路径.write_text(样例表格, encoding="utf-8")

    assert load_spec(路径)["P1-001"].batch == "第二批"


def test_规格文件不存在时报中文错(tmp_path):
    with pytest.raises(SpecError) as failure:
        load_spec(tmp_path / "没有这个文件.md")

    assert "规格" in str(failure.value)


def test_仓库里真规格表有171条留项():
    编号表 = retained_codes("docs/功能规格-P0.md")

    assert len(编号表) == 171
    assert 编号表[0] == "P0-001"
    assert "P1-069" in 编号表


def test_仓库里真规格表没有记忆相关条目():
    编号表 = retained_codes("docs/功能规格-P0.md")

    assert "P0-047" not in 编号表
    assert "P0-048" not in 编号表
    assert "P0-049" not in 编号表
