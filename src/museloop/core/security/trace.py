"""全链路追踪与指标统计（P1-037）。

一次调用开一段追踪，链路上每一步都记成一条带同一个追踪号的指标采样，
追踪系统里能看完整调用链。指标只落本地，不上传。
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from museloop.domain.ids import new_id
from museloop.domain.time import now_ms
from museloop.core.security.repositories import MetricsRepository


@dataclass(frozen=True)
class TraceContext:
    """一段追踪。"""

    trace_id: str
    name: str
    scope_type: str = "全局"
    scope_id: str | None = None


class Tracer:
    """追踪器。"""

    def __init__(self, repository: MetricsRepository) -> None:
        self.repository = repository

    def 开始(
        self, name: str, scope_type: str = "全局", scope_id: str | None = None
    ) -> TraceContext:
        """开一段追踪，返回带追踪号的上下文。"""
        return TraceContext(
            trace_id=new_id(), name=name, scope_type=scope_type, scope_id=scope_id
        )

    def 记一步(
        self,
        trace: TraceContext,
        step: str,
        value: float = 1.0,
        unit: str | None = None,
        window: str | None = None,
        detail: dict[str, Any] | None = None,
    ) -> None:
        """记一步。链路信息写进指标窗口字段：``追踪号.步骤名``。"""
        from museloop.core.security.repositories import MetricSample

        窗口 = window or "{}.{}".format(trace.trace_id, step)
        self.repository.record_metric(
            MetricSample(
                id=new_id(),
                name=trace.name,
                scope_type=trace.scope_type,
                scope_id=trace.scope_id,
                value=value,
                unit=unit,
                window=窗口,
                recorded_at=now_ms(),
            )
        )

    def 查链路(self, trace_id: str) -> list[Any]:
        """按追踪号查完整调用链，按记录时间排。"""
        全部 = self.repository.query_metrics(limit=1000)
        链路 = [s for s in 全部 if s.window and s.window.startswith(trace_id + ".")]
        # 同毫秒内写入的步骤靠 id 排序也未必稳定，用库里的写入序兜底
        return sorted(链路, key=lambda s: (s.recorded_at, s.写入序))

