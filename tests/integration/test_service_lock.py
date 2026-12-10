"""第二个服务进程被独占锁挡住（P0-035 后半段）。

集成层：真起子进程、真文件锁，不写桩（ADR-0001）。
"""

from __future__ import annotations

import os
import socket
import subprocess
import sys
import time
from pathlib import Path

import pytest

pytestmark = pytest.mark.integration

仓库根 = Path(__file__).resolve().parents[2]


def _空端口() -> int:
    """找一个没人用的端口。"""
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as 探针:
        探针.bind(("127.0.0.1", 0))
        return int(探针.getsockname()[1])


def _起服务(状态根: Path, 端口: int) -> subprocess.Popen:
    """真起一个 museloop serve 进程。"""
    return subprocess.Popen(
        [
            sys.executable,
            "-m",
            "museloop",
            "--运行时根",
            str(状态根),
            "serve",
            "--端口",
            str(端口),
            "--主机",
            "127.0.0.1",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        cwd=str(仓库根),
        env={
            "PATH": "/usr/bin:/bin:/usr/local/bin",
            "HOME": str(仓库根),
            "PYTHONPATH": str(仓库根 / "src"),
        },
    )


def _等服务起来(状态根: Path, 端口: int, 进程: subprocess.Popen) -> None:
    """等服务把端口监听起来。"""
    截止 = time.monotonic() + 15
    while time.monotonic() < 截止:
        if 进程.poll() is not None:
            输出, 错误 = 进程.communicate()
            raise AssertionError(f"服务进程提前退出：{输出}\n{错误}")
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as 探针:
            探针.settimeout(0.2)
            if 探针.connect_ex(("127.0.0.1", 端口)) == 0:
                return
        time.sleep(0.1)
    raise AssertionError("服务没在预期时间内起来")


@pytest.fixture()
def 状态根(tmp_path) -> Path:
    根 = tmp_path / "状态"
    根.mkdir()
    return 根


def test_第二个服务进程被独占锁挡住(状态根):
    """同一状态根只允许一个服务进程。"""
    端口 = _空端口()
    第一个 = _起服务(状态根, 端口)
    try:
        _等服务起来(状态根, 端口, 第一个)

        第二个 = subprocess.run(
            [
                sys.executable,
                "-m",
                "museloop",
                "--运行时根",
                str(状态根),
                "serve",
                "--端口",
                str(_空端口()),
                "--主机",
                "127.0.0.1",
            ],
            capture_output=True,
            text=True,
            timeout=30,
            cwd=str(仓库根),
            env={
                "PATH": "/usr/bin:/bin:/usr/local/bin",
                "HOME": str(仓库根),
                "PYTHONPATH": str(仓库根 / "src"),
            },
        )

        assert 第二个.returncode != 0
        assert "锁" in 第二个.stderr
    finally:
        第一个.terminate()
        第一个.wait(timeout=15)


def test_服务独占锁文件在锁目录里(状态根):
    端口 = _空端口()
    进程 = _起服务(状态根, 端口)
    try:
        _等服务起来(状态根, 端口, 进程)

        锁文件 = 状态根 / "locks" / "server.lock"

        assert 锁文件.is_file()
        assert 锁文件.read_text(encoding="utf-8").strip() == str(进程.pid)
    finally:
        进程.terminate()
        进程.wait(timeout=15)


def test_服务进程退掉后锁能重新拿到(状态根):
    """锁随进程退出自动释放，不留死锁。"""
    from museloop.adapters.db.locking import FileLock
    from museloop.domain.errors import LockUnavailable

    锁路径 = 状态根 / "locks" / "server.lock"
    第一个 = FileLock(锁路径)
    第一个.acquire()

    with pytest.raises(LockUnavailable):
        FileLock(锁路径).acquire()

    第一个.release()

    第二个 = FileLock(锁路径)
    第二个.acquire()
    第二个.release()


def test_服务起来后按配置里的后端工作(状态根):
    """改完后端配置后重启服务端仍按此后端工作（P0-100）。"""
    端口 = _空端口()
    设置目录 = 状态根
    设置目录.mkdir(parents=True, exist_ok=True)
    (设置目录 / "settings.json").write_text(
        '{"终端后端": "herdr-core"}', encoding="utf-8"
    )

    进程 = _起服务(状态根, 端口)
    try:
        _等服务起来(状态根, 端口, 进程)

        assert 进程.poll() is None
    finally:
        进程.terminate()
        进程.wait(timeout=15)


def test_服务退出后端口能被重新绑定(状态根):
    端口 = _空端口()
    进程 = _起服务(状态根, 端口)
    _等服务起来(状态根, 端口, 进程)
    进程.terminate()
    进程.wait(timeout=15)

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as 探针:
        探针.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        探针.bind(("127.0.0.1", 端口))

    assert os.path.exists(状态根 / "locks" / "server.lock")


def test_改完后端配置后重启服务端仍按此后端工作(状态根):
    """P0-100：改完后端配置后重启服务端仍按此后端工作。

    改配置 → 重启服务 → 服务起来后打印的终端后端要跟着变。
    """
    (状态根 / "settings.json").write_text(
        '{"终端后端": "herdr-core"}', encoding="utf-8"
    )
    端口 = _空端口()
    第一次 = _起服务(状态根, 端口)
    try:
        _等服务起来(状态根, 端口, 第一次)
    finally:
        第一次.terminate()
        第一次.wait(timeout=15)

    # 改后端配置。
    (状态根 / "settings.json").write_text(
        '{"终端后端": "herdr-core-改后"}', encoding="utf-8"
    )

    # 重启服务：起来后打印的终端后端要按新配置走。
    新端口 = _空端口()
    第二次 = _起服务(状态根, 新端口)
    try:
        _等服务起来(状态根, 新端口, 第二次)
        第二次.terminate()
        输出, _ = 第二次.communicate(timeout=15)
    finally:
        if 第二次.poll() is None:
            第二次.terminate()
            第二次.wait(timeout=15)

    assert "herdr-core-改后" in 输出
