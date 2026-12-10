"""状态根目录与各类路径（P0-035、P0-104、P0-110）。

状态根目录是一个可整体搬迁的目录树：数据库、日志、管道、锁、智能体目录、
配置档、交给编程助手的环境变量文件都在它下面。改了 ``MUSELOOP_HOME``
环境变量，全部落点跟着换。

目录布局照上游 CAO 的 ``constants.py`` 约定（功能规格 P0-035 的追溯来源）：
``db/``、``logs/``、``logs/terminal/``、``fifos/``、``locks/``、
``agent-store/``、``agent-context/``。
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

HOME_ENV_VAR = "MUSELOOP_HOME"
REGISTRY_ENV_VAR = "MUSELOOP_REGISTRY"
JOURNAL_ENV_VAR = "MUSELOOP_DELIVERY_JOURNAL_DIR"

DEFAULT_ROOT_NAME = ".museloop"
DATABASE_FILENAME = "museloop.db"
SETTINGS_FILENAME = "settings.json"
LEGACY_SETTINGS_FILENAME = "config.json"
REGISTRY_FILENAME = "registry.json"
ENV_FILENAME = ".env"
SERVER_LOCK_FILENAME = "server.lock"


class PathError(Exception):
    """路径不合法。"""


@dataclass(frozen=True)
class StatePaths:
    """状态根目录下的各类路径。"""

    root: Path

    @property
    def database(self) -> Path:
        """主状态库文件。"""
        return self.db_dir / DATABASE_FILENAME

    @property
    def db_dir(self) -> Path:
        return self.root / "db"

    @property
    def logs_dir(self) -> Path:
        """服务日志目录。"""
        return self.root / "logs"

    @property
    def terminal_logs_dir(self) -> Path:
        """每个终端的输出日志目录。"""
        return self.logs_dir / "terminal"

    @property
    def pipes_dir(self) -> Path:
        """命名管道目录，供终端输出流使用。"""
        return self.root / "fifos"

    @property
    def locks_dir(self) -> Path:
        """旁路锁目录。"""
        return self.root / "locks"

    @property
    def server_lock_file(self) -> Path:
        """服务独占锁。同一状态根只允许一个服务进程。"""
        return self.locks_dir / SERVER_LOCK_FILENAME

    @property
    def agents_dir(self) -> Path:
        """智能体档案目录。"""
        return self.root / "agent-store"

    @property
    def agent_context_dir(self) -> Path:
        """会话间共享的智能体上下文目录。"""
        return self.root / "agent-context"

    @property
    def profiles_dir(self) -> Path:
        """已安装配置档的落盘位置。"""
        return self.root / "profiles"

    @property
    def settings_file(self) -> Path:
        """统一配置文件。"""
        return self.root / SETTINGS_FILENAME

    @property
    def legacy_settings_file(self) -> Path:
        """旧格式配置文件，迁移进统一配置文件后保留在原地。"""
        return self.root / LEGACY_SETTINGS_FILENAME

    @property
    def registry_file(self) -> Path:
        """全局注册表文件。"""
        return self.root / REGISTRY_FILENAME

    @property
    def env_file(self) -> Path:
        """托管给编程助手的环境变量文件。"""
        return self.root / ENV_FILENAME

    def all_dirs(self) -> list[Path]:
        """初始化时要建出的全部目录。"""
        return [
            self.root,
            self.db_dir,
            self.logs_dir,
            self.terminal_logs_dir,
            self.pipes_dir,
            self.locks_dir,
            self.agents_dir,
            self.agent_context_dir,
            self.profiles_dir,
        ]

    def ensure_dirs(self) -> None:
        """建出全部目录，并收紧状态根权限。"""
        for directory in self.all_dirs():
            directory.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(self.root, 0o700)
        except OSError:
            # 有些文件系统不支持改权限，不影响使用。
            pass


def default_state_root() -> Path:
    """默认状态根目录：`~/.museloop`。"""
    return Path.home() / DEFAULT_ROOT_NAME


def resolve_state_root(
    runtime_root: str | os.PathLike[str] | None = None,
    env: dict[str, str] | None = None,
) -> Path:
    """定出状态根目录。

    优先级：命令行 `--运行时根` > 环境变量 `MUSELOOP_HOME` > 默认 `~/.museloop`。
    """
    environ = os.environ if env is None else env
    candidate = runtime_root or environ.get(HOME_ENV_VAR)
    if not candidate:
        return default_state_root()
    path = Path(candidate).expanduser()
    if not path.is_absolute():
        raise PathError(f"状态根目录必须是绝对路径：{candidate}")
    return path.absolute()


def resolve_registry(
    registry: str | os.PathLike[str] | None = None,
    env: dict[str, str] | None = None,
    state_root: Path | None = None,
) -> Path:
    """定出注册表文件位置。"""
    environ = os.environ if env is None else env
    candidate = registry or environ.get(REGISTRY_ENV_VAR)
    if candidate:
        return Path(candidate).expanduser().absolute()
    root = state_root if state_root is not None else resolve_state_root(env=environ)
    return root / REGISTRY_FILENAME


def resolve_journal_dir(
    journal_dir: str | os.PathLike[str] | None = None,
    env: dict[str, str] | None = None,
    state_root: Path | None = None,
) -> Path:
    """定出投递账本目录。

    必须在运行时快照之外 —— 不能落在状态根目录里面，
    否则「快照」会把账本一起卷走，账本就失去了独立留痕的意义。
    """
    environ = os.environ if env is None else env
    candidate = journal_dir or environ.get(JOURNAL_ENV_VAR)
    root = state_root if state_root is not None else resolve_state_root(env=environ)
    path = Path(candidate).expanduser() if candidate else root.parent / f"{root.name}-journal"
    if not path.is_absolute():
        raise PathError(f"投递账本目录必须是绝对路径：{path}")
    path = path.absolute()
    if path == root or root in path.parents:
        raise PathError(f"投递账本目录必须在状态根目录之外：{path}")
    return path


def state_paths(
    runtime_root: str | os.PathLike[str] | None = None,
    env: dict[str, str] | None = None,
) -> StatePaths:
    """取状态根目录下的全部路径。"""
    return StatePaths(resolve_state_root(runtime_root, env))
