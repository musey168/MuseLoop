"""类型化配置目录（P0-108）。

每个配置项有名字、类型、默认值、说明和来源。`museloop config list`
列的就是这份目录，能说明每一项是「可用」还是「不可用」。
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Literal

ConfigType = Literal["文本", "数值", "布尔", "JSON", "路径"]


@dataclass(frozen=True)
class ConfigItem:
    """一条配置项。"""

    key: str
    type: ConfigType
    default: str
    description: str
    available: bool = True
    unavailable_reason: str = ""


@dataclass(frozen=True)
class ConfigCatalog:
    """配置项目录。"""

    items: tuple[ConfigItem, ...] = field(default_factory=tuple)

    def find(self, key: str) -> ConfigItem | None:
        """按名字查一项配置。"""
        for item in self.items:
            if item.key == key:
                return item
        return None

    def all(self) -> tuple[ConfigItem, ...]:
        return self.items


CATALOG = ConfigCatalog(
    items=(
        ConfigItem(
            key="后端地址",
            type="文本",
            default="http://127.0.0.1:8765",
            description="本地状态服务的监听地址",
        ),
        ConfigItem(
            key="服务主机",
            type="文本",
            default="127.0.0.1",
            description="本地状态服务绑定的地址",
        ),
        ConfigItem(
            key="服务端口",
            type="数值",
            default="8765",
            description="本地状态服务监听的端口",
        ),
        ConfigItem(
            key="终端后端",
            type="文本",
            default="herdr-core",
            description="终端后端，唯一合法值 herdr-core",
        ),
        ConfigItem(
            key="编程助手",
            type="文本",
            default="codex",
            description="被编排的编程助手，唯一合法值 codex",
        ),
        ConfigItem(
            key="状态根目录",
            type="路径",
            default="",
            description="状态根目录，可用 MUSELOOP_HOME 覆盖",
        ),
        ConfigItem(
            key="注册表文件",
            type="路径",
            default="",
            description="全局注册表文件位置",
        ),
        ConfigItem(
            key="投递账本目录",
            type="路径",
            default="",
            description="投递账本目录，必须在状态根目录之外",
        ),
        ConfigItem(
            key="输出格式",
            type="文本",
            default="text",
            description="命令行输出格式，text 或 json",
        ),
        ConfigItem(
            key="事件保留天数",
            type="数值",
            default="30",
            description="事件流保留天数，超期归档后删除",
        ),
        ConfigItem(
            key="断网开关",
            type="布尔",
            default="false",
            description="禁止本机一切对外请求",
        ),
        ConfigItem(
            key="终端输出保留字节",
            type="数值",
            default="1048576",
            description="每个终端输出滚动窗口保留的字节数",
        ),
        ConfigItem(
            key="智能体目录",
            type="JSON",
            default="{}",
            description="按编程助手分列的智能体目录映射",
        ),
        ConfigItem(
            key="偏好",
            type="JSON",
            default="{}",
            description="偏好设置，如界面与默认值",
        ),
    )
)


def all_config_items() -> tuple[ConfigItem, ...]:
    """目录里的全部配置项。"""
    return CATALOG.all()


def find_config_item(key: str) -> ConfigItem | None:
    """按名字查一项配置。"""
    return CATALOG.find(key)
