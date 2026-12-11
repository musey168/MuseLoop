"""CLI Agent Orchestrator 的智能体集群命令。

`museloop fleet` 是集群整体视图，`museloop worker` 显示的是其中一行。两者都通过 HTTP 跟
broker 通信，都不知道 Kubernetes 是什么；契约和它唯一需要的端口转发见
`utils/fleet.py`。

注意名字已经有人占了：`museloop shutdown` 停的是本机的 tmux 会话，`museloop fleet shutdown`
释放的是远程集群里的工作节点。动词相同、对象不同，所以第二个要写全。
"""

import json
import sys
from collections import Counter

import click

from museloop.utils.fleet import FleetClient


def _stdin_is_tty() -> bool:
    return sys.stdin.isatty()


@click.group()
def fleet():
    """查看并拆除 MUSELOOP 智能体集群里的工作节点。

    这里没有用来「建」集群的动词。集群由它自己的清单部署 —— EKS 上就是
    `examples/museloop-clusters/kubernetes/eks/deploy.sh` —— 这些命令只操作已经存在的
    集群。`shutdown` 不是创建的逆操作：它释放工作节点，集群本身照旧存在。

    这个分组看的是整个集群。要操作单个节点 —— 跟它的智能体对话、读它的日志、只释放
    它 —— 见 `museloop worker`，它读的是同样两个环境变量。它是同级的兄弟而不是子分组，
    因为无论集群跑在什么之上，寻址一个节点的方式都一样。
    """


@fleet.command()
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出")
def status(as_json):
    """汇总集群状况：broker 在不在，它手上有什么。

    已结算的数量不是错误数量。`completed` 和 `released` 是任务正常的终点；
    `terminated`、`failed`、`expired` 是 broker 会记下原因的三种，
    `museloop worker list --all` 会打印这些原因。
    """
    client = FleetClient.from_env()
    workers = client.workers()
    counts = Counter(w.get("state", "unknown") for w in workers)
    live = [w for w in workers if w.get("workload_present") is True]
    cleanup_pending = [w for w in workers if w.get("cleanup_pending") is True]

    if as_json:
        click.echo(
            json.dumps(
                {
                    "broker": client.url,
                    "live": len(live),
                    "cleanup_pending": len(cleanup_pending),
                    "states": dict(counts),
                },
                indent=2,
            )
        )
        return

    click.echo(f"Broker：  {client.url}")
    click.echo(f"存活：    {len(live)} 个工作节点")
    if cleanup_pending:
        click.echo(f"清理中：  {len(cleanup_pending)} 个工作节点结算后仍然存在")
    if counts:
        click.echo("状态：    " + ", ".join(f"{state}={n}" for state, n in sorted(counts.items())))
    else:
        click.echo("状态：    没有租约记录")


@fleet.command()
@click.option("--yes", "-y", is_flag=True, help="跳过确认提示。")
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出（需要同时给 --yes）")
def shutdown(yes, as_json):
    """释放集群里所有存活的工作节点。

    这会删除工作节点以及其中的智能体会话，之后什么都接不回来，因为被释放节点的状态
    卷会一起消失。它不碰 supervisor、面板和集群本身 —— 那些由集群清单部署，也用同样
    的方式删除，所以这个命令不会让你连造新节点要用的集群都没了。

    已结算但工作负载仍然存在的租约也会被包括进来。那说明之前的清理失败了，
    shutdown 就是使用者的重试路径。

    `--json` 没法在破坏自己输出的前提下要确认，所以它必须配 `--yes`，两者合起来才是
    唯一的无人值守形态。两种模式下，只要有节点释放失败，退出码就非零。
    """
    if as_json and not yes:
        # 直接拒绝，而且在联系 broker 之前：交互提示会破坏 JSON 输出，所以这个错误的
        # 替代品就是一个会静默毁掉集群的参数。只读的看法是 `status --json`。
        raise click.ClickException(
            "`--json` 没法要确认，所以必须同时给 `--yes`。"
            "只想看在线的节点而不释放它们，用 `museloop fleet status --json`。"
        )

    client = FleetClient.from_env()
    live = [w for w in client.workers() if w.get("workload_present") is True]
    if not live:
        if as_json:
            click.echo(json.dumps({"released": [], "failed": []}, indent=2))
        else:
            click.echo("没有可释放的存活工作节点")
        return

    if not yes and not as_json:
        click.echo(f"即将释放 {len(live)} 个工作节点：")
        for w in live:
            click.echo(
                f"  {w.get('worker_id')}  {w.get('agent_profile') or '无'}"
                f"  {w.get('age_seconds')} 秒"
            )
        if not _stdin_is_tty():
            raise click.ClickException(
                "不从管道或重定向输入里读取关闭确认。"
                "请在终端里运行，或者传 --yes 做无人值守关闭。"
            )
        click.confirm("释放它们并丢掉它们的会话？", abort=True)

    released, failed = [], []
    for w in live:
        worker_id = w.get("worker_id")
        try:
            client.release(worker_id)
            released.append(worker_id)
        except click.ClickException as exc:
            # 继续往下走。一个连不上的节点不能拖住其余节点 —— 之所以要跑这个命令，
            # 本来就是因为已经有东西不对了。
            failed.append({"worker_id": worker_id, "error": exc.format_message()})

    if as_json:
        click.echo(json.dumps({"released": released, "failed": failed}, indent=2))
    else:
        for worker_id in released:
            click.echo(f"✓ 已释放工作节点 {worker_id}")
        for entry in failed:
            click.echo(f"✗ {entry['worker_id']}: {entry['error']}", err=True)

    # 放在汇报之后而不是替代它，两种模式都这样：调用方既能得到完整的成功/失败清单，
    # 也能拿到表示集群没干净收场的退出码。只看 `$?` 的脚本不能把部分关闭当成关闭完成。
    if failed:
        raise click.ClickException(f"{len(live)} 个工作节点里有 {len(failed)} 个无法释放")
