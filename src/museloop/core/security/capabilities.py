"""能力名与能力范围匹配。

能力名统一「域.动作」形式，全中文。令牌的能力范围是能力名清单，匹配规则：

- 精确匹配：``会话.读``
- 域通配：``会话.*`` 覆盖该域下的动作
- 全量：``*`` 覆盖一切
"""

from __future__ import annotations

from typing import Iterable

SCOPE_ALL = "*"


class Capability:
    """能力名常量。路由按能力挂依赖，越权在这里判。"""

    SESSION_READ = "会话.读"
    SESSION_WRITE = "会话.写"
    TERMINAL_READ = "终端.读"
    TERMINAL_WRITE = "终端.写"
    TASK_READ = "任务.读"
    TASK_WRITE = "任务.写"
    DELEGATE = "派工.执行"
    FLOW_READ = "流程.读"
    FLOW_WRITE = "流程.写"
    APPROVE = "审批.放行"
    EVENT_READ = "事件.读"
    EVIDENCE_READ = "证据.读"
    SKILL_READ = "技能.读"
    SKILL_WRITE = "技能.写"
    PLUGIN_WRITE = "插件.写"
    VERIFY_READ = "验收.读"
    VERIFY_WRITE = "验收.写"
    CONFIG_WRITE = "配置.写"
    TOKEN_MANAGE = "令牌.管理"
    AUDIT_READ = "审计.读"
    AUDIT_CLEAR = "审计.清"
    METRIC_READ = "指标.读"
    NET_SWITCH = "断网.切换"
    OUTBOUND_CHECK = "外发.检查"


def scope_allows(scopes: Iterable[str], capability: str) -> bool:
    """判断能力范围里有没有这项能力。"""
    for scope in scopes:
        if scope == SCOPE_ALL or scope == capability:
            return True
        if scope.endswith(".*") and capability.startswith(scope[:-1]):
            return True
    return False

