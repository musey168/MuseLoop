"""CLI Agent Orchestrator 的工作节点命令。

`museloop worker` 是给不在本机上的智能体用的 `museloop session`。动词故意对齐 —— list、
status、send、sessions —— 因为对面那个东西本身就是 museloop-server；只是走过去的路不同，
而且不同到不能是同一条命令。那条路见 `utils/fleet.py`。

故意没有的东西：create。工作节点由主持智能体调用 `assign_elastic` 创建，按它要派的
任务定规模。`museloop worker create` 造出来的是没有智能体的节点，之后没人跟它说话。
"""

import json
import sys
import time

import click

from museloop.utils.fleet import FleetClient
from museloop.utils.terminal import poll_until_done

# 同步发送的默认轮询超时，与 `museloop session send` 保持一致。工作节点在干被派的活，
# 所以等待时间是同一个量级。
_DEFAULT_SEND_TIMEOUT = 300


def _rows(workers, *, live_only):
    return [w for w in workers if not live_only or w.get("workload_present") is True]


def _print_table(workers):
    click.echo(f"{'节点':<10} {'状态':<12} {'智能体':<22} {'PROVIDER':<14} {'时长':<8} 原因")
    click.echo("-" * 100)
    for w in workers:
        reason = w.get("reason") or ""
        click.echo(
            f"{w.get('worker_id', ''):<10} {w.get('state', ''):<12} "
            f"{w.get('agent_profile') or '无':<22} {w.get('provider') or '无':<14} "
            f"{str(w.get('age_seconds', '')) + ' 秒':<8} {reason}"
        )


@click.group()
def worker():
    """查看 MUSELOOP 集群里的工作节点并与它们对话。

    这些动词本来是 `museloop session` 的，只是指向集群里的工作节点而不是本机的会话，
    而且它们不提任何调度器：无论集群把节点跑成 Kubernetes Deployment 还是别的什么，
    寻址方式都一样。`museloop fleet` 是集群整体视图 —— broker 在不在、它手上有什么、
    全部释放 —— 并共用这个分组的两个环境变量。
    """


@worker.command("list")
@click.option("--all", "show_all", is_flag=True, help="连已结算的租约和结算原因一起显示")
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出")
def list_workers(show_all, as_json):
    """列出集群里的工作节点。

    已结算的租约默认隐藏，可当某次派活声称成功却什么也没产出时，它们才是最有意思的
    行：`--all` 会显示 broker 记录的状态和它记下的原因，而那些内容不在主持智能体的
    自己的对话记录里。
    """
    workers = _rows(FleetClient.from_env().workers(), live_only=not show_all)
    if as_json:
        click.echo(json.dumps(workers, indent=2))
        return
    if not workers:
        click.echo("没有存活的工作节点" if not show_all else "没有工作节点")
        return
    _print_table(workers)


@worker.command()
@click.argument("worker_id")
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出")
def status(worker_id, as_json):
    """显示一个工作节点的租约，以及它的智能体正在做什么。

    两个来源都要：租约说明集群是否还认为这个节点活着，终端说明里面的智能体是否在
    干活。它们不一致的时候，恰恰是最值得抓的情况 —— pod 显示 Ready，而里面的智能体
    几分钟前就悄悄干完了。
    """
    client = FleetClient.from_env()
    lease = next((w for w in client.workers() if w.get("worker_id") == worker_id), None)
    terminal = None
    last_output = None
    terminal_error = None
    if lease is None or lease.get("workload_present") is True:
        try:
            terminal = client.sole_terminal(worker_id)
            terminal = client.terminal(worker_id, terminal["id"])
            last_output = client.terminal_output(worker_id, terminal["id"])
        except click.ClickException as exc:
            # 工作负载存在但 museloop-server 还没应答，是每个工作节点生命的第一分钟 ——
            # pod 可能还在拉镜像或装配置档。清单里的那一行已经在手上了，所以降级用它，
            # 而不是把答案换成一条连接错误。清单里没有、终端也没有则是另一回事：什么都
            # 没找到，那条错误就是答案。
            if lease is None:
                raise
            terminal_error = exc.format_message()

    if as_json:
        click.echo(
            json.dumps(
                {
                    "worker_id": worker_id,
                    "lease": lease,
                    "terminal": terminal,
                    "terminal_error": terminal_error,
                    "last_output": last_output,
                },
                indent=2,
            )
        )
        return

    click.echo(f"节点：    {worker_id}")
    if lease:
        click.echo(f"租约：    {lease.get('state')}（{lease.get('age_seconds')} 秒）")
        if lease.get("reason"):
            click.echo(f"原因：    {lease['reason']}")
    else:
        # 租约存在 broker 的内存里；工作负载存在集群里。
        # broker 重启之后，一个完全健康的工作节点也没有租约记录。
        click.echo("租约：    不在 broker 的账本里（它可能重启过）")
    if terminal:
        click.echo(f"终端：    {terminal['id']}")
        click.echo(f"智能体：  {terminal.get('agent_profile', '无')}")
        click.echo(f"Provider：{terminal.get('provider', '无')}")
        click.echo(f"状态：    {terminal.get('status', '无')}")
    elif terminal_error:
        click.echo(f"终端：    还没应答 —— {terminal_error}")
        if "museloop worker logs" not in terminal_error:
            click.echo(f"          `museloop worker logs {worker_id}` 可以看到启动走到了哪一步。")
    if last_output:
        lines = last_output.splitlines()
        click.echo("\n最后一次回复：")
        click.echo("\n".join(lines[:20]))
        if len(lines) > 20:
            click.echo(f"……（还有 {len(lines) - 20} 行）")


