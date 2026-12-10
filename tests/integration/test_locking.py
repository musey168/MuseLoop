"""P0-044：跨进程文件锁。并发写只有一个成功。

用真进程测：进程内拿两次锁不算数，跨进程才是真并发。
"""

from __future__ import annotations

import os
import subprocess
import sys
import textwrap
from pathlib import Path

import pytest

from museloop.adapters.db.locking import FileLock, acquire_lock
from museloop.domain.errors import LockUnavailable


def test_拿得到锁(state_dir: Path) -> None:
    lock = acquire_lock(state_dir / "museloop.lock")
    assert lock.held
    lock.release()


def test_同一进程第二次拿不到锁(state_dir: Path) -> None:
    lock = acquire_lock(state_dir / "museloop.lock")
    try:
        with pytest.raises(LockUnavailable):
            acquire_lock(state_dir / "museloop.lock")
    finally:
        lock.release()


def test_放锁之后能再拿到(state_dir: Path) -> None:
    lock = acquire_lock(state_dir / "museloop.lock")
    lock.release()
    second = acquire_lock(state_dir / "museloop.lock")
    assert second.held
    second.release()


def _另一个进程试拿锁(lock_path: Path) -> subprocess.CompletedProcess:
    """在另一个进程里试拿同一把锁。"""
    script = textwrap.dedent(
        """
        import sys
        sys.path.insert(0, {src!r})
        from museloop.adapters.db.locking import acquire_lock
        from museloop.domain.errors import LockUnavailable
        try:
            acquire_lock({lock!r})
        except LockUnavailable:
            print("被挡住")
            sys.exit(1)
        print("拿到了")
        sys.exit(0)
        """
    ).format(src=str(Path(__file__).resolve().parents[2] / "src"), lock=str(lock_path))
    return subprocess.run(
        [sys.executable, "-c", script],
        capture_output=True,
        text=True,
        timeout=30,
    )


def test_另一个进程拿不到锁(state_dir: Path) -> None:
    lock_path = state_dir / "museloop.lock"
    lock = acquire_lock(lock_path)
    try:
        result = _另一个进程试拿锁(lock_path)
        assert result.returncode == 1, result.stdout + result.stderr
        assert "被挡住" in result.stdout
    finally:
        lock.release()


def test_放锁之后另一个进程能拿到(state_dir: Path) -> None:
    lock_path = state_dir / "museloop.lock"
    lock = acquire_lock(lock_path)
    lock.release()
    result = _另一个进程试拿锁(lock_path)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "拿到了" in result.stdout


def test_并发写只有一个成功(state_dir: Path) -> None:
    """两个进程同时抢锁，只能有一个拿到。"""
    lock_path = state_dir / "museloop.lock"
    script = textwrap.dedent(
        """
        import sys, time
        sys.path.insert(0, {src!r})
        from museloop.adapters.db.locking import acquire_lock
        from museloop.domain.errors import LockUnavailable
        try:
            acquire_lock({lock!r})
        except LockUnavailable:
            print("输")
        else:
            print("赢")
            time.sleep(0.5)
        """
    ).format(src=str(Path(__file__).resolve().parents[2] / "src"), lock=str(lock_path))

    first = subprocess.Popen([sys.executable, "-c", script], stdout=subprocess.PIPE, text=True)
    second = subprocess.Popen([sys.executable, "-c", script], stdout=subprocess.PIPE, text=True)
    outputs = [p.communicate(timeout=30)[0].strip() for p in (first, second)]

    assert sorted(outputs) == ["赢", "输"], outputs


def test_锁文件里有进程号(state_dir: Path) -> None:
    lock_path = state_dir / "museloop.lock"
    lock = acquire_lock(lock_path)
    try:
        content = lock_path.read_text(encoding="utf-8")
        assert content.strip() == str(os.getpid())
    finally:
        lock.release()


def test_上下文管理器退出自动放锁(state_dir: Path) -> None:
    lock_path = state_dir / "museloop.lock"
    with FileLock(lock_path):
        pass
    result = _另一个进程试拿锁(lock_path)
    assert result.returncode == 0
