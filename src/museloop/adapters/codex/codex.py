"""Codex CLI 编程助手的真身适配（P0-021 ~ P0-027、P1-004）。

事实依据（本机 codex-cli 0.175.0 实测，2026-12-10）：

- 主抽取路径是 `codex exec --json`：stdout 是 JSONL 事件流，含
  `thread.started` / `turn.started` / `item.*` / `turn.completed` / `turn.failed`。
- **必须把 stdin 接到 `DEVNULL`**：实测 stdin 是一条永远不关的管道时，
  codex 会等 stdin 读完再跑，整轮挂死（pytest 继承的 stdin 就是这种管道）。
- 成功判据（规格第 5.6 节）：退出码 0 + 有 `turn.completed` + 无 `type=="error"`
  的 item + 有 `agent_message` 的 `item.completed`。退出码 0 本身不算成功。
- 交互式 TUI 的输入框提示符是 `›`（U+203A），占位提示是
  `Ask Codex to do anything`；状态行里带会话号，进程退出时 stdout 末尾打印
  `Session ID: <会话号>`。
- 工具白名单在 Codex 侧的落地方式：
  - 内置工具用 `--disable <功能名>`（功能名见 `codex features list`），
    `codex doctor --json` 的 `enabled feature flags` 能直接读出开关结果；
    实测能关掉的：`shell_tool` / `view_image` / `sleep_tool` / `unified_exec_tty`；
    `unified_exec` 关不掉（仍在 flags 里）；
  - `web_search` 是配置项不是功能名：`tools.web_search` 是合法键，
    `tools.shell` / `tools.view_image` / `tools.apply_patch` 都不是合法键；
  - `apply_patch` 没有开关（`--disable apply_patch` 报 Unknown feature flag）；
  - MCP 工具用 `[mcp_servers.<名>] enabled_tools` / `disabled_tools`。
- MCP 配置用 `-c mcp_servers.<名>.<键>=<值>` 投递，stdio 服务给
  `command` + `args`，HTTP 服务给 `url`。
- **服务名必须是 ASCII**：实测服务名带非 ASCII 字符时，服务能起来，
  但工具进不了 codex 的工具检索索引，模型空转到超时。
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from dataclasses import dataclass
from pathlib import Path

from museloop.adapters.codex.contract import (
    McpDelivery,
    ProviderInfo,
    ToolPermission,
    宿主能力,
    激活包,
)

CODEX_BIN = "codex"

# 交互式 TUI 的输入框特征（实测 0.175.0）
输入提示符 = "›"
输入占位符 = "Ask Codex to do anything"
_输入框正则 = re.compile(
    rf"{re.escape(输入提示符)}|{re.escape(输入占位符)}"
)

# TUI 退出时打印的会话号行
会话号正则 = re.compile(r"Session ID:\s*([0-9a-fA-F-]{36})")
_通用会话号正则 = re.compile(
    r"\b([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b"
)

# MCP 服务名的合法形状：ASCII 字母、数字、下划线、连字符
_服务名正则 = re.compile(r"^[A-Za-z0-9_-]+$")

# 内置工具里真能用 `--disable` 关掉的功能名（实测 0.175.0：
# `codex doctor --json` 的 enabled feature flags 里这名字会消失）。
# `unified_exec` 关不掉（实测 disable 后仍在 flags 里），不在表内。
_内置功能名 = frozenset({"shell_tool", "view_image", "sleep_tool", "unified_exec_tty"})


class Codex失败(Exception):
    """Codex 跑出了不该有的结果。"""


class 服务名不合法(Codex失败):
    """MCP 服务名不合法，Codex 那边发现不了这个服务。"""


class 工具无法落地(Codex失败):
    """这个工具在 Codex 侧没有可用的开关。"""


@dataclass(frozen=True)
class Codex结果:
    """一轮 codex 执行的抽取结果。

    字段与 `docs/规格-v1.md` 第 5.6 节的失败底线一一对应。
    """

    退出码: int
    会话号: str | None
    最终答复: str | None
    事件: tuple[dict, ...] = ()
    错误: tuple[str, ...] = ()
    输出不完整: bool = False

    @property
    def 成功(self) -> bool:
        return (
            self.退出码 == 0
            and not self.错误
            and not self.输出不完整
            and self.最终答复 is not None
        )

    @property
    def 失败原因(self) -> str:
        if self.错误:
            return "；".join(self.错误)
        if self.输出不完整:
            return "输出不完整：这一轮没有拿到最终答复"
        if self.退出码 != 0:
            return f"执行失败：退出码 {self.退出码}"
        return ""


def 抽取事件(stdout: str) -> tuple[list[dict], list[str], str | None, bool]:
    """从 JSONL 事件流里抽最终答复、错误与「有没有 turn.completed」。

    这是规格第 5.6 节判定规则的唯一实现点。解析不了的行按「输出不可信」处理：
    记成错误，不当成结论。
    """
    事件: list[dict] = []
    错误: list[str] = []
    最终答复: str | None = None
    有回合完成 = False
    for 行 in stdout.splitlines():
        行 = 行.strip()
        if not 行:
            continue
        try:
            事件项 = json.loads(行)
        except json.JSONDecodeError:
            错误.append(f"事件流有解析不了的行：{行[:120]}")
            continue
        if not isinstance(事件项, dict):
            错误.append(f"事件流里有非对象行：{行[:120]}")
            continue
        事件.append(事件项)
        类型 = 事件项.get("type")
        if 类型 == "turn.completed":
            有回合完成 = True
        elif 类型 == "turn.failed":
            错误.append(str(事件项.get("error", {}).get("message", "回合失败")))
        elif 类型 == "error":
            错误.append(str(事件项.get("message", "事件流报错误")))
        elif 类型 == "item.completed":
            项 = 事件项.get("item", {})
            if 项.get("type") == "error":
                错误.append(str(项.get("message", "执行项报错")))
            elif 项.get("type") == "agent_message":
                最终答复 = str(项.get("text", ""))
    return 事件, 错误, 最终答复, 有回合完成


class CodexProvider:
    """Codex CLI 的编程助手实现。

    契约挂载点：登记信息 / 宿主类型 / 工具落地 / 投递MCP /
    生成激活包 / 能力探测。
    """

    名称 = "Codex CLI"
    宿主 = "codex"

    def __init__(self, 二进制: str = CODEX_BIN) -> None:
        self.二进制 = 二进制

    # ---- 挂载点 1：登记信息（P0-022）----

    def 登记信息(self) -> ProviderInfo:
        路径 = shutil.which(self.二进制)
        if 路径 is None:
            return ProviderInfo(名称=self.名称, 二进制=self.二进制, 是否已安装=False)
        return ProviderInfo(
            名称=self.名称,
            二进制=self.二进制,
            是否已安装=True,
            版本=self.读版本(),
        )

    def 读版本(self) -> str | None:
        完 = self._跑([self.二进制, "--version"], 超时秒=30)
        if 完 is None or 完.returncode != 0:
            return None
        return 完.stdout.strip() or None

    # ---- 挂载点 2：宿主类型（P0-027）----

    def 宿主类型(self) -> str:
        return self.宿主

    # ---- 挂载点 3：工具落地（P0-024）----

    def 工具落地(self, 工具: str, 允许: bool) -> ToolPermission:
        """把一条工具权限翻译成 Codex 的真实开关。

        Codex 侧的三种落地方式（实测 0.175.0）：

        - 内置工具：`--disable <功能名>` 关掉；不关即允许。
          能关掉的只有 `shell_tool` / `view_image` / `sleep_tool` /
          `unified_exec_tty` 这几个功能名
        - `web_search`：是配置项不是功能名，走 `-c tools.web_search=...`
        - MCP 工具：`[mcp_servers.<名>] enabled_tools` / `disabled_tools`

        没有开关的工具（如 `apply_patch`）照实说「关不掉」，不假装关上。
        """
        归属, 裸名 = self._拆工具名(工具)
        if 归属 == "内置":
            if 裸名 in _内置功能名:
                if 允许:
                    return ToolPermission(
                        工具=工具,
                        助手=self.宿主,
                        允许=True,
                        落地方式="不传开关（默认开），内置功能名 {}".format(裸名),
                    )
                return ToolPermission(
                    工具=工具,
                    助手=self.宿主,
                    允许=False,
                    落地方式="--disable {}".format(裸名),
                    参数=("--disable", 裸名),
                )
            if 裸名 == "web_search":
                值 = "true" if 允许 else "false"
                return ToolPermission(
                    工具=工具,
                    助手=self.宿主,
                    允许=允许,
                    落地方式="-c tools.web_search={}".format(值),
                    参数=("-c", "tools.web_search={}".format(值)),
                )
            if 允许:
                return ToolPermission(
                    工具=工具,
                    助手=self.宿主,
                    允许=True,
                    落地方式="不传开关（默认开）",
                )
            return ToolPermission(
                工具=工具,
                助手=self.宿主,
                允许=False,
                落地方式="Codex 侧没有这项工具的开关，关不掉",
                可落地=False,
            )
        键 = "enabled_tools" if 允许 else "disabled_tools"
        return ToolPermission(
            工具=工具,
            助手=self.宿主,
            允许=允许,
            落地方式='[mcp_servers.{}] {} = ["{}"]'.format(归属, 键, 裸名),
            参数=("-c", 'mcp_servers.{}.{}=["{}"]'.format(归属, 键, 裸名)),
        )

    @staticmethod
    def _拆工具名(工具: str) -> tuple[str, str]:
        """`mcp__探针__回声` 拆成 `("探针", "回声")`，其余算内置工具。"""
        段 = 工具.split("__")
        if len(段) == 3 and 段[0] == "mcp":
            return 段[1], 段[2]
        return "内置", 工具

    # ---- 挂载点 4：MCP 投递（P0-025）----

    def 投递MCP(
        self,
        服务名: str,
        命令: tuple[str, ...] = (),
        环境变量: dict[str, str] | None = None,
        地址: str | None = None,
    ) -> McpDelivery:
        """把编排用的 MCP 服务投递进 Codex 会话。

        stdio 服务走 `command` + `args`，HTTP 服务走 `url`。
        落地方式是 `-c mcp_servers.<名>.<键>=<值>`，不写宿主配置。
        """
        if not _服务名正则.match(服务名):
            # 实测 0.175.0：服务名带非 ASCII 字符时，服务能起来，
            # 但工具进不了 codex 的工具检索索引，模型会一直搜索到超时。
            raise 服务名不合法(
                f"MCP 服务名只能用 ASCII 字母、数字、下划线和连字符：{服务名}"
            )
        参数: list[tuple[str, str]] = []
        if 地址:
            参数.append(("url", 地址))
        else:
            if not 命令:
                raise ValueError("投递 MCP 服务至少要给命令或地址")
            参数.append(("command", 命令[0]))
            if len(命令) > 1:
                参数.append(("args", json.dumps(list(命令[1:]), ensure_ascii=False)))
        if 环境变量:
            for 键, 值 in 环境变量.items():
                参数.append((f"env.{键}", 值))
        落地 = " ".join(f"-c mcp_servers.{服务名}.{键}={值}" for 键, 值 in 参数)
        return McpDelivery(
            助手=self.宿主,
            服务名=服务名,
            落地方式=落地,
            参数=tuple(参数),
        )

    # ---- 挂载点 5：激活包（P0-021、P0-027）----

    def 生成激活包(self, 工作目录: str) -> 激活包:
        """生成宿主激活包。

        命令行保持可见：不带 `--headless`、不带后台开关，
        交互式 codex 留在终端里，人能看见、能接管。

        `--no-daemon` 是硬要求：herdr-core 明确要求 codex 带这个参数，
        否则它的命令会跑到 hc 外面去（见 `hc --skill`）。
        """
        命令 = (
            self.二进制,
            "--no-daemon",
            "--no-alt-screen",
            "-C",
            工作目录,
        )
        return 激活包(
            宿主类型=self.宿主,
            命令=命令,
            工作目录=工作目录,
            可见=True,
            安装引导="" if self.登记信息().是否已安装 else self.安装引导(),
        )

    def 安装引导(self) -> str:
        """没装时给的装法。装了就不给。"""
        return (
            "本机没装 Codex CLI。装法：brew install codex，或者从 "
            "https://github.com/openai/codex/releases 下对应平台的二进制，"
            "装完确认 `codex --version` 能出版本号。"
        )

    # ---- 挂载点 6：能力探测（P1-004）----

    def 能力探测(self) -> 宿主能力:
        """探测宿主支持哪些能力。

        判据用真身行为：命令在不在、JSONL 事件流能不能出、
        交互式输入框认不认得、续跑和游标用不用得上。
        """
        能力 = {
            "非交互执行": shutil.which(self.二进制) is not None,
            "事件流抽取": False,
            "输入框识别": False,
            "会话续跑": False,
            "游标续读": False,
        }
        if not 能力["非交互执行"]:
            return 宿主能力(能力)
        能力["输入框识别"] = self._支持内联模式()
        能力["会话续跑"] = self._支持续跑()
        能力["游标续读"] = self.rollout目录() is not None
        能力["事件流抽取"] = self._支持事件流()
        return 宿主能力(能力)

    def _支持内联模式(self) -> bool:
        """交互式 codex 有没有内联模式（有才谈得上识别输入框）。"""
        完 = self._跑([self.二进制, "--help"], 超时秒=30)
        return 完 is not None and 完.returncode == 0 and "--no-alt-screen" in 完.stdout

    def _支持续跑(self) -> bool:
        完 = self._跑([self.二进制, "exec", "resume", "--help"], 超时秒=30)
        return 完 is not None and 完.returncode == 0 and "SESSION_ID" in 完.stdout

    def _支持事件流(self) -> bool:
        """`codex exec --json` 的事件流能出，说明抽取这条路通。"""
        完 = self._跑([self.二进制, "exec", "--help"], 超时秒=30)
        return 完 is not None and 完.returncode == 0 and "--json" in 完.stdout

    # ---- 真身执行 ----

    def 执行(
        self,
        提示: str,
        工作目录: str | None = None,
        会话号: str | None = None,
        禁用工具: tuple[str, ...] = (),
        mcp: tuple[McpDelivery, ...] = (),
        超时秒: int = 600,
    ) -> Codex结果:
        """跑一轮 codex，按规格第 5.6 节的判定规则给结论。

        `禁用工具` 是白名单之外要关掉的工具（白名单外的调用在这里就断掉）。
        开关参数统一由 `工具落地` 产出，命令行与落地方式永远是同一份。
        """
        命令 = self._拼命令(提示, 工作目录, 会话号, 禁用工具, mcp)
        完 = self._跑(命令, 超时秒=超时秒, 目录=工作目录)
        if 完 is None:
            raise Codex失败(f"codex 执行超时（{超时秒} 秒）")
        return self._判定(完.stdout, 完.stderr, 完.returncode)

    def _拼命令(
        self,
        提示: str,
        工作目录: str | None,
        会话号: str | None,
        禁用工具: tuple[str, ...],
        mcp: tuple[McpDelivery, ...],
    ) -> list[str]:
        if 会话号:
            # 实测 0.175.0：`codex exec resume` 不认 `-C`，
            # 工作目录靠进程的 cwd 传（见 `_跑` 的 `目录` 参数）。
            命令 = [
                self.二进制,
                "exec",
                "resume",
                "--skip-git-repo-check",
                "--json",
                会话号,
                提示,
            ]
            return 命令
        命令 = [self.二进制, "exec", "--json", "--skip-git-repo-check"]
        if 工作目录:
            命令 += ["-C", 工作目录]
        for 工具 in 禁用工具:
            落地 = self.工具落地(工具, False)
            if 落地.可落地:
                命令 += list(落地.参数)
        for 一项 in mcp:
            for 键, 值 in 一项.参数:
                命令 += ["-c", f"mcp_servers.{一项.服务名}.{键}={值}"]
        命令.append(提示)
        return 命令

    @staticmethod
    def _跑(
        命令: list[str],
        超时秒: int = 60,
        目录: str | None = None,
    ) -> subprocess.CompletedProcess | None:
        """跑一条命令，超时或起不来返回 None。

        stdin 接 `DEVNULL`：codex 见到一条永远不关的管道会等 stdin 读完再跑，
        整轮挂死（实测，pytest 继承的 stdin 就是这种管道）。
        """
        try:
            return subprocess.run(
                命令,
                capture_output=True,
                text=True,
                timeout=超时秒,
                cwd=目录,
                stdin=subprocess.DEVNULL,
            )
        except (subprocess.TimeoutExpired, OSError):
            return None

    @staticmethod
    def _判定(stdout: str, stderr: str, 退出码: int) -> Codex结果:
        事件, 错误, 最终答复, 有回合完成 = 抽取事件(stdout)
        会话号 = None
        for 事件项 in 事件:
            if 事件项.get("type") == "thread.started":
                会话号 = 事件项.get("thread_id")
        if 退出码 != 0:
            错误.append(f"执行失败：退出码 {退出码}")
        if 退出码 == 0 and not 有回合完成:
            错误.append("这一轮没有 turn.completed 事件，判为未结算")
        if 最终答复 is None:
            return Codex结果(
                退出码=退出码,
                会话号=会话号,
                最终答复=None,
                事件=tuple(事件),
                错误=tuple(错误),
                输出不完整=True,
            )
        return Codex结果(
            退出码=退出码,
            会话号=会话号,
            最终答复=最终答复,
            事件=tuple(事件),
            错误=tuple(错误),
        )

    # ---- 输入框识别（P0-021）----

    @staticmethod
    def 识别输入框(字节流: bytes) -> bool:
        """认不认得出 Codex 新版输入框。

        判据：提示符 `›`（U+203A）或占位提示 `Ask Codex to do anything`
        出现在字节流里。ANSI 控制序列不参与判断。
        """
        文本 = 字节流.decode("utf-8", "replace")
        return bool(_输入框正则.search(文本))

    @staticmethod
    def 输入框特征() -> tuple[str, str]:
        return (输入提示符, 输入占位符)

    @staticmethod
    def 抽会话号(字节流: bytes) -> str | None:
        """从 TUI 字节流里抽会话号。

        TUI 的状态行里就带会话号，进程退出时 stdout 末尾还会打印
        `Session ID: <会话号>`。两处都能取到，取第一个像样的。
        """
        文本 = 字节流.decode("utf-8", "replace")
        匹配 = 会话号正则.search(文本)
        if 匹配:
            return 匹配.group(1)
        通用 = _通用会话号正则.findall(文本)
        return 通用[0] if 通用 else None

    # ---- 会话游标（P1-004）----

    @staticmethod
    def rollout目录(家目录: str | None = None) -> Path | None:
        根 = Path(家目录 or os.environ.get("CODEX_HOME") or (Path.home() / ".codex"))
        会话目录 = 根 / "sessions"
        return 会话目录 if 会话目录.is_dir() else None

    @classmethod
    def 找rollout(cls, 会话号: str, 家目录: str | None = None) -> Path | None:
        """按会话号找 rollout 文件。"""
        目录 = cls.rollout目录(家目录)
        if 目录 is None:
            return None
        for 路径 in sorted(目录.rglob(f"*{会话号}*.jsonl")):
            return 路径
        return None

    @staticmethod
    def 读rollout(路径: Path, 游标: int = 0) -> tuple[list[dict], int]:
        """按游标续读 rollout，返回新增事件与新的游标。

        游标是「已经读到第几行」，续读只拿之后的行。
        """
        新事件: list[dict] = []
        行号 = 0
        for 行 in 路径.read_text(encoding="utf-8").splitlines():
            if 行号 >= 游标:
                行 = 行.strip()
                if 行:
                    新事件.append(json.loads(行))
            行号 += 1
        return 新事件, 行号

    @staticmethod
    def rollout最终答复(事件: list[dict]) -> str | None:
        """从 rollout 事件里取最终答复。"""
        for 一项 in 事件:
            载荷 = 一项.get("payload", {})
            if 一项.get("type") == "event_msg" and 载荷.get("type") == "task_complete":
                return 载荷.get("last_agent_message")
        return None

    @classmethod
    def 读会话(cls, 会话号: str, 游标: int = 0, 家目录: str | None = None):
        """续读一个会话：返回新增事件、新游标与最终答复。"""
        路径 = cls.找rollout(会话号, 家目录)
        if 路径 is None:
            raise Codex失败(f"找不到会话 {会话号} 的 rollout 文件")
        事件, 新游标 = cls.读rollout(路径, 游标)
        return 事件, 新游标, cls.rollout最终答复(事件)
