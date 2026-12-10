"""规格表是唯一功能基准（``docs/功能规格-P0.md``）。

登记项与规格表一一对应，这条靠本模块读出来的留项集合保证，不靠人手维护。
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

# 规格表里功能行：`| P0-001 | 域 | 说明 | ... | 留 |`
ROW_RE = re.compile(r"^\|\s*(P[01]-\d{3})\s*\|")

# 第一批 P0 / 第二批 P1
P0_RE = re.compile(r"^P0-\d{3}$")


class SpecError(Exception):
    """规格表读不出来。"""


@dataclass(frozen=True)
class SpecEntry:
    """规格表里的一条功能。"""

    code: str
    domain: str
    title: str
    acceptance: str
    batch: str
    retained: bool


def _cells(line: str) -> list[str]:
    return [cell.strip() for cell in line.strip().strip("|").split("|")]


def load_spec(path: Path) -> dict[str, SpecEntry]:
    """读规格表，返回「编号 → 条目」。"""
    path = Path(path)
    if not path.is_file():
        raise SpecError("规格表不存在：{}".format(path))

    规格表: dict[str, SpecEntry] = {}
    for 行 in path.read_text(encoding="utf-8").splitlines():
        if not ROW_RE.match(行):
            continue
        格 = _cells(行)
        if len(格) < 9:
            continue
        编号 = 格[0]
        规格表[编号] = SpecEntry(
            code=编号,
            domain=格[1],
            title=格[2],
            acceptance=格[7],
            batch="第一批" if P0_RE.match(编号) else "第二批",
            retained=格[8] == "留",
        )
    if not 规格表:
        raise SpecError("规格表里一条功能都没读到：{}".format(path))
    return 规格表


def retained_codes(path: Path) -> list[str]:
    """规格表里留项的编号，按表格出现顺序。"""
    return [code for code, entry in load_spec(path).items() if entry.retained]
