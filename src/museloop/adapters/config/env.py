"""交给编程助手的环境变量（P1-060）。

变量存在状态根目录下的 `.env` 文件里。museloop 拉起编程助手时把这份变量
拼进子进程的环境，被拉起的进程里就能读到。
"""

from __future__ import annotations

import os
from pathlib import Path

from museloop.paths import StatePaths


class EnvError(Exception):
    """环境变量名或值不合法。"""


def validate_key(key: str) -> None:
    """环境变量名只能用字母、数字与下划线，且不能以数字开头。"""
    if not key:
        raise EnvError("环境变量名不能为空")
    if not all(char.isascii() and (char.isalnum() or char == "_") for char in key):
        raise EnvError(f"环境变量名只能含字母、数字与下划线：{key}")
    if key[0].isdigit():
        raise EnvError(f"环境变量名不能以数字开头：{key}")


def read_env(paths: StatePaths) -> dict[str, str]:
    """读出托管的环境变量。"""
    file = paths.env_file
    if not file.exists():
        return {}
    result: dict[str, str] = {}
    for line in file.read_text(encoding="utf-8").splitlines():
        text = line.strip()
        if not text or text.startswith("#"):
            continue
        if "=" not in text:
            continue
        key, value = text.split("=", 1)
        result[key.strip()] = _strip_quotes(value.strip())
    return result


def write_env(paths: StatePaths, variables: dict[str, str]) -> None:
    """整体写出托管的环境变量。"""
    for key in variables:
        validate_key(key)
    file = paths.env_file
    file.parent.mkdir(parents=True, exist_ok=True)
    content = "".join(f"{key}={variables[key]}\n" for key in sorted(variables))
    temp = file.with_suffix(".env.tmp")
    temp.write_text(content, encoding="utf-8")
    temp.replace(file)


def set_env(paths: StatePaths, key: str, value: str) -> None:
    """写一个环境变量。"""
    validate_key(key)
    variables = read_env(paths)
    variables[key] = value
    write_env(paths, variables)


def unset_env(paths: StatePaths, key: str) -> bool:
    """删一个环境变量。返回是否真删掉了。"""
    variables = read_env(paths)
    if key not in variables:
        return False
    del variables[key]
    write_env(paths, variables)
    return True


def build_child_env(paths: StatePaths, base_env: dict[str, str] | None = None) -> dict[str, str]:
    """把托管的环境变量拼进子进程环境。

    宿主已有同名变量优先 —— museloop 只补必要的，不覆盖宿主配置。
    """
    environ = dict(os.environ if base_env is None else base_env)
    for key, value in read_env(paths).items():
        environ.setdefault(key, value)
    return environ


def _strip_quotes(value: str) -> str:
    """去掉值外面的一层引号。"""
    if len(value) >= 2 and value[0] == value[-1] and value[0] in {"'", '"'}:
        return value[1:-1]
    return value
