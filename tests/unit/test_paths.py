"""状态根目录与路径解析（P0-035 的目录部分、P0-104、P0-110）。

单元层：纯逻辑，不碰外部依赖，路径全落在 pytest 的临时目录里。
"""

from __future__ import annotations

import pytest

from museloop.paths import (
    HOME_ENV_VAR,
    JOURNAL_ENV_VAR,
    PathError,
    StatePaths,
    default_state_root,
    resolve_journal_dir,
    resolve_registry,
    resolve_state_root,
    state_paths,
)

pytestmark = pytest.mark.unit


# --- P0-035：目录布局按约定出现 ---


def test_状态根目录下的目录按约定摆好(tmp_path):
    """CAO constants.py:173 的布局：库、日志、管道、锁、智能体目录。"""
    paths = state_paths(tmp_path)

    assert paths.db_dir == tmp_path / "db"
    assert paths.logs_dir == tmp_path / "logs"
    assert paths.terminal_logs_dir == tmp_path / "logs" / "terminal"
    assert paths.pipes_dir == tmp_path / "fifos"
    assert paths.locks_dir == tmp_path / "locks"
    assert paths.agents_dir == tmp_path / "agent-store"
    assert paths.agent_context_dir == tmp_path / "agent-context"
    assert paths.database == tmp_path / "db" / "museloop.db"
    assert paths.server_lock_file == tmp_path / "locks" / "server.lock"


def test_建目录后每个约定目录都在(tmp_path):
    paths = state_paths(tmp_path)

    paths.ensure_dirs()

    for directory in paths.all_dirs():
        assert directory.is_dir(), f"目录没建出来：{directory}"
    assert paths.terminal_logs_dir.is_dir()
    assert paths.profiles_dir.is_dir()


def test_重复建目录不会报错(tmp_path):
    paths = state_paths(tmp_path)

    paths.ensure_dirs()
    paths.ensure_dirs()

    assert paths.logs_dir.is_dir()


def test_状态根目录权限收紧到只有本人(tmp_path):
    """CAO 把 CAO_HOME_DIR 权限设 0o700，状态根同理。"""
    paths = state_paths(tmp_path)

    paths.ensure_dirs()

    assert paths.root.stat().st_mode & 0o777 == 0o700


# --- P0-104：状态根目录可用环境变量覆盖 ---


def test_改了环境变量数据目录跟着换(tmp_path):
    """MUSELOOP_HOME 一改，状态根与库文件都跟着换。"""
    env = {HOME_ENV_VAR: str(tmp_path / "新目录")}

    paths = state_paths(env=env)

    assert paths.root == tmp_path / "新目录"
    assert paths.database == tmp_path / "新目录" / "db" / "museloop.db"


def test_命令行给的运行时根压过环境变量(tmp_path):
    env = {HOME_ENV_VAR: str(tmp_path / "环境目录")}

    paths = state_paths(tmp_path / "命令目录", env=env)

    assert paths.root == tmp_path / "命令目录"


def test_没给环境变量时用默认家目录():
    assert resolve_state_root(env={}) == default_state_root()


def test_相对路径的状态根被拒():
    with pytest.raises(PathError) as 错:
        resolve_state_root("相对/路径", env={})

    assert "绝对路径" in str(错.value)


def test_注册表默认落在状态根目录下(tmp_path):
    paths = state_paths(tmp_path)

    assert resolve_registry(env={}, state_root=paths.root) == tmp_path / "registry.json"


def test_注册表能用环境变量改位置(tmp_path):
    env = {"MUSELOOP_REGISTRY": str(tmp_path / "别处.json")}

    assert resolve_registry(env=env, state_root=tmp_path) == tmp_path / "别处.json"


# --- P0-110：投递账本目录必须在状态根之外 ---


def test_投递账本目录落在状态根里被拒(tmp_path):
    """账本落在状态根里，运行时快照会把它一起卷走，独立留痕就没了。"""
    with pytest.raises(PathError) as 错:
        resolve_journal_dir(str(tmp_path / "账本"), state_root=tmp_path)

    assert "状态根目录之外" in str(错.value)


def test_投递账本目录等于状态根本身也被拒(tmp_path):
    with pytest.raises(PathError):
        resolve_journal_dir(str(tmp_path), state_root=tmp_path)


def test_投递账本目录在状态根之外就放行(tmp_path):
    账本 = tmp_path / "外面" / "账本"

    结果 = resolve_journal_dir(str(账本), state_root=tmp_path / "状态根")

    assert 结果 == 账本


def test_投递账本目录能用环境变量指定(tmp_path):
    env = {JOURNAL_ENV_VAR: str(tmp_path / "环境账本")}

    结果 = resolve_journal_dir(env=env, state_root=tmp_path / "状态根")

    assert 结果 == tmp_path / "环境账本"


def test_投递账本目录不是绝对路径被拒(tmp_path):
    with pytest.raises(PathError):
        resolve_journal_dir("相对账本", state_root=tmp_path)


# --- StatePaths 本身的形状 ---


def test_状态路径对象是冻结的(tmp_path):
    paths = StatePaths(tmp_path)

    with pytest.raises(Exception):
        paths.root = tmp_path / "别的"  # type: ignore[misc]
