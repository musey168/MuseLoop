"""登记项生成与一致性校验。

规格 6.1 要求「登记项与规格表一一对应」，这条靠脚本保证，不靠人手维护：
从 ``docs/功能规格-P0.md`` 的留项自动生成全部登记项骨架，
再校验「规格表的留项编号集合 == features/ 下的编号集合」，不一致就报错退出。
"""

from __future__ import annotations

import json
from pathlib import Path

import yaml

from museloop.verify.registry import RegistryError, load_registry
from museloop.verify.spec import SpecError, load_spec


class GeneratorError(Exception):
    """生成或校验不通过。"""


def render_entry(
    code: str,
    requirement: str,
    acceptance_command: str,
    batch: str,
    dependencies: list[str] | None = None,
) -> str:
    """渲染一个登记项的 YAML 文本。"""
    内容 = {
        "编号": code,
        "需求": requirement,
        "验收命令": acceptance_command,
        "批次": batch,
        "依赖": list(dependencies or []),
    }
    正文 = yaml.safe_dump(内容, allow_unicode=True, sort_keys=False, default_flow_style=False)
    return 正文


def _default_command(code: str) -> str:
    """占位验收命令。后面补真实验收命令时只改 YAML，不改代码。

    不能用 ``museloop verify feature <编号>``：那条命令会回头再跑本登记项，
    自己调自己没完没了。占位命令只报「还没写验收命令」，退出码非 0。
    """
    正文 = "import sys; print('功能 " + code + " 还没登记真实验收命令'); sys.exit(1)"
    return "{python} -c " + json.dumps(正文, ensure_ascii=False)


def generate_registry(spec_path: Path, target_dir: Path, overwrite: bool = False) -> int:
    """按规格表的留项生成登记项骨架。

    已存在的登记项默认不覆盖（人工改过的验收命令要保住）。
    返回新生成的数量。
    """
    try:
        规格表 = load_spec(spec_path)
    except SpecError as err:
        raise GeneratorError(str(err)) from err

    target_dir = Path(target_dir)
    target_dir.mkdir(parents=True, exist_ok=True)

    新生成 = 0
    for code, entry in 规格表.items():
        if not entry.retained:
            continue
        路径 = target_dir / "{}.yaml".format(code)
        if 路径.exists() and not overwrite:
            continue
        路径.write_text(
            render_entry(
                code=code,
                requirement=entry.title,
                acceptance_command=_default_command(code),
                batch=entry.batch,
            ),
            encoding="utf-8",
        )
        新生成 += 1
    return 新生成


def check_registry_matches_spec(spec_path: Path, target_dir: Path) -> list[str]:
    """校验登记项与规格表一一对应。

    返回差异清单，空列表表示一致。
    """
    try:
        规格表 = load_spec(spec_path)
    except SpecError as err:
        raise GeneratorError(str(err)) from err

    规格留项 = {code for code, entry in 规格表.items() if entry.retained}
    try:
        登记项 = load_registry(Path(target_dir))
    except RegistryError as err:
        return [str(err)]

    登记编号 = {entry.code for entry in 登记项}

    差异: list[str] = []
    for code in sorted(规格留项 - 登记编号):
        差异.append("规格表有 {}，登记目录里没有".format(code))
    for code in sorted(登记编号 - 规格留项):
        差异.append("登记目录有 {}，规格表里没有留这一条".format(code))
    return 差异


def check_registry_fields(target_dir: Path) -> list[str]:
    """校验登记项本身合不合规：缺验收命令等。

    返回问题清单，空列表表示全都合规。
    """
    from museloop.verify.check import 检查登记项

    try:
        问题表 = 检查登记项(Path(target_dir))
    except RegistryError as err:
        return [str(err)]
    return [str(项) for 项 in 问题表]
