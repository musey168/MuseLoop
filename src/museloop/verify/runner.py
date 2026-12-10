"""验收命令约定：一条功能一句命令，退出码就是结论（P0-096）。

命令内部可组合任意断言（跑测试、查库、起真终端），对外只有一条，
退出码 0 是通过、非 0 是失败，失败时把原因带出来。
"""

from __future__ import annotations

import shlex
import subprocess
import sys
import time
from dataclasses import dataclass

# 单条输出的摘要上限，防止把整屏日志塞进库里
摘要长度 = 4000

# 登记项里的解释器占位符
PYTHON_PLACEHOLDER = "{python}"

# 带管道、重定向、命令连接这类 shell 语法的命令要交给 shell 跑，
# 否则 shell 符号会被当成普通参数传给程序。
SHELL_CHARS = ("|", ">", "<", "&", ";", "$(", "`")

@dataclass(frozen=True)
class RunResult:
    """一条验收命令的跑法与结论。"""

    command: str
    exit_code: int
    status: str
    output: str
    reason: str
    duration_ms: int

    @property
    def passed(self) -> bool:
        return self.exit_code == 0


def parse_command(command: str) -> tuple[str, list[str]]:
    """把一行命令拆成程序与参数。命令不能为空。

    ``{python}`` 会被换成当前解释器，登记项里不用写死路径。
    """
    if not command or not command.strip():
        raise ValueError("验收命令不能为空")
    词 = shlex.split(command.replace(PYTHON_PLACEHOLDER, sys.executable))
    if not 词:
        raise ValueError("验收命令不能为空")
    return 词[0], 词[1:]


def needs_shell(command: str) -> bool:
    """命令带 shell 语法就要交给 shell 跑。"""
    return any(符号 in command for 符号 in SHELL_CHARS)


def _clip(text: str) -> str:
    text = text.strip()
    if len(text) <= 摘要长度:
        return text
    return text[:摘要长度] + "\n…（输出过长，已截断）"


class CommandRunner:
    """跑验收命令。真跑真命令，不写替代实现。"""

    def run(self, command: str, cwd: str | None = None, timeout: int | None = None) -> RunResult:
        try:
            if needs_shell(command):
                程序, 参数 = "/bin/sh", ["-c", command.replace(PYTHON_PLACEHOLDER, sys.executable)]
            else:
                程序, 参数 = parse_command(command)
        except ValueError as err:
            return RunResult(
                command=command,
                exit_code=2,
                status="失败",
                output="",
                reason=str(err),
                duration_ms=0,
            )

        开始 = time.monotonic()
        try:
            完成 = subprocess.run(
                [程序, *参数],
                cwd=cwd,
                capture_output=True,
                text=True,
                timeout=timeout,
                check=False,
            )
        except FileNotFoundError:
            耗时 = int((time.monotonic() - 开始) * 1000)
            return RunResult(
                command=command,
                exit_code=127,
                status="失败",
                output="",
                reason="找不到命令：{}".format(程序),
                duration_ms=耗时,
            )
        except subprocess.TimeoutExpired:
            耗时 = int((time.monotonic() - 开始) * 1000)
            return RunResult(
                command=command,
                exit_code=124,
                status="失败",
                output="",
                reason="命令超时：超过 {} 秒".format(timeout),
                duration_ms=耗时,
            )

        耗时 = int((time.monotonic() - 开始) * 1000)
        输出 = _clip(完成.stdout or "") + ("\n" + _clip(完成.stderr or "") if 完成.stderr else "")
        通过 = 完成.returncode == 0
        return RunResult(
            command=command,
            exit_code=完成.returncode,
            status="通过" if 通过 else "失败",
            output=_clip(输出),
            reason="" if 通过 else _clip(完成.stderr or 完成.stdout or "命令返回 {}".format(完成.returncode)),
            duration_ms=耗时,
        )
