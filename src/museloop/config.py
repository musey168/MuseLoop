"""配置加载与校验（P0-100、P0-105、P0-108）。

这里是配置能力的公共门面：别的模块要读写配置、要列配置目录、要装配置档、
要管交给编程助手的环境变量，都从这里进。真正的实现落在 `adapters/config/` 里，
按分层规矩 `core` 不碰适配层，`cli` 与 `api` 都走这个门面。
"""

from __future__ import annotations

from museloop.adapters.config.catalog import (
    全部配置项,
    查配置项,
    配置目录,
    配置项,
)
from museloop.adapters.config.env import (
    删环境变量,
    写环境变量,
    读环境变量,
    拼进进程环境,
    环境变量错误,
    设环境变量,
)
from museloop.adapters.config.profiles import (
    列配置档,
    装内置配置档,
    装配置档,
    配置档,
    配置档错误,
)
from museloop.adapters.config.settings import (
    列设置,
    删设置,
    写偏好,
    写设置,
    读偏好,
    读设置,
    设置错误,
)
from museloop.adapters.config.store import (
    写配置,
    迁移旧配置,
    读配置,
    配置可用性,
    配置存储,
    配置错误,
)
from museloop.paths import (
    取状态路径,
    解析注册表,
    解析投递账本目录,
    解析状态根,
    状态路径,
    路径错误,
)

__all__ = [
    "列设置",
    "列配置档",
    "删环境变量",
    "删设置",
    "写偏好",
    "写环境变量",
    "写设置",
    "写配置",
    "取状态路径",
    "拼进进程环境",
    "读偏好",
    "读环境变量",
    "读设置",
    "读配置",
    "解析注册表",
    "解析投递账本目录",
    "解析状态根",
    "设环境变量",
    "装内置配置档",
    "装配置档",
    "全部配置项",
    "查配置项",
    "状态路径",
    "配置档",
    "配置档错误",
    "配置存储",
    "配置可用性",
    "配置目录",
    "配置项",
    "配置错误",
    "迁移旧配置",
    "路径错误",
]
