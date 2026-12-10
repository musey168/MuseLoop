"""机器策略文件：读得出、格式不对就报错。"""

from __future__ import annotations

import pytest

from museloop.domain.errors import ConfigError
from museloop.domain.machine_policy import MachinePolicy


def test_读机器策略文件() -> None:
    policy = MachinePolicy.from_json('{"版本": 1, "策略": {"并发上限": 3}}')
    assert policy.get("并发上限") == 3
    assert policy.version == 1


def test_策略写回文件能原样读回() -> None:
    policy = MachinePolicy(entries={"并发上限": 3, "默认后端": "herdr-core"})
    assert MachinePolicy.from_json(policy.to_json()).entries == policy.entries


def test_不是合法JSON时报中文错() -> None:
    with pytest.raises(ConfigError) as excinfo:
        MachinePolicy.from_json("{ 不是 JSON")
    assert "JSON" in excinfo.value.message


def test_顶层不是对象时报中文错() -> None:
    with pytest.raises(ConfigError):
        MachinePolicy.from_json("[1, 2, 3]")
