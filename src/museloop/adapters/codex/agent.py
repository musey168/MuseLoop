"""智能体注册与宿主会话绑定（P0-026、P0-027）。

智能体 = 终端里运行的一个编程助手实例（见 `GLOSSARY.md`）。
状态落在单一 SQLite 库的 `agents` 表，状态变化先追加 `智能体.*` 事件
（ADR-0003：单一状态库，事件只追加）。库路径由调用方传入。

通用 worker 桥接（P0-027）留一个扩展点：`通用worker桥接` 返回
「不由编程助手托管、由外部调度器驱动」的宿主类型，目录可见，
但不占智能体名。
"""

from __future__ import annotations

import json
import sqlite3
from dataclasses import dataclass, field
from pathlib import Path

from museloop.adapters.codex.contract import (
    ProviderRegistry,
    宿主类型未知,
    宿主类型歧义,
)
from museloop.domain.ids import new_id
from museloop.domain.time import now_ms


class 智能体已存在(Exception):
    """同名智能体已登记。"""


class 智能体未知(Exception):
    """查不到这个智能体。"""


class 绑定冲突(Exception):
    """这个会话号已经绑到别的智能体。"""


@dataclass
class 智能体:
    """一个编程助手实例的登记记录。"""

    编号: str
    名字: str
    宿主类型: str
    会话号: str
    状态: str = "待命"
    模型: str | None = None
    终端: str | None = None
    创建时间: int = field(default_factory=now_ms)
    更新时间: int = field(default_factory=now_ms)


@dataclass(frozen=True)
class 宿主类型项:
    """宿主类型目录里的一项（P0-027）。"""

    标识: str
    名称: str
    说明: str
    可登记: bool = True


def 通用worker桥接(输入: str) -> 宿主类型项 | None:
    """通用 worker 桥接：识别「不由编程助手托管」的宿主类型（P0-027）。

    目前只认 `manual`（人工或外部调度器驱动）与 `other-agent`（自定义宿主）。
    """
    桥接 = {
        "manual": 宿主类型项(
            标识="manual",
            名称="人工驱动",
            说明="外部调度器或人工驱动宿主循环",
            可登记=False,
        ),
        "other-agent": 宿主类型项(
            标识="other-agent",
            名称="自定义智能体",
            说明="自定义宿主循环驱动门面",
            可登记=False,
        ),
    }
    return 桥接.get(输入)


def 宿主类型目录(登记簿: ProviderRegistry | None = None) -> list[宿主类型项]:
    """全部宿主类型：通用 worker 桥接 + 登记簿里的编程助手（P0-027）。

    不碰数据库，纯查询。
    """
    目录 = [
        通用worker桥接("manual"),
        通用worker桥接("other-agent"),
    ]
    if 登记簿 is not None:
        目录.extend(登记簿.宿主类型目录())
    return [项 for 项 in 目录 if 项 is not None]


def 解析宿主类型(输入: str, 登记簿: ProviderRegistry | None = None) -> str:
    """解析宿主类型；歧义输入被拒（P0-027）。

    精确命中优先；前缀命中必须唯一，否则报歧义。不碰数据库。
    """
    目录 = 宿主类型目录(登记簿)
    if 登记簿 is not None:
        面 = 登记簿.宿主类型面()
        if 输入 in 面:
            return 面[输入]
    for 项 in 目录:
        if 项.标识 == 输入:
            return 项.标识
    候选 = {项.标识 for 项 in 目录 if 项.标识.startswith(输入)}
    if len(候选) == 1:
        return 候选.pop()
    if not 候选:
        raise 宿主类型未知("未知宿主类型：{}".format(输入))
    raise 宿主类型歧义(
        "宿主类型有歧义：{}，候选：{}".format(输入, "、".join(sorted(候选)))
    )


def 开智能体目录(库路径: Path, 登记簿: ProviderRegistry | None = None) -> "智能体目录":
    """开一个状态库并升好结构，返回智能体目录。

    库路径由调用方给（T03 的 `paths.py` 定状态根，T02 的 `open_db`/`migrate`
    管连接与结构升级）。
    """
    from museloop.adapters.db.connection import open_db
    from museloop.adapters.db.migrator import migrate

    库路径 = Path(库路径)
    连接 = open_db(库路径)
    migrate(连接, 库路径)
    return 智能体目录(连接, 登记簿)


