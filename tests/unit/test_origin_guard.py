"""P1-038：挡住本地服务被非预期访问。伪造来源的请求被拒。"""

from __future__ import annotations

import pytest

from museloop.core.security.errors import OriginRejected
from museloop.core.security.origin import OriginGuard


def test_伪造来源的请求被拒():
    闸 = OriginGuard()

    with pytest.raises(OriginRejected) as 出错:
        闸.判定("http://evil.example", None)

    assert "evil.example" in 出错.value.message
    assert 出错.value.to_dict()["错误码"] == "来源不可信"


def test_本机来源放行():
    闸 = OriginGuard()

    闸.判定("http://127.0.0.1:8765", None)
    闸.判定("http://localhost:3000", None)


def test_没有来源头放行_命令行与脚本调用():
    闸 = OriginGuard()

    闸.判定(None, None)


def test_只有Referer时也校验():
    闸 = OriginGuard()

    with pytest.raises(OriginRejected):
        闸.判定(None, "http://evil.example/attack")


def test_Referer来自本机放行():
    闸 = OriginGuard()

    闸.判定(None, "http://127.0.0.1:8765/web/index.html")


def test_默认端口与显式端口算同一个来源():
    闸 = OriginGuard()

    闸.判定("http://127.0.0.1:80", None)


def test_额外来源可以登记():
    闸 = OriginGuard()
    闸.允许("http://trusted.example")

    闸.判定("http://trusted.example", None)

    with pytest.raises(OriginRejected):
        闸.判定("http://other.example", None)


def test_协议不在允许名单里不放行():
    闸 = OriginGuard()

    with pytest.raises(OriginRejected):
        闸.判定("ftp://127.0.0.1", None)

