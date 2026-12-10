"""编程助手在终端里的宿主会话（P0-021、P0-027）。

museloop 把 Codex 跑在独立终端里（终端后端归 T05 的 herdr-core）。
本模块只依赖终端后端的能力接口，不 import 后端的具体实现：

    终端后端要能提供这四样（形状照 `museloop.adapters.herdr.contract.终端后端`）：
    - 起终端(命令, *, 名称, 目录, 标签, 保留) -> 带句柄与状态的终端事实
    - 写输入(句柄, 文本, *, 强制) -> None
    - 读输出(句柄, *, 行数) -> str
    - 取状态(句柄) -> 带句柄与状态的终端事实

T05 的 `HerdrClient` 结构上满足这个接口，装配时直接传进来即可。
"""

from __future__ import annotations

import re
import time
from dataclasses import dataclass
from typing import Any, Protocol, runtime_checkable

from museloop.adapters.codex.codex import CodexProvider, 激活包


@runtime_checkable
class 宿主终端(Protocol):
    """museloop 用到的终端后端能力。"""

    名字: str

    def 起终端(
        self,
        命令: str,
        *,
        名称: str,
        目录: str | None = None,
        标签: dict[str, str] | None = None,
        保留: bool = False,
    ) -> Any: ...

    def 写输入(self, 句柄: str, 文本: str, *, 强制: bool = False) -> None: ...

    def 读输出(self, 句柄: str, *, 行数: int = 0) -> str: ...

    def 取状态(self, 句柄: str) -> Any: ...


class 宿主会话失败(Exception):
    """宿主会话起不来、发不出消息或收不到结果。"""


@dataclass(frozen=True)
class 宿主会话:
    """一个跑在终端里的 Codex 会话。"""

    句柄: str
    名称: str
    工作目录: str
    会话号: str | None = None
    激活包: 激活包 | None = None


def _取句柄(终端事实: Any) -> str:
    """从终端事实里取句柄。

    结构上兼容两种形状：带 `句柄` 属性的对象，或带 `address` 键的字典。
    """
    句柄 = getattr(终端事实, "句柄", None)
    if isinstance(句柄, str) and 句柄:
        return 句柄
    if isinstance(终端事实, dict):
        地址 = 终端事实.get("address")
        if isinstance(地址, str) and 地址:
            return 地址
    句柄 = getattr(终端事实, "address", None)
    if isinstance(句柄, str) and 句柄:
        return 句柄
    raise 宿主会话失败(f"终端事实里取不到句柄：{终端事实!r}")


class Codex终端宿主:
    """把 Codex 挂到终端后端上：起会话、发消息、读输出、收回结果。

    命令行保持可见：起的是交互式 codex（`--no-alt-screen`），人接管得了。
    最终答复从 Codex 自己的 rollout 文件里取（`task_complete.last_agent_message`），
    这是交互式会话唯一可靠的答复落点。
    """

    def __init__(self, 后端: 宿主终端, 提供者: CodexProvider | None = None) -> None:
        self.后端 = 后端
        self.提供者 = 提供者 or CodexProvider()

    def 起会话(
        self,
        工作目录: str,
        名称: str,
        标签: dict[str, str] | None = None,
        等待秒: int = 120,
    ) -> 宿主会话:
        """起一个终端跑 Codex，等输入框出现再返回。"""
        包 = self.提供者.生成激活包(工作目录)
        命令 = " ".join(包.命令)
        事实 = self.后端.起终端(命令, 名称=名称, 目录=工作目录, 标签=标签)
        句柄 = _取句柄(事实)
        输出 = self._等到输入框(句柄, 等待秒)
        会话号 = self.提供者.抽会话号(输出.encode("utf-8", "replace"))
        return 宿主会话(
            句柄=句柄,
            名称=名称,
            工作目录=工作目录,
            会话号=会话号,
            激活包=包,
        )

    def _等到输入框(self, 句柄: str, 等待秒: int) -> str:
        截止 = time.time() + 等待秒
        输出 = ""
        while time.time() < 截止:
            输出 = self.后端.读输出(句柄)
            if self.提供者.识别输入框(输出.encode("utf-8", "replace")):
                return 输出
            time.sleep(1)
        raise 宿主会话失败(f"等不到 Codex 的输入框（{等待秒} 秒）：{句柄}")

    def 发消息(self, 句柄: str, 消息: str) -> None:
        """给终端里的 Codex 发一条消息。"""
        self.后端.写输入(句柄, 消息)

    def 读输出(self, 句柄: str, 行数: int = 0) -> str:
        """读终端屏幕与历史。"""
        return self.后端.读输出(句柄, 行数=行数)

    def 收回结果(
        self,
        会话号: str,
        游标: int = 0,
        等待秒: int = 300,
    ) -> tuple[str | None, int]:
        """收回结果：读会话的 rollout，拿最终答复与新游标。

        游标是「已经读到第几行」，续读只拿之后的行。
        """
        截止 = time.time() + 等待秒
        while True:
            事件, 新游标, 答复 = self.提供者.读会话(会话号, 游标)
            if 答复 is not None:
                return 答复, 新游标
            if time.time() >= 截止:
                raise 宿主会话失败(f"等不到会话 {会话号} 的结果（{等待秒} 秒）")
            time.sleep(2)
