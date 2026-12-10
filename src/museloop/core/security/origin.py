"""挡住本地服务被非预期访问（P1-038）。

本地服务只认本机来源：请求的 ``Origin`` / ``Referer`` 必须在允许名单里。
允许名单默认含本机地址，另外可登记额外来源。

判定规则：
- 没有 ``Origin`` 也没有 ``Referer``：命令行与脚本调用，放行
- 有 ``Origin``：必须在允许名单里
- 只有 ``Referer``：取它的来源部分，同样要在允许名单里
"""

from __future__ import annotations

from urllib.parse import urlsplit

from museloop.core.security.errors import OriginRejected

# 本机默认允许的来源
本机来源 = (
    "http://127.0.0.1",
    "http://localhost",
    "http://[::1]",
    "https://127.0.0.1",
    "https://localhost",
)


class OriginGuard:
    """来源校验。"""

    def __init__(self, allowed: list[str] | None = None) -> None:
        self.allowed = list(allowed) if allowed is not None else list(本机来源)

    def 允许(self, origin: str) -> None:
        """把一个来源加进允许名单。"""
        if origin not in self.allowed:
            self.allowed.append(origin)

    def 判定(self, origin: str | None, referer: str | None) -> None:
        """校验来源，不可信就抛 :class:`OriginRejected`。"""
        来源 = origin or _来源自(referer)
        if 来源 is None:
            # 没有来源头：命令行或脚本调用，放行
            return
        if not _命中(来源, self.allowed):
            raise OriginRejected(
                "请求来源不可信：{}。允许的来源：{}".format(
                    来源, "、".join(self.allowed)
                )
            )

    def 校验(self, origin: str | None, referer: str | None) -> None:
        """校验来源（:meth:`判定` 的别名，语义一样）。"""
        self.判定(origin, referer)


def _来源自(referer: str | None) -> str | None:
    """从 Referer 里取出来源部分。"""
    if not referer:
        return None
    部分 = urlsplit(referer)
    if not 部分.scheme or not 部分.netloc:
        return None
    return "{}://{}".format(部分.scheme, 部分.netloc)


def _命中(origin: str, allowed: list[str]) -> bool:
    """来源是否在允许名单里（按协议 + 主机比，端口不参与）。"""
    来源 = urlsplit(origin)
    for 候选 in allowed:
        允许 = urlsplit(候选)
        if (
            来源.scheme == 允许.scheme
            and _主机(来源) == _主机(允许)
        ):
            return True
    return False


def _主机(部分) -> str:
    """取主机名并归一化（IPv6 的 ``[::1]`` 与 ``::1`` 算同一个）。"""
    try:
        主机 = 部分.hostname
    except ValueError:
        主机 = None
    if not 主机:
        return ""
    return 主机.strip("[]").lower()

