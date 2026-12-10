"""安全上下文门面：把真库存储与各个安全用例拼成一个对象。

API 层（``api/deps.py``）与领域用例都从这里拿东西，不直接碰 SQLite。
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any

from museloop.core.security.audit import AuditLog
from museloop.core.security.auth import IssuedToken, TokenAuthenticator, TokenIdentity
from museloop.core.security.errors import PermissionDenied
from museloop.core.security.egress import OutboundCheck, OutboundChecker
from museloop.domain.time import now_ms
from museloop.core.security.net import NetSwitch
from museloop.core.security.registry import PublicPushDecision, RegistryPolicy
from museloop.core.security.sqlite_store import SqliteSecurityStore
from museloop.core.security.tool_gate import ToolGate
from museloop.core.security.trace import TraceContext, Tracer


@dataclass
class SecurityContext:
    """安全相关能力打包，供 API 依赖与领域用例注入。"""

    store: SqliteSecurityStore
    鉴权: TokenAuthenticator
    审计: AuditLog
    工具闸: ToolGate
    注册表策略: RegistryPolicy
    外发检查: OutboundChecker
    断网: NetSwitch
    追踪: Tracer

    @classmethod
    def from_connection(cls, conn) -> "SecurityContext":
        """按真库连接组装一套安全上下文。"""
        store = SqliteSecurityStore(conn)
        return cls.from_store(store)

    @classmethod
    def from_db_path(cls, db_path) -> "SecurityContext":
        """按库文件路径组装一套安全上下文。

        FastAPI 的同步依赖跑在线程池里，SQLite 连接不能跨线程用，
        所以 API 那边按路径开连接。
        """
        return cls.from_store(SqliteSecurityStore(db_path))

    @classmethod
    def from_store(cls, store: SqliteSecurityStore) -> "SecurityContext":
        """按存储组装一套安全上下文。"""
        审计 = AuditLog(store)
        断网 = NetSwitch(store)
        return cls(
            store=store,
            鉴权=TokenAuthenticator(store),
            审计=审计,
            工具闸=ToolGate(store, 审计),
            注册表策略=RegistryPolicy(),
            外发检查=OutboundChecker(store, 断网),
            断网=断网,
            追踪=Tracer(store),
        )

    # --- 便捷入口 ---

    def 签发令牌(
        self,
        name: str,
        capabilities: list[str],
        expires_at: int | None = None,
    ) -> IssuedToken:
        """签发一个本地令牌。"""
        return self.鉴权.签发(name, capabilities, expires_at)

    def 认证(self, raw: str) -> TokenIdentity:
        """认证令牌原文。"""
        return self.鉴权.认证(raw)

    def 校验能力(self, identity: TokenIdentity, capability: str) -> None:
        """校验令牌能力。"""
        self.鉴权.校验能力(identity, capability)

    def 查令牌(self, name: str):
        """按名字查令牌记录。"""
        return self.store.get_token_by_name(name)

    @property
    def 令牌(self):
        """令牌仓储（按名查、按号查都在这里）。"""
        return self.store

    @property
    def 连接(self):
        """底层真库连接，测试查库时用。"""
        return self.store.conn

    def 令牌列表(self) -> list[Any]:
        """列出全部令牌。"""
        return self.store.list_tokens()

    def 作废令牌(self, name: str) -> None:
        """按名字禁用一个令牌。"""
        记录 = self.store.get_token_by_name(name)
        if 记录 is None:
            raise PermissionDenied("令牌不存在：{}".format(name))
        self.store.set_token_status(记录.id, "禁用", now_ms())

    def 登记白名单(self, agent_id: str, tools: list[str]) -> None:
        """给编程助手设工具白名单。"""
        self.store.set_tool_allowlist(agent_id, tools)

    def 开始追踪(self, name: str, scope_type: str = "全局", scope_id: str | None = None):
        """开一段追踪。"""
        return self.追踪.开始(name, scope_type, scope_id)

    def 写审计(
        self,
        actor: str,
        action: str,
        resource_type: str,
        resource_id: str | None = None,
        detail: dict[str, Any] | None = None,
    ) -> None:
        """写一条审计记录（细节先脱敏）。"""
        self.审计.记录(actor, action, resource_type, resource_id, detail)

    def 查审计(self, **筛选) -> list[Any]:
        """查审计记录。"""
        return self.审计.查(**筛选)

    def 清审计(self) -> int:
        """清审计记录。"""
        return self.审计.清()

    def 查指标(self, **筛选) -> list[Any]:
        """查指标采样。"""
        return self.store.query_metrics(**筛选)

    def 判公开推送(self, entries: list[dict[str, Any]]) -> PublicPushDecision:
        """判定注册表里哪些内容允许公开推送。"""
        return self.注册表策略.判定(entries)

    def 查外发(self, target: str, content: str, declared: list[str] | None = None) -> OutboundCheck:
        """做一次外发检查。"""
        return self.外发检查.检查(target, content, declared)

    def 声明外发目标(
        self, targets: list[str], private_markers: list[str] | None = None
    ) -> None:
        """声明允许外发的目标与私有上下文标记。"""
        self.外发检查.声明(targets, private_markers)

    def 断网状态(self) -> bool:
        """断网开关当前是否打开。"""
        return self.断网.已开启()

    def 设断网(self, 开启: bool) -> None:
        """切换断网开关。"""
        self.断网.设置(开启)

    def 追查链路(self, trace_id: str) -> list[Any]:
        """按追踪号查完整调用链。"""
        return self.追踪.查链路(trace_id)

    def 序列化审计(self, records: list[Any]) -> list[dict[str, Any]]:
        """审计记录转成对外 JSON 形状。"""
        return [
            {
                "操作者": r.actor,
                "动作": r.action,
                "资源类型": r.resource_type,
                "资源号": r.resource_id,
                "细节": json.loads(r.detail) if r.detail else None,
                "发生时间": r.created_at,
            }
            for r in records
        ]

    def 序列化指标(self, samples: list[Any]) -> list[dict[str, Any]]:
        """指标采样转成对外 JSON 形状。"""
        return [
            {
                "指标名": s.name,
                "作用域类型": s.scope_type,
                "作用域号": s.scope_id,
                "数值": s.value,
                "单位": s.unit,
                "窗口": s.window,
                "记录时间": s.recorded_at,
            }
            for s in samples
        ]


__all__ = ["SecurityContext", "TraceContext", "PublicPushDecision", "OutboundCheck"]

