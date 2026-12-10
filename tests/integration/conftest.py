"""集成层测试的公共设置。

集成层连真身：真 SQLite 临时库、真 herdr-core、真 codex，不写桩后端（ADR-0001）。

``features`` 与 ``verification_runs`` 两张表的建表语句归 T02（``src/museloop/adapters/db/``），
本票不自己写 CREATE TABLE。T02 还没并进来时，从同机并行 worktree 里找它的 ``src`` 挂上；
T02 合进主干后这一步自然失效，走正常 import。
"""

import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "src"))


def _attach_parallel_worktree_src():
    """T02 的 ``adapters.db.schema`` 不可导入时，找同机并行 worktree 补上。"""
    try:
        import museloop.adapters.db.schema  # noqa: F401

        return
    except ModuleNotFoundError:
        pass

    for candidate in sorted(REPO_ROOT.parent.glob("museloop-t*/src")):
        if (candidate / "museloop" / "adapters" / "db" / "schema.py").is_file():
            sys.path.append(str(candidate))
            return


_attach_parallel_worktree_src()


@pytest.fixture()
def 安全上下文(conn):
    """安全上下文：真 SQLite 临时库上的令牌、审计、指标、设置、工具白名单。"""
    from museloop.core.security.context import SecurityContext

    return SecurityContext.from_connection(conn)
