"""生成与校验的命令行入口。

入口只是把 ``generator`` 的能力接到命令行上，测试入口的退出码与中文输出。
"""

from __future__ import annotations

from museloop.verify.__main__ import main

规格样例 = """# 规格

| 编号 | 域 | 白话说明 | 来源 | 上游条目 | 借鉴自(上游:行) | 规模 | 验收方式 | 你的选择 |
|---|---|---|---|---|---|---|---|---|
| P0-001 | 派工与协作 | 把任务派给新终端 | CAO | CA-A03 | CAO x.py:1 | XL | 派工后终端被创建 | 留 |
"""


def test_生成动作建出登记项(tmp_path, capsys):
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"

    退出码 = main(["生成", "--规格表", str(规格), "--登记目录", str(目录)])

    assert 退出码 == 0
    assert "新生成 1 条" in capsys.readouterr().out
    assert (目录 / "P0-001.yaml").exists()


def test_校验一致时退出码为零(tmp_path, capsys):
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"
    main(["生成", "--规格表", str(规格), "--登记目录", str(目录)])
    capsys.readouterr()

    退出码 = main(["校验", "--规格表", str(规格), "--登记目录", str(目录)])

    assert 退出码 == 0
    assert "一一对应" in capsys.readouterr().out


def test_登记项缺验收命令时校验失败(tmp_path, capsys):
    """P0-095：新增功能必须同时登记验收命令，缺失则检查失败。"""
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"
    main(["生成", "--规格表", str(规格), "--登记目录", str(目录)])
    (目录 / "P0-001.yaml").write_text(
        "编号: P0-001\n需求: 缺了验收命令\n批次: 第一批\n依赖: []\n",
        encoding="utf-8",
    )
    capsys.readouterr()

    退出码 = main(["校验", "--规格表", str(规格), "--登记目录", str(目录)])

    assert 退出码 == 1
    输出 = capsys.readouterr().out
    assert "不合规" in 输出
    assert "验收命令" in 输出


def test_校验不一致时退出码非零(tmp_path, capsys):
    规格 = tmp_path / "功能规格.md"
    规格.write_text(规格样例, encoding="utf-8")
    目录 = tmp_path / "features"
    main(["生成", "--规格表", str(规格), "--登记目录", str(目录)])
    (目录 / "P0-001.yaml").unlink()
    capsys.readouterr()

    退出码 = main(["校验", "--规格表", str(规格), "--登记目录", str(目录)])

    assert 退出码 == 1
    assert "不一致" in capsys.readouterr().out


def test_规格表读不出来时退出码非零(tmp_path, capsys):
    退出码 = main(
        ["校验", "--规格表", str(tmp_path / "没有.md"), "--登记目录", str(tmp_path / "features")]
    )

    assert 退出码 == 1
    assert "出错" in capsys.readouterr().err


def test_仓库里真规格表与真登记目录一致():
    """这条守住规格 6.1：登记项与规格表一一对应。"""
    from pathlib import Path

    仓库根 = Path(__file__).resolve().parents[2]

    退出码 = main(
        [
            "校验",
            "--规格表",
            str(仓库根 / "docs" / "功能规格-P0.md"),
            "--登记目录",
            str(仓库根 / "features"),
        ]
    )

    assert 退出码 == 0
