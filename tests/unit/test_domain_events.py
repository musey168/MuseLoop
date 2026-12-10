"""事件类型命名：聚合根用中文，格式是「聚合根.动作」。"""

from __future__ import annotations

import pytest

from museloop.domain.errors import EventTypeError
from museloop.domain.events import validate_event_type


@pytest.mark.parametrize(
    "event_type",
    ["会话.创建", "任务.结算", "流程运行.启动", "派工.发出"],
)
def test_中文聚合根的事件类型合法规(event_type: str) -> None:
    assert validate_event_type(event_type) == event_type


@pytest.mark.parametrize(
    "event_type",
    ["session.created", "会话创建", "会话.", ".创建", ""],
)
def test_不合规的事件类型被拒(event_type: str) -> None:
    with pytest.raises(EventTypeError):
        validate_event_type(event_type)
