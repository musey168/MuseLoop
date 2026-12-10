"""跨进程文件锁与服务独占锁（P0-035）。

服务独占锁用 `fcntl.flock`，同一状态根只允许一个服务进程；
第二个进程启动时被挡住。
"""

from __future__ import annotations

import fcntl
import os
from pathlib import Path
from types import TracebackType


class 锁已被占用(Exception):
    """锁已被别的进程占着。"""


class 文件锁:
    """一个跨进程独占锁。"""

    def __init__(self, 文件: Path) -> None:
        self.文件 = 文件
        self._句柄 = None

    def 获取(self) -> "文件锁":
        """拿锁。已被别人占着就报错。"""
        self.文件.parent.mkdir(parents=True, exist_ok=True)
        句柄 = open(self.文件, "a+")
        try:
            fcntl.flock(句柄.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as 错:
            句柄.close()
            raise 锁已被占用(f"锁被别的进程占着：{self.文件}") from 错
        句柄.seek(0)
        句柄.truncate()
        句柄.write(f"{os.getpid()}\n")
        句柄.flush()
        self._句柄 = 句柄
        return self
    def 释放(self) -> None:
        """放锁。"""
        if self._句柄 is None:
            return
        try:
            fcntl.flock(self._句柄.fileno(), fcntl.LOCK_UN)
        finally:
            self._句柄.close()
            self._句柄 = None

    def __enter__(self) -> "文件锁":
        return self.获取()

    def __exit__(
        self,
        异常类型: type[BaseException] | None,
        异常值: BaseException | None,
        回溯: TracebackType | None,
    ) -> None:
        self.释放()


class 服务独占锁(文件锁):
    """服务进程的独占锁。"""
