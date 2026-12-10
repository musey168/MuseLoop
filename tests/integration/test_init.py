"""初始化：真跑 `museloop init`，验数据库文件与各张表都出现（P0-101、P0-035）。

集成层连真身：真 SQLite 临时库、真 Typer 命令，不写桩（ADR-0001）。
"""

from __future__ import annotations

import sqlite3
import subprocess
import sys
from pathlib import Path

import pytest
from typer.testing import CliRunner

from museloop.cli.main import app

pytestmark = pytest.mark.integration

runner = CliRunner()

仓库根 = Path(__file__).resolve().parents[2]


@pytest.fixture()
def 状态根(tmp_path) -> Path:
    """一个空的状态根目录。"""
    return tmp_path / "状态"


def _跑(argv: list[str]) -> subprocess.CompletedProcess:
    """真起一个子进程跑 museloop 命令。"""
    return subprocess.run(
        [sys.executable, "-m", "museloop", *argv],
        capture_output=True,
        text=True,
        cwd=str(仓库根),
        env={
            "PATH": "/usr/bin:/bin:/usr/local/bin",
            "HOME": str(仓库根),
            "PYTHONPATH": str(仓库根 / "src"),
        },
    )


def _表名(库路径: Path) -> set[str]:
    连接 = sqlite3.connect(库路径)
    try:
        行 = 连接.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        ).fetchall()
    finally:
        连接.close()
    return {行[0] for 行 in 行}


# --- P0-101：一键初始化本地状态库和目录 ---


def test_init后数据库文件出现(状态根):
    结果 = runner.invoke(app, ["--运行时根", str(状态根), "init"])

    assert 结果.exit_code == 0, 结果.output
    assert (状态根 / "db" / "museloop.db").is_file()


def test_init后各张数据表都出现(状态根):
    """规格的数据表清单里那 46 张表，一张都不能少。"""
    runner.invoke(app, ["--运行时根", str(状态根), "init"])

    表 = _表名(状态根 / "db" / "museloop.db")

    assert "sessions" in 表
    assert "terminals" in 表
    assert "tasks" in 表
    assert "events" in 表
    assert "evidence" in 表
    assert "settings" in 表
    assert "schema_version" in 表
    # 业务表 46 张，schema_version 是迁移器自有表。
    assert len(表 - {"schema_version"}) == 46


def test_init后库是最新结构(状态根):
    """init 建出来的库必须是最新结构，不能停在半路。"""
    from museloop.adapters.db.migrator import CURRENT_VERSION, current_version

    runner.invoke(app, ["--运行时根", str(状态根), "init"])

    连接 = sqlite3.connect(状态根 / "db" / "museloop.db")
    try:
        assert current_version(连接) == CURRENT_VERSION
    finally:
        连接.close()


def test_init输出说清状态根与表数(状态根):
    结果 = runner.invoke(app, ["--运行时根", str(状态根), "init"])

    assert 结果.exit_code == 0
    assert str(状态根) in 结果.output
    assert "46 张表" in 结果.output


def test_init重复跑不报错(状态根):
    第一次 = runner.invoke(app, ["--运行时根", str(状态根), "init"])
    第二次 = runner.invoke(app, ["--运行时根", str(状态根), "init"])

    assert 第一次.exit_code == 0
    assert 第二次.exit_code == 0
    assert (状态根 / "db" / "museloop.db").is_file()


# --- P0-035：目录按约定出现 ---


def test_init后目录按约定出现(状态根):
    """CAO constants.py:173 的布局。"""
    runner.invoke(app, ["--运行时根", str(状态根), "init"])

    assert (状态根 / "db").is_dir()
    assert (状态根 / "logs").is_dir()
    assert (状态根 / "logs" / "terminal").is_dir()
    assert (状态根 / "fifos").is_dir()
    assert (状态根 / "locks").is_dir()
    assert (状态根 / "agent-store").is_dir()
    assert (状态根 / "agent-context").is_dir()


def test_init后状态根权限收紧(状态根):
    runner.invoke(app, ["--运行时根", str(状态根), "init"])

    assert 状态根.stat().st_mode & 0o777 == 0o700


def test_init的目录参数能单独指定状态根(tmp_path):
    目录 = tmp_path / "别处"

    结果 = runner.invoke(app, ["init", "--目录", str(目录)])

    assert 结果.exit_code == 0
    assert (目录 / "db" / "museloop.db").is_file()


# --- P0-103：命令入口可用 ---


def test_python_m_museloop能跑起来(状态根):
    """`python -m museloop` 入口可用。"""
    结果 = _跑(["--运行时根", str(状态根), "--version"])

    assert 结果.returncode == 0, 结果.stderr
    assert "museloop" in 结果.stdout


def test_museloop入口能建出状态库(状态根):
    """`museloop` 与 `python -m museloop` 等价，两个入口都灵。"""
    结果 = _跑(["--运行时根", str(状态根), "init"])

    assert 结果.returncode == 0, 结果.stderr
    assert (状态根 / "db" / "museloop.db").is_file()


def test_帮助信息是中文的():
    结果 = _跑(["--help"])

    assert 结果.returncode == 0, 结果.stderr
    assert "用法：" in 结果.stdout
    assert "状态根目录" in 结果.stdout


def test_serve的帮助能正常打印():
    """服务 `--help` 正常（P0-103）。"""
    结果 = _跑(["serve", "--help"])

    assert 结果.returncode == 0, 结果.stderr
    assert "--端口" in 结果.stdout
    assert "--主机" in 结果.stdout


def test_版本号打印出来():
    结果 = _跑(["--version"])

    assert 结果.returncode == 0
    assert "museloop" in 结果.stdout


def test_改了环境变量数据目录跟着换(tmp_path):
    """P0-104：MUSELOOP_HOME 一改，init 建出来的目录就换地方。"""
    新的根 = tmp_path / "换过目录的状态"
    结果 = subprocess.run(
        [sys.executable, "-m", "museloop", "init"],
        capture_output=True,
        text=True,
        timeout=60,
        cwd=str(仓库根),
        env={
            "PATH": "/usr/bin:/bin:/usr/local/bin",
            "HOME": str(仓库根),
            "PYTHONPATH": str(仓库根 / "src"),
            "MUSELOOP_HOME": str(新的根),
        },
    )

    assert 结果.returncode == 0, 结果.stderr
    assert (新的根 / "db" / "museloop.db").is_file()
    assert (新的根 / "logs").is_dir()


def test_安装后的museloop命令能跑(tmp_path):
    """P0-103：安装后 `museloop` 入口可用。"""
    脚本 = Path(sys.executable).parent / "museloop"
    if not 脚本.exists():
        pytest.skip("当前环境没装 museloop 命令")

    结果 = subprocess.run(
        [str(脚本), "--运行时根", str(tmp_path / "状态"), "init"],
        capture_output=True,
        text=True,
        timeout=60,
        cwd=str(仓库根),
    )

    assert 结果.returncode == 0, 结果.stderr
    assert (tmp_path / "状态" / "db" / "museloop.db").is_file()
