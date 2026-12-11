"""CLI Agent Orchestrator 的命令行主入口。

命令按需加载：``museloop --help`` 只读取静态的 ``_COMMANDS`` 表，不导入任何应用
代码，也不触碰任何文件；某个命令第一次被解析时才导入它的模块。
"""

import importlib
from importlib.metadata import PackageNotFoundError, version

import click

from museloop.cli.agent_guide import AGENT_GUIDE, FOOTER


def _zh_gettext(message: str) -> str:
    """让 Click 自带的帮助骨架（Options/Commands 标题、--help/--version 说明）也显示中文。"""
    return {
        "Options": "选项",
        "Commands": "命令",
        "Arguments": "参数",
        "Usage:": "用法：",
        "Error: {message}": "错误：{message}",
        "Invalid value for {param_hint}: {message}": "参数 {param_hint} 的值无效：{message}",
        "Invalid value: {message}": "值无效：{message}",
        "No such command {name!r}.": "没有此命令 {name!r}。",
        "No such option {name!r}.": "没有此选项 {name!r}。",
        "Missing command.": "缺少命令。",
        "Missing argument": "缺少参数",
        "Missing option": "缺少选项",
        "Missing parameter": "缺少参数",
        "Missing parameter: {param_name}": "缺少参数：{param_name}",
        "Missing {param_type}": "缺少{param_type}",
        "Argument {name!r} takes {nargs} values.": "参数 {name!r} 需要 {nargs} 个值。",
        "Option {name!r} does not take a value.": "选项 {name!r} 不接受值。",
        "Do you want to continue?": "是否继续？",
        "Aborted!": "已中止！",
        "Value must be an iterable.": "值必须是可迭代对象。",
        "Try '{command} {option}' for help.": "运行 '{command} {option}' 查看帮助。",
        "Show this message and exit.": "显示此帮助并退出。",
        "Show the version and exit.": "显示版本并退出。",
    }.get(message, message)


for _click_module in (
    click.core,
    click.decorators,
    click.exceptions,
    click.formatting,
    click.termui,
):
    if hasattr(_click_module, "_"):
        _click_module._ = _zh_gettext

try:
    __version__ = version("museloop")
except PackageNotFoundError:
    __version__ = "unknown"

_PKG = "museloop.cli.commands."

# （命令名、模块、属性、简短说明、是否隐藏）。简短说明必须与命令自身
# get_short_help_str() 一致；test/cli/test_agent_help.py 会校验这一点。
_COMMANDS: tuple[tuple[str, str, str, str, bool], ...] = (
    ("agent", _PKG + "agent", "agent", "在命令行里调度其它智能体。", False),
    (
        "config",
        _PKG + "config",
        "config",
        "查看和编辑统一的 MUSELOOP 配置（settings.json）。",
        False,
    ),
    ("decisions", _PKG + "decisions", "decisions", "管理本地启动决策。", False),
    ("env", _PKG + "env", "env", "管理 MUSELOOP 环境变量。", False),
    ("fleet", _PKG + "fleet", "fleet", "查看并拆除 MUSELOOP 智能体集群中的工作节点。", False),
    ("flow", _PKG + "schedule", "flow", "【已弃用】'museloop schedule' 的别名。", True),
    ("info", _PKG + "info", "info", "显示当前会话的信息。", False),
    ("init", _PKG + "init", "init", "初始化 CLI Agent Orchestrator 的数据库。", False),
    (
        "install",
        _PKG + "install",
        "install",
        "按名称、文件路径或 URL 安装智能体。",
        False,
    ),
    (
        "launch",
        _PKG + "launch",
        "launch",
        "用指定的智能体配置档启动 museloop 会话。",
        False,
    ),
    ("mcp-server", _PKG + "mcp_server", "mcp_server", "启动 MUSELOOP MCP 服务。", False),
    ("memory", _PKG + "memory", "memory", "管理 MUSELOOP 记忆。", False),
    (
        "plugin",
        _PKG + "agent_plugin",
        "agent_plugin",
        "管理智能体插件（Agent Plugins 1.0.0）。",
        True,
    ),
    ("profile", _PKG + "profile", "profile", "管理智能体配置档。", False),
    (
        "remote",
        _PKG + "remote",
        "remote",
        "注册并检查实验性的远程 MUSELOOP 机器。",
        False,
    ),
    ("schedule", _PKG + "schedule", "schedule", "管理定时智能体工作流。", False),
    ("session", _PKG + "session", "session", "管理 MUSELOOP 会话。", False),
    (
        "shutdown",
        _PKG + "shutdown",
        "shutdown",
        "关闭会话并清理终端记录。",
        False,
    ),
    ("skills", _PKG + "skills", "skills", "管理已安装的技能。", False),
    ("terminal", _PKG + "terminal", "terminal", "管理 MUSELOOP 终端。", False),
    ("tui", _PKG + "tui", "tui", "【已移除】本项目只提供 Web 界面。", False),
    ("update", _PKG + "update", "update", "把 MUSELOOP 更新到最新版本。", False),
    ("worker", _PKG + "worker", "worker", "查看 MUSELOOP 集群中的工作节点并与它们对话。", False),
    ("workflow", _PKG + "workflow", "workflow", "编写和查看 MUSELOOP 工作流规格。", False),
)
_BY_NAME = {entry[0]: entry for entry in _COMMANDS}


def _add_footer(cmd: click.Command) -> None:
    """把面向智能体的页脚追加到某个分组的帮助以及它下面每个子分组的帮助里。"""
    if not isinstance(cmd, click.Group):
        return
    if cmd.epilog is None:
        cmd.epilog = FOOTER
    elif FOOTER not in cmd.epilog:
        cmd.epilog = f"{cmd.epilog}\n\n{FOOTER}"
    for sub in cmd.commands.values():
        _add_footer(sub)


class _LazyGroup(click.Group):
    """根分组：只有在命令被解析时才导入该命令的模块。"""

    def list_commands(self, ctx: click.Context) -> list[str]:
        return sorted(_BY_NAME)

    def get_command(self, ctx: click.Context, cmd_name: str) -> click.Command | None:
        entry = _BY_NAME.get(cmd_name)
        if entry is None:
            return None
        _, module, attr, _, _ = entry
        cmd: click.Command = getattr(importlib.import_module(module), attr)
        _add_footer(cmd)
        return cmd

    def format_commands(self, ctx: click.Context, formatter: click.HelpFormatter) -> None:
        # Click 默认会解析每个命令以读取其简短说明，那会导入整个应用。这里直接读表。
        rows = [(name, short) for name, _, _, short, hidden in _COMMANDS if not hidden]
        limit = formatter.width - 6 - max(len(name) for name, _ in rows)
        with formatter.section("命令"):
            formatter.write_dl(
                [(name, click.utils.make_default_short_help(short, limit)) for name, short in rows]
            )


def _print_agent_guide(ctx: click.Context, _param: click.Parameter, value: bool) -> None:
    if not value or ctx.resilient_parsing:
        return
    click.echo(AGENT_GUIDE, nl=False)
    ctx.exit()


@click.group(cls=_LazyGroup, epilog=FOOTER)
@click.version_option(__version__, "-V", "--version", prog_name="museloop")
@click.option(
    "--skill",
    is_flag=True,
    is_eager=True,
    expose_value=False,
    callback=_print_agent_guide,
    help="打印面向 AI 智能体的指南（一份 SKILL.md）后退出。",
)
def cli() -> None:
    """CLI Agent Orchestrator（智能体编排控制面）。"""


if __name__ == "__main__":
    cli()
