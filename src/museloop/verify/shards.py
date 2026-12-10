"""Python 测试主工作流：分片与失败上下文产物（P0-091）。

分片按测试目录切（单元 / 集成 / 契约 / 端到端），每片单独跑一遍 pytest，
跑完把每片的结果与失败上下文写成产物，出问题时能直接看到是哪片、哪条用例炸的。
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from pathlib import Path

# 已知分层目录（见 ``docs/规格-v1.md`` 6.3）
LAYERS = ("unit", "integration", "contract", "e2e")

# 失败上下文产物名
ARTIFACT_NAME = "失败上下文.json"

# pytest 失败摘要行：`FAILED tests/unit/test_a.py::test_x - 断言不成立`
FAILED_RE = re.compile(r"^(?:FAILED|ERROR)\s+(\S+)")


class ShardError(Exception):
    """分片或产物出问题。"""


@dataclass
class Shard:
    """一个分片：一层测试目录。"""

    name: str
    tests: list[str] = field(default_factory=list)


def build_shards(test_files: list[str]) -> list[Shard]:
    """按测试目录切分片。目录不在已知层里就按目录名单独成片。"""
    分片表: dict[str, Shard] = {}
    for 路径 in test_files:
        归类 = _layer_of(路径)
        分片 = 分片表.get(归类)
        if 分片 is None:
            分片 = Shard(name=归类)
            分片表[归类] = 分片
        分片.tests.append(路径)
    return [分片表[name] for name in sorted(分片表)]


def _layer_of(test_file: str) -> str:
    parts = Path(test_file).parts
    for part in parts:
        if part in LAYERS:
            return part
    return Path(test_file).stem or "other"


def failure_context(
    shard_name: str,
    exit_code: int,
    stdout: str = "",
    stderr: str = "",
    failed_tests: list[str] | None = None,
) -> dict:
    """整理一片的失败上下文。"""
    失败用例 = list(failed_tests or [])
    if not 失败用例:
        失败用例 = _parse_failed_tests(stdout)
    return {
        "分片": shard_name,
        "退出码": exit_code,
        "结论": "通过" if exit_code == 0 else "失败",
        "失败用例": 失败用例,
        "标准输出": stdout[-8000:],
        "错误输出": stderr[-8000:],
    }


def _parse_failed_tests(stdout: str) -> list[str]:
    失败用例: list[str] = []
    for line in stdout.splitlines():
        line = line.strip()
        match = FAILED_RE.match(line)
        if match:
            失败用例.append(match.group(1))
    return 失败用例


def write_artifacts(output_dir: Path, contexts: list[dict]) -> Path:
    """把失败上下文写成产物文件，返回产物路径。"""
    if not contexts:
        raise ShardError("没有分片结果，写不出产物")
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    路径 = output_dir / ARTIFACT_NAME
    路径.write_text(
        json.dumps(contexts, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    return 路径
