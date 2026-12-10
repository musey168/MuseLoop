"""跨进程文件锁（P0-044、P0-035）。

同一时刻只允许一个进程持有锁：拿不到就报 :class:`LockUnavailable`。
用 ``fcntl.flock``，锁随进程退出自动释放，进程被杀不会留死锁。
"""

from __future__ import annotations

import fcntl
import os
from contextlib import contextmanager
from pathlib import Path
from typing import Iterator

from museloop.domain.errors import LockUnavailable

LOCK_FILENAME = "museloop.lock"


class FileLock:
    """跨进程排他锁。"""

    def __init__(self, path: Path) -> None:
        self.path = Path(path)
        self._fd: int | None = None

    @property
    def held(self) -> bool:
        """锁是否已经握在手里。"""
        return self._fd is not None

    def acquire(self) -> "FileLock":
        """拿锁。拿不到就抛 :class:`LockUnavailable`。"""
        if self._fd is not None:
            return self
        self.path.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(self.path, os.O_RDWR | os.O_CREAT, 0o644)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            os.close(fd)
            raise LockUnavailable(
                "锁 {} 已被别的进程占着".format(self.path)
            ) from exc
        self._fd = fd
        os.write(fd, str(os.getpid()).encode("ascii"))
        return self

    def release(self) -> None:
        """放锁。没握着锁时什么都不做。"""
        if self._fd is None:
            return
        fcntl.flock(self._fd, fcntl.LOCK_UN)
        os.close(self._fd)
        self._fd = None

    def __enter__(self) -> "FileLock":
        return self.acquire()

    def __exit__(self, exc_type, exc, tb) -> None:
        self.release()


def acquire_lock(path: Path) -> FileLock:
    """拿一把跨进程锁。路径由调用方给。"""
    return FileLock(path).acquire()


def release_lock(lock: FileLock) -> None:
    """放掉一把跨进程锁。"""
    lock.release()


@contextmanager
def file_lock(path: Path) -> Iterator[FileLock]:
    """上下文管理器：进则拿锁，出则放锁。"""
    lock = FileLock(path)
    lock.acquire()
    try:
        yield lock
    finally:
        lock.release()
