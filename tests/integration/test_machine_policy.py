"""P0-044：机器配置文件。能读到机器策略文件。"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from museloop.domain.errors import ConfigError
from museloop.domain.machine_policy import MachinePolicy, load_policy, save_policy

POLICY_DIR = "机器"
POLICY_FILE = "configuration.json"


def _策略文件路径(root: Path) -> Path:
    return root / POLICY_DIR / POLICY_FILE


def test_读得到机器策略文件(state_dir: Path) -> None:
    path = _策略文件路径(state_dir)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        json.dumps({"版本": 1, "策略": {"并发上限": 3, "默认后端": "herdr-core"}},
                   ensure_ascii=False),
        encoding="utf-8",
    )

    policy = MachinePolicy.from_json(path.read_text(encoding="utf-8"))

    assert policy.get("并发上限") == 3
    assert policy.get("默认后端") == "herdr-core"


def test_策略文件内容不合法时报中文错(tmp_path: Path) -> None:
    path = tmp_path / "configuration.json"
    path.write_text("{ 这不是 JSON", encoding="utf-8")
    with pytest.raises(ConfigError) as excinfo:
        MachinePolicy.from_json(path.read_text(encoding="utf-8"))
    assert "JSON" in excinfo.value.message


def test_写回策略再读一致(state_dir: Path) -> None:
    path = _策略文件路径(state_dir)
    path.parent.mkdir(parents=True, exist_ok=True)

    original = MachinePolicy(entries={"并发上限": 5})
    path.write_text(original.to_json(), encoding="utf-8")

    reloaded = MachinePolicy.from_json(path.read_text(encoding="utf-8"))
    assert reloaded.entries == original.entries
    assert reloaded.version == original.version


def test_存了再读一致(state_dir: Path) -> None:
    path = _策略文件路径(state_dir)
    original = MachinePolicy(entries={"并发上限": 8, "默认后端": "herdr-core"})
    save_policy(path, original)
    reloaded = load_policy(path)
    assert reloaded.entries == original.entries
    assert reloaded.version == original.version


def test_读不到策略文件时报中文错(tmp_path: Path) -> None:
    with pytest.raises(ConfigError) as excinfo:
        load_policy(tmp_path / "没有这个目录" / "configuration.json")
    assert "机器策略文件" in excinfo.value.message
