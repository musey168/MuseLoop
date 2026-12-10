"""领域错误：错误码 + 中文说明。

对外错误体统一 ``{"错误码": ..., "说明": ...}``（见 ``docs/规格-v1.md`` 第 4 节）。
"""

from __future__ import annotations


class MuseloopError(Exception):
    """领域错误基类。"""

    code = "内部错误"

    def __init__(self, message: str = "") -> None:
        self.message = message or self.code
        super().__init__(self.message)

    def to_dict(self) -> dict[str, str]:
        """转成对外错误体。"""
        return {"错误码": self.code, "说明": self.message}


class ConfigError(MuseloopError):
    """配置文件不合法。"""

    code = "配置不合法"


class LockUnavailable(MuseloopError):
    """锁已被别的进程占着。"""

    code = "锁被占用"


class MigrationError(MuseloopError):
    """结构升级失败，已回滚到备份。"""

    code = "升级失败"


class EventTypeError(MuseloopError):
    """事件类型命名不合法。"""

    code = "事件类型不合法"
