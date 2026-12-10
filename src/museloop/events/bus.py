"""事件总线：各处产生的事件都能被订阅方收到（P0-034）。

订阅方在进程内收到事件；事件本身同时落在 ``events`` 表里留档，
两者是同一份事实的两个出口（ADR-0003）。
"""

from __future__ import annotations

from typing import Callable

from museloop.domain.events import Event
from museloop.events.store import EventStore

Subscriber = Callable[[Event], None]


class Subscription:
    """一次订阅。可以取消。"""

    def __init__(self, bus: "EventBus", subscriber: Subscriber) -> None:
        self._bus = bus
        self._subscriber = subscriber
        self._active = True

    @property
    def active(self) -> bool:
        """订阅是否还在。"""
        return self._active

    def unsubscribe(self) -> None:
        """退订。退过之后不会再收到事件。"""
        if self._active:
            self._bus._remove(self)
            self._active = False

    def __enter__(self) -> "Subscription":
        return self

    def __exit__(self, exc_type, exc, tb) -> None:
        self.unsubscribe()


class EventBus:
    """进程内的事件总线。"""

    def __init__(self) -> None:
        self._subscribers: list[Subscription] = []

    def subscribe(self, subscriber: Subscriber) -> Subscription:
        """订阅所有事件。返回的订阅对象可以退订。"""
        subscription = Subscription(self, subscriber)
        self._subscribers.append(subscription)
        return subscription

    def publish(self, event: Event) -> int:
        """发一条事件，返回收到的订阅方数量。

        订阅方抛错不影响别人，也不影响事件本身已经落库。
        """
        delivered = 0
        for subscription in list(self._subscribers):
            if not subscription.active:
                continue
            try:
                subscription._subscriber(event)
                delivered += 1
            except Exception:
                # 一个订阅方出错不该拖垮发布方
                continue
        return delivered

    def _remove(self, subscription: Subscription) -> None:
        if subscription in self._subscribers:
            self._subscribers.remove(subscription)

    @property
    def subscriber_count(self) -> int:
        """当前订阅方数量。"""
        return len(self._subscribers)


class EventPublisher:
    """把事件写进库并广播出去的组合口。"""

    def __init__(self, store: EventStore, bus: EventBus | None = None) -> None:
        self.store = store
        self.bus = bus or EventBus()

    def publish(
        self,
        event_type: str,
        aggregate_type: str,
        aggregate_id: str,
        payload: dict[str, Any] | None = None,
        session_id: str | None = None,
        project_id: str | None = None,
        actor: str = "系统",
        ts: int | None = None,
        event_id: str | None = None,
    ) -> Event:
        """先落库留档，再广播给订阅方。"""
        event = self.store.append(
            event_type=event_type,
            aggregate_type=aggregate_type,
            aggregate_id=aggregate_id,
            payload=payload,
            session_id=session_id,
            project_id=project_id,
            actor=actor,
            ts=ts,
            event_id=event_id,
        )
        self.bus.publish(event)
        return event
