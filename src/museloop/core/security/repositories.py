"""安全模块用的仓储接口（Protocol）。

分层规矩（``docs/规格-v1.md`` 第 3 节）：``core`` 只认仓储接口，不碰实现。
SQLite 实现放在 ``sqlite_store.py``，等 T02 的 ``adapters/db`` 落定后，
那边可以照这些 Protocol 实现一份，本模块换成注入。
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class TokenRecord:
    """一条令牌记录。``token_hash`` 是散列，原文不落库。"""

    id: str
    name: str
    token_hash: str
    scopes: tuple[str, ...] = ()
    status: str = "启用"
    expires_at: int | None = None
    created_at: int = 0
    updated_at: int = 0
    last_used_at: int | None = None


@dataclass(frozen=True)
class AuditRecord:
    """一条审计记录。``detail`` 是脱敏后的 JSON 文本。"""

    id: str
    actor: str
    action: str
    resource_type: str
    resource_id: str | None = None
    detail: str | None = None
    created_at: int = 0


@dataclass(frozen=True)
class MetricSample:
    """一条指标采样。"""

    id: str
    name: str
    scope_type: str
    scope_id: str | None = None
    value: float = 0.0
    unit: str | None = None
    window: str | None = None
    recorded_at: int = 0
    写入序: int = 0


class TokenRepository(Protocol):
    """令牌存取。"""

    def insert_token(self, token: TokenRecord) -> None:
        """写入一条令牌。"""

    def get_token_by_hash(self, token_hash: str) -> TokenRecord | None:
        """按散列查令牌。"""

    def get_token_by_name(self, name: str) -> TokenRecord | None:
        """按名字查令牌。"""

    def list_tokens(self) -> list[TokenRecord]:
        """列出全部令牌。"""

    def touch_token_used(self, token_id: str, used_at: int) -> None:
        """记一次使用时间。"""

    def set_token_status(self, token_id: str, status: str, updated_at: int) -> None:
        """改令牌状态（启用 / 禁用）。"""


class AuditRepository(Protocol):
    """审计记录存取。"""

    def append_audit(self, record: AuditRecord) -> None:
        """追加一条审计记录。"""

    def query_audit(
        self,
        actor: str | None = None,
        resource_type: str | None = None,
        resource_id: str | None = None,
        limit: int = 100,
    ) -> list[AuditRecord]:
        """查审计记录，按时间倒序。"""

    def clear_audit(self) -> int:
        """清空审计记录，返回清掉的条数。"""


class MetricsRepository(Protocol):
    """指标采样存取。"""

    def record_metric(self, sample: MetricSample) -> None:
        """写入一条指标采样。"""

    def query_metrics(
        self,
        name: str | None = None,
        scope_type: str | None = None,
        scope_id: str | None = None,
        limit: int = 100,
    ) -> list[MetricSample]:
        """查指标采样，按时间倒序。"""


class SettingsRepository(Protocol):
    """设置项存取（断网开关、声明过的外发目标都放这里）。"""

    def get_setting(
        self, key: str, scope: str = "全局", scope_id: str | None = None
    ) -> str | None:
        """读一个设置项的值，没有就返回 None。"""

    def set_setting(
        self,
        key: str,
        value: str,
        value_type: str = "文本",
        scope: str = "全局",
        scope_id: str | None = None,
        source: str = "界面",
    ) -> None:
        """写一个设置项。"""


class CapabilityRepository(Protocol):
    """编程助手的能力与工具白名单存取。"""

    def set_tool_allowlist(self, agent_id: str, tools: list[str]) -> None:
        """给编程助手设工具白名单。"""

    def allowed_tools(self, agent_id: str) -> list[str]:
        """读编程助手的工具白名单。"""

    def record_capability(
        self, agent_id: str, capability: str, value: str | None = None
    ) -> None:
        """记一条能力（工具白名单里的一项也是一条能力）。"""

