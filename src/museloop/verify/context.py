"""验收层的公共装配：把登记目录、库连接、服务组装起来。

库路径由调用方传入（``paths.py`` 归 T03 管），本层不自己算路径。
"""

from __future__ import annotations

import sqlite3
from pathlib import Path

from museloop.verify.registry import FeatureEntry, load_registry
from museloop.verify.runner import CommandRunner
from museloop.verify.service import VerifyService
from museloop.verify.store import FeatureStore

# 默认登记目录：仓库根的 features/
DEFAULT_REGISTRY_DIR = Path("features")


def load_entries(registry_dir: Path) -> list[FeatureEntry]:
    """读登记目录。"""
    return load_registry(Path(registry_dir))


def open_store(conn: sqlite3.Connection | None) -> FeatureStore | None:
    """有连接就给仓储层，没有就返回 None（只读不落库）。"""
    return FeatureStore(conn) if conn is not None else None


def spec_domains(spec_path: Path) -> dict[str, str]:
    """从规格表取每个功能的所属域（登记项 YAML 里没有这个字段）。"""
    from museloop.verify.spec import load_spec

    try:
        规格表 = load_spec(spec_path)
    except Exception:
        return {}
    return {code: entry.domain for code, entry in 规格表.items()}


def build_service(
    registry_dir: Path,
    conn: sqlite3.Connection | None = None,
    runner=None,
    spec_path: Path | None = None,
) -> VerifyService:
    """组装验收服务。

    有库时先把登记目录同步进 ``features`` 表，跑完的状态才落得住。
    """
    登记项 = load_entries(registry_dir)
    store = open_store(conn)
    if store is not None:
        store.sync_registry(
            登记项,
            domains=spec_domains(spec_path or Path("docs/功能规格-P0.md")),
        )
    return VerifyService(
        registry=登记项,
        runner=runner or CommandRunner(),
        store=store,
    )