class 智能体目录:
    """智能体登记簿：名字 → 智能体，会话号 → 智能体。

    绑定后按会话号能解析到同一目标（P0-026）。
    """

    def __init__(
        self,
        连接: sqlite3.Connection,
        登记簿: ProviderRegistry | None = None,
    ) -> None:
        self.连接 = 连接
        self.登记簿 = 登记簿 or ProviderRegistry()

    # --- 写入 ---

    def 登记(
        self,
        名字: str,
        宿主类型: str,
        会话号: str,
        模型: str | None = None,
        终端: str | None = None,
        能力: dict[str, bool] | None = None,
    ) -> 智能体:
        """注册智能体并绑定宿主会话。"""
        规范宿主 = self.解析宿主类型(宿主类型)
        if self._取行("name = ?", (名字,)) is not None:
            raise 智能体已存在("智能体已存在：{}".format(名字))
        已有 = self._取行("session_id = ?", (会话号,))
        if 已有 is not None:
            raise 绑定冲突(
                "会话 {} 已绑到智能体 {}".format(会话号, 已有["name"])
            )
        时刻 = now_ms()
        条目 = 智能体(
            编号=new_id(),
            名字=名字,
            宿主类型=规范宿主,
            会话号=会话号,
            模型=模型,
            终端=终端 or 会话号,
            创建时间=时刻,
            更新时间=时刻,
        )
        self.连接.execute(
            "INSERT INTO agents (id, terminal_id, session_id, name, host_type,"
            " status, model, capability, created_at, updated_at)"
            " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                条目.编号,
                条目.终端,
                条目.会话号,
                条目.名字,
                条目.宿主类型,
                条目.状态,
                条目.模型,
                _能力文本(能力),
                条目.创建时间,
                条目.更新时间,
            ),
        )
        self._追加事件("智能体.注册", 条目)
        return 条目

    def 解绑(self, 会话号: str) -> None:
        行 = self._取行("session_id = ?", (会话号,))
        if 行 is None:
            return
        self.连接.execute("DELETE FROM agents WHERE id = ?", (行["id"],))
        self._追加事件("智能体.解绑", _还原(行))

    def _追加事件(self, 事件类型: str, 条目: 智能体) -> None:
        """状态变化先落事件（ADR-0003）。"""
        from museloop.events.store import EventStore

        EventStore(self.连接).append(
            事件类型,
            "智能体",
            条目.编号,
            payload={
                "名字": 条目.名字,
                "宿主类型": 条目.宿主类型,
                "会话号": 条目.会话号,
            },
            session_id=条目.会话号,
        )

    # --- 读取 ---

    def 列出(self) -> list[智能体]:
        行列表 = self.连接.execute("SELECT * FROM agents ORDER BY name").fetchall()
        return [_还原(行) for 行 in 行列表]

    def 取(self, 编号: str) -> 智能体:
        行 = self._取行("id = ?", (编号,))
        if 行 is None:
            raise 智能体未知("查不到智能体：{}".format(编号))
        return _还原(行)

    def 按名字取(self, 名字: str) -> 智能体:
        行 = self._取行("name = ?", (名字,))
        if 行 is None:
            raise 智能体未知("查不到智能体：{}".format(名字))
        return _还原(行)

    def 解析会话(self, 会话号: str) -> 智能体:
        """按会话号解析到绑定的智能体。"""
        行 = self._取行("session_id = ?", (会话号,))
        if 行 is None:
            raise 智能体未知("会话 {} 没绑智能体".format(会话号))
        return _还原(行)

    def _取行(self, 条件: str, 参数: tuple) -> sqlite3.Row | None:
        return self.连接.execute(
            "SELECT * FROM agents WHERE " + 条件, 参数
        ).fetchone()

    # --- 宿主类型（P0-027）---

    def 宿主类型目录(self) -> list[宿主类型项]:
        """列出全部宿主类型（P0-027）。"""
        return 宿主类型目录(self.登记簿)

    def 解析宿主类型(self, 输入: str) -> str:
        """解析宿主类型；歧义输入被拒（P0-027）。

        精确命中优先；前缀命中必须唯一，否则报歧义。
        """
        return 解析宿主类型(输入, self.登记簿)


def _还原(行: sqlite3.Row) -> 智能体:
    return 智能体(
        编号=行["id"],
        名字=行["name"],
        宿主类型=行["host_type"],
        会话号=行["session_id"],
        状态=行["status"],
        模型=行["model"],
        终端=行["terminal_id"],
        创建时间=行["created_at"],
        更新时间=行["updated_at"],
    )


def _能力文本(能力: dict[str, bool] | None) -> str | None:
    if not 能力:
        return None
    return json.dumps(能力, ensure_ascii=False, sort_keys=True)
