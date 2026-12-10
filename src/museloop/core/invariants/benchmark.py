"""基准四臂：同一场景四组配置对照，测并发与容量，出闸门结论（P1-053）。

四臂是固定的四组配置（对照组、实验组一、实验组二、实验组三），跑同一个
场景，比并发与容量。成本要能归因到「哪一臂」与「哪个源版本」，超容量的
请求要被拒并且留回执。

术语口径见仓库根目录 ``GLOSSARY.md``。
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Iterable

from museloop.domain.time import now_ms

# 四臂的名字与角色
ARM_CONTROL = "对照组"
ARM_TREATMENT_A = "实验组一"
ARM_TREATMENT_B = "实验组二"
ARM_TREATMENT_C = "实验组三"

# 四个臂的固定顺序，跑批与报告都按这个顺序
FOUR_ARMS = (ARM_CONTROL, ARM_TREATMENT_A, ARM_TREATMENT_B, ARM_TREATMENT_C)

# 闸门结论
GATE_PASS = "放行"
GATE_BLOCK = "拦住"


@dataclass(frozen=True)
class ArmConfig:
    """一臂的配置。"""

    arm: str
    source_revision: str
    max_concurrency: int
    token_capacity: int


@dataclass(frozen=True)
class ArmResult:
    """一臂的跑批结果。"""

    arm: str
    source_revision: str
    completed: int
    rejected: int
    peak_concurrency: int
    tokens_used: int
    duration_ms: int
    cost: float

    @property
    def admitted(self) -> int:
        """准入数：跑完的加被拒的。"""
        return self.completed + self.rejected


@dataclass(frozen=True)
class CapacityRejection:
    """一条超容量拒绝回执。"""

    arm: str
    source_revision: str
    requested_tokens: int
    capacity: int
    operation_id: str
    reason: str
    created_at: int = 0

    def to_dict(self) -> dict[str, Any]:
        """转成能落库的字典。"""
        return {
            "operation_id": self.operation_id,
            "kind": "容量拒绝",
            "payload": {
                "实验臂": self.arm,
                "源版本": self.source_revision,
                "请求量": self.requested_tokens,
                "容量": self.capacity,
                "原因": self.reason,
            },
            "created_at": self.created_at,
        }


@dataclass(frozen=True)
class BenchmarkStudy:
    """一次基准研究：同一个场景，四臂对照。"""

    scenario: str
    arms: list[ArmResult] = field(default_factory=list)
    rejections: list[CapacityRejection] = field(default_factory=list)
    source_revision: str = ""
    created_at: int = 0


@dataclass(frozen=True)
class GateConclusion:
    """闸门结论：放行还是拦住，理由是什么。"""

    verdict: str
    reason: str
    blocking_arm: str = ""
    cost_attribution: dict[str, float] = field(default_factory=dict)


def admit(
    config: ArmConfig, requested_tokens: int, operation_id: str
) -> tuple[bool, CapacityRejection | None]:
    """按容量闸门判断一个请求能不能进。

    超容量就拒，并给一条拒绝回执：回执里说清是哪一臂、哪个源版本、
    要了多少、容量多少。
    """
    if requested_tokens <= config.token_capacity:
        return True, None
    rejection = CapacityRejection(
        arm=config.arm,
        source_revision=config.source_revision,
        requested_tokens=requested_tokens,
        capacity=config.token_capacity,
        operation_id=operation_id,
        reason="请求 {} 超过容量 {}".format(requested_tokens, config.token_capacity),
        created_at=now_ms(),
    )
    return False, rejection


def attribute_cost(study: BenchmarkStudy) -> dict[str, float]:
    """把成本归因到实验臂与源版本。

    归因键是「臂@源版本」，这样同一臂的不同源版本能分开看。
    """
    attribution: dict[str, float] = {}
    for result in study.arms:
        key = "{}@{}".format(result.arm, result.source_revision)
        attribution[key] = round(attribution.get(key, 0.0) + result.cost, 6)
    return attribution


def judge_gate(
    study: BenchmarkStudy, max_rejection_ratio: float = 0.0
) -> GateConclusion:
    """出闸门结论。

    任一臂出现超容量拒绝（除非允许一定比例），或者有臂没跑起来，就拦住。
    """
    attribution = attribute_cost(study)
    for result in study.arms:
        if result.admitted == 0:
            return GateConclusion(
                verdict=GATE_BLOCK,
                reason="臂 {} 一条都没跑起来".format(result.arm),
                blocking_arm=result.arm,
                cost_attribution=attribution,
            )
        ratio = result.rejected / result.admitted
        if ratio > max_rejection_ratio:
            return GateConclusion(
                verdict=GATE_BLOCK,
                reason="臂 {} 的拒绝率 {:.0%} 超过容许的 {:.0%}".format(
                    result.arm, ratio, max_rejection_ratio
                ),
                blocking_arm=result.arm,
                cost_attribution=attribution,
            )
    return GateConclusion(
        verdict=GATE_PASS,
        reason="四臂都在容量内跑完了",
        cost_attribution=attribution,
    )


def run_four_arm(
    scenario: str,
    configs: Iterable[ArmConfig],
    source_revision: str,
    requests_per_arm: int = 1,
    tokens_per_request: int = 100,
    cost_per_request: float = 1.0,
) -> BenchmarkStudy:
    """按四臂跑同一个场景，得出研究结果。

    请求量按臂的并发上限算：容量够就全跑完，超容量的部分被拒并留回执。
    """
    arms: list[ArmResult] = []
    rejections: list[CapacityRejection] = []
    for config in configs:
        completed = 0
        rejected = 0
        tokens_used = 0
        for index in range(requests_per_arm):
            operation_id = "{}#{}#{}".format(config.arm, source_revision, index)
            allowed, rejection = admit(config, tokens_per_request, operation_id)
            if allowed:
                completed += 1
                tokens_used += tokens_per_request
            else:
                rejected += 1
                assert rejection is not None
                rejections.append(rejection)
        peak = min(requests_per_arm, config.max_concurrency)
        arms.append(
            ArmResult(
                arm=config.arm,
                source_revision=config.source_revision,
                completed=completed,
                rejected=rejected,
                peak_concurrency=peak,
                tokens_used=tokens_used,
                duration_ms=completed * 10,
                cost=round(completed * cost_per_request, 6),
            )
        )
    return BenchmarkStudy(
        scenario=scenario,
        arms=arms,
        rejections=rejections,
        source_revision=source_revision,
        created_at=now_ms(),
    )


def four_arm_configs(
    source_revision: str,
    max_concurrency: int = 4,
    token_capacity: int = 1000,
) -> list[ArmConfig]:
    """四臂的默认配置：对照组照基线，实验组逐臂加码。"""
    return [
        ArmConfig(ARM_CONTROL, source_revision, max_concurrency, token_capacity),
        ArmConfig(ARM_TREATMENT_A, source_revision, max_concurrency + 1, token_capacity),
        ArmConfig(ARM_TREATMENT_B, source_revision, max_concurrency + 2, token_capacity),
        ArmConfig(ARM_TREATMENT_C, source_revision, max_concurrency + 3, token_capacity),
    ]
