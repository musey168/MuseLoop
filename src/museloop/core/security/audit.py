"""审计日志：谁做了什么（P1-036）。

写入前脱敏，明文密钥不进库。可查、可清。
"""

from __future__ import annotations

import json
from typing import Any

from museloop.domain.ids import new_id
from museloop.domain.time import now_ms
from museloop.core.security.redaction import 脱敏
from museloop.core.security.repositories import AuditRecord, AuditRepository


class AuditLog:
    """审计记录的写与查。"""

    def __init__(self, repository: AuditRepository) -> None:
        self.repository = repository

    def 记录(
        self,
        actor: str,
        action: str,
        resource_type: str,
        resource_id: str | None = None,
        detail: dict[str, Any] | None = None,
    ) -> AuditRecord:
        """写一条审计记录，细节先脱敏。"""
        干净细节 = None
        if detail is not None:
            干净细节 = json.dumps(脱敏(detail), ensure_ascii=False, sort_keys=True)
        record = AuditRecord(
            id=new_id(),
            actor=actor,
            action=action,
            resource_type=resource_type,
            resource_id=resource_id,
            detail=干净细节,
            created_at=now_ms(),
        )
        self.repository.append_audit(record)
        return record

    def 查(
        self,
        actor: str | None = None,
        resource_type: str | None = None,
        resource_id: str | None = None,
        limit: int = 100,
    ) -> list[AuditRecord]:
        """查审计记录，按时间倒序。"""
        return self.repository.query_audit(
            actor=actor,
            resource_type=resource_type,
            resource_id=resource_id,
            limit=limit,
        )

    def 清(self) -> int:
        """清空审计记录，返回清掉的条数。"""
        return self.repository.clear_audit()

