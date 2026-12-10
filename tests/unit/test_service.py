"""验收服务：跑一条、跑全部、查状态（P0-096、P0-097、P0-098）。

纯逻辑：这里用假的登记项与假的执行器，不碰数据库也不起真终端。
真库的读写在 ``tests/integration/test_service_db.py`` 里验。
"""

from __future__ import annotations

import pytest

from museloop.verify.registry import FeatureEntry
from museloop.verify.service import VerifyService, VerifyError
from museloop.verify.runner import RunResult


class 预设执行器:
    """单元层的纯逻辑替身：只记录被跑过的命令，按预设结果作答。

    这不是桩后端 —— 单元层不涉及外部依赖（ADR-0001）。
    真跑真命令在 ``tests/unit/test_runner.py`` 与集成层里验。
    """

    def __init__(self, results: dict[str, RunResult] | None = None) -> None:
        self.results = results or {}
        self.calls: list[str] = []

    def run(self, command, cwd=None, timeout=None):
        self.calls.append(command)
        return self.results.get(
            command,
            RunResult(
                command=command,
                exit_code=0,
                status="通过",
                output="",
                reason="",
                duration_ms=1,
            ),
        )


def entry(code: str, command: str = "") -> FeatureEntry:
    return FeatureEntry(
        code=code,
        requirement="需求 {}".format(code),
        acceptance_command=command or "museloop verify feature {}".format(code),
        batch="第一批",
        dependencies=(),
    )


def test_跑一条功能给出通过结论():
    runner = 预设执行器()
    service = VerifyService(registry=[entry("P0-095")], runner=runner)

    结论 = service.run_feature("P0-095")

    assert 结论.status == "通过"
    assert 结论.exit_code == 0
    assert runner.calls == ["museloop verify feature P0-095"]


def test_跑一条功能退出码非零算失败并带原因():
    runner = 预设执行器(
        {
            "museloop verify feature P0-096": RunResult(
                command="museloop verify feature P0-096",
                exit_code=2,
                status="失败",
                output="出错了",
                reason="断言不成立",
                duration_ms=5,
            )
        }
    )
    service = VerifyService(registry=[entry("P0-096")], runner=runner)

    结论 = service.run_feature("P0-096")

    assert 结论.status == "失败"
    assert 结论.exit_code == 2
    assert 结论.reason == "断言不成立"


def test_跑一条不存在的功能报错():
    service = VerifyService(registry=[entry("P0-095")], runner=预设执行器())

    with pytest.raises(VerifyError) as failure:
        service.run_feature("P0-999")

    assert "P0-999" in str(failure.value)


def test_跑全部输出通过与失败清单():
    runner = 预设执行器(
        {
            "museloop verify feature P0-096": RunResult(
                command="museloop verify feature P0-096",
                exit_code=1,
                status="失败",
                output="",
                reason="没通过",
                duration_ms=1,
            )
        }
    )
    service = VerifyService(
        registry=[entry("P0-095"), entry("P0-096")], runner=runner
    )

    汇总 = service.run_all()

    assert 汇总.total == 2
    assert 汇总.passed == 1
    assert 汇总.failed == 1
    assert [项.code for 项 in 汇总.results if 项.status == "失败"] == ["P0-096"]


def test_跑全部会按依赖顺序跑():
    runner = 预设执行器()
    service = VerifyService(
        registry=[entry("P0-002"), entry("P0-001", "museloop verify feature P0-001")],
        runner=runner,
    )

    service.run_all()

    assert runner.calls == ["museloop verify feature P0-001", "museloop verify feature P0-002"]


def test_跑全部遇到有依赖的功能先跑前置():
    runner = 预设执行器()
    前置 = FeatureEntry(
        code="P0-001",
        requirement="前置",
        acceptance_command="museloop verify feature P0-001",
        batch="第一批",
        dependencies=(),
    )
    后置 = FeatureEntry(
        code="P0-002",
        requirement="后置",
        acceptance_command="museloop verify feature P0-002",
        batch="第一批",
        dependencies=("P0-001",),
    )
    service = VerifyService(registry=[后置, 前置], runner=runner)

    service.run_all()

    assert runner.calls == ["museloop verify feature P0-001", "museloop verify feature P0-002"]


def test_状态表给每条功能一条状态():
    runner = 预设执行器()
    service = VerifyService(
        registry=[entry("P0-095"), entry("P0-096")], runner=runner
    )

    service.run_feature("P0-095")

    状态表 = service.status()
    assert {项.code: 项.status for 项 in 状态表} == {
        "P0-095": "通过",
        "P0-096": "未跑",
    }


def test_状态表带上最近退出码与时间():
    runner = 预设执行器()
    service = VerifyService(registry=[entry("P0-095")], runner=runner)

    service.run_feature("P0-095")
    状态表 = service.status()

    assert 状态表[0].exit_code == 0
    assert 状态表[0].last_run_at is not None


def test_没有登记任何功能时汇总是空的():
    service = VerifyService(registry=[], runner=预设执行器())

    汇总 = service.run_all()

    assert 汇总.total == 0
    assert 汇总.passed == 0
    assert 汇总.failed == 0


def test_依赖在前同层按编号():
    """依赖必须在前，同层可跑的按编号排，跑法是确定的。"""
    runner = 预设执行器()
    后置 = FeatureEntry(
        code="P0-003",
        requirement="需求 P0-003",
        acceptance_command="museloop verify feature P0-003",
        batch="第一批",
        dependencies=("P0-001",),
    )
    service = VerifyService(
        registry=[后置, entry("P0-002"), entry("P0-001")],
        runner=runner,
    )

    service.run_all()

    assert runner.calls == [
        "museloop verify feature P0-001",
        "museloop verify feature P0-002",
        "museloop verify feature P0-003",
    ]
    assert runner.calls.index("museloop verify feature P0-001") < runner.calls.index(
        "museloop verify feature P0-003"
    )
