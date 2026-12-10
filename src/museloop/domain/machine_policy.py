"""机器策略文件的内容（P0-044）。

文件本身是机器级的策略，格式沿用上游 LoopX 的 ``machine/configuration.json``：
一个 JSON 对象。路径由调用方传入（``paths.py`` 归 T03 管）。
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from museloop.domain.errors import ConfigError

POLICY_FILENAME = "configuration.json"


@dataclass(frozen=True)
class MachinePolicy:
    """机器策略：按名字取值的条目集合。"""

    entries: dict[str, Any] = field(default_factory=dict)
    version: int = 1

    def get(self, key: str, default: Any = None) -> Any:
        """取一条策略。"""
        return self.entries.get(key, default)

    def to_dict(self) -> dict[str, Any]:
        """转成可写盘的结构。"""
        return {"版本": self.version, "策略": dict(self.entries)}

    def to_json(self) -> str:
        """转成 JSON 文本。"""
        return json.dumps(self.to_dict(), ensure_ascii=False, indent=2, sort_keys=True) + "\n"

    @classmethod
    def from_dict(cls, data: Any) -> "MachinePolicy":
        """从解析好的 JSON 结构还原，结构不对就报错。"""
        if not isinstance(data, dict):
            raise ConfigError("机器策略文件必须是一个 JSON 对象")
        entries = data.get("策略", {})
        if not isinstance(entries, dict):
            raise ConfigError("机器策略文件的「策略」必须是 JSON 对象")
        version = data.get("版本", 1)
        if not isinstance(version, int):
            raise ConfigError("机器策略文件的「版本」必须是整数")
        return cls(entries=dict(entries), version=version)

    @classmethod
    def from_json(cls, text: str) -> "MachinePolicy":
        """从 JSON 文本还原。"""
        try:
            data = json.loads(text)
        except json.JSONDecodeError as exc:
            raise ConfigError("机器策略文件不是合法 JSON：{}".format(exc)) from exc
        return cls.from_dict(data)


def load_policy(path: Path) -> MachinePolicy:
    """读机器策略文件。路径由调用方给（``paths.py`` 归 T03 管）。"""
    path = Path(path)
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        raise ConfigError("读不到机器策略文件 {}：{}".format(path, exc)) from exc
    return MachinePolicy.from_json(text)


def save_policy(path: Path, policy: MachinePolicy) -> None:
    """写机器策略文件。父目录不存在就建出来。"""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(policy.to_json(), encoding="utf-8")
