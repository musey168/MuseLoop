"""状态根目录与各类路径（P0-035、P0-104、P0-110）。

状态根目录是一个可整体搬迁的目录树：数据库、日志、管道、锁、配置档、
交给编程助手的环境变量文件都在它下面。改了 `MUSELOOP_HOME` 环境变量，
全部落点跟着换。
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

运行时根环境变量 = "MUSELOOP_HOME"
注册表环境变量 = "MUSELOOP_REGISTRY"
投递账本环境变量 = "MUSELOOP_DELIVERY_JOURNAL_DIR"

默认状态根名 = ".museloop"
默认数据库名 = "museloop.db"
默认配置文件名 = "settings.json"
默认注册表名 = "registry.json"
默认环境变量文件名 = ".env"


class 路径错误(Exception):
    """路径不合法。"""


@dataclass(frozen=True)
class 状态路径:
    """状态根目录下的各类路径。"""

    根目录: Path

    @property
    def 数据库(self) -> Path:
        """主状态库文件。"""
        return self.根目录 / "db" / 默认数据库名

    @property
    def 数据库目录(self) -> Path:
        return self.根目录 / "db"

    @property
    def 日志目录(self) -> Path:
        """服务日志目录。"""
        return self.根目录 / "logs"

    @property
    def 终端日志目录(self) -> Path:
        """每个终端的输出日志目录。"""
        return self.根目录 / "logs" / "terminal"

    @property
    def 管道目录(self) -> Path:
        """命名管道目录，供终端输出流使用。"""
        return self.根目录 / "pipes"

    @property
    def 锁目录(self) -> Path:
        """旁路锁目录。"""
        return self.根目录 / "locks"

    @property
    def 服务锁文件(self) -> Path:
        """服务独占锁。同一状态根只允许一个服务进程。"""
        return self.锁目录 / "server.lock"

    @property
    def 智能体目录(self) -> Path:
        """智能体档案目录。"""
        return self.根目录 / "agents"

    @property
    def 智能体上下文目录(self) -> Path:
        """会话间共享的智能体上下文目录。"""
        return self.根目录 / "agent-context"

    @property
    def 配置档目录(self) -> Path:
        """已安装配置档的落盘位置。"""
        return self.根目录 / "profiles"

    @property
    def 配置文件(self) -> Path:
        """统一配置文件。"""
        return self.根目录 / 默认配置文件名

    @property
    def 旧配置文件(self) -> Path:
        """旧格式配置文件，迁移进统一配置文件后保留在原地。"""
        return self.根目录 / "config.json"

    @property
    def 注册表文件(self) -> Path:
        """全局注册表文件。"""
        return self.根目录 / 默认注册表名

    @property
    def 环境变量文件(self) -> Path:
        """托管给编程助手的环境变量文件。"""
        return self.根目录 / 默认环境变量文件名

    def 全部目录(self) -> list[Path]:
        """初始化时要建出的全部目录。"""
        return [
            self.根目录,
            self.数据库目录,
            self.日志目录,
            self.终端日志目录,
            self.管道目录,
            self.锁目录,
            self.智能体目录,
            self.智能体上下文目录,
            self.配置档目录,
        ]

    def 建目录(self) -> None:
        """建出全部目录，并收紧状态根权限。"""
        for 目录 in self.全部目录():
            目录.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(self.根目录, 0o700)
        except OSError:
            # 有些文件系统不支持改权限，不影响使用。
            pass


def 默认状态根() -> Path:
    """默认状态根目录：`~/.museloop`。"""
    return Path.home() / 默认状态根名


def 解析状态根(
    运行时根: str | os.PathLike[str] | None = None,
    环境: dict[str, str] | None = None,
) -> Path:
    """定出状态根目录。

    优先级：命令行 `--运行时根` > 环境变量 `MUSELOOP_HOME` > 默认 `~/.museloop`。
    """
    取环境 = os.environ if 环境 is None else 环境
    候选 = 运行时根 if 运行时根 else 取环境.get(运行时根环境变量)
    if not 候选:
        return 默认状态根()
    路径 = Path(候选).expanduser()
    if not 路径.is_absolute():
        raise 路径错误(f"状态根目录必须是绝对路径：{候选}")
    return 路径.absolute()


def 解析注册表(
    注册表: str | os.PathLike[str] | None = None,
    环境: dict[str, str] | None = None,
    状态根: Path | None = None,
) -> Path:
    """定出注册表文件位置。"""
    取环境 = os.environ if 环境 is None else 环境
    候选 = 注册表 if 注册表 else 取环境.get(注册表环境变量)
    if 候选:
        return Path(候选).expanduser().absolute()
    根 = 状态根 if 状态根 is not None else 解析状态根(环境=取环境)
    return 根 / 默认注册表名


def 解析投递账本目录(
    账本目录: str | os.PathLike[str] | None = None,
    环境: dict[str, str] | None = None,
    状态根: Path | None = None,
) -> Path:
    """定出投递账本目录。

    必须在运行时快照之外 —— 不能落在状态根目录里面，
    否则「快照」会把账本一起卷走，账本就失去了独立留痕的意义。
    """
    取环境 = os.environ if 环境 is None else 环境
    候选 = 账本目录 if 账本目录 else 取环境.get(投递账本环境变量)
    根目录 = 状态根 if 状态根 is not None else 解析状态根(环境=取环境)
    根 = Path(候选).expanduser() if 候选 else 根目录.parent / f"{根目录.name}-journal"
    if not 根.is_absolute():
        raise 路径错误(f"投递账本目录必须是绝对路径：{根}")
    根 = 根.absolute()
    if 根 == 根目录 or 根目录 in 根.parents:
        raise 路径错误(f"投递账本目录必须在状态根目录之外：{根}")
    return 根


def 取状态路径(
    运行时根: str | os.PathLike[str] | None = None,
    环境: dict[str, str] | None = None,
) -> 状态路径:
    """取状态根目录下的全部路径。"""
    return 状态路径(解析状态根(运行时根, 环境))
