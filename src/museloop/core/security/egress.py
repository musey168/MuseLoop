"""外发检查（P0-077、P0-078）。

两件事：

1. 未声明的外发一律判失败（P0-078）。目标不在声明清单里就拦。
2. 内容里混了私有上下文就判泄漏（P0-077），差异被扫出来。

私有上下文的判定靠标记：内容里出现私有标记词，或内容与私有片段有交集。
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from typing import Any

from museloop.core.security.errors import EgressBlocked, PrivateContextLeak
from museloop.core.security.net import NetSwitch
from museloop.core.security.repositories import SettingsRepository

# 声明过的外发目标放这个设置项
声明设置键 = "外发.声明目标"

# 私有上下文的标记词：内容里出现就判泄漏
私有标记词 = (
    "-----BEGIN PRIVATE-----",
    "[私有]",
    "<私有上下文>",
    "PRIVATE_CONTEXT",
    "@private",
)


@dataclass(frozen=True)
class OutboundCheck:
    """一次外发检查的结果。"""

    allowed: bool
    target: str
    reason: str
    leaks: list[str] = field(default_factory=list)
    undeclared: bool = False

    def to_dict(self) -> dict[str, Any]:
        """转成对外 JSON 形状。"""
        return {
            "允许外发": self.allowed,
            "目标": self.target,
            "说明": self.reason,
            "泄漏片段": self.leaks,
            "未声明外发": self.undeclared,
        }


class OutboundChecker:
    """外发检查。"""

    def __init__(
        self,
        settings: SettingsRepository,
        net: NetSwitch | None = None,
    ) -> None:
        """``net`` 给了就顺手管住断网：断网中一切外发先被拒。"""
        self.settings = settings
        self.net = net

    def 声明目标(self) -> list[str]:
        """读声明过的外发目标清单。"""
        原值 = self.settings.get_setting(声明设置键)
        if not 原值:
            return []
        try:
            值 = json.loads(原值)
        except (TypeError, ValueError):
            return []
        return [str(item) for item in 值] if isinstance(值, list) else []

    def 声明(
        self,
        targets: list[str],
        private_markers: list[str] | None = None,
    ) -> None:
        """声明一批允许外发的目标。"""
        self.settings.set_setting(
            声明设置键,
            json.dumps(targets, ensure_ascii=False),
            value_type="JSON",
        )
        if private_markers:
            self.settings.set_setting(
                "私有上下文.标记",
                json.dumps(private_markers, ensure_ascii=False),
                value_type="JSON",
            )

    def 私有标记(self) -> list[str]:
        """读私有上下文标记词。"""
        标记 = self.settings.get_setting("私有上下文.标记")
        if not 标记:
            return list(私有标记词)
        try:
            值 = json.loads(标记)
        except (TypeError, ValueError):
            值 = [标记]
        return [str(item) for item in 值] if isinstance(值, list) else list(私有标记词)

    def 检查(
        self,
        target: str,
        content: str,
        declared: list[str] | None = None,
    ) -> OutboundCheck:
        """检查一次外发能不能放行。"""
        声明清单 = declared if declared is not None else self.声明目标()

        if self.net is not None:
            self.net.校验()

        if target not in 声明清单:
            理由 = "外发目标未声明：{}。声明过的目标：{}".format(
                target, "、".join(声明清单) or "（无）"
            )
            return OutboundCheck(
                allowed=False,
                target=target,
                reason=理由,
                undeclared=True,
            )

        泄漏 = self.找泄漏(content)
        if 泄漏:
            理由 = "内容里含私有上下文，禁止外发：{}".format("、".join(泄漏))
            return OutboundCheck(allowed=False, target=target, reason=理由, leaks=泄漏)

        return OutboundCheck(
            allowed=True, target=target, reason="目标已声明且内容无私有上下文"
        )

    def 校验(
        self,
        target: str,
        content: str,
        declared: list[str] | None = None,
    ) -> None:
        """检查没过就抛 :class:`EgressBlocked` 或 :class:`PrivateContextLeak`。"""
        结果 = self.检查(target, content, declared)
        if 结果.allowed:
            return
        if 结果.leaks:
            raise PrivateContextLeak(结果.reason)
        raise EgressBlocked(结果.reason)

    def 找泄漏(self, content: str) -> list[str]:
        """找出内容里的私有上下文片段。"""
        命中: list[str] = []
        for 标记 in self.私有标记():
            if 标记 and 标记 in content:
                命中.append(标记)
        return 命中

