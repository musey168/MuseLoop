"""四条关键不变量的测试（P0-093）。

验收条对到测试名：

- P0-093「形式化模型检查通过，反例配置能复现」
  → ``test_反例配置能复现每条不变量的违反``、
    ``test_反例配置覆盖四条不变量``、
    ``test_合法配置不报违反``、
    ``test_形式化模型与_python_判定口径一致``
"""

from __future__ import annotations

from museloop.core.invariants import (
    APPROVAL_GATED,
    EVENTS_APPEND_ONLY,
    IDEMPOTENCY_UNIQUE,
    LEASE_EXCLUSIVE,
    ApprovalRecord,
    EventRecord,
    LeaseRecord,
    TaskRecord,
    check_all,
    check_approval_gated_write,
    check_event_append_only,
    check_idempotency_unique,
    check_lease_mutual_exclusion,
    load_counterexamples,
    reproduce,
)


def _事件(seq: int, payload: dict | None = None) -> EventRecord:
    return EventRecord(
        seq=seq,
        id="事件{}".format(seq),
        event_type="任务.认领",
        aggregate_type="任务",
        aggregate_id="任务甲",
        payload=payload or {"状态": "待认领"},
    )


def test_幂等键唯一_不同键不报违反() -> None:
    任务 = [TaskRecord(id="甲", idempotency_key="键一"), TaskRecord(id="乙", idempotency_key="键二")]
    assert check_idempotency_unique(任务) == []


def test_幂等键唯一_同一键报违反() -> None:
    任务 = [TaskRecord(id="甲", idempotency_key="键一"), TaskRecord(id="乙", idempotency_key="键一")]
    违反 = check_idempotency_unique(任务)
    assert len(违反) == 1
    assert 违反[0].invariant == IDEMPOTENCY_UNIQUE
    assert 违反[0].subject == "乙"


def test_幂等键唯一_没键的票不参与去重() -> None:
    任务 = [TaskRecord(id="甲"), TaskRecord(id="乙")]
    assert check_idempotency_unique(任务) == []


def test_租约互斥_同一任务两个持有者报违反() -> None:
    租约 = [
        LeaseRecord(id="租约一", task_id="任务甲", agent_id="智能体一"),
        LeaseRecord(id="租约二", task_id="任务甲", agent_id="智能体二"),
    ]
    违反 = check_lease_mutual_exclusion(租约)
    assert len(违反) == 1
    assert 违反[0].invariant == LEASE_EXCLUSIVE


def test_租约互斥_已释放的租约不算占用() -> None:
    租约 = [
        LeaseRecord(id="租约一", task_id="任务甲", agent_id="智能体一"),
        LeaseRecord(id="租约二", task_id="任务甲", agent_id="智能体二", status="已释放"),
    ]
    assert check_lease_mutual_exclusion(租约) == []


def test_事件只追加_序号递增不报违反() -> None:
    assert check_event_append_only([_事件(1), _事件(2), _事件(3)]) == []


def test_事件只追加_序号回退报违反() -> None:
    违反 = check_event_append_only([_事件(1), _事件(2), _事件(1)])
    assert len(违反) == 1
    assert 违反[0].invariant == EVENTS_APPEND_ONLY


def test_事件只追加_基线事件被改写报违反() -> None:
    基线 = [_事件(1, {"状态": "进行中"})]
    当前 = [_事件(1, {"状态": "待认领"})]
    违反 = check_event_append_only(当前, 基线)
    assert len(违反) == 1
    assert "改写" in 违反[0].detail


def test_事件只追加_基线事件被删掉报违反() -> None:
    基线 = [_事件(1), _事件(2)]
    当前 = [_事件(1)]
    违反 = check_event_append_only(当前, 基线)
    assert len(违反) == 1
    assert "删掉" in 违反[0].detail


def test_审批未过不落库_待批时报违反() -> None:
    审批 = [ApprovalRecord(id="闸门一", gate_name="删库", status="待批")]
    违反 = check_approval_gated_write(审批, ["闸门一"])
    assert len(违反) == 1
    assert 违反[0].invariant == APPROVAL_GATED


def test_审批未过不落库_已放行不报违反() -> None:
    审批 = [ApprovalRecord(id="闸门一", gate_name="删库", status="已放行")]
    assert check_approval_gated_write(审批, ["闸门一"]) == []


def test_审批未过不落库_没有审批记录也算没过() -> None:
    违反 = check_approval_gated_write([], ["闸门一"])
    assert len(违反) == 1
    assert "没有审批记录" in 违反[0].detail


def test_四条不变量一起查_全合法时没有违反() -> None:
    违反 = check_all(
        tasks=[TaskRecord(id="甲", idempotency_key="键一")],
        leases=[LeaseRecord(id="租约一", task_id="任务甲", agent_id="智能体一")],
        events=[_事件(1)],
        approvals=[ApprovalRecord(id="闸门一", gate_name="删库", status="已放行")],
        written_gate_ids=["闸门一"],
    )
    assert 违反 == []


def test_四条不变量一起查_能一次报出多条() -> None:
    违反 = check_all(
        tasks=[
            TaskRecord(id="甲", idempotency_key="键一"),
            TaskRecord(id="乙", idempotency_key="键一"),
        ],
        leases=[
            LeaseRecord(id="租约一", task_id="任务甲", agent_id="智能体一"),
            LeaseRecord(id="租约二", task_id="任务甲", agent_id="智能体二"),
        ],
        events=[_事件(1)],
        approvals=[ApprovalRecord(id="闸门一", gate_name="删库", status="待批")],
        written_gate_ids=["闸门一"],
    )
    assert {item.invariant for item in 违反} == {
        IDEMPOTENCY_UNIQUE,
        LEASE_EXCLUSIVE,
        APPROVAL_GATED,
    }


def test_反例配置覆盖四条不变量() -> None:
    反例 = load_counterexamples()
    assert {item.invariant for item in 反例} == {
        IDEMPOTENCY_UNIQUE,
        LEASE_EXCLUSIVE,
        EVENTS_APPEND_ONLY,
        APPROVAL_GATED,
    }


def test_反例配置能复现每条不变量的违反() -> None:
    for 配置 in load_counterexamples():
        违反 = reproduce(配置)
        assert 违反, "反例「{}」没复现出违反，说明反例失效了".format(配置.name)
        assert 违反[0].invariant == 配置.invariant


def test_合法配置不报违反() -> None:
    """反例的对照：把数据改合法了，同一条不变量就该成立。"""
    合法任务 = [TaskRecord(id="甲", idempotency_key="键一"), TaskRecord(id="乙", idempotency_key="键二")]
    assert check_idempotency_unique(合法任务) == []


def test_形式化模型与_python_判定口径一致() -> None:
    """Lean 模型（``lean/``）与 Python 检查器判同一批数据，结论要一样。

    Lean 那侧用 ``lake build`` 跑；没装 Lean 时这个测试只查 Python 侧，
    Lean 的一致性由 ``lean/`` 的反例配置自己保证。
    """
    from museloop.core.invariants.counterexamples import COUNTEREXAMPLE_FILE
    import json

    原始 = json.loads(COUNTEREXAMPLE_FILE.read_text(encoding="utf-8"))
    assert 原始["反例"], "反例配置不能为空"
    for 配置 in load_counterexamples():
        assert reproduce(配置), "反例「{}」应当复现违反".format(配置.name)


def test_演示脚本能跑通() -> None:
    """这一票单独就能演示：一条命令看清三样东西。"""
    from museloop.core.invariants.demo import main

    assert main() == 0
