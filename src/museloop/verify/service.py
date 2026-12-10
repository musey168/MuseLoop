"""验收服务：跑一条、跑全部、查状态（P0-096、P0-097、P0-098）。

一条功能一句命令，退出码就是结论。跑完全部出通过/失败清单，
跑完把状态回写（回写由 :class:`museloop.verify.store.FeatureStore` 落库）。
"""

from __future__ import annotations

import time
from dataclasses import dataclass, field

from museloop.verify.registry import FeatureEntry
from museloop.verify.runner import CommandRunner, RunResult


class VerifyError(Exception):
    """验收跑不了。"""


@dataclass(frozen=True)
class FeatureVerdict:
    """一条功能的验收结论。"""

    code: str
    status: str
    exit_code: int | None
    reason: str
    output: str
    duration_ms: int
    last_run_at: int | None = None


@dataclass(frozen=True)
class VerifySummary:
    """全量验收的汇总。"""

    total: int
    passed: int
    failed: int
    results: list[FeatureVerdict] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return self.failed == 0


def _now_ms() -> int:
    return time.time_ns() // 1_000_000


class VerifyService:
    """验收的服务层。登记项与执行器由调用方传入。"""

    def __init__(self, registry, runner=None, store=None) -> None:
        self.registry: list[FeatureEntry] = list(registry)
        self.runner = runner or CommandRunner()
        self.store = store
        self._last: dict[str, FeatureVerdict] = {}

    def _find(self, code: str) -> FeatureEntry:
        for entry in self.registry:
            if entry.code == code:
                return entry
        raise VerifyError("功能 {} 没登记过".format(code))

    def _record(self, verdict: FeatureVerdict) -> None:
        """把结论回写库（有库才写）。"""
        if self.store is None:
            return
        try:
            self.store.write_back_run(
                feature_code=verdict.code,
                status=verdict.status,
                exit_code=verdict.exit_code if verdict.exit_code is not None else -1,
                stdout_digest=verdict.output or None,
                stderr_digest=verdict.reason or None,
                duration_ms=verdict.duration_ms,
            )
        except LookupError:
            # 库里没这条登记项时，状态只留在内存里，不算失败
            pass

    def _verdict(self, entry: FeatureEntry, result: RunResult) -> FeatureVerdict:
        结论 = FeatureVerdict(
            code=entry.code,
            status=result.status,
            exit_code=result.exit_code,
            reason=result.reason,
            output=result.output,
            duration_ms=result.duration_ms,
            last_run_at=_now_ms(),
        )
        self._last[entry.code] = 结论
        self._record(结论)
        return 结论

    def run_feature(self, code: str, cwd: str | None = None) -> FeatureVerdict:
        """跑一条功能，给出结论。"""
        entry = self._find(code)
        result = self.runner.run(entry.acceptance_command, cwd=cwd)
        return self._verdict(entry, result)

    def _ordered(self) -> list[FeatureEntry]:
        """按依赖排好序：前置在前，同层按编号。

        一次只取一个可跑的条目，前置刚跑完的那条接着跑，
        不用等整层都跑完。
        """
        编号表 = {entry.code for entry in self.registry}
        待排 = {entry.code: entry for entry in self.registry}
        已排: list[FeatureEntry] = []
        已定: set[str] = set()

        while 待排:
            可排 = [
                entry
                for entry in 待排.values()
                if all(dep in 已定 or dep not in 编号表 for dep in entry.dependencies)
            ]
            if not 可排:
                # 有环依赖：剩下的按编号硬排，不卡住
                可排 = sorted(待排.values(), key=lambda e: e.code)
            下一个 = min(可排, key=lambda e: e.code)
            已排.append(下一个)
            已定.add(下一个.code)
            待排.pop(下一个.code)
        return 已排

    def run_all(self, cwd: str | None = None) -> VerifySummary:
        """跑全部已登记功能，输出通过/失败清单。"""
        结论表: list[FeatureVerdict] = []
        for entry in self._ordered():
            result = self.runner.run(entry.acceptance_command, cwd=cwd)
            结论表.append(self._verdict(entry, result))

        通过 = sum(1 for v in 结论表 if v.status == "通过")
        return VerifySummary(
            total=len(结论表),
            passed=通过,
            failed=len(结论表) - 通过,
            results=结论表,
        )

    def status(self) -> list[FeatureVerdict]:
        """每条功能的状态与最近一次结果。"""
        表: list[FeatureVerdict] = []
        for entry in self.registry:
            结论 = self._last.get(entry.code)
            状态 = 结论.status if 结论 else "未跑"
            退出码 = 结论.exit_code if 结论 else None
            原因 = 结论.reason if 结论 else ""
            输出 = 结论.output if 结论 else ""
            耗时 = 结论.duration_ms if 结论 else 0
            时间 = 结论.last_run_at if 结论 else None
            if self.store is not None:
                行 = self.store.get_by_code(entry.code)
                if 行 is not None:
                    状态 = 行["status"]
                    退出码 = 行["last_exit_code"]
                    时间 = 行["last_run_at"]
                    记录 = self.store.runs(entry.code)
                    if 记录:
                        原因 = 记录[0]["stderr_digest"] or ""
                        输出 = 记录[0]["stdout_digest"] or ""
                        耗时 = 记录[0]["duration_ms"]
            表.append(
                FeatureVerdict(
                    code=entry.code,
                    status=状态,
                    exit_code=退出码,
                    reason=原因,
                    output=输出,
                    duration_ms=耗时,
                    last_run_at=时间,
                )
            )
        return 表
