"""P0-075：限定每个编程助手只能调哪些工具。"""

from __future__ import annotations

import pytest

from museloop.core.security.errors import ToolNotAllowed


def test_白名单内的工具放行(安全上下文):
    安全上下文.登记白名单("智能体甲", ["读文件", "写文件"])

    判定 = 安全上下文.工具闸.判定("智能体甲", "读文件", "甲")

    assert 判定.allowed is True


def test_白名单外的工具被拒(安全上下文):
    安全上下文.登记白名单("智能体甲", ["读文件"])

    with pytest.raises(ToolNotAllowed) as 出错:
        安全上下文.工具闸.校验("智能体甲", "删库", "甲")

    assert "删库" in 出错.value.message
    assert 出错.value.to_dict()["错误码"] == "工具未授权"


def test_越权发起者被绑住_拒绝记录带发起者(安全上下文):
    安全上下文.登记白名单("智能体甲", ["读文件"])

    判定 = 安全上下文.工具闸.判定("智能体甲", "删库", "甲")

    assert 判定.allowed is False
    assert 判定.agent_id == "智能体甲"
    assert "甲" in 判定.reason


def test_越权发起者被绑住_审计里查得到人(安全上下文):
    安全上下文.登记白名单("智能体甲", ["读文件"])

    with pytest.raises(ToolNotAllowed):
        安全上下文.工具闸.校验("智能体甲", "删库", "甲")

    记录 = 安全上下文.查审计(actor="甲")

    assert len(记录) == 1
    assert 记录[0].resource_id == "删库"
    assert "拒绝" in 记录[0].detail


def test_没设白名单的助手_任何工具都被拒(安全上下文):
    with pytest.raises(ToolNotAllowed):
        安全上下文.工具闸.校验("智能体乙", "读文件", "乙")


def test_白名单按助手分开_互不串(安全上下文):
    安全上下文.登记白名单("智能体甲", ["读文件"])
    安全上下文.登记白名单("智能体丙", ["写文件"])

    assert 安全上下文.工具闸.判定("智能体甲", "读文件").allowed is True
    assert 安全上下文.工具闸.判定("智能体甲", "写文件").allowed is False
    assert 安全上下文.工具闸.判定("智能体丙", "写文件").allowed is True


def test_白名单能改_旧的那条立刻失效(安全上下文):
    安全上下文.登记白名单("智能体甲", ["读文件"])
    assert 安全上下文.工具闸.判定("智能体甲", "写文件").allowed is False

    安全上下文.登记白名单("智能体甲", ["读文件", "写文件"])

    assert 安全上下文.工具闸.判定("智能体甲", "写文件").allowed is True

