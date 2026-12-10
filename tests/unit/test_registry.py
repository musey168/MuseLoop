"""功能注册表：一条功能 = 需求 + 验收命令 + 状态（P0-095）。

纯逻辑：读 YAML、校验字段。不碰数据库。
"""

from __future__ import annotations

import pytest

from museloop.verify.registry import (
    BATCHES,
    FeatureEntry,
    RegistryError,
    load_entry,
    load_registry,
)


def write_entry(directory, code: str, requirement: str = "需求甲"):
    path = directory / f"{code}.yaml"
    path.write_text(
        "编号: {编号}\n"
        "需求: {需求}\n"
        "验收命令: museloop verify feature {编号}\n"
        "批次: 第一批\n"
        "依赖: []\n".format(编号=code, 需求=requirement),
        encoding="utf-8",
    )
    return path


def test_登记项读得出编号需求验收命令批次依赖(tmp_path):
    path = write_entry(tmp_path, "P0-095", "功能注册表：一条功能 = 需求 + 验收命令 + 状态")

    entry = load_entry(path)

    assert entry.code == "P0-095"
    assert entry.requirement == "功能注册表：一条功能 = 需求 + 验收命令 + 状态"
    assert entry.acceptance_command == "museloop verify feature P0-095"
    assert entry.batch == "第一批"
    assert entry.dependencies == ()


def test_缺验收命令算不合规(tmp_path):
    path = tmp_path / "P0-095.yaml"
    path.write_text(
        "编号: P0-095\n需求: 功能注册表\n批次: 第一批\n依赖: []\n",
        encoding="utf-8",
    )

    with pytest.raises(RegistryError) as failure:
        load_entry(path)

    assert "验收命令" in str(failure.value)


def test_验收命令为空也算缺失(tmp_path):
    path = tmp_path / "P0-095.yaml"
    path.write_text(
        "编号: P0-095\n需求: 功能注册表\n验收命令: ''\n批次: 第一批\n依赖: []\n",
        encoding="utf-8",
    )

    with pytest.raises(RegistryError) as failure:
        load_entry(path)

    assert "验收命令" in str(failure.value)


def test_编号格式不对时报错(tmp_path):
    path = tmp_path / "P0-095.yaml"
    path.write_text(
        "编号: 随便什么\n"
        "需求: 功能注册表\n"
        "验收命令: museloop verify feature P0-095\n"
        "批次: 第一批\n"
        "依赖: []\n",
        encoding="utf-8",
    )

    with pytest.raises(RegistryError) as failure:
        load_entry(path)

    assert "编号" in str(failure.value)


def test_批次只能是第一批或第二批(tmp_path):
    path = tmp_path / "P0-095.yaml"
    path.write_text(
        "编号: P0-095\n"
        "需求: 功能注册表\n"
        "验收命令: museloop verify feature P0-095\n"
        "批次: 第三批\n"
        "依赖: []\n",
        encoding="utf-8",
    )

    with pytest.raises(RegistryError) as failure:
        load_entry(path)

    assert "批次" in str(failure.value)


def test_文件名与登记项编号不一致时报错(tmp_path):
    path = write_entry(tmp_path, "P0-096")
    path.write_text(
        path.read_text(encoding="utf-8").replace("编号: P0-096", "编号: P0-095"),
        encoding="utf-8",
    )

    with pytest.raises(RegistryError) as failure:
        load_entry(path)

    assert "编号" in str(failure.value)


def test_多出没定义的字段时报错(tmp_path):
    path = tmp_path / "P0-095.yaml"
    path.write_text(
        "编号: P0-095\n"
        "需求: 功能注册表\n"
        "验收命令: museloop verify feature P0-095\n"
        "批次: 第一批\n"
        "依赖: []\n"
        "负责人: 某某\n",
        encoding="utf-8",
    )

    with pytest.raises(RegistryError) as failure:
        load_entry(path)

    assert "负责人" in str(failure.value)


def test_登记目录里所有项都能读出来(tmp_path):
    write_entry(tmp_path, "P0-095")
    write_entry(tmp_path, "P0-096")

    registry = load_registry(tmp_path)

    assert [entry.code for entry in registry] == ["P0-095", "P0-096"]


def test_登记目录为空时给出空表(tmp_path):
    assert load_registry(tmp_path) == []


def test_默认状态是未跑(tmp_path):
    write_entry(tmp_path, "P0-095")

    entry = load_registry(tmp_path)[0]

    assert entry.status == "未跑"
    assert isinstance(entry, FeatureEntry)


def test_批次取值就这两个():
    assert BATCHES == ("第一批", "第二批")


def test_登记项字段名就是规格定的那五个(tmp_path):
    write_entry(tmp_path, "P0-095")

    entry = load_registry(tmp_path)[0]

    assert entry.code == "P0-095"
    assert entry.requirement
    assert entry.acceptance_command
    assert entry.batch
    assert entry.dependencies == ()
