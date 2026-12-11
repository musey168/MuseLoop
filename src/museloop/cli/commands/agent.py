"""CLI Agent Orchestrator 的智能体编排命令（issue #616）。

会内 MCP 编排工具（``assign``、``handoff``、``send_message``、``delete_terminal``）
的命令行等价物，外加用来查看工作节点的 ``status``/``result``。典型场景：某个智能体的
``museloop-mcp-server`` 子进程死了（或者压根没接上），但终端自己的 shell 还健康 —— 这些命令
就是没有活着的 MCP 连接时退回编排的逃生口。

每个子命令都只是 ``utils.orchestration`` 的薄包装 —— 与 ``mcp_server/server.py`` 里的
MCP 工具调用的是同一个模块 —— 所以「通过 MCP 编排」和「通过这个 CLI 编排」的行为不可能
分叉。调用方自己的终端由 ``MUSELOOP_TERMINAL_ID`` 推断（见该模块里的
``_current_terminal_id``，assign/handoff/send-message 内部调用它，与 MCP 工具一致），
永远不走命令行参数。
"""

import asyncio
import json as _json
import sys
import threading

import click

from museloop.utils.orchestration import (
    _assign_impl,
    _cancel_impl,
    _handoff_impl,
    _result_impl,
    _send_message_impl,
    _status_impl,
)

# `museloop agent handoff` 进度心跳的间隔（秒）。handoff 是对 museloop-server 的一次阻塞调用，
# 没有可轮询的 run id，所以心跳只能报已耗时，报不了真实进度。
_HANDOFF_HEARTBEAT_INTERVAL_S = 30


def _machine_mode(as_json: bool) -> bool:
    """判断输出是否应该是单个稳定的 JSON 对象。

    与 ``cli/commands/workflow.py`` 的 ``_machine_mode`` 一致：只要设了 --json 或
    stdout 不是 TTY 就开启，这样管道/CI 调用拿到的是可解析的结果，而不是给人看的进度流。
    """
    return bool(as_json) or not sys.stdout.isatty()


def _emit(result: dict, as_json: bool) -> bool:
    """把实现函数返回的结果字典渲染出来（给人看或走 --json），并返回它的成功标志。

    刻意保持通用：assign / send-message / status / result / cancel 各自返回结构不同的
    字典 -- 没有任何 MCP 工具为它们统一过同一种信封 -- 所以这里按现有键渲染，而不是
    针对每个命令硬编码字段。``output``（工作节点的完整回复文本）单独用多行块输出，
    其它每个键一行 ``key: value``。``success`` 本身从不作为一行打印——退出码已经承载它。
    """
    if as_json:
        click.echo(_json.dumps(result, indent=2))
        return bool(result.get("success"))
    for key, value in result.items():
        if key == "success" or value is None:
            continue
        if key == "output":
            click.echo("输出：")
            click.echo(value)
        else:
            click.echo(f"{key}: {value}")
    return bool(result.get("success"))


def _resolve_message(message, message_file):
    """从 MESSAGE 参数或 ``--message-file`` 取出任务文本，两者只能给一个。

    共用一个 helper，让 assign / handoff / send-message 三者在读取消息的方式上不会分叉
    （issue #616 要求三者都支持文件/标准输入）。``--message-file`` 是一个按 UTF-8 打开的
    ``click.File``，所以 ``-`` 表示标准输入，不可读的路径在本函数运行前就已经是用法错误。
    只丢弃结尾的一个换行（每个编辑器和 ``echo`` 都会留一个，而 MCP 工具从来看不到它），
    而刻意保留的空末行（两个换行）会保留。处理之后为空的消息会被拒绝，因为把空白任务交给
    工作节点等于让它无事可做。
    """
    if message is not None and message_file is not None:
        raise click.UsageError("MESSAGE 与 --message-file 互斥，只能给一个。")
    if message is None and message_file is None:
        raise click.UsageError(
            "缺少消息：请给 MESSAGE 或 --message-file 路径（用 '-' 读标准输入）。"
        )
    if message_file is None:
        return message
    text = message_file.read()
    if text.endswith("\n"):
        text = text[:-1]
    if not text.strip():
        raise click.UsageError(f"--message-file '{message_file.name}' 是空的。")
    return text


# 所有接收自由文本消息的命令共用这一个参数；只声明一次，保证三处不会在类型、
# 编码或帮助文本上分叉。
_message_file_option = click.option(
    "--message-file",
    "message_file",
    type=click.File("r", encoding="utf-8"),
    default=None,
    help=(
        "从这个 UTF-8 文件读消息，而不是从 MESSAGE 取（'-' 读标准输入）。"
        "末尾的一个换行会被去掉。与 MESSAGE 互斥。"
    ),
)


