"""P1-040：一键断网开关。断网时禁止一切对外请求。"""

from __future__ import annotations

import pytest

from museloop.core.security.errors import OfflineBlocked


def test_断网默认关闭(安全上下文):
    assert 安全上下文.断网状态() is False


def test_打开断网后对外请求被拦(安全上下文):
    安全上下文.设断网(True)

    with pytest.raises(OfflineBlocked) as 出错:
        安全上下文.断网.校验()

    assert 出错.value.to_dict()["错误码"] == "断网中"


def test_断网时外发检查也过不去(安全上下文):
    安全上下文.声明外发目标(["https://已声明.example"])
    安全上下文.设断网(True)

    with pytest.raises(OfflineBlocked):
        安全上下文.断网.校验()


def test_关掉断网后恢复(安全上下文):
    安全上下文.设断网(True)
    安全上下文.设断网(False)

    安全上下文.断网.校验()
    assert 安全上下文.断网状态() is False


def test_断网状态落库_重启后还在(安全上下文):
    安全上下文.设断网(True)

    行 = 安全上下文.连接.execute(
        "SELECT value FROM settings WHERE key = '断网.开关'"
    ).fetchone()

    assert 行["value"] == "开"


def test_零出网时不派发外部调度(安全上下文):
    """断网时对外调度直接被拒，不发出去。"""
    安全上下文.设断网(True)
    已派发: list[str] = []

    def 派发外部调度(目标: str) -> None:
        安全上下文.断网.校验()
        已派发.append(目标)

    with pytest.raises(OfflineBlocked):
        派发外部调度("https://外部.example")

    assert 已派发 == []

