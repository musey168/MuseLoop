"""敏感信息脱敏（P1-036）。

写入前把明文密钥、令牌、密码这些换掉，日志里看不到原文。
"""

from __future__ import annotations

import re
from typing import Any

MASK = "***"

# 键名命中就整段替换：这些键的值一律不当明文落库
敏感键名 = (
    "token",
    "令牌",
    "secret",
    "密钥",
    "password",
    "口令",
    "passwd",
    "api_key",
    "apikey",
    "authorization",
    "凭据",
    "cookie",
)

# 值长这样的直接替换：ml_xxx、Bearer xxx、常见密钥前缀
值模式 = re.compile(
    r"(ml_[0-9a-f]{16,}|Bearer\s+[A-Za-z0-9._\-]{8,}|"
    r"sk-[A-Za-z0-9\-_]{12,}|gh[pousr]_[A-Za-z0-9]{16,})"
)


def 脱敏文本(text: str) -> str:
    """把一段文本里的明文密钥换掉。"""
    if not isinstance(text, str):
        return text
    return 值模式.sub(MASK, text)


def 脱敏(detail: Any) -> Any:
    """把一段细节（任意 JSON 形状）里的敏感信息换掉。"""
    if isinstance(detail, dict):
        return {k: (MASK if _是敏感键(k) else 脱敏(v)) for k, v in detail.items()}
    if isinstance(detail, list):
        return [脱敏(item) for item in detail]
    if isinstance(detail, str):
        return 脱敏文本(detail)
    return detail


def _是敏感键(key: str) -> bool:
    """键名是否敏感（不区分大小写）。"""
    小写 = str(key).lower()
    return any(名字 in 小写 for 名字 in 敏感键名)

