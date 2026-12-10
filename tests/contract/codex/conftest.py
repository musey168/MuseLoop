"""Codex 契约测试的公共夹具。

按 ADR-0001：默认连真身，不写桩后端。真身测试慢是真身测试的固有代价。
隔离靠数据：临时目录、临时会话，跑完清理。
"""

from __future__ import annotations

import os
import shutil
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "src"))

from museloop.adapters.codex.codex import CodexProvider  # noqa: E402
from museloop.adapters.codex.contract import ProviderRegistry  # noqa: E402


def pytest_configure(config):
    # pyproject.toml 归 T03 管，marker 由那里的 pytest 配置统一提供；
    # 这里兜底一份，测试目录单独跑也不会报未知 marker。
    config.addinivalue_line("markers", "contract: 对着真身跑的契约测试")


@pytest.fixture(scope="session")
def codex() -> CodexProvider:
    提供者 = CodexProvider()
    if shutil.which("codex") is None:
        pytest.skip("本机没装 codex CLI")
    return 提供者


@pytest.fixture
def 登记簿() -> ProviderRegistry:
    """登记簿：只接 Codex 一个 provider。"""
    本簿 = ProviderRegistry()
    本簿.register(CodexProvider(), 别名=("codex-cli", "codex_cli"))
    return 本簿


@pytest.fixture
def 临时目录(tmp_path: Path) -> Path:
    return tmp_path


@pytest.fixture(autouse=True)
def _不污染宿主配置():
    """测试期间别改宿主 codex 配置。"""
    原本 = os.environ.get("CODEX_HOME")
    yield
    if 原本 is None:
        os.environ.pop("CODEX_HOME", None)
    else:
        os.environ["CODEX_HOME"] = 原本
