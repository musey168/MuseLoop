"""注册表里哪些内容允许公开推送（P0-076）。

注册表条目分公有与私有：只含本地的条目一律禁止公开推送。
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

# 注册表条目里标记公有的字段
公有字段 = "公开"
私有字段 = "私有"


@dataclass(frozen=True)
class PublicPushDecision:
    """公开推送判定结果。"""

    allowed: bool
    reason: str
    public_entries: list[dict[str, Any]] = field(default_factory=list)
    private_entries: list[dict[str, Any]] = field(default_factory=list)

    def to_dict(self) -> dict[str, Any]:
        """转成对外 JSON 形状。"""
        return {
            "允许公开推送": self.allowed,
            "说明": self.reason,
            "可公开条目": self.public_entries,
            "私有条目": self.private_entries,
        }


class RegistryPolicy:
    """注册表公开推送策略。"""

    def 判定(self, entries: list[dict[str, Any]]) -> PublicPushDecision:
        """判定一批注册表条目能不能公开推送。"""
        公有: list[dict[str, Any]] = []
        私有: list[dict[str, Any]] = []

        for 条目 in entries:
            if _是私有(条目):
                私有.append(条目)
            else:
                公有.append(条目)

        if 私有:
            理由 = "注册表含 {} 条私有内容，禁止公开推送".format(len(私有))
            return PublicPushDecision(
                allowed=False, reason=理由, public_entries=公有, private_entries=私有
            )

        return PublicPushDecision(
            allowed=True,
            reason="注册表只含可公开内容，允许推送",
            public_entries=公有,
            private_entries=私有,
        )


def _是私有(entry: dict[str, Any]) -> bool:
    """判断一个注册表条目是不是私有。"""
    if entry.get(私有字段) is True:
        return True
    if entry.get(公有字段) is False:
        return True
    范围 = entry.get("范围")
    if isinstance(范围, str) and 范围 == "本地":
        return True
    return False

