"""令牌鉴权（P0-074、D-05）。

只做本地令牌：明文只在签发那一刻出现一次，库里只落散列。
能力范围存在令牌记录里，匹配规则见 :mod:`museloop.core.security.capabilities`。
"""

from __future__ import annotations

import hashlib
import hmac
import secrets
from dataclasses import dataclass

from museloop.core.security.capabilities import scope_allows
from museloop.core.security.errors import PermissionDenied, TokenInvalid
from museloop.domain.ids import new_id
from museloop.domain.time import now_ms
from museloop.core.security.repositories import TokenRecord, TokenRepository

# 散列用的盐：同一台机器一个进程内固定即可，散列只用来防明文落库被直接读出
_HASH_SALT = b"museloop-token-v1"


def hash_token(raw: str) -> str:
    """算令牌散列。库里只存这个，不存原文。"""
    return hmac.new(_HASH_SALT, raw.encode("utf-8"), hashlib.sha256).hexdigest()


def new_raw_token() -> str:
    """生成一段新的令牌原文（带前缀，方便人眼认出）。"""
    return "ml_" + secrets.token_hex(24)


@dataclass(frozen=True)
class TokenIdentity:
    """认证通过的调用者身份。"""

    id: str
    名字: str
    能力: tuple[str, ...]


@dataclass(frozen=True)
class IssuedToken:
    """签发结果：原文只在这一次返回。"""

    id: str
    名字: str
    明文: str
    能力: tuple[str, ...]
    过期时刻: int | None = None


class TokenAuthenticator:
    """令牌签发、认证与能力校验。"""

    def __init__(self, repository: TokenRepository) -> None:
        self.repository = repository

    def 签发(
        self,
        name: str,
        capabilities: list[str],
        expires_at: int | None = None,
    ) -> IssuedToken:
        """签发一个令牌。原文只在这里出现一次。"""
        if self.repository.get_token_by_name(name) is not None:
            raise PermissionDenied("令牌名已存在：{}".format(name))

        raw = new_raw_token()
        stamp = now_ms()
        record = TokenRecord(
            id=new_id(),
            name=name,
            token_hash=hash_token(raw),
            scopes=tuple(capabilities),
            status="启用",
            expires_at=expires_at,
            created_at=stamp,
            updated_at=stamp,
        )
        self.repository.insert_token(record)
        return IssuedToken(
            id=record.id,
            名字=name,
            明文=raw,
            能力=record.scopes,
            过期时刻=expires_at,
        )

    def 认证(self, raw: str) -> TokenIdentity:
        """认证令牌原文，返回调用者身份。无效 / 禁用 / 过期都抛 :class:`TokenInvalid`。"""
        if not raw:
            raise TokenInvalid("缺少令牌")

        record = self.repository.get_token_by_hash(hash_token(raw))
        if record is None:
            raise TokenInvalid("令牌无效")
        if record.status != "启用":
            raise TokenInvalid("令牌已禁用：{}".format(record.name))
        if record.expires_at is not None and record.expires_at <= now_ms():
            raise TokenInvalid("令牌已过期：{}".format(record.name))

        self.repository.touch_token_used(record.id, now_ms())
        return TokenIdentity(
            id=record.id, 名字=record.name, 能力=tuple(record.scopes)
        )

    def 校验能力(self, identity: TokenIdentity, capability: str) -> None:
        """校验令牌有没有这项能力，没有就抛 :class:`PermissionDenied`。"""
        if not scope_allows(identity.能力, capability):
            raise PermissionDenied(
                "令牌「{}」没有「{}」这项能力，当前能力：{}".format(
                    identity.名字,
                    capability,
                    "、".join(identity.能力) or "（无）",
                )
            )

