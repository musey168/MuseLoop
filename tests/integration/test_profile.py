"""配置档安装与列表、配置读写、投递目录校验（P0-102、P0-100、P0-105、P0-110、P1-061）。

集成层连真身：真文件、真命令、真 SQLite（ADR-0001）。
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import pytest
from typer.testing import CliRunner

from museloop.cli.main import app

pytestmark = pytest.mark.integration

runner = CliRunner()

仓库根 = Path(__file__).resolve().parents[2]


def _跑(argv: list[str]) -> subprocess.CompletedProcess:
    """真起一个子进程跑 museloop 命令。"""
    return subprocess.run(
        [sys.executable, "-m", "museloop", *argv],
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


@pytest.fixture()
def 状态根(tmp_path) -> Path:
    根 = tmp_path / "状态"
    根.mkdir()
    return 根


@pytest.fixture()
def 配置档(tmp_path) -> Path:
    """一个合法的配置档文件。"""
    源 = tmp_path / "审查.json"
    源.write_text(
        json.dumps(
            {
                "name": "审查",
                "version": "1.0",
                "category": "代码",
                "description": "审一遍改动",
            },
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    return 源


# --- P0-102：装完配置档出现在本地列表并可校验通过 ---


def test_install后配置档出现在本地列表(状态根, 配置档):
    结果 = runner.invoke(
        app, ["--运行时根", str(状态根), "install", str(配置档)]
    )

    assert 结果.exit_code == 0, 结果.output
    列表 = runner.invoke(app, ["--运行时根", str(状态根), "profile", "list"])
    assert 列表.exit_code == 0
    assert "审查" in 列表.output


def test_install装完的文件落在配置档目录(状态根, 配置档):
    runner.invoke(app, ["--运行时根", str(状态根), "install", str(配置档)])

    assert (状态根 / "profiles" / "审查.json").is_file()


def test_装完的合法配置档校验通过(状态根, 配置档):
    """可校验通过：没有非法字段。"""
    runner.invoke(app, ["--运行时根", str(状态根), "install", str(配置档)])

    列表 = runner.invoke(app, ["--运行时根", str(状态根), "profile", "list"])

    assert "不可用" not in 列表.output


def test_重复安装同一个配置档要加强制(状态根, 配置档):
    runner.invoke(app, ["--运行时根", str(状态根), "install", str(配置档)])
    配置档.write_text(
        json.dumps({"name": "审查", "version": "2.0"}, ensure_ascii=False),
        encoding="utf-8",
    )

    第二次 = runner.invoke(
        app, ["--运行时根", str(状态根), "install", str(配置档)]
    )

    assert 第二次.exit_code != 0
    assert "--强制" in 第二次.output


def test_加强制后能覆盖安装(状态根, 配置档):
    runner.invoke(app, ["--运行时根", str(状态根), "install", str(配置档)])
    配置档.write_text(
        json.dumps({"name": "审查", "version": "2.0"}, ensure_ascii=False),
        encoding="utf-8",
    )

    结果 = runner.invoke(
        app, ["--运行时根", str(状态根), "install", str(配置档), "--强制"]
    )

    assert 结果.exit_code == 0
    装好的 = json.loads((状态根 / "profiles" / "审查.json").read_text(encoding="utf-8"))
    assert 装好的["version"] == "2.0"


def test_装不存在的配置档报错(状态根):
    结果 = runner.invoke(
        app, ["--运行时根", str(状态根), "install", "/根本不存在/配置档.json"]
    )

    assert 结果.exit_code != 0
    assert "找不到" in 结果.output


# --- P1-061：profile list 列出已装配置档并指出非法字段 ---


def test_profile_list能列出已装配置档(状态根, 配置档):
    runner.invoke(app, ["--运行时根", str(状态根), "install", str(配置档)])

    结果 = runner.invoke(app, ["--运行时根", str(状态根), "profile", "list"])

    assert 结果.exit_code == 0
    assert "审查" in 结果.output
    assert "代码" in 结果.output


def test_profile_list指出非法字段(状态根, tmp_path):
    残缺 = tmp_path / "残缺.json"
    残缺.write_text(json.dumps({"name": "残缺"}, ensure_ascii=False), encoding="utf-8")
    runner.invoke(app, ["--运行时根", str(状态根), "install", str(残缺)])

    结果 = runner.invoke(app, ["--运行时根", str(状态根), "profile", "list"])

    assert "残缺" in 结果.output
    assert "非法字段" in 结果.output
    assert "version" in 结果.output


def test_profile_list在还没装配置档时说清楚(状态根):
    结果 = runner.invoke(app, ["--运行时根", str(状态根), "profile", "list"])

    assert 结果.exit_code == 0
    assert "还没装任何配置档" in 结果.output


# --- P0-100：改完后端配置后重启服务端仍按此后端工作 ---


def test_改完配置重启后仍然生效(状态根):
    """配置每次都从磁盘读，重启后读到的是新值。"""
    第一次 = runner.invoke(
        app, ["--运行时根", str(状态根), "config", "set", "终端后端", "herdr-core"]
    )
    assert 第一次.exit_code == 0

    重启后 = runner.invoke(
        app, ["--运行时根", str(状态根), "config", "get", "终端后端"]
    )

    assert 重启后.exit_code == 0
    assert "herdr-core" in 重启后.output


def test_改配置在真进程重启后仍生效(状态根):
    """真起子进程改配置，另一个真子进程读到的是新值。"""
    改完 = _跑(
        ["--运行时根", str(状态根), "config", "set", "服务端口", "9123"]
    )
    assert 改完.returncode == 0, 改完.stderr

    读出 = _跑(["--运行时根", str(状态根), "config", "get", "服务端口"])

    assert 读出.returncode == 0
    assert "9123" in 读出.stdout


def test_config_list列出全部配置项(状态根):
    结果 = runner.invoke(app, ["--运行时根", str(状态根), "config", "list"])

    assert 结果.exit_code == 0
    assert "终端后端" in 结果.output
    assert "服务端口" in 结果.output
    assert "可用" in 结果.output


# --- P0-105：旧格式配置文件迁移 ---


def test_旧格式配置文件能被迁移读入(状态根):
    (状态根 / "config.json").write_text(
        json.dumps({"host": "0.0.0.0", "port": 9123}), encoding="utf-8"
    )

    结果 = runner.invoke(app, ["--运行时根", str(状态根), "config", "migrate"])

    assert 结果.exit_code == 0
    assert "迁移" in 结果.output
    读出 = runner.invoke(app, ["--运行时根", str(状态根), "config", "get", "服务主机"])
    assert "0.0.0.0" in 读出.output


# --- P0-110：非法投递目录被拒 ---


def test_非法投递目录被拒(状态根, monkeypatch):
    """投递账本目录落在状态根里必须被拒。"""
    monkeypatch.setenv("MUSELOOP_DELIVERY_JOURNAL_DIR", str(状态根 / "账本"))

    结果 = runner.invoke(app, ["--运行时根", str(状态根), "config", "path"])

    assert "不可用" in 结果.output
    assert "状态根目录之外" in 结果.output


def test_投递目录在状态根之外时能定出来(状态根, monkeypatch):
    monkeypatch.setenv("MUSELOOP_DELIVERY_JOURNAL_DIR", str(状态根.parent / "账本"))

    结果 = runner.invoke(app, ["--运行时根", str(状态根), "config", "path"])

    assert 结果.exit_code == 0
    assert "账本" in 结果.output
