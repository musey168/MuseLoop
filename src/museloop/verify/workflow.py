"""Python 测试主工作流：分片跑 pytest，产物齐全（P0-091）。

每片单独跑一遍 pytest（带覆盖率），跑完把失败上下文与覆盖率写成产物。
需要真身的测试在本机跑，结果回写到功能总览页（见 ADR-0001）。
"""

from __future__ import annotations

import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

from museloop.verify.shards import (
    Shard,
    build_shards,
    failure_context,
    write_artifacts,
)


@dataclass
class ShardResult:
    """一片的跑法与结论。"""

    name: str
    tests: list[str]
    exit_code: int
    stdout: str = ""
    stderr: str = ""
    failed_tests: list[str] = field(default_factory=list)
    coverage: float | None = None


class TestWorkflow:
    """按目录分片跑 pytest。"""

    # pytest 看见 Test 开头的类会想收成测试类，这个不是测试
    __test__ = False

    def __init__(
        self,
        project_root: Path,
        output_dir: Path | None = None,
        python: str | None = None,
        coverage: bool = True,
        coverage_source: str = "src/museloop",
        分片白名单: list[str] | None = None,
    ) -> None:
        self.project_root = Path(project_root)
        self.output_dir = Path(output_dir) if output_dir else self.project_root / ".artifacts"
        self.python = python or sys.executable
        self.coverage = coverage
        self.coverage_source = coverage_source
        self.分片白名单 = list(分片白名单) if 分片白名单 else None

    def _discover(self) -> list[str]:
        测试目录 = self.project_root / "tests"
        if not 测试目录.is_dir():
            return []
        return sorted(str(p.relative_to(self.project_root)) for p in 测试目录.rglob("test_*.py"))

    def _run_shard(self, shard: Shard) -> ShardResult:
        命令 = [self.python, "-m", "pytest", *shard.tests, "-q"]
        if self.coverage and (self.project_root / self.coverage_source).exists():
            命令 += ["--cov={}".format(self.coverage_source), "--cov-report=term-missing"]
        完成 = subprocess.run(
            命令,
            cwd=self.project_root,
            capture_output=True,
            text=True,
            check=False,
        )
        上下文 = failure_context(
            shard_name=shard.name,
            exit_code=完成.returncode,
            stdout=完成.stdout,
            stderr=完成.stderr,
        )
        return ShardResult(
            name=shard.name,
            tests=list(shard.tests),
            exit_code=完成.returncode,
            stdout=完成.stdout,
            stderr=完成.stderr,
            failed_tests=上下文["失败用例"],
            coverage=self._parse_coverage(完成.stdout),
        )

    @staticmethod
    def _parse_coverage(stdout: str) -> float | None:
        """从 pytest-cov 的输出里取总覆盖率。"""
        for line in stdout.splitlines():
            if line.startswith("TOTAL"):
                字段 = line.split()
                for piece in 字段:
                    if piece.endswith("%"):
                        try:
                            return float(piece[:-1])
                        except ValueError:
                            continue
        return None

    def run(self) -> list[ShardResult]:
        """跑完全部分片，写出产物，返回每片的结果。"""
        分片表 = build_shards(self._discover())
        if self.分片白名单 is not None:
            分片表 = [片 for 片 in 分片表 if 片.name in self.分片白名单]
        if not 分片表:
            return []
        结果表 = [self._run_shard(shard) for shard in 分片表]
        write_artifacts(
            self.output_dir,
            [
                failure_context(
                    shard_name=结果.name,
                    exit_code=结果.exit_code,
                    stdout=结果.stdout,
                    stderr=结果.stderr,
                    failed_tests=结果.failed_tests,
                )
                for 结果 in 结果表
            ],
        )
        return 结果表

    @property
    def ok(self) -> bool:
        return all(结果.exit_code == 0 for 结果 in self.run())
