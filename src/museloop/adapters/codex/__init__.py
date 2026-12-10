"""Codex CLI 编程助手适配层。

只接 Codex 一个 provider；多宿主扩展点留在 `adapters/codex/contract.py` 的
挂载点里，新增别家助手只要实现那几处即可通过契约测试。
"""

from museloop.adapters.codex.agent import (
    宿主类型项,
    智能体,
    智能体目录,
    开智能体目录,
    通用worker桥接,
)
from museloop.adapters.codex.codex import CodexProvider, Codex结果, 抽取事件
from museloop.adapters.codex.contract import (
    McpDelivery,
    Provider,
    ProviderInfo,
    ProviderRegistry,
    ToolPermission,
    激活包,
    宿主能力,
    宿主类型歧义,
    宿主类型未知,
    契约条款表,
)
from museloop.adapters.codex.terminal import (
    Codex终端宿主,
    宿主会话,
    宿主会话失败,
    宿主终端,
)

__all__ = [
    "CodexProvider",
    "Codex终端宿主",
    "Codex结果",
    "McpDelivery",
    "Provider",
    "ProviderInfo",
    "ProviderRegistry",
    "ToolPermission",
    "激活包",
    "宿主会话",
    "宿主会话失败",
    "宿主能力",
    "宿主终端",
    "宿主类型歧义",
    "宿主类型未知",
    "宿主类型项",
    "开智能体目录",
    "抽取事件",
    "契约条款表",
    "智能体",
    "智能体目录",
    "通用worker桥接",
]
