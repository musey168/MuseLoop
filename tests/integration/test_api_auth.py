"""集成层：真起 FastAPI 后端，打真接口验鉴权（P0-074、P1-038）。

按 ADR-0001，这里不写桩后端：真 SQLite 临时库、真 FastAPI 应用、真 HTTP 请求。
"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest
from fastapi import Depends, FastAPI
from fastapi.testclient import TestClient

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "src"))

from museloop.api.deps import (  # noqa: E402
    安全异常处理器,
    绑定应用,
    require_capability,
    set_security_context,
)
from museloop.core.security.capabilities import Capability  # noqa: E402
from museloop.core.security.context import SecurityContext  # noqa: E402
from museloop.core.security.errors import SecurityError  # noqa: E402


@pytest.fixture()
def 应用(db_path, conn):
    """真 FastAPI 应用：路由挂真实鉴权依赖，连真库。"""
    # conn 夹具负责建库升结构，应用自己按路径开连接（跨线程用）
    安全 = SecurityContext.from_db_path(db_path)
    set_security_context(安全)

    app = FastAPI()
    绑定应用(app, 安全)
    app.add_exception_handler(SecurityError, 安全异常处理器)

    @app.get("/api/会话")
    def 读会话(身份=Depends(require_capability(Capability.SESSION_READ))):
        return {"调用者": 身份.名字}

    @app.get("/api/终端")
    def 写终端(身份=Depends(require_capability(Capability.TERMINAL_WRITE))):
        return {"调用者": 身份.名字}

    yield app
    set_security_context(None)


def test_合法令牌通过(应用, 安全上下文):
    token = 安全上下文.签发令牌("看会话的", ["会话.读"])

    with TestClient(应用) as 客户端:
        响应 = 客户端.get(
            "/api/会话", headers={"Authorization": "Bearer {}".format(token.明文)}
        )

    assert 响应.status_code == 200
    assert 响应.json() == {"调用者": "看会话的"}


def test_越权调用被拒_返回明确的权限提示(应用, 安全上下文):
    token = 安全上下文.签发令牌("只读的", ["会话.读"])

    with TestClient(应用) as 客户端:
        响应 = 客户端.get(
            "/api/终端", headers={"Authorization": "Bearer {}".format(token.明文)}
        )

    assert 响应.status_code == 403
    assert "终端.写" in 响应.json()["说明"]
    assert "只读的" in 响应.json()["说明"]


def test_缺令牌被拒(应用):
    with TestClient(应用) as 客户端:
        响应 = 客户端.get("/api/会话")

    assert 响应.status_code == 401


def test_无效令牌被拒(应用):
    with TestClient(应用) as 客户端:
        响应 = 客户端.get("/api/会话", headers={"Authorization": "Bearer ml_invalid"})

    assert 响应.status_code == 401


def test_伪造来源的请求被拒(应用, 安全上下文):
    token = 安全上下文.签发令牌("看会话的", ["会话.读"])

    with TestClient(应用) as 客户端:
        响应 = 客户端.get(
            "/api/会话",
            headers={
                "Authorization": "Bearer {}".format(token.明文),
                "Origin": "http://evil.example",
            },
        )

    assert 响应.status_code == 403
    assert 响应.json()["错误码"] == "来源不可信"


def test_没装配安全上下文时报错不静默放行():
    set_security_context(None)

    with pytest.raises(SecurityError):
        from museloop.api.deps import get_security_context

        get_security_context()


def test_安全上下文从应用上取_不依赖模块级全局(db_path, conn):
    """只装配 ``app.state.security`` 也能用：同进程多应用互不串味。"""
    set_security_context(None)
    安全 = SecurityContext.from_db_path(db_path)
    令牌 = 安全.签发令牌("看会话的", ["会话.读"])

    app = FastAPI()
    绑定应用(app, 安全)
    app.add_exception_handler(SecurityError, 安全异常处理器)

    @app.get("/api/会话")
    def 读会话(身份=Depends(require_capability(Capability.SESSION_READ))):
        return {"调用者": 身份.名字}

    with TestClient(app) as 客户端:
        响应 = 客户端.get(
            "/api/会话", headers={"Authorization": "Bearer {}".format(令牌.明文)}
        )

    assert 响应.status_code == 200
    assert 响应.json() == {"调用者": "看会话的"}

