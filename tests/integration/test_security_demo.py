"""集成层：这一票单独就能演示。

一条链路走完四件事：
令牌限定能力范围 → 越权被拒 → 私有上下文扫干净 → 一键断网生效。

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
from museloop.core.security.errors import (  # noqa: E402
    EgressBlocked,
    OfflineBlocked,
    SecurityError,
)


@pytest.fixture()
def 应用(db_path, conn):
    """真 FastAPI 应用：路由挂真实鉴权依赖，连真库。"""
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


def test_单票演示_限能力拒越权扫私有一键断网(应用, 安全上下文):
    # 一、签一个只能看会话的令牌
    令牌 = 安全上下文.签发令牌("看会话的", ["会话.读"])

    with TestClient(应用) as 客户端:
        # 二、能碰的放行
        放行 = 客户端.get(
            "/api/会话", headers={"Authorization": "Bearer {}".format(令牌.明文)}
        )
        assert 放行.status_code == 200
        assert 放行.json() == {"调用者": "看会话的"}

        # 三、越权的被拒，且说清缺哪项能力
        越权 = 客户端.get(
            "/api/终端", headers={"Authorization": "Bearer {}".format(令牌.明文)}
        )
        assert 越权.status_code == 403
        assert 越权.json()["错误码"] == "权限不足"
        assert "终端.写" in 越权.json()["说明"]

    # 四、私有上下文扫干净：含私有标记的内容外发被拦
    安全上下文.声明外发目标(["https://已声明.example"])
    脏内容 = "本次改动如下：\n-----BEGIN PRIVATE-----\n内部草稿\n-----END PRIVATE-----"
    脏检查 = 安全上下文.查外发("https://已声明.example", 脏内容)
    assert 脏检查.allowed is False
    assert 脏检查.leaks == ["-----BEGIN PRIVATE-----"]

    干净检查 = 安全上下文.查外发("https://已声明.example", "一段干净的正文")
    assert 干净检查.allowed is True

    # 五、一键断网生效：对外请求一律被拒
    安全上下文.设断网(True)
    with pytest.raises(OfflineBlocked):
        安全上下文.断网.校验()


def test_断网时外发被拦_不是只拦网络层(应用, 安全上下文):
    """断网优先级高于外发检查：外发请求直接被拒。"""
    安全上下文.声明外发目标(["https://已声明.example"])
    安全上下文.设断网(True)

    with pytest.raises(OfflineBlocked):
        安全上下文.查外发("https://已声明.example", "干净的正文")

    # 未声明的外发，断网先拦
    with pytest.raises(OfflineBlocked):
        安全上下文.查外发("https://没声明.example", "干净的正文")


def test_断网关掉后外发恢复正常(应用, 安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])
    安全上下文.设断网(True)
    安全上下文.设断网(False)

    结果 = 安全上下文.查外发("https://已声明.example", "干净的正文")

    assert 结果.allowed is True


def test_未声明的外发使检查失败(应用, 安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])

    with pytest.raises(EgressBlocked):
        安全上下文.外发检查.校验("https://没声明.example", "一段正文")


def test_未声明的外发使检查失败(应用, 安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])

    with pytest.raises(EgressBlocked):
        安全上下文.外发检查.校验("https://没声明.example", "一段正文")