@click.group()
def agent():
    """在命令行里调度其它智能体。

    这是 museloop-mcp-server 编排工具（assign、handoff、send_message、delete_terminal）的
    命令行等价物，外加查看工作节点的 status/result —— 用于终端的 MCP 连接不可用时。
    调用方自己的终端由 MUSELOOP_TERMINAL_ID 环境变量推断，和 MCP 工具完全一样。`handoff`
    在 MUSELOOP 终端外也能用；`assign` 必须在 MUSELOOP 终端内运行。

    需要 museloop-server 正在运行。

    \b
    示例：
      museloop agent handoff developer "给 parse_args 补一个单元测试" --timeout 900
      museloop agent handoff developer "跑一遍测试" --no-wait
      museloop agent handoff reviewer --message-file task.md --json
      git diff | museloop agent send-message --message-file - --to c0ffee01
    """


@agent.command(name="assign")
@click.argument("agent_profile")
@click.argument("message", required=False, default=None)
@_message_file_option
@click.option(
    "--working-directory",
    default=None,
    help="工作节点的工作目录（默认取调用方的当前目录）。",
)
@click.option(
    "--engine",
    default=None,
    help="显式指定工作节点用的 Kiro 引擎（v2 或 v3；kas 是 v3 的别名）。",
)
@click.option("--model", default=None, help="给工作节点指定模型（不是每个 provider 都采用）。")
@click.option(
    "--use-worktree",
    is_flag=True,
    default=False,
    help="给工作节点单独开一个 git worktree，而不是共用调用方的检出。",
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
@click.option(
    "--description",
    default=None,
    help="可选的职责说明（最多 64 个 Unicode 码点，创建时超长会被截断）。",
)
def assign_cmd(
    agent_profile,
    message,
    message_file,
    working_directory,
    engine,
    model,
    use_worktree,
    as_json,
    description,
):
    """把任务派给一个新的工作节点终端，不阻塞。

    等价于 MCP 的 `assign` 工具。必须在 MUSELOOP 终端内运行（已设置 MUSELOOP_TERMINAL_ID），
    这样工作节点会加入调用方的会话、结果也能回流 —— 发送方的终端 ID 和回调说明会自动
    追加到 MESSAGE 里，和 MCP 工具一样。工作节点可以用 `museloop agent send-message` 回复
    （省略 --to 就是回给本终端），你也可以用 `museloop agent status` / `museloop agent result`
    轮询它。用完用 `museloop agent cancel --delete 终端ID` 清理。

    任务内容就是 MESSAGE；比一个 shell 参数能舒服塞下的更长时，用 --message-file 路径
    （'-' 读标准输入）。

    需要 museloop-server 正在运行。
    """
    message = _resolve_message(message, message_file)
    result = _assign_impl(
        agent_profile,
        message,
        working_directory,
        engine=engine,
        model=model,
        use_worktree=use_worktree,
        description=description,
    )
    if not _emit(result, as_json):
        raise click.exceptions.Exit(1)


@agent.command(name="handoff")
@click.argument("agent_profile")
@click.argument("message", required=False, default=None)
@_message_file_option
@click.option(
    "--timeout",
    type=click.IntRange(1, 3600),
    default=600,
    show_default=True,
    help="最多等多少秒让工作节点完成。",
)
@click.option(
    "--working-directory",
    default=None,
    help="工作节点的工作目录（默认取调用方的当前目录）。",
)
@click.option(
    "--engine",
    default=None,
    help="显式指定工作节点用的 Kiro 引擎（v2 或 v3；kas 是 v3 的别名）。",
)
@click.option("--model", default=None, help="给工作节点指定模型（不是每个 provider 都采用）。")
@click.option(
    "--use-worktree",
    is_flag=True,
    default=False,
    help="给工作节点单独开一个 git worktree，而不是共用调用方的检出。",
)
@click.option(
    "--no-wait",
    "no_wait",
    is_flag=True,
    default=False,
    help="工作节点一创建就返回，不等它结束。",
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
@click.option(
    "--description",
    default=None,
    help="可选的职责说明（最多 64 个 Unicode 码点，创建时超长会被截断）。",
)
def handoff_cmd(
    agent_profile,
    message,
    message_file,
    timeout,
    working_directory,
    engine,
    model,
    use_worktree,
    no_wait,
    as_json,
    description,
):
    """把一个任务交给工作节点并等它完成。

    按 AGENT_PROFILE 创建工节点、把 MESSAGE（或 --message-file 路径的内容，'-' 读标准
    输入）发过去、打印它的输出，成功后删除该节点。在 MUSELOOP 终端外也能用，但最好在终端内
    运行，这样工作节点会继承该终端的会话和工具限制。

    工作节点一存在，它的 terminal_id 就会写到 stderr。--no-wait 在 MESSAGE 发出后就
    返回，节点继续运行；之后用 `museloop agent status`、`museloop agent result`、
    `museloop agent cancel --delete` 跟进。中断后重跑会创建一个新节点，不会接着用旧的那个。

    需要 museloop-server 正在运行。

    \b
    退出码：
      0    已完成（或带 --no-wait 时已创建）
      1    失败、出错或超时
      130  被中断；工作节点可能还在运行
    """
    message = _resolve_message(message, message_file)
    machine = _machine_mode(as_json)
    if not machine and not no_wait:
        click.echo(f"正在等待 '{agent_profile}' 完成（超时 {timeout} 秒）……")

    def _report_terminal_id(terminal_id: str) -> None:
        click.echo(f"terminal_id: {terminal_id}", err=True)

    stop_heartbeat = threading.Event()

    def _heartbeat() -> None:
        elapsed = 0
        while not stop_heartbeat.wait(_HANDOFF_HEARTBEAT_INTERVAL_S):
            elapsed += _HANDOFF_HEARTBEAT_INTERVAL_S
            click.echo(f"  …… 仍在等待（已过 {elapsed} 秒）", err=True)

    heartbeat_thread = None
    if not machine and not no_wait:
        heartbeat_thread = threading.Thread(target=_heartbeat, daemon=True)
        heartbeat_thread.start()

    try:
        result = asyncio.run(
            _handoff_impl(
                agent_profile,
                message,
                timeout,
                working_directory,
                engine=engine,
                model=model,
                use_worktree=use_worktree,
                description=description,
                on_terminal_id=_report_terminal_id,
                wait=not no_wait,
            )
        )
    except KeyboardInterrupt:
        click.echo(
            "\n已中断 —— 这次 handoff 请求可能还在 museloop-server 上运行。"
            "如果上面打印过 terminal_id，用 `museloop agent status` 查它；"
            "否则用 `museloop session list` 找出并清理被遗落的工作节点。",
            err=True,
        )
        sys.exit(130)
    finally:
        stop_heartbeat.set()
        if heartbeat_thread is not None:
            heartbeat_thread.join(timeout=1.0)

    if not _emit(result.model_dump(), as_json):
        raise click.exceptions.Exit(1)


@agent.command(name="send-message")
@click.argument("message", required=False, default=None)
@_message_file_option
@click.option(
    "--to",
    "receiver_id",
    default=None,
    help=("目标终端 ID。省略就是回给派活/交付给本终端的那个终端（记录里的调用方）。"),
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def send_message_cmd(message, message_file, receiver_id, as_json):
    """往另一个终端的收件箱发消息。

    等价于 MCP 的 `send_message` 工具。目标终端处于 IDLE 时才会投递。省略 --to 就是回
    给记录里的调用方 —— 通过 assign/handoff 创建本终端的那个终端，由 MUSELOOP_TERMINAL_ID
    解析出来 —— 这是把结果回给主持智能体的可靠方式。内容就是 MESSAGE，或者
    --message-file 路径的内容（'-' 读标准输入）—— 转发结果文件或命令输出时最自然的方式。

    需要 museloop-server 正在运行。
    """
    message = _resolve_message(message, message_file)
    result = _send_message_impl(receiver_id, message)
    if not _emit(result, as_json):
        raise click.exceptions.Exit(1)


@agent.command(name="status")
@click.argument("terminal_id")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def status_cmd(terminal_id, as_json):
    """显示某个工作节点终端的当前状态。

    状态取值：unknown、idle、processing、completed、waiting_user_answer、error。

    目前没有 MCP 工具暴露这个能力 —— assign 的调用方通常从工作节点自己的 send_message
    回调里得知完成。这个命令是轮询式的检查，用于回调还没到（或者压根没让工作节点发回调）
    的情况。

    需要 museloop-server 正在运行。
    """
    result = _status_impl(terminal_id)
    if not _emit(result, as_json):
        raise click.exceptions.Exit(1)


@agent.command(name="result")
@click.argument("terminal_id")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def result_cmd(terminal_id, as_json):
    """显示某个工作节点终端的最后一次回复。

    取它最近一轮的尾部 —— 也就是主持智能体平时靠工作节点 send_message 回调得知的内容，
    这里是它的命令行版本。

    需要 museloop-server 正在运行。
    """
    result = _result_impl(terminal_id)
    if not _emit(result, as_json):
        raise click.exceptions.Exit(1)


@agent.command(name="cancel")
@click.argument("terminal_id")
@click.option(
    "--delete",
    "delete_flag",
    is_flag=True,
    default=False,
    help=("彻底释放该终端（等同于 delete_terminal MCP 工具），而不是只打断它当前这一轮。"),
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def cancel_cmd(terminal_id, delete_flag, as_json):
    """中止工作节点终端当前这一轮。

    默认行为：发一个中断（C-c）—— 协作式的，终端存活下来，还能再被派活（与
    `museloop workflow cancel` 同理）。--delete 则彻底释放终端，等同于 delete_terminal
    MCP 工具 —— 某个工作节点用完之后就用它（assign 自己的成功提示也会指到这里做清理）。

    --delete 立即执行，没有确认提示。

    需要 museloop-server 正在运行。
    """
    result = _cancel_impl(terminal_id, delete=delete_flag)
    if not _emit(result, as_json):
        raise click.exceptions.Exit(1)
