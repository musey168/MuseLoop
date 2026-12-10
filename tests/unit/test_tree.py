"""验证树：依赖 → 契约 → 用例三层（P0-092，做了加分）。

纯逻辑：树的形状与叶子挂哪些功能编号。
契约文件归 T25（``tests/contract/``），这里用临时目录喂给它。
"""

from __future__ import annotations

import pytest

from museloop.verify.tree import build_tree, render_tree


@pytest.fixture()
def 契约目录(tmp_path):
    目录 = tmp_path / "contract"
    目录.mkdir()
    (目录 / "herdr.yaml").write_text(
        "依赖: herdr-core\n"
        "契约:\n"
        "  - 键: 起会话\n"
        "    说明: 起一个终端会话\n"
        "  - 键: 读写流\n"
        "    说明: 读输出写输入\n",
        encoding="utf-8",
    )
    (目录 / "codex.yaml").write_text(
        "依赖: codex-cli\n"
        "契约:\n"
        "  - 键: 版本探测\n"
        "    说明: 读出版本号\n",
        encoding="utf-8",
    )
    return 目录


def test_树有三层(契约目录):
    树 = build_tree(features={}, contract_dir=契约目录)

    assert 树["依赖"] == ["codex-cli", "herdr-core"]
    assert 树["契约"][0]["依赖"] == "codex-cli"


def test_叶子挂着功能编号(契约目录):
    树 = build_tree(
        features={"P0-016": {"验收命令": "museloop verify feature P0-016"}},
        contract_dir=契约目录,
    )

    叶子 = [叶子 for 依赖项 in 树["契约"] for 叶子 in 依赖项["叶子"]]
    assert 叶子
    assert all("功能编号" in 项 for 项 in 叶子)


def test_契约条目声明的功能编号挂到叶子上(tmp_path):
    """契约条目用「功能」字段声明它覆盖哪几条功能。"""
    目录 = tmp_path / "contract"
    目录.mkdir()
    (目录 / "herdr.yaml").write_text(
        "依赖: herdr-core\n"
        "契约:\n"
        "  - 键: 起会话\n"
        "    说明: 起一个终端会话\n"
        "    功能: [P0-016, P0-017]\n",
        encoding="utf-8",
    )

    树 = build_tree(
        features={"P0-016": {}, "P0-017": {}},
        contract_dir=目录,
    )

    叶子 = 树["契约"][0]["叶子"][0]
    assert 叶子["功能编号"] == ["P0-016", "P0-017"]


def test_没声明功能编号的叶子挂空(tmp_path):
    目录 = tmp_path / "contract"
    目录.mkdir()
    (目录 / "herdr.yaml").write_text(
        "依赖: herdr-core\n契约:\n  - 键: 起会话\n",
        encoding="utf-8",
    )

    树 = build_tree(features={"P0-016": {}}, contract_dir=目录)

    叶子 = 树["契约"][0]["叶子"][0]
    assert 叶子["功能编号"] == []


def test_渲染出中文的三层树(契约目录):
    文本 = render_tree(
        build_tree(
            features={"P0-016": {"验收命令": "museloop verify feature P0-016"}},
            contract_dir=契约目录,
        )
    )

    assert "herdr-core" in 文本
    assert "起会话" in 文本


def test_没有契约时也给空树(tmp_path):
    树 = build_tree(features={}, contract_dir=tmp_path / "空的")

    assert 树["依赖"] == []
    assert "验证树" in render_tree(树)


def test_契约目录不存在时不报错(tmp_path):
    树 = build_tree(features={}, contract_dir=tmp_path / "不存在")

    assert 树["依赖"] == []


def test_没有契约文件时先出功能依赖这一层(tmp_path):
    """契约文件归 T25，没到位时也要能看出功能之间的依赖。"""
    树 = build_tree(
        features={
            "P0-001": {"依赖": ["P0-095"]},
            "P0-095": {"依赖": []},
        },
        contract_dir=tmp_path / "没有契约",
    )

    assert 树["依赖"] == []
    assert 树["功能依赖"]
    assert 树["功能依赖"][0]["功能"] == "P0-001"
    assert 树["功能依赖"][0]["前置"] == ["P0-095"]


def test_有契约文件时功能依赖这层也在(tmp_path, 契约目录):
    树 = build_tree(
        features={"P0-001": {"依赖": ["P0-095"]}},
        contract_dir=契约目录,
    )

    assert 树["功能依赖"][0]["功能"] == "P0-001"
