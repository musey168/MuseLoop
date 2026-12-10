"""验证树：依赖 → 契约 → 用例三层（P0-092）。

规格 6.4 的形状：每个外部依赖一份契约文件，契约条目挂在功能登记项下，
叶子标出挂了哪些功能编号。

契约文件本身归 T25（``tests/contract/``）。本模块只负责把契约与登记项拼成树并打印。
"""

from __future__ import annotations

from pathlib import Path

# 契约文件放哪（相对仓库根）
CONTRACT_DIR = Path("tests/contract")


def _load_contracts(contract_dir: Path) -> list[dict]:
    """读契约文件。每个文件一个依赖，契约条目是文件里的列表。"""
    契约表: list[dict] = []
    if not contract_dir.is_dir():
        return 契约表
    for 路径 in sorted(contract_dir.glob("*.yaml")):
        try:
            import yaml

            内容 = yaml.safe_load(路径.read_text(encoding="utf-8"))
        except Exception:
            continue
        if not isinstance(内容, dict):
            continue
        依赖 = 内容.get("依赖") or 路径.stem
        条目 = 内容.get("契约") or []
        契约表.append({"依赖": 依赖, "契约": 条目})
    return 契约表


def _features_by_contract(contract_dir: Path, features: dict) -> dict[str, list[str]]:
    """看每条契约挂哪些功能编号：按功能编号与契约文件同名来找。"""
    挂载: dict[str, list[str]] = {}
    if not contract_dir.is_dir():
        return 挂载
    for 依赖, 条目表 in _load_contracts(contract_dir):
        for 条目 in 条目表:
            键 = 条目.get("键") if isinstance(条目, dict) else 条目
            if not 键:
                continue
            编号表 = _declared_codes(条目, features)
            if 编号表:
                挂载.setdefault(str(键), []).extend(编号表)
    return 挂载


def _declared_codes(条目, features: dict) -> list[str]:
    """契约条目声明的功能编号。

    契约条目用 ``功能`` 字段声明它覆盖哪几条功能；
    键本身是功能编号时（老写法）也认。
    """
    if isinstance(条目, dict):
        声明 = 条目.get("功能")
        if isinstance(声明, list):
            return sorted({str(编号) for 编号 in 声明 if str(编号) in features})
        if isinstance(声明, str) and 声明:
            return sorted({编号 for 编号 in 声明.split() if 编号 in features})
    键 = 条目.get("键") if isinstance(条目, dict) else 条目
    if 键 and str(键) in features:
        return [str(键)]
    return []


def build_tree(features: dict, contract_dir: Path | None = None) -> dict:
    """拼出「依赖 → 契约 → 用例」三层树。"""
    contract_dir = Path(contract_dir) if contract_dir else CONTRACT_DIR
    契约表 = _load_contracts(contract_dir)
    挂载 = _features_by_contract(contract_dir, features)

    依赖表: list[dict] = []
    for 依赖项 in 契约表:
        叶子表 = []
        for 契约项 in 依赖项["契约"]:
            键 = 契约项.get("键") if isinstance(契约项, dict) else 契约项
            说明 = 契约项.get("说明", "") if isinstance(契约项, dict) else ""
            编号表 = _declared_codes(契约项, features)
            叶子表.append(
                {
                    "用例": 键,
                    "说明": 说明,
                    "功能编号": 编号表 or sorted(挂载.get(str(键), [])),
                }
            )
        依赖表.append({"依赖": 依赖项["依赖"], "叶子": 叶子表})

    依赖表.sort(key=lambda x: x["依赖"])
    return {
        "依赖": [项["依赖"] for 项 in 依赖表],
        "契约": 依赖表,
        "功能依赖": _feature_dependencies(features),
    }


def _feature_dependencies(features: dict) -> list[dict]:
    """功能之间的依赖：谁要先跑才能跑谁。"""
    表: list[dict] = []
    for code in sorted(features):
        前置 = features[code].get("依赖") or []
        if not 前置:
            continue
        表.append({"功能": code, "前置": list(前置)})
    return 表


def render_tree(tree: dict) -> str:
    """把树渲染成中文文本。"""
    行表: list[str] = ["验证树（依赖 → 契约 → 用例）"]
    if not tree["契约"]:
        行表.append("  （还没有契约文件，契约层归 T25）")

    for 依赖项 in tree["契约"]:
        行表.append("{}".format(依赖项["依赖"]))
        for 叶子 in 依赖项["叶子"]:
            编号 = "、".join(叶子["功能编号"]) if 叶子["功能编号"] else "未挂功能"
            说明 = "（{}）".format(叶子["说明"]) if 叶子["说明"] else ""
            行表.append("  ├─ {} {}{}".format(叶子["用例"], 说明, 编号))

    if tree.get("功能依赖"):
        行表.append("功能依赖（前置 → 功能）")
        for 项 in tree["功能依赖"]:
            行表.append("  {} → {}".format("、".join(项["前置"]), 项["功能"]))
    return "\n".join(行表)
