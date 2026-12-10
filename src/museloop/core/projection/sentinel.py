"""进度哨兵：盯进度偏离，只产记录不回写（P0-089）。

影子模式（``shadow``）下哨兵只产出漂移回执，不改任何状态：任务还是那个
任务，进度还是那个进度，回执是另存的旁证。协助模式（``assist``）才把
结论附在回执里供人看，但同样不替人改状态。

术语口径见仓库根目录 ``GLOSSARY.md``。
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from typing import Any, Iterable

from museloop.domain.time import now_ms

# 哨兵的两种模式
MODE_SHADOW = "影子"
MODE_ASSIST = "协助"

# 漂移回执的种类
DRIFT_KIND = "进度偏离"


@dataclass(frozen=True)
class ProgressSnapshot:
    """一份进度快照：任务现在走到哪儿了。"""

    task_id: str
    expected_progress: float
    actual_progress: float
    scope_type: str = "任务"
    scope_id: str = ""
    observed_at: int = 0

    @property
    def scope(self) -> str:
        """作用域：优先用显式给的 ``scope_id``，没有就用任务 id。"""
        return self.scope_id or self.task_id

    @property
    def drift(self) -> float:
        """偏离度：实际比预期落后多少。落后为正，超前为负。"""
        return self.expected_progress - self.actual_progress


@dataclass(frozen=True)
class DriftReceipt:
    """一条漂移回执：说清哪儿偏了、偏多少、按什么口径判的。"""

    kind: str
    severity: str
    scope_type: str
    scope_id: str
    message: str
    detail: dict[str, Any] = field(default_factory=dict)
    created_at: int = 0

    def to_dict(self) -> dict[str, Any]:
        """转成能落库的字典。"""
        return {
            "kind": self.kind,
            "severity": self.severity,
            "scope_type": self.scope_type,
            "scope_id": self.scope_id,
            "message": self.message,
            "detail": json.dumps(self.detail, ensure_ascii=False, sort_keys=True),
            "created_at": self.created_at,
        }


@dataclass(frozen=True)
class SentinelPolicy:
    """哨兵的口径：偏离多少算偏离、算多严重、影子还是协助。"""

    drift_threshold: float = 0.2
    warning_threshold: float = 0.5
    mode: str = MODE_SHADOW

    def severity_of(self, drift: float) -> str | None:
        """按偏离度给严重级别。不到门槛返回 ``None``，表示不算偏离。"""
        if drift < self.drift_threshold:
            return None
        if drift >= self.warning_threshold:
            return "警告"
        return "提示"


def evaluate_snapshot(
    snapshot: ProgressSnapshot, policy: SentinelPolicy
) -> DriftReceipt | None:
    """看一份快照有没有偏离。没偏离返回 ``None``。

    这一步只读快照、只产结论，不碰任何状态。
    """
    severity = policy.severity_of(snapshot.drift)
    if severity is None:
        return None
    return DriftReceipt(
        kind=DRIFT_KIND,
        severity=severity,
        scope_type=snapshot.scope_type,
        scope_id=snapshot.scope,
        message="任务 {} 的进度落后 {:.0%}（预期 {:.0%}，实际 {:.0%}）".format(
            snapshot.task_id,
            snapshot.drift,
            snapshot.expected_progress,
            snapshot.actual_progress,
        ),
        detail={
            "任务": snapshot.task_id,
            "预期进度": snapshot.expected_progress,
            "实际进度": snapshot.actual_progress,
            "偏离度": round(snapshot.drift, 6),
            "门槛": policy.drift_threshold,
            "模式": policy.mode,
            "观测时间": snapshot.observed_at,
        },
        created_at=now_ms(),
    )


def watch(
    snapshots: Iterable[ProgressSnapshot], policy: SentinelPolicy | None = None
) -> list[DriftReceipt]:
    """盯一批快照，产出全部漂移回执。

    影子模式下这就是哨兵的全部动作：只产记录，不回写。
    """
    effective_policy = policy or SentinelPolicy()
    receipts: list[DriftReceipt] = []
    for snapshot in snapshots:
        receipt = evaluate_snapshot(snapshot, effective_policy)
        if receipt is not None:
            receipts.append(receipt)
    return receipts


def to_alert_rows(receipts: Iterable[DriftReceipt]) -> list[dict[str, Any]]:
    """把回执转成 ``alerts`` 表的行。

    表结构照 ``docs/规格-数据表.md``；``id`` 与 ``is_acknowledged`` 由写库的一方补。
    """
    return [receipt.to_dict() for receipt in receipts]
