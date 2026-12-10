"""验收命令连真身：真 herdr-core、真 codex（ADR-0001）。

集成层不写桩后端。真身连不上就明说连不上，不拿替代实现糊弄。
"""

from __future__ import annotations

import shutil

import pytest

from museloop.verify.runner import CommandRunner


def test_真herdr_core能跑验收命令():
    """P0-016 的登记项跑的就是这条：终端后端只用 herdr-core。"""
    if shutil.which("hc") is None:
        pytest.skip("本机没装 herdr-core")

    结果 = CommandRunner().run('hc exec "echo herdr-core-alive" | grep -q herdr-core-alive')

    assert 结果.status == "通过"


def test_真codex能报版本():
    """真 codex CLI 在本机跑得起来，验收命令才敢用真身。"""
    if shutil.which("codex") is None:
        pytest.skip("本机没装 codex")

    结果 = CommandRunner().run("codex --version")

    assert 结果.status == "通过"
    assert "codex" in 结果.output.lower()
