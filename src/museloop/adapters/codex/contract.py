"""编程助手共同遵守的行为契约（P0-022、P0-023、P0-024、P0-025、P0-027）。

这一层是「所有编程助手都得遵守」的挂载点清单。新增一家助手时，
实现 `Provider` 的挂载点即可通过 `tests/contract/codex/` 里的契约测试。

挂载点一共六处：

1. `登记信息` —— 名称、二进制、是否已安装、版本
2. `宿主类型` —— 宿主类型标识，用于绑定与解析
3. `工具落地` —— 工具白名单在该助手上的真实开关
4. `投递MCP` —— 编排用的 MCP 配置怎么进到助手里
5. `生成激活包` —— 起一个宿主会话的命令
6. `能力探测` —— 宿主支持哪些能力，缺哪些
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Protocol


class 宿主类型歧义(Exception):
    """宿主类型输入有歧义，调用方必须给更具体的名字。"""


class 宿主类型未知(Exception):
    """宿主类型输入无法解析到任何已知助手。"""


@dataclass(frozen=True)
class ProviderInfo:
    """一家编程助手的登记信息（P0-022）。"""

    名称: str
    二进制: str
    是否已安装: bool
    版本: str | None = None


@dataclass(frozen=True)
class ToolPermission:
    """一条工具权限在某个助手上的落地结果（P0-024）。"""

    工具: str
    助手: str
    允许: bool
    落地方式: str
    参数: tuple[str, ...] = ()
    可落地: bool = True


@dataclass(frozen=True)
class McpDelivery:
    """MCP 配置在某个助手上的投递结果（P0-025）。"""

    助手: str
    服务名: str
    落地方式: str
    参数: tuple[tuple[str, str], ...] = ()


@dataclass(frozen=True)
class 激活包:
    """宿主激活包（P0-021、P0-027）。

    命令行保持可见：不切 headless、不进后台，助手自己的命令行留在终端里。
    """

    宿主类型: str
    命令: tuple[str, ...]
    工作目录: str
    可见: bool = True
    安装引导: str = ""


@dataclass(frozen=True)
class 宿主类型项:
    """宿主类型目录里的一项（P0-027）。"""

    标识: str
    名称: str
    说明: str
    可登记: bool = True


class Provider(Protocol):
    """编程助手契约（P0-023）。

    挂载点一共六处，缺一不可：
    1. `登记信息` —— 名称、二进制、是否已安装、版本
    2. `宿主类型` —— 宿主类型标识，用于绑定与解析
    3. `工具落地` —— 工具白名单在该助手上的真实开关
    4. `投递MCP` —— 编排用的 MCP 配置怎么进到助手里
    5. `生成激活包` —— 起一个宿主会话的命令
    6. `能力探测` —— 宿主支持哪些能力，缺哪些
    """

    def 登记信息(self) -> ProviderInfo: ...

    def 宿主类型(self) -> str: ...

    def 工具落地(self, 工具: str, 允许: bool) -> ToolPermission: ...

    def 投递MCP(
        self,
        服务名: str,
        命令: tuple[str, ...] = (),
        环境变量: dict[str, str] | None = None,
        地址: str | None = None,
    ) -> McpDelivery: ...

    def 生成激活包(self, 工作目录: str) -> 激活包: ...

    def 能力探测(self) -> "宿主能力": ...


def 契约条款表() -> list[tuple[str, str]]:
    """所有编程助手共同遵守的行为契约，逐条列出。"""
    return [
        ("登记信息", "返回名称、二进制、是否已安装、版本"),
        ("宿主类型", "宿主类型唯一标识，用于绑定与解析"),
        ("工具落地", "工具白名单翻译成该助手的真实开关"),
        ("投递MCP", "编排用的 MCP 配置投进该助手的会话"),
        ("生成激活包", "起一个宿主会话的命令，命令行保持可见"),
        ("能力探测", "宿主支持哪些能力，缺失的能力判定降级"),
    ]


class ProviderRegistry:
    """各家编程助手的统一登记簿（P0-022）。

    本项目只接 Codex 一个 provider，但这里留多宿主扩展点：
    新增一家助手时 `register` 一次即可，CLI 与契约测试不用改。
    """

    def __init__(self) -> None:
        self._providers: dict[str, Provider] = {}
        self._别名: dict[str, str] = {}

    def register(self, provider: Provider, 别名: tuple[str, ...] = ()) -> None:
        宿主类型 = provider.宿主类型()
        if 宿主类型 in self._providers:
            raise ValueError(f"宿主类型重复登记：{宿主类型}")
        self._providers[宿主类型] = provider
        for 名 in 别名:
            self._别名[名] = 宿主类型

    def 宿主类型面(self) -> dict[str, str]:
        """所有能指到一个宿主类型的名字：规范名 + 别名。"""
        面 = {名: 名 for 名 in self._providers}
        面.update(self._别名)
        return 面

    def 宿主类型目录(self) -> list[宿主类型项]:
        """列出登记簿里全部宿主类型。"""
        目录 = []
        for 提供者 in self._providers.values():
            信息 = 提供者.登记信息()
            目录.append(
                宿主类型项(
                    标识=提供者.宿主类型(),
                    名称=信息.名称,
                    说明=(
                        f"编程助手，二进制 {信息.二进制}，"
                        + ("已安装" if 信息.是否已安装 else "未安装")
                    ),
                )
            )
        return 目录

    def 列出(self) -> list[ProviderInfo]:
        return [p.登记信息() for p in self._providers.values()]

    def 取(self, 宿主类型: str) -> Provider:
        规范名 = self._别名.get(宿主类型, 宿主类型)
        if 规范名 not in self._providers:
            raise 宿主类型未知(f"未知宿主类型：{宿主类型}")
        return self._providers[规范名]

    def 解析宿主类型(self, 输入: str) -> str:
        """把用户输入解析成唯一宿主类型；歧义输入被拒（P0-027）。"""
        面 = self.宿主类型面()
        if 输入 in 面:
            return 面[输入]
        候选 = {目标 for 名, 目标 in 面.items() if 名.startswith(输入)}
        if len(候选) == 1:
            return 候选.pop()
        if not 候选:
            raise 宿主类型未知(f"未知宿主类型：{输入}")
        raise 宿主类型歧义(f"宿主类型有歧义：{输入}，候选：{'、'.join(sorted(候选))}")


@dataclass
class 宿主能力:
    """宿主能力快照（P1-004）。"""

    能力: dict[str, bool] = field(default_factory=dict)

    def 支持(self, 能力名: str) -> bool:
        return self.能力.get(能力名, False)

    def 判定降级(self, 必需: tuple[str, ...]) -> list[str]:
        """必需能力缺了就降级，返回降级说明。"""
        return [名 for 名 in 必需 if not self.支持(名)]

    def __contains__(self, 能力名: str) -> bool:
        return 能力名 in self.能力

    def __getitem__(self, 能力名: str) -> bool:
        return self.能力[能力名]
