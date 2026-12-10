"""P1-036：审计记录可查可清，日志里看不到明文密钥。"""

from __future__ import annotations

import json


def test_审计记录可查(安全上下文):
    安全上下文.写审计("令牌甲", "任务.删除", "任务", "任务号甲", {"原因": "测试"})

    记录 = 安全上下文.查审计()

    assert len(记录) == 1
    assert 记录[0].actor == "令牌甲"
    assert 记录[0].action == "任务.删除"


def test_审计按操作者查(安全上下文):
    安全上下文.写审计("令牌甲", "任务.删除", "任务", "任务号甲")
    安全上下文.写审计("令牌乙", "会话.关闭", "会话", "会话号乙")

    记录 = 安全上下文.查审计(actor="令牌甲")

    assert len(记录) == 1
    assert 记录[0].actor == "令牌甲"


def test_审计可清(安全上下文):
    安全上下文.写审计("令牌甲", "任务.删除", "任务", "任务号甲")
    安全上下文.写审计("令牌乙", "会话.关闭", "会话", "会话号乙")

    清掉 = 安全上下文.清审计()

    assert 清掉 == 2
    assert 安全上下文.查审计() == []


def test_日志里看不到明文密钥(安全上下文):
    安全上下文.写审计(
        "令牌甲",
        "令牌.签发",
        "令牌",
        None,
        {"令牌原文": "ml_0123456789abcdef0123456789abcdef", "备注": "普通内容"},
    )

    记录 = 安全上下文.查审计()[0]
    细节 = json.loads(记录.detail)

    assert 细节["令牌原文"] == "***"
    assert "ml_0123456789abcdef" not in 记录.detail
    assert 细节["备注"] == "普通内容"


def test_文本里的密钥也被扫掉(安全上下文):
    安全上下文.写审计(
        "本地",
        "配置.改",
        "配置",
        None,
        {"内容": "调用时带了 Bearer abcdefghijklmnop"},
    )

    记录 = 安全上下文.查审计()[0]

    assert "abcdefghijklmnop" not in 记录.detail
    assert "***" in 记录.detail


def test_审计明细是合法JSON(安全上下文):
    安全上下文.写审计("本地", "配置.改", "配置", None, {"键": "值"})

    记录 = 安全上下文.查审计()[0]

    assert json.loads(记录.detail) == {"键": "值"}

