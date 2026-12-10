"""配置档的安装与列表（P0-102、P1-061）。

按 D-02 收窄：只做安装与列表。增删改查、校验、模板全不做。
"""

from __future__ import annotations

import hashlib
import json
import sqlite3
from dataclasses import dataclass
from pathlib import Path

from museloop.paths import StatePaths


class ProfileError(Exception):
    """配置档装不了或读不出来。"""


@dataclass(frozen=True)
class Profile:
    """一个已安装的配置档。"""

    name: str
    category: str
    version: str
    source: str
    path: str
    checksum: str
    manifest: dict
    invalid_fields: tuple[str, ...]

    @property
    def available(self) -> bool:
        return not self.invalid_fields


def install_profile(
    paths: StatePaths,
    source: str,
    *,
    force: bool = False,
) -> Profile:
    """按路径装一个配置档。"""
    src = Path(source).expanduser()
    if not src.is_absolute():
        raise ProfileError(f"配置档路径必须是绝对路径：{source}")
    if not src.is_file():
        raise ProfileError(f"找不到配置档文件：{source}")
    raw = src.read_bytes()
    try:
        manifest = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise ProfileError(f"配置档不是合法 JSON：{source}（{exc}）") from exc
    if not isinstance(manifest, dict):
        raise ProfileError(f"配置档顶层必须是对象：{source}")

    name = str(manifest.get("name") or src.stem)
    checksum = hashlib.sha256(raw).hexdigest()
    invalid_fields = _find_invalid_fields(manifest)

    target = paths.profiles_dir / f"{name}.json"
    if target.exists() and not force:
        installed_checksum = hashlib.sha256(target.read_bytes()).hexdigest()
        if installed_checksum != checksum:
            raise ProfileError(f"配置档「{name}」已安装且内容不同，要覆盖请加 --强制")
    paths.profiles_dir.mkdir(parents=True, exist_ok=True)
    target.write_bytes(raw)

    return Profile(
        name=name,
        category=str(manifest.get("category") or ""),
        version=str(manifest.get("version") or "1"),
        source="路径",
        path=str(target),
        checksum=checksum,
        manifest=manifest,
        invalid_fields=invalid_fields,
    )


def install_builtin_profile(paths: StatePaths, name: str) -> Profile:
    """按名称装一个内置配置档。"""
    builtin_dir = paths.profiles_dir / "内置"
    src = builtin_dir / f"{name}.json"
    if not src.is_file():
        raise ProfileError(f"没有名为「{name}」的内置配置档")
    return install_profile(paths, str(src))


def list_profiles(paths: StatePaths) -> list[Profile]:
    """列出全部已安装配置档。"""
    directory = paths.profiles_dir
    if not directory.is_dir():
        return []
    result: list[Profile] = []
    for file in sorted(directory.glob("*.json")):
        try:
            raw = file.read_bytes()
            manifest = json.loads(raw.decode("utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            result.append(
                Profile(
                    name=file.stem,
                    category="",
                    version="",
                    source="路径",
                    path=str(file),
                    checksum="",
                    manifest={},
                    invalid_fields=("文件读不出来",),
                )
            )
            continue
        result.append(
            Profile(
                name=str(manifest.get("name") or file.stem),
                category=str(manifest.get("category") or ""),
                version=str(manifest.get("version") or "1"),
                source="路径",
                path=str(file),
                checksum=hashlib.sha256(raw).hexdigest(),
                manifest=manifest if isinstance(manifest, dict) else {},
                invalid_fields=(
                    _find_invalid_fields(manifest)
                    if isinstance(manifest, dict)
                    else ("顶层不是对象",)
                ),
            )
        )
    return result


_REQUIRED_FIELDS = ("name", "version")
_KNOWN_FIELDS = frozenset(
    {"name", "version", "category", "provider", "description", "settings", "commands"}
)


def _find_invalid_fields(manifest: dict) -> tuple[str, ...]:
    """找出配置档里的非法字段。"""
    problems: list[str] = []
    for field in _REQUIRED_FIELDS:
        if field not in manifest:
            problems.append(f"缺必填字段「{field}」")
    for field in manifest:
        if field not in _KNOWN_FIELDS:
            problems.append(f"未知字段「{field}」")
    return tuple(problems)
