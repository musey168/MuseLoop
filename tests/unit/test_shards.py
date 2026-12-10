"""Python 测试主工作流：分片与失败上下文产物齐全（P0-091）。

纯逻辑：分片怎么切、产物写什么。跑测试本身是 subprocess 的事。
"""

from __future__ import annotations

import json

import pytest

from museloop.verify.shards import (
    ShardError,
    build_shards,
    failure_context,
    write_artifacts,
)


def test_按测试目录切分片():
    分片 = build_shards(["tests/unit/test_a.py", "tests/unit/test_b.py", "tests/integration/test_c.py"])

    名字表 = [分片.name for 分片 in 分片]
    assert "unit" in 名字表
    assert "integration" in 名字表


def test_同一个目录里的文件分到同一片():
    分片 = build_shards(["tests/unit/test_a.py", "tests/unit/test_b.py"])

    assert len(分片) == 1
    assert 分片[0].tests == ["tests/unit/test_a.py", "tests/unit/test_b.py"]


def test_目录不在已知层里单独成片():
    分片 = build_shards(["tests/contract/test_x.py"])

    assert 分片[0].name == "contract"


def test_空列表给不出分片():
    assert build_shards([]) == []


def test_失败上下文记下哪条失败与输出():
    上下文 = failure_context(
        shard_name="unit",
        exit_code=1,
        stdout="3 failed, 1 passed",
        stderr="断言不成立",
        failed_tests=["tests/unit/test_a.py::test_某条"],
    )

    assert 上下文["分片"] == "unit"
    assert 上下文["退出码"] == 1
    assert 上下文["失败用例"] == ["tests/unit/test_a.py::test_某条"]
    assert "断言不成立" in 上下文["错误输出"]


def test_成功时上下文标明通过():
    上下文 = failure_context(shard_name="unit", exit_code=0, stdout="ok", stderr="")

    assert 上下文["退出码"] == 0
    assert 上下文["失败用例"] == []


def test_产物写成json文件(tmp_path):
    上下文 = failure_context(shard_name="unit", exit_code=1, stdout="", stderr="炸了")

    路径 = write_artifacts(tmp_path, [{"分片": "unit", **上下文}])

    assert 路径.exists()
    数据 = json.loads(路径.read_text(encoding="utf-8"))
    assert 数据[0]["分片"] == "unit"


def test_没有分片时报错(tmp_path):
    with pytest.raises(ShardError) as failure:
        write_artifacts(tmp_path, [])

    assert "分片" in str(failure.value)


def test_产物文件名按要求(tmp_path):
    路径 = write_artifacts(tmp_path, [{"分片": "unit", "退出码": 0}])

    assert 路径.name == "失败上下文.json"
