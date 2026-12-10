"""FastAPI 鉴权依赖（P0-074、P1-038）。

T04 的 ``api/app.py`` 装配方式：

.. code-block:: python

    from fastapi import Depends
    from museloop.api.deps import get_security_context, require_capability
    from museloop.core.security.capabilities import Capability

    app = FastAPI()
    app.state.security = SecurityContext.from_connection(conn)   # 启动时组装一次

    @app.get("/api/session")
    def 读会话(身份 = Depends(require_capability(Capability.SESSION_READ))):
        ...

``require_capability`` 返回一个能直接挂 ``Depends()`` 的依赖对象：
认证令牌 → 校验能力 → 把调用者身份交给路由。

依赖对象有两个来源，优先级从高到低：

1. ``app.state.security``：T04 装配时放进去的安全上下文（见 :func:`绑定应用`）
2. 模块级 :func:`set_security_context`：命令行或测试用

都没配就抛 :class:`SecurityError`，不静默放行。
"""

from __future__ import annotations

from typing import Callable

from fastapi import Request
from fastapi.responses import JSONResponse

from museloop.core.security.auth import TokenIdentity
from museloop.core.security.capabilities import Capability
from museloop.core.security.context import SecurityContext
from museloop.core.security.errors import SecurityError, TokenInvalid
from museloop.core.security.origin import OriginGuard

# 模块级安全上下文，供命令行与测试直接设置
_安全上下文: SecurityContext | None = None

# 令牌请求头
令牌头 = "authorization"


def set_security_context(context: SecurityContext | None) -> None:
    """设置模块级安全上下文。"""
    global _安全上下文
    _安全上下文 = context


def 绑定应用(app, context: SecurityContext) -> None:
    """把安全上下文挂到 FastAPI 应用上（T04 装配时调一次）。

    只写 ``app.state.security``，不动模块级全局：同进程起多个应用时互不串味。
    """
    app.state.security = context


def get_security_context() -> SecurityContext:
    """取安全上下文。找不到就报错，不静默放行。"""
    if _安全上下文 is not None:
        return _安全上下文
    raise SecurityError("安全上下文没装配，先在启动时调用 set_security_context")


def _从应用取(request: Request) -> SecurityContext | None:
    """从 ``app.state.security`` 取安全上下文。"""
    return getattr(request.app.state, "security", None)


def 取令牌(request: Request) -> str:
    """从请求头里取令牌原文。"""
    头 = request.headers.get(令牌头)
    if not 头:
        raise TokenInvalid("缺少令牌")
    if 头.lower().startswith("bearer "):
        return 头[7:].strip()
    return 头.strip()


def 认证请求(request: Request, context: SecurityContext | None = None) -> TokenIdentity:
    """认证一次请求：先校验来源，再认证令牌。"""
    安全 = context or _从应用取(request) or get_security_context()
    来源闸 = OriginGuard()
    来源闸.判定(request.headers.get("origin"), request.headers.get("referer"))
    return 安全.鉴权.认证(取令牌(request))


def require_capability(capability: str) -> Callable:
    """造一个能力依赖，挂在路由的 ``Depends()`` 上。

    越权时抛 :class:`PermissionDenied`，由应用的异常处理器按
    ``{"错误码": ..., "说明": ...}`` 返回。
    """

    def 依赖(request: Request) -> TokenIdentity:
        安全 = _从应用取(request) or get_security_context()
        身份 = 认证请求(request, 安全)
        安全.校验能力(身份, capability)
        return 身份

    依赖.__name__ = "require_{}".format(capability.replace(".", "_"))
    return 依赖


def require_authenticated(request: Request) -> TokenIdentity:
    """只要认证通过就放行，不限能力。"""
    return 认证请求(request, _从应用取(request))


def 安全异常处理器(request: Request, exc: Exception) -> JSONResponse:
    """把安全错误转成对外错误体：``{"错误码": ..., "说明": ...}``。

    T04 的 ``api/app.py`` 装配时挂上：

    .. code-block:: python

        from museloop.api.deps import 安全异常处理器
        from museloop.core.security.errors import SecurityError

        app.add_exception_handler(SecurityError, 安全异常处理器)
    """
    if isinstance(exc, SecurityError):
        return JSONResponse(status_code=exc.status, content=exc.to_dict())
    return JSONResponse(status_code=500, content={"错误码": "内部错误", "说明": str(exc)})


__all__ = [
    "Capability",
    "SecurityContext",
    "安全异常处理器",
    "绑定应用",
    "get_security_context",
    "require_authenticated",
    "require_capability",
    "set_security_context",
]

