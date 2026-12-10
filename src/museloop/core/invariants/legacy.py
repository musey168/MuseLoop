"""遗留代码校验：声称删掉的符号是不是真删了（P1-054）。

做法：给一份「已退役符号」的清单，再给一份差异（改了哪些文件、加了哪些行），
检查这些符号有没有又冒出来。冒出来就判失败。

术语口径见仓库根目录 ``GLOSSARY.md``。
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Any, Iterable


@dataclass(frozen=True)
class LegacySymbol:
    """一个已退役的符号。"""

    name: str
    retired_in: str = ""
    note: str = ""


@dataclass(frozen=True)
class LegacyFinding:
    """一处遗留符号复现。"""

    symbol: str
    path: str
    line_number: int
    line: str

    def __str__(self) -> str:
        return "{}:{}：{} 仍在 {}".format(self.path, self.line_number, self.symbol, self.line.strip())


@dataclass(frozen=True)
class DiffFile:
    """差异里的一个文件，带它新增的行。"""

    path: str
    added_lines: list[tuple[int, str]] = field(default_factory=list)


def parse_unified_diff(diff_text: str) -> list[DiffFile]:
    """从统一差异文本里抽出每个文件新增的行与行号。

    只看新增行（以 ``+`` 开头且不是 ``+++``），因为删掉的符号又被加回来
    才是要抓的情况。
    """
    files: list[DiffFile] = []
    current: DiffFile | None = None
    line_number = 0

    for raw in diff_text.splitlines():
        if raw.startswith("+++ "):
            path = raw[4:].strip()
            if path.startswith("b/"):
                path = path[2:]
            current = DiffFile(path=path)
            files.append(current)
            line_number = 0
            continue
        if raw.startswith("--- "):
            continue
        if raw.startswith("@@"):
            hunk = raw.split("+", 1)[1].split(" ", 1)[0]
            line_number = int(hunk.split(",")[0] or 1)
            continue
        if current is None:
            continue
        if raw.startswith("+"):
            current.added_lines.append((line_number, raw[1:]))
            line_number += 1
        elif raw.startswith("-"):
            continue
        else:
            line_number += 1
    return files


def find_legacy_symbols(
    files: Iterable[DiffFile], symbols: Iterable[LegacySymbol]
) -> list[LegacyFinding]:
    """在差异新增行里找已退役符号。"""
    symbol_table = list(symbols)
    findings: list[LegacyFinding] = []
    for file in files:
        for line_number, line in file.added_lines:
            for symbol in symbol_table:
                if re.search(r"\b{}\b".format(re.escape(symbol.name)), line):
                    findings.append(
                        LegacyFinding(
                            symbol=symbol.name,
                            path=file.path,
                            line_number=line_number,
                            line=line,
                        )
                    )
    return findings


def verify_retired(
    diff_text: str, symbols: Iterable[LegacySymbol]
) -> list[LegacyFinding]:
    """校验差异里没有遗留符号复现。返回发现列表，空列表表示通过。"""
    return find_legacy_symbols(parse_unified_diff(diff_text), symbols)


def to_dict(finding: LegacyFinding) -> dict[str, Any]:
    """把一处发现转成字典。"""
    return {
        "符号": finding.symbol,
        "文件": finding.path,
        "行号": finding.line_number,
        "内容": finding.line.strip(),
    }
