"""P0-074：限定每个令牌能碰哪些能力，越权调用被拒且说清原因。"""

from __future__ import annotations

import pytest

from museloop.core.security.auth import TokenAuthenticator
from museloop.core.security.capabilities import Capability
from museloop.core.security.errors import PermissionDenied, TokenInvalid


def test_合法令牌通过_拿到令牌身份(安全上下文):
    token = 安全上下文.签发令牌("看会话的", ["会话.读"])

    身份 = 安全上下文.鉴权.认证(token.明文)

    assert 身份.名字 == "看会话的"
    assert 身份.能力 == ("会话.读",)


def test_越权调用被拒_并说明缺哪项能力(安全上下文):
    token = 安全上下文.签发令牌("只读的", ["会话.读"])
    身份 = 安全上下文.鉴权.认证(token.明文)

    with pytest.raises(PermissionDenied) as 出错:
        安全上下文.鉴权.校验能力(身份, Capability.SESSION_WRITE)

    assert "会话.写" in 出错.value.message
    assert "只读的" in 出错.value.message
    assert 出错.value.to_dict()["错误码"] == "权限不足"


def test_令牌无效被拒(安全上下文):
    with pytest.raises(TokenInvalid):
        安全上下文.鉴权.认证("根本没有这个令牌")


def test_禁用的令牌被拒(安全上下文):
    token = 安全上下文.签发令牌("停用的", ["会话.读"])
    安全上下文.作废令牌(token.名字)

    with pytest.raises(TokenInvalid) as 出错:
        安全上下文.鉴权.认证(token.明文)

    assert "停用的" in 出错.value.message


def test_过期的令牌被拒(安全上下文):
    token = 安全上下文.签发令牌("过期的", ["会话.读"], expires_at=1)

    with pytest.raises(TokenInvalid):
        安全上下文.鉴权.认证(token.明文)


def test_域通配覆盖该域全部动作(安全上下文):
    token = 安全上下文.签发令牌("会话通配的", ["会话.*"])
    身份 = 安全上下文.鉴权.认证(token.明文)

    安全上下文.鉴权.校验能力(身份, Capability.SESSION_READ)
    安全上下文.鉴权.校验能力(身份, Capability.SESSION_WRITE)


def test_全量令牌能碰一切(安全上下文):
    token = 安全上下文.签发令牌("管理员", ["*"])
    身份 = 安全上下文.鉴权.认证(token.明文)

    安全上下文.鉴权.校验能力(身份, Capability.TOKEN_MANAGE)


def test_令牌明文不落库(安全上下文):
    token = 安全上下文.签发令牌("不落库的", ["会话.读"])

    行 = 安全上下文.连接.execute(
        "SELECT token_hash FROM tokens WHERE id = ?", (token.id,)
    ).fetchone()

    assert 行["token_hash"] != token.明文
    assert token.明文 not in 行["token_hash"]


def test_认证后记一次使用时间(安全上下文):
    token = 安全上下文.签发令牌("用过的", ["会话.读"])

    安全上下文.鉴权.认证(token.明文)

    记录 = 安全上下文.令牌.get_token_by_name("用过的")
    assert 记录 is not None
    assert 记录.last_used_at is not None

