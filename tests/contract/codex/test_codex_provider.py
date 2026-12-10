"""P0-021：接入 Codex CLI 作为可编排的编程助手。

真身验证：真的起 codex、真的发消息、真的读输出。
"""

from __future__ import annotations

import os
import pty
import select
import signal
import struct
import fcntl
import termios
import time

import pytest

from museloop.adapters.codex.codex import Codex失败

pytestmark = pytest.mark.contract


def test_P0_021_能起codex会话发消息并收回结果(codex, 临时目录):
    """起一个 codex 会话、发一条消息、收回结果。"""
    结果 = codex.执行(
        "只回答两个字：收到",
        工作目录=str(临时目录),
        超时秒=300,
    )
    assert 结果.退出码 == 0, 结果.失败原因
    assert 结果.最终答复 is not None
    assert "收到" in 结果.最终答复
    assert 结果.会话号, "事件流里没有 thread.started，拿不到会话号"


def test_P0_021_认得出codex新版输入框(codex):
    """真起交互式 codex，用 pty 抓字节流，认输入框。"""
    pid, fd = pty.fork()
    if pid == 0:
        os.environ["TERM"] = "xterm-256color"
        os.execvp("codex", ["codex", "--no-daemon", "--no-alt-screen"])
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 120, 0, 0))
    字节流 = b""
    截止 = time.time() + 90
    try:
        while time.time() < 截止:
            可读, _, _ = select.select([fd], [], [], 1.0)
            if not 可读:
                continue
            try:
                数据 = os.read(fd, 65536)
            except OSError:
                break
            if not 数据:
                break
            字节流 += 数据
            if codex.识别输入框(字节流):
                break
    finally:
        # 先杀再收：waitpid 阻塞等一个已被杀掉的子进程会挂住。
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
        for _ in range(50):
            try:
                已收, _ = os.waitpid(pid, os.WNOHANG)
            except ChildProcessError:
                break
            if 已收:
                break
            time.sleep(0.1)
        try:
            os.close(fd)
        except OSError:
            pass

    assert 字节流, "没抓到任何字节流"
    assert codex.识别输入框(字节流), "没认出 Codex 的输入框"


def test_P0_021_生成激活包且命令行保持可见(codex, 临时目录):
    """激活包里的命令不切后台，命令行留在终端里可见。"""
    包 = codex.生成激活包(str(临时目录))
    assert 包.可见 is True
    命令 = " ".join(包.命令)
    assert "--no-alt-screen" in 命令, "要显式走内联模式，命令行才留得住"
    assert "headless" not in 命令
    assert "--no-daemon" in 命令, "herdr-core 要求 codex 带 --no-daemon"
    assert 包.工作目录 == str(临时目录)


def test_P0_021_激活包命令真能跑起来(codex, 临时目录):
    """激活包给的命令是真能用的。"""
    import subprocess

    包 = codex.生成激活包(str(临时目录))
    完 = subprocess.run(
        [*包.命令, "--version"],
        capture_output=True,
        text=True,
        timeout=90,
        stdin=subprocess.DEVNULL,
    )
    assert 完.returncode == 0, 完.stderr
    assert "codex" in 完.stdout.lower()


def test_P0_021_失败时不当结论(codex):
    """跑挂了不许当成功。"""
    with pytest.raises(Codex失败):
        codex.执行(
            "只回答 ok",
            工作目录="/nonexistent-dir-xyz-t06",
            超时秒=120,
        )


def test_P0_021_能续跑同一个会话(codex, 临时目录):
    """`codex exec resume` 能接着上一轮跑。"""
    第一轮 = codex.执行(
        "记住一个数字：4242。只回复「记住了」三个字，不要多说。",
        工作目录=str(临时目录),
        超时秒=300,
    )
    assert 第一轮.退出码 == 0, 第一轮.失败原因
    assert 第一轮.会话号

    第二轮 = codex.执行(
        "我刚才让你记的数字是多少？只回复数字本身。",
        工作目录=str(临时目录),
        会话号=第一轮.会话号,
        超时秒=300,
    )
    assert 第二轮.退出码 == 0, 第二轮.失败原因
    assert "4242" in (第二轮.最终答复 or "")
