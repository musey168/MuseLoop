"""编程助手的工具白名单（P0-075）。

白名单外的工具调用被拒，越权发起者被绑住：拒绝记录里带着发起者，
审计与追踪都能追到人。
"""

from __future__ import annotations

from dataclasses import dataclass

from museloop.core.security.audit import AuditLog
from museloop.core.security.errors import ToolNotAllowed
from museloop.core.security.repositories import CapabilityRepository


@dataclass(frozen=True)
class ToolDecision:
    """一次工具调用的判定结果。"""

    allowed: bool
    tool: str
    agent_id: str
    reason: str = ""


class ToolGate:
    """工具白名单闸门。"""

    def __init__(
        self,
        repository: CapabilityRepository,
        audit: AuditLog | None = None,
    ) -> None:
        """``audit`` 给了就把越权发起者记进审计，事后查得到人。"""
        self.repository = repository
        self.audit = audit

    def 允许的工具(self, agent_id: str) -> list[str]:
        """读一个编程助手的工具白名单。"""
        return self.repository.allowed_tools(agent_id)

    def 判定(self, agent_id: str, tool: str, agent_name: str = "") -> ToolDecision:
        """判定一次工具调用能不能放行。"""
        白名单 = self.允许的工具(agent_id)
        if tool in 白名单:
            return ToolDecision(allowed=True, tool=tool, agent_id=agent_id)

        发起者 = agent_name or agent_id
        理由 = "编程助手「{}」没有「{}」这项工具，白名单：{}".format(
            发起者, tool, "、".join(白名单) or "（空）"
        )
        if self.audit is not None:
            self.audit.记录(
                actor=发起者,
                action="工具.调用",
                resource_type="工具",
                resource_id=tool,
                detail={"助手": agent_id, "结果": "拒绝", "白名单": 白名单},
            )
        return ToolDecision(allowed=False, tool=tool, agent_id=agent_id, reason=理由)

    def 校验(self, agent_id: str, tool: str, agent_name: str = "") -> None:
        """工具不在白名单里就抛 :class:`ToolNotAllowed`。"""
        判定 = self.判定(agent_id, tool, agent_name)
        if not 判定.allowed:
            raise ToolNotAllowed(判定.reason)

