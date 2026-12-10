"""功能注册表：一条功能 = 需求 + 验收命令 + 状态（P0-095）。

``features/`` 下每条规格一个 YAML，字段固定五个：编号、需求、验收命令、批次、依赖。
校验规矩：缺验收命令就是不合规（新增功能必须同时登记验收命令，缺失则检查失败）。
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

import yaml

# 批次取值，只有第一批与第二批
BATCHES = ("第一批", "第二批")

# 功能编号格式：P0-001 / P1-069
CODE_RE = re.compile(r"^P[01]-\d{3}$")

# YAML 里允许出现的字段
FIELDS = ("编号", "需求", "验收命令", "批次", "依赖")


class RegistryError(Exception):
    """登记项不合法。"""


@dataclass(frozen=True)
class FeatureEntry:
    """一条功能登记项。"""

    code: str
    requirement: str
    acceptance_command: str
    batch: str
    dependencies: tuple[str, ...]
    domain: str = ""
    status: str = "未跑"

    @property
    def title(self) -> str:
        """功能名：取需求的第一句，够短。"""
        return self.requirement.split("。")[0]


def load_entry(path: Path) -> FeatureEntry:
    """读一个登记项 YAML，不合法就抛 :class:`RegistryError`。"""
    path = Path(path)
    try:
        raw = yaml.safe_load(path.read_text(encoding="utf-8"))
    except yaml.YAMLError as err:
        raise RegistryError("登记项读不出来：{}：{}".format(path.name, err)) from err

    if not isinstance(raw, dict):
        raise RegistryError("登记项格式不对：{}：内容要是一组键值".format(path.name))

    多余字段 = sorted(set(raw) - set(FIELDS))
    if 多余字段:
        raise RegistryError(
            "登记项有多余字段：{}：{}".format(path.name, "、".join(多余字段))
        )

    编号 = raw.get("编号")
    if not isinstance(编号, str) or not CODE_RE.match(编号):
        raise RegistryError(
            "登记项编号不合法：{}：编号要形如 P0-001".format(path.name)
        )
    if 编号 != path.stem:
        raise RegistryError(
            "登记项编号与文件名不一致：{}：编号写的是 {}".format(path.name, 编号)
        )

    需求 = raw.get("需求")
    if not isinstance(需求, str) or not 需求.strip():
        raise RegistryError("登记项缺需求：{}".format(path.name))

    验收命令 = raw.get("验收命令")
    if not isinstance(验收命令, str) or not 验收命令.strip():
        raise RegistryError(
            "登记项缺验收命令：{}：新增功能必须同时登记验收命令".format(path.name)
        )

    批次 = raw.get("批次")
    if 批次 not in BATCHES:
        raise RegistryError(
            "登记项批次不合法：{}：批次只能是 {}".format(
                path.name, " 或 ".join(BATCHES)
            )
        )

    依赖 = raw.get("依赖", [])
    if 依赖 is None:
        依赖 = []
    if not isinstance(依赖, list) or not all(isinstance(x, str) for x in 依赖):
        raise RegistryError("登记项依赖不合法：{}：依赖要是一串编号".format(path.name))

    return FeatureEntry(
        code=编号,
        requirement=需求.strip(),
        acceptance_command=验收命令.strip(),
        batch=批次,
        dependencies=tuple(依赖),
    )


def load_registry(directory: Path) -> list[FeatureEntry]:
    """读整个登记目录，按编号排序返回。"""
    directory = Path(directory)
    if not directory.is_dir():
        raise RegistryError("登记目录不存在：{}".format(directory))

    登记项 = [load_entry(path) for path in sorted(directory.glob("*.yaml"))]
    编号表 = [entry.code for entry in 登记项]
    重复 = sorted({code for code in 编号表 if 编号表.count(code) > 1})
    if 重复:
        raise RegistryError("登记项编号重复：{}".format("、".join(重复)))
    return 登记项
