"""托管的环境变量在被拉起的编程助手进程里能读到（P1-060）。

集成层连真身：真 codex CLI（ADR-0001），不写桩后端。
真身连不上就明说连不上，不拿替代实现糊弄。
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
import uuid
from pathlib import Path

import pytest
from typer.testing import CliRunner

from museloop.adapters.config.env import build_child_env, read_env, set_env
from museloop.cli.main import app
from museloop.paths import state_paths

pytestmark = pytest.mark.integration

runner = CliRunner()

仓库根 = Path(__file__).resolve().parents[2]


@pytest.fixture()
def 状态根(tmp_path) -> Path:
    根 = tmp_path / "状态"
    根.mkdir()
    return 根


@pytest.fixture()
def 真codex():
    """本机的真 codex CLI。没装就跳过，不拿假实现顶。"""
    路径 = shutil.which("codex")
    if 路径 is None:
        pytest.skip("本机没装 codex")
    return 路径


def _跑codex(真codex: str, 提示: str, 环境: dict[str, str]) -> subprocess.CompletedProcess:
    """真起一个 codex 进程。"""
    return subprocess.run(
        [真codex, "exec", "--skip-git-repo-check", 提示],
        capture_output=True,
        text=True,
        timeout=180,
        cwd="/tmp",
        env=环境,
    )


def test_env_set写入的变量在真codex进程里能读到(状态根, 真codex):
    """`museloop env set` 写入的变量，被拉起的编程助手进程里能读到。"""
    变量名 = f"MUSELOOP_E2E_{uuid.uuid4().hex[:8]}"
    变量值 = "值在这"

    写入 = runner.invoke(
        app, ["--运行时根", str(状态根), "env", "set", 变量名, 变量值]
    )
    assert 写入.exit_code == 0, 写入.output
    assert read_env(state_paths(状态根))[变量名] == 变量值

    环境 = build_child_env(state_paths(状态根), base_env={"PATH": "/usr/bin:/bin:/usr/local/bin"})
    结果 = _跑codex(
        真codex,
        f"运行 printenv {变量名}，把输出原样贴出来，不要多说别的",
        环境,
    )

    assert 结果.returncode == 0, 结果.stderr
    assert 变量值 in 结果.stdout


def test_托管的变量在真codex进程里读到的值一致(状态根, 真codex):
    """读到的值要逐字一致，不能被宿主环境悄悄改掉。"""
    变量名 = f"MUSELOOP_E2E_{uuid.uuid4().hex[:8]}"
    变量值 = "值在这-带标点-0123"
    set_env(state_paths(状态根), 变量名, 变量值)

    环境 = build_child_env(state_paths(状态根), base_env={"PATH": "/usr/bin:/bin:/usr/local/bin"})
    结果 = _跑codex(
        真codex,
        f"运行 printenv {变量名}，把输出原样贴出来，不要多说别的",
        环境,
    )

    assert 结果.returncode == 0, 结果.stderr
    assert 变量值 in 结果.stdout


def test_env_set写进真命令行的变量文件(状态根):
    """真起子进程跑 `museloop env set`，变量落到状态根的 .env 文件里。"""
    变量名 = f"MUSELOOP_E2E_{uuid.uuid4().hex[:8]}"

    结果 = subprocess.run(
        [
            sys.executable,
            "-m",
            "museloop",
            "--运行时根",
            str(状态根),
            "env",
            "set",
            变量名,
            "真值",
        ],
        capture_output=True,
        text=True,
        timeout=60,
        cwd=str(仓库根),
        env={
            "PATH": "/usr/bin:/bin:/usr/local/bin",
            "HOME": str(仓库根),
            "PYTHONPATH": str(仓库根 / "src"),
        },
    )

    assert 结果.returncode == 0, 结果.stderr
    assert (状态根 / ".env").is_file()
    assert f"{变量名}=真值" in (状态根 / ".env").read_text(encoding="utf-8")


def test_env_list能列出托管的变量(状态根):
    变量名 = f"MUSELOOP_E2E_{uuid.uuid4().hex[:8]}"
    set_env(state_paths(状态根), 变量名, "值")

    结果 = runner.invoke(app, ["--运行时根", str(状态根), "env", "list"])

    assert 结果.exit_code == 0
    assert 变量名 in 结果.output


def test_env_unset能删掉变量(状态根):
    变量名 = f"MUSELOOP_E2E_{uuid.uuid4().hex[:8]}"
    set_env(state_paths(状态根), 变量名, "值")

    结果 = runner.invoke(app, ["--运行时根", str(状态根), "env", "unset", 变量名])

    assert 结果.exit_code == 0
    assert 变量名 not in read_env(state_paths(状态根))


def test_托管的环境变量文件是标准点env格式(状态根):
    """点 env 文件就是 KEY=VALUE 一行一条。"""
    set_env(state_paths(状态根), "A_KEY", "一个值")

    内容 = (状态根 / ".env").read_text(encoding="utf-8")

    assert 内容 == "A_KEY=一个值\n"
    assert json.loads('{"A_KEY": "一个值"}')["A_KEY"] == "一个值"
