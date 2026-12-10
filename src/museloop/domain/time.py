"""时间：统一用 UTC 毫秒整数（规格「通用约定」）。"""

from __future__ import annotations

import time


def now_ms() -> int:
    """当前时刻的 UTC 毫秒整数。"""
    return time.time_ns() // 1_000_000
