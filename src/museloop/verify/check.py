"""登记项检查：新增功能必须同时登记验收命令，缺失则检查失败（P0-095）。

``load_registry`` 读到一个不合规登记项就抛错，那适合「读之前先保证干净」。
这里要的是另一种用法：把全目录扫一遍，把不合规的登记项一条条报出来，
让人知道哪几条要补。
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

from museloop.verify.registry import RegistryError, load_entry


@dataclass(frozen=True)
class 登记项问题:
    """一个不合规的登记项。"""

    编号: str
    文件名: str
    说明: str

    def __str__(self) -> str:
        return "{}：{}".format(self.文件名, self.说明)


def 检查登记项(directory: Path) -> list[登记项问题]:
    """扫全登记目录，返回不合规的登记项。

    空列表表示全都合规。目录不存在按读不了处理。
    """
    directory = Path(directory)
    if not directory.is_dir():
        raise RegistryError("登记目录不存在：{}".format(directory))

    问题表: list[登记项问题] = []
    for 路径 in sorted(directory.glob("*.yaml")):
        try:
            load_entry(路径)
        except RegistryError as 错:
            问题表.append(
                登记项问题(
                    编号=路径.stem,
                    文件名=路径.name,
                    说明=str(错),
                )
            )
    return 问题表
