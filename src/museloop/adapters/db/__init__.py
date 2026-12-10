"""状态库适配层：SQLite 仓储与升级器。

按规格第 3 节的分层规矩，这里是唯一写 SQLite 的地方。库路径由调用方传入，
本层不自己算路径。
"""

from museloop.adapters.db.connection import DB_FILENAME, open_db
from museloop.adapters.db.locking import acquire_lock, release_lock
from museloop.adapters.db.migrator import (
    CURRENT_VERSION,
    MigrationError,
    current_version,
    migrate,
)

__all__ = [
    "CURRENT_VERSION",
    "DB_FILENAME",
    "MigrationError",
    "acquire_lock",
    "current_version",
    "migrate",
    "open_db",
    "release_lock",
]
