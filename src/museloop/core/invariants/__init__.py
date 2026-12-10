"""关键不变量：幂等键唯一、租约互斥、事件只追加、审批未过不落库（P0-093）。

这里是纯逻辑层，不碰 IO：把不变量写成可判定的性质，给检查器用。
形式化模型在 ``lean/`` 子项目（``lake build`` 跑），是这套性质的更强验证；
本目录是主交付，纯 Python 就能跑。

术语口径见仓库根目录 ``GLOSSARY.md``。
"""

from museloop.core.invariants.checker import (
    APPROVAL_GATED,
    EVENTS_APPEND_ONLY,
    IDEMPOTENCY_UNIQUE,
    LEASE_EXCLUSIVE,
    InvariantViolation,
    check_all,
    check_approval_gated_write,
    check_event_append_only,
    check_idempotency_unique,
    check_lease_mutual_exclusion,
)
from museloop.core.invariants.benchmark import (
    ARM_CONTROL,
    ARM_TREATMENT_A,
    ARM_TREATMENT_B,
    ARM_TREATMENT_C,
    FOUR_ARMS,
    GATE_BLOCK,
    GATE_PASS,
    ArmConfig,
    ArmResult,
    BenchmarkStudy,
    CapacityRejection,
    GateConclusion,
    admit,
    attribute_cost,
    four_arm_configs,
    judge_gate,
    run_four_arm,
)
from museloop.core.invariants.counterexamples import (
    Counterexample,
    load_counterexamples,
    reproduce,
)
from museloop.core.invariants.legacy import (
    DiffFile,
    LegacyFinding,
    LegacySymbol,
    find_legacy_symbols,
    parse_unified_diff,
    verify_retired,
)
from museloop.core.invariants.model import (
    ApprovalRecord,
    EventRecord,
    LeaseRecord,
    TaskRecord,
    check_approval_gate,
    check_events_append_only,
    check_idempotency_keys_unique,
    check_lease_holders_exclusive,
)
from museloop.core.invariants.observation import (
    CollectionPlan,
    ObservationEvent,
    ReliabilityProjection,
    assert_no_execution_authority,
    inspect_profile,
    observe_reliability,
    plan_collection,
)
from museloop.core.invariants.rows import (
    approvals_from_rows,
    events_from_rows,
    leases_from_rows,
    tasks_from_rows,
)
from museloop.core.invariants.ratchet import (
    ModuleBudget,
    RatchetFinding,
    SmokeFinding,
    SmokeProfile,
    check_budgets,
    check_profiles,
    ratchet_down,
    to_profile_dict,
)

__all__ = [
    "APPROVAL_GATED",
    "ARM_CONTROL",
    "ARM_TREATMENT_A",
    "ARM_TREATMENT_B",
    "ARM_TREATMENT_C",
    "EVENTS_APPEND_ONLY",
    "FOUR_ARMS",
    "GATE_BLOCK",
    "GATE_PASS",
    "IDEMPOTENCY_UNIQUE",
    "LEASE_EXCLUSIVE",
    "ApprovalRecord",
    "ArmConfig",
    "ArmResult",
    "BenchmarkStudy",
    "CapacityRejection",
    "CollectionPlan",
    "Counterexample",
    "DiffFile",
    "EventRecord",
    "GateConclusion",
    "InvariantViolation",
    "LeaseRecord",
    "LegacyFinding",
    "LegacySymbol",
    "ModuleBudget",
    "ObservationEvent",
    "RatchetFinding",
    "ReliabilityProjection",
    "SmokeFinding",
    "SmokeProfile",
    "TaskRecord",
    "admit",
    "approvals_from_rows",
    "assert_no_execution_authority",
    "attribute_cost",
    "check_all",
    "check_approval_gate",
    "check_approval_gated_write",
    "check_event_append_only",
    "check_events_append_only",
    "check_idempotency_keys_unique",
    "check_idempotency_unique",
    "check_lease_holders_exclusive",
    "check_lease_mutual_exclusion",
    "check_budgets",
    "check_profiles",
    "events_from_rows",
    "find_legacy_symbols",
    "four_arm_configs",
    "inspect_profile",
    "judge_gate",
    "leases_from_rows",
    "load_counterexamples",
    "observe_reliability",
    "parse_unified_diff",
    "plan_collection",
    "ratchet_down",
    "reproduce",
    "run_four_arm",
    "tasks_from_rows",
    "to_profile_dict",
    "verify_retired",
]


def run_demo() -> int:
    """跑一遍本票的演示脚本（延迟导入，避免循环引用）。"""
    from museloop.core.invariants.demo import main

    return main()
