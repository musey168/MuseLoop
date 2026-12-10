"""验收命令约定：一条功能一句命令，退出码就是结论（P0-096）。

纯逻辑：命令怎么解析、怎么跑、结论怎么定。跑的是真命令，不写桩后端。
"""

from __future__ import annotations

import sys

import pytest

from museloop.verify.runner import (
    CommandRunner,
    RunResult,
    parse_command,
)


def test_命令按空白拆成程序与参数():
    程序, 参数 = parse_command("museloop verify feature P0-095")

    assert 程序 == "museloop"
    assert 参数 == ["verify", "feature", "P0-095"]


def test_空命令报中文错():
    with pytest.raises(ValueError) as failure:
        parse_command("   ")

    assert "验收命令" in str(failure.value)


def test_退出码为零算通过():
    runner = CommandRunner()

    result = runner.run(f"{sys.executable} -c pass")

    assert isinstance(result, RunResult)
    assert result.exit_code == 0
    assert result.status == "通过"


def test_退出码非零算失败():
    runner = CommandRunner()

    result = runner.run(f'{sys.executable} -c "raise SystemExit(3)"')

    assert result.exit_code == 3
    assert result.status == "失败"


def test_失败时把原因记下来():
    runner = CommandRunner()

    result = runner.run(f'{sys.executable} -c "print(\'这是失败原因\'); raise SystemExit(2)"')

    assert result.status == "失败"
    assert "这是失败原因" in result.output


def test_命令不存在算失败并说明原因():
    runner = CommandRunner()

    result = runner.run("museloop-绝对不存在的命令-xyz")

    assert result.status == "失败"
    assert result.exit_code != 0
    assert result.reason


def test_记录耗时():
    runner = CommandRunner()

    result = runner.run(f"{sys.executable} -c pass")

    assert result.duration_ms >= 0


def test_跑命令用当前解释器不依赖外部环境(tmp_path):
    脚本 = tmp_path / "标记.py"
    脚本.write_text("print('跑起来了')\n", encoding="utf-8")
    runner = CommandRunner()

    result = runner.run(f"{sys.executable} {脚本}")

    assert result.status == "通过"
    assert "跑起来了" in result.output


def test_命令里的python占位符换成本解释器():
    runner = CommandRunner()

    result = runner.run("{python} -c pass")

    assert result.status == "通过"


def test_占位符替换后命令仍然记着原文():
    runner = CommandRunner()

    result = runner.run("{python} -c pass")

    assert result.command == "{python} -c pass"


def test_带管道的命令按管道跑():
    runner = CommandRunner()

    result = runner.run('printf "真身活着" | grep -q "真身活着"')

    assert result.status == "通过"


def test_带管道的命令失败时报原因():
    runner = CommandRunner()

    result = runner.run('printf "活着" | grep -q "死了"')

    assert result.status == "失败"
    assert result.exit_code != 0
