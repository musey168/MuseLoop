"""P0-077、P0-078：对外提交前扫掉私有上下文；禁止未声明的外发。"""

from __future__ import annotations

import pytest

from museloop.core.security.errors import EgressBlocked, PrivateContextLeak


def test_未声明的外发使检查失败(安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])

    结果 = 安全上下文.查外发("https://没声明.example", "一段正文")

    assert 结果.allowed is False
    assert 结果.undeclared is True
    assert "未声明" in 结果.reason


def test_违规外发被拦_抛外发被拦(安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])

    with pytest.raises(EgressBlocked) as 出错:
        安全上下文.外发检查.校验("https://没声明.example", "一段正文")

    assert 出错.value.to_dict()["错误码"] == "外发被拦"


def test_含私有上下文的差异被判泄漏(安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])
    内容 = "本次改动如下：\n-----BEGIN PRIVATE-----\n内部草稿\n-----END PRIVATE-----"

    结果 = 安全上下文.查外发("https://已声明.example", 内容)

    assert 结果.allowed is False
    assert 结果.leaks == ["-----BEGIN PRIVATE-----"]
    assert "私有上下文" in 结果.reason


def test_含私有上下文被拦_抛私有上下文泄漏(安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])
    内容 = "正文后面粘了 [私有] 一段"

    with pytest.raises(PrivateContextLeak) as 出错:
        安全上下文.外发检查.校验("https://已声明.example", 内容)

    assert 出错.value.to_dict()["错误码"] == "私有上下文泄漏"


def test_声明过且内容干净_放行(安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])

    结果 = 安全上下文.查外发("https://已声明.example", "一段干净的正文")

    assert 结果.allowed is True
    assert 结果.leaks == []


def test_自定义私有标记也认(安全上下文):
    安全上下文.声明外发目标(
        ["https://已声明.example"], ["内部口令：xyz"]
    )

    结果 = 安全上下文.查外发(
        "https://已声明.example", "正文里混着 内部口令：xyz 这段"
    )

    assert 结果.allowed is False
    assert 结果.leaks == ["内部口令：xyz"]


def test_多个自定义私有标记都认(安全上下文):
    安全上下文.声明外发目标(
        ["https://已声明.example"], ["内部口令：xyz", "客户名：某公司"]
    )

    结果 = 安全上下文.查外发(
        "https://已声明.example", "正文里混着 内部口令：xyz 这段"
    )

    assert 结果.leaks == ["内部口令：xyz"]

    另一个 = 安全上下文.查外发(
        "https://已声明.example", "正文里混着 客户名：某公司 这段"
    )

    assert 另一个.leaks == ["客户名：某公司"]


def test_声明清单落库_重启后还在(安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])

    清单 = 安全上下文.连接.execute(
        "SELECT value FROM settings WHERE key = '外发.声明目标'"
    ).fetchone()

    assert "已声明.example" in 清单["value"]

