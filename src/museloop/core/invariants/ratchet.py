"""可维护性棘轮与冒烟资质档案（P1-057）。

棘轮：给每个模块记一条行数预算，超预算就拦下；预算只许变好不许变差。
冒烟档案：每个档案得有命令与理由，没理由的档案不算数。

术语口径见仓库根目录 ``GLOSSARY.md``。
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Iterable


@dataclass(frozen=True)
class ModuleBudget:
    """一个模块的体积预算。"""

    module: str
    max_lines: int
    current_lines: int

    @property
    def over_budget(self) -> bool:
        """超预算了吗。"""
        return self.current_lines > self.max_lines

    @property
    def overage(self) -> int:
        """超了多少行。"""
        return max(0, self.current_lines - self.max_lines)


@dataclass(frozen=True)
class RatchetFinding:
    """一条棘轮结论。"""

    module: str
    current_lines: int
    max_lines: int
    reason: str

    def __str__(self) -> str:
        return "模块 {} 超预算：{} 行 > {} 行（{}）".format(
            self.module, self.current_lines, self.max_lines, self.reason
        )


@dataclass(frozen=True)
class SmokeProfile:
    """一个冒烟档案：一组验收命令加上为什么要有它。"""

    name: str
    commands: list[str]
    reason: str
    feature_codes: list[str] = field(default_factory=list)
    is_required: bool = False

    @property
    def is_valid(self) -> bool:
        """档案合格吗：得有命令，也得有理由。"""
        return bool(self.commands) and bool(self.reason.strip())


@dataclass(frozen=True)
class SmokeFinding:
    """一条冒烟档案的结论。"""

    profile: str
    reason: str

    def __str__(self) -> str:
        return "档案 {}：{}".format(self.profile, self.reason)


def check_budgets(budgets: Iterable[ModuleBudget]) -> list[RatchetFinding]:
    """查所有模块的预算，超预算的报出来。"""
    findings: list[RatchetFinding] = []
    for budget in budgets:
        if budget.over_budget:
            findings.append(
                RatchetFinding(
                    module=budget.module,
                    current_lines=budget.current_lines,
                    max_lines=budget.max_lines,
                    reason="超出 {} 行".format(budget.overage),
                )
            )
    return findings


def ratchet_down(
    baseline: dict[str, int], current: dict[str, int]
) -> dict[str, int]:
    """棘轮往下收：预算只能变小。

    新出现的模块按当前行数记；已经变小的按新的算。
    """
    ratchet: dict[str, int] = {}
    for module, lines in current.items():
        old_budget = baseline.get(module)
        if old_budget is None:
            ratchet[module] = lines
        else:
            ratchet[module] = min(old_budget, lines)
    return ratchet


def check_profiles(profiles: Iterable[SmokeProfile]) -> list[SmokeFinding]:
    """查冒烟档案：每个档案都得有命令与理由。"""
    findings: list[SmokeFinding] = []
    for profile in profiles:
        if not profile.commands:
            findings.append(
                SmokeFinding(profile=profile.name, reason="没有命令，不算档案")
            )
        if not profile.reason.strip():
            findings.append(
                SmokeFinding(profile=profile.name, reason="没有理由，不算档案")
            )
    return findings


def to_profile_dict(profile: SmokeProfile) -> dict[str, Any]:
    """把档案转成 ``smoke_profiles.definition`` 的形状。"""
    return {
        "功能编号": list(profile.feature_codes),
        "命令": list(profile.commands),
        "理由": profile.reason,
    }
