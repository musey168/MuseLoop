"""P0-076：判定注册表里哪些内容允许公开推送。"""

from __future__ import annotations


def test_只含本地的注册表返回禁止推送标记(安全上下文):
    条目 = [{"键": "项目甲", "范围": "本地"}, {"键": "终端乙", "范围": "本地"}]

    判定 = 安全上下文.判公开推送(条目)

    assert 判定.allowed is False
    assert 判定.to_dict()["允许公开推送"] is False
    assert len(判定.private_entries) == 2
    assert 判定.public_entries == []


def test_含私有标记的条目判禁止推送(安全上下文):
    条目 = [{"键": "项目甲", "私有": True}]

    判定 = 安全上下文.判公开推送(条目)

    assert 判定.allowed is False
    assert 判定.private_entries == 条目


def test_明确标为不公开的条目判禁止推送(安全上下文):
    条目 = [{"键": "会话甲", "公开": False}]

    判定 = 安全上下文.判公开推送(条目)

    assert 判定.allowed is False


def test_全公开的注册表允许推送(安全上下文):
    条目 = [{"键": "项目甲", "公开": True}, {"键": "目标乙", "范围": "公开"}]

    判定 = 安全上下文.判公开推送(条目)

    assert 判定.allowed is True
    assert len(判定.public_entries) == 2
    assert 判定.private_entries == []


def test_公有私有混在一起_整体禁止推送(安全上下文):
    条目 = [{"键": "项目甲", "公开": True}, {"键": "终端乙", "范围": "本地"}]

    判定 = 安全上下文.判公开推送(条目)

    assert 判定.allowed is False
    assert len(判定.public_entries) == 1
    assert len(判定.private_entries) == 1

