"""测试夹具：真临时目录 + 真 SQLite 库，不用桩后端（ADR-0001）。"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

# 源码还没进包（pyproject.toml 归 T03 管），这里直接挂到 sys.path
SRC = Path(__file__).resolve().parents[1] / "src"
if str(SRC) not in sys.path:
    sys.path.insert(0, str(SRC))


@pytest.fixture()
def state_dir(tmp_path: Path) -> Path:
    """一个临时状态目录。"""
    return tmp_path / "状态"


@pytest.fixture()
def db_path(state_dir: Path) -> Path:
    """状态目录里的库文件路径。"""
    return state_dir / "museloop.db"


@pytest.fixture()
def conn(db_path: Path):
    """建好并升到最新结构的真库连接。"""
    from museloop.adapters.db.connection import open_db
    from museloop.adapters.db.migrator import migrate

    connection = open_db(db_path)
    migrate(connection, db_path)
    yield connection
    connection.close()
