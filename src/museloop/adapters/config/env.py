"""交给编程助手的环境变量（P1-060）。

变量存在状态根目录下的 `.env` 文件里。museloop 拉起编程助手时把这份变量
拼进子进程的环境，被拉起的进程里就能读到。
"""

from __future__ import annotations

import os
from pathlib import Path

from museloop.paths import 状态路径


class 环境变量错误(Exception):
    """环境变量名或值不合法。"""


def 校验键(键: str) -> None:
    """环境变量名只能用字母、数字与下划线，且不能以数字开头。"""
    if not 键:
        raise 环境变量错误("环境变量名不能为空")
    if not all(字符.isalnum() or 字符 == "_" for 字符 in 键):
        raise 环境变量错误(f"环境变量名只能含字母、数字与下划线：{键}")
    if 键[0].isdigit():
        raise 环境变量错误(f"环境变量名不能以数字开头：{键}")


def 读环境变量(路径: 状态路径) -> dict[str, str]:
    """读出托管的环境变量。"""
    文件 = 路径.环境变量文件
    if not 文件.exists():
        return {}
    结果: dict[str, str] = {}
    for 行 in 文件.read_text(encoding="utf-8").splitlines():
        文本 = 行.strip()
        if not 文本 or 文本.startswith("#"):
            continue
        if "=" not in 文本:
            continue
        键, 值 = 文本.split("=", 1)
        结果[键.strip()] = _去引号(值.strip())
    return 结果


def 写环境变量(路径: 状态路径, 变量: dict[str, str]) -> None:
    """整体写出托管的环境变量。"""
    for 键 in 变量:
        校验键(键)
    文件 = 路径.环境变量文件
    文件.parent.mkdir(parents=True, exist_ok=True)
    内容 = "".join(f"{键}={变量[键]}\n" for 键 in sorted(变量))
    临时 = 文件.with_suffix(".env.tmp")
    临时.write_text(内容, encoding="utf-8")
    临时.replace(文件)


def 设环境变量(路径: 状态路径, 键: str, 值: str) -> None:
    """写一个环境变量。"""
    校验键(键)
    变量 = 读环境变量(路径)
    变量[键] = 值
    写环境变量(路径, 变量)


def 删环境变量(路径: 状态路径, 键: str) -> bool:
    """删一个环境变量。返回是否真删掉了。"""
    变量 = 读环境变量(路径)
    if 键 not in 变量:
        return False
    del 变量[键]
    写环境变量(路径, 变量)
    return True


def 拼进进程环境(路径: 状态路径, 基础环境: dict[str, str] | None = None) -> dict[str, str]:
    """把托管的环境变量拼进子进程环境。

    宿主已有同名变量优先 —— museloop 只补必要的，不覆盖宿主配置。
    """
    环境 = dict(os.environ if 基础环境 is None else 基础环境)
    for 键, 值 in 读环境变量(路径).items():
        环境.setdefault(键, 值)
    return 环境


def _去引号(值: str) -> str:
    """去掉值外面的一层引号。"""
    if len(值) >= 2 and 值[0] == 值[-1] and 值[0] in {"'", '"'}:
        return 值[1:-1]
    return 值


def 环境变量文件路径(路径: 状态路径) -> Path:
    """托管环境变量文件的位置。"""
    return 路径.环境变量文件
