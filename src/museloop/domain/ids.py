"""标识符：UUID4 十六进制短串，32 字符（规格「通用约定」）。"""

from __future__ import annotations

import uuid

ID_LENGTH = 32
_HEX = set("0123456789abcdef")


def new_id() -> str:
    """生成一个新的实体标识符。"""
    return uuid.uuid4().hex


def is_valid_id(value: str) -> bool:
    """判断是不是合法的标识符：32 字符十六进制。"""
    return isinstance(value, str) and len(value) == ID_LENGTH and set(value) <= _HEX
