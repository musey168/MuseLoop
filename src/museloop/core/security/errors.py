"""安全相关错误。

对外错误体统一 ``{"错误码": ..., "说明": ...}``（见 ``docs/规格-v1.md`` 第 4 节）。
错误码与说明全中文，代码标识符英文。
"""

from __future__ import annotations

from museloop.domain.errors import MuseloopError


class SecurityError(MuseloopError):
    """安全检查没通过。"""

    code = "安全检查未通过"
    status = 400


class TokenInvalid(SecurityError):
    """令牌缺失、无效、禁用或过期。"""

    code = "令牌无效"
    status = 401


class PermissionDenied(SecurityError):
    """令牌没有这项能力。"""

    code = "权限不足"
    status = 403


class ToolNotAllowed(SecurityError):
    """工具不在编程助手的白名单里。"""

    code = "工具未授权"
    status = 403


class PrivateContextLeak(SecurityError):
    """对外内容里混进了私有上下文。"""

    code = "私有上下文泄漏"
    status = 400


class EgressBlocked(SecurityError):
    """外发目标没有声明，或内容里有私有上下文。"""

    code = "外发被拦"
    status = 400


class OfflineBlocked(SecurityError):
    """断网开关已打开，一切对外请求被拒。"""

    code = "断网中"
    status = 503


class OriginRejected(SecurityError):
    """请求来源不可信。"""

    code = "来源不可信"
    status = 403

