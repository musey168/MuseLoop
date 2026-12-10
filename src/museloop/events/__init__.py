"""事件层：事件存储、事件总线、只读投影。

事件是所有状态变化的追加流，只写不改，可以重放（ADR-0003）。
"""

from museloop.events.bus import EventBus, Subscription
from museloop.events.projection import ProjectionStore
from museloop.events.store import EventStore

__all__ = ["EventBus", "EventStore", "ProjectionStore", "Subscription"]
