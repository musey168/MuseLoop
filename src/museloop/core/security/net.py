"""一键断网开关（P1-040）。

打开后一切对外请求被拒：不派发外部调度，也不放行外发检查。
状态落 ``settings`` 表的 ``断网.开关``，重启后还在。
"""

from __future__ import annotations

from museloop.core.security.errors import OfflineBlocked
from museloop.core.security.repositories import SettingsRepository

断网设置键 = "断网.开关"


class NetSwitch:
    """断网开关。"""

    def __init__(self, settings: SettingsRepository) -> None:
        self.settings = settings

    def 已开启(self) -> bool:
        """断网开关当前是否打开。"""
        原值 = self.settings.get_setting(断网设置键)
        return 原值 == "开"

    def 设置(self, 开启: bool) -> None:
        """切换断网开关。"""
        self.settings.set_setting(
            断网设置键,
            "开" if 开启 else "关",
            value_type="文本",
        )

    def 校验(self) -> None:
        """断网中就抛 :class:`OfflineBlocked`。"""
        if self.已开启():
            raise OfflineBlocked("断网开关已打开，一切对外请求被拒")

    def 状态(self) -> dict[str, bool]:
        """断网开关状态。"""
        return {"开启": self.已开启()}