@worker.command()
@click.argument("worker_id")
@click.argument("message")
@click.option("--async", "is_async", is_flag=True, help="发出去就立即返回")
@click.option(
    "--timeout",
    type=int,
    default=None,
    help=f"超时秒数（默认 {_DEFAULT_SEND_TIMEOUT} 秒；与 --async 一起用时不生效）",
)
def send(worker_id, message, is_async, timeout):
    """给工作节点里的智能体发一条消息，并打印它的回复。"""
    client = FleetClient.from_env()
    terminal_id = client.sole_terminal(worker_id)["id"]
    client.send_input(worker_id, terminal_id, message)
    if is_async:
        click.echo(f"消息已发给工作节点 {worker_id}（终端 {terminal_id}）")
        return

    time.sleep(3)
    interrupted = False
    try:
        # Same done-detection as a local send, reading status through the broker.
        # Duplicating that logic here would mean a kiro worker looked hung.
        # The broker's terminal_status route reports a status string only, so
        # the read_status override cannot carry a generation and this wait runs
        # on the frame-based rules; closing that needs a broker route change
        # (the #735 follow-up, not fixed here).
        # staleness-ok: remote read_status override; the broker names no generation
        poll_until_done(
            terminal_id,
            timeout if timeout is not None else _DEFAULT_SEND_TIMEOUT,
            read_status=lambda tid: client.terminal_status(worker_id, tid),
        )
    except KeyboardInterrupt:
        interrupted = True

    output = client.terminal_output(worker_id, terminal_id)
    if output:
        click.echo(output)
    if interrupted:
        sys.exit(130)


@worker.command()
@click.argument("worker_id")
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出")
def sessions(worker_id, as_json):
    """列出一个工作节点内部的会话和终端。"""
    client = FleetClient.from_env()
    rows = [
        {
            "session": s["name"],
            # 列表接口不带 `status`，所以按 id 逐个查终端。
            # 一个工作节点只有一个终端，一个永远显示「无」的状态列比多一次请求更糟。
            "terminals": [
                client.terminal(worker_id, t["id"]) for t in client.terminals(worker_id, s["name"])
            ],
        }
        for s in client.sessions(worker_id)
    ]
    if as_json:
        click.echo(json.dumps(rows, indent=2))
        return
    if not rows:
        click.echo(f"工作节点 {worker_id} 里没有会话")
        return
    for row in rows:
        click.echo(f"{row['session']}")
        for t in row["terminals"]:
            click.echo(
                f"  {t['id']:<10} {t.get('agent_profile', '无'):<22} "
                f"{t.get('provider', '无'):<14} {t.get('status', '无')}"
            )


@worker.command()
@click.argument("worker_id")
def attach(worker_id):
    """跟工作节点里的智能体一轮一轮对话，直到你退出。

    这不是 PTY。真正的 attach 是一条打到工作节点 pty 上的 WebSocket，而那条路没法在不
    把每台工作节点的无鉴权 shell 暴露出来的前提下通过 broker 的允许清单 —— 所以这里是
    基于 `museloop worker send` 用的那同两条路由的发送/读取循环。它给的是一段对话，不是一个
    终端：没有回滚，没有按键，也没法把 Ctrl-C 送进智能体。

    输入 `exit` 或按 Ctrl-D 退出。退出不会释放工作节点。
    """
    client = FleetClient.from_env()
    terminal = client.sole_terminal(worker_id)
    terminal_id = terminal["id"]
    click.echo(
        f"已连接到工作节点 {worker_id}（终端 {terminal_id}，"
        f"{terminal.get('agent_profile', '未知配置档')}）。"
        "输入 'exit' 退出；工作节点的租约照旧保留。"
    )
    while True:
        try:
            message = click.prompt(f"{worker_id}>", prompt_suffix=" ")
        except (EOFError, click.Abort):
            click.echo()
            return
        if message.strip() in {"exit", "quit"}:
            return
        client.send_input(worker_id, terminal_id, message)
        time.sleep(3)
        try:
            # staleness-ok: same remote read_status override as `museloop worker send`
            poll_until_done(
                terminal_id,
                _DEFAULT_SEND_TIMEOUT,
                read_status=lambda tid: client.terminal_status(worker_id, tid),
            )
        except KeyboardInterrupt:
            # 这一轮不再等了，会话保留。智能体还在干活；下一次提问会显示它走到哪儿了。
            click.echo("\n（已停止等待；智能体仍在工作）")
            continue
        output = client.terminal_output(worker_id, terminal_id)
        if output:
            click.echo(output)


@worker.command()
@click.argument("worker_id")
@click.option("-n", "--tail", "tail_lines", type=int, default=200, help="显示的尾部行数")
@click.option("-f", "--follow", is_flag=True, help="有新行就跟着输出")
def logs(worker_id, tail_lines, follow):
    """打印工作节点容器的日志。

    这是给始终没变成可用的工作节点准备的命令。`museloop worker status` 只能报告租约和终端
    说的话，而当失败原因是拉镜像或配置档安装启动即死时，这两者都还不存在。
    """
    client = FleetClient.from_env()
    if not follow:
        click.echo(client.logs(worker_id, tail_lines=tail_lines).rstrip("\n"))
        return
    try:
        for line in client.follow_logs(worker_id, tail_lines=tail_lines):
            click.echo(line)
    except KeyboardInterrupt:
        return


@worker.command()
@click.argument("worker_id")
def release(worker_id):
    """释放一个工作节点，删除它以及它当时在跑的会话。

    租约自身的到期是兜底，不是计划：干完了却没说的节点会一直占着一整个节点的内存，
    直到 broker 的完成期限。这个命令就是现在把它收回来。

    立即执行，没有确认提示。
    """
    FleetClient.from_env().release(worker_id)
    click.echo(f"✓ 已释放工作节点 {worker_id}")
