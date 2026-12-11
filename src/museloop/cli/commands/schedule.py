"""CLI Agent Orchestrator 的定时工作流命令（定时智能体流程）。"""

import asyncio

import click

from museloop.clients.database import init_db
from museloop.services import flow_service


@click.group()
def schedule():
    """管理定时智能体工作流。"""


@schedule.command()
@click.argument("file_path", type=click.Path(exists=True))
def add(file_path):
    """从文件添加一个工作流。"""
    init_db()
    try:
        added = flow_service.add_flow(file_path)
        click.echo(f"工作流 '{added.name}' 添加完成")
        click.echo(f"  定时：{added.schedule}")
        click.echo(f"  智能体：{added.agent_profile}")
        click.echo(f"  下次运行：{added.next_run}")
    except Exception as e:
        raise click.ClickException(str(e))


@schedule.command()
def list():
    """列出所有工作流。"""
    init_db()
    try:
        flows = flow_service.list_flows()
        if not flows:
            click.echo("没有找到工作流")
            return

        click.echo(
            f"{'名称':<20} {'定时':<15} {'智能体':<15} {'上次运行':<20} {'下次运行':<20} {'已启用':<8}"
        )
        click.echo("-" * 110)

        for f in flows:
            last_run = f.last_run.strftime("%Y-%m-%d %H:%M") if f.last_run else "从未"
            next_run = f.next_run.strftime("%Y-%m-%d %H:%M") if f.next_run else "无"
            enabled = "是" if f.enabled else "否"

            click.echo(
                f"{f.name:<20} {f.schedule:<15} {f.agent_profile:<15} {last_run:<20} {next_run:<20} {enabled:<8}"
            )
    except Exception as e:
        raise click.ClickException(str(e))


@schedule.command()
@click.argument("name")
def remove(name):
    """删除一个工作流。

    立即执行，没有确认提示。
    """
    init_db()
    try:
        flow_service.remove_flow(name)
        click.echo(f"工作流 '{name}' 已删除")
    except Exception as e:
        raise click.ClickException(str(e))


@schedule.command()
@click.argument("name")
def disable(name):
    """停用一个工作流。"""
    init_db()
    try:
        flow_service.disable_flow(name)
        click.echo(f"工作流 '{name}' 已停用")
    except Exception as e:
        raise click.ClickException(str(e))


@schedule.command()
@click.argument("name")
def enable(name):
    """启用一个工作流。"""
    init_db()
    try:
        flow_service.enable_flow(name)
        click.echo(f"工作流 '{name}' 已启用")
    except Exception as e:
        raise click.ClickException(str(e))


async def _run_flow_with_pipeline(name):
    """在进程内事件流水线已引导的情况下运行一个工作流。

    ``execute_flow`` -> ``create_terminal`` -> ``provider.initialize`` 依赖 FIFO
    读取器 -> EventBus -> StatusMonitor 这条流水线给 StatusMonitor 缓冲区喂数据。
    在服务进程之外这条流水线不在跑，所以必须在这里把事件循环注册到 bus 上，并启动
    StatusMonitor/LogWriter 两个消费者；否则 ``wait_for_shell``/``wait_until_status``
    永远看不到输出，初始化会一直卡到超时。
    """
    from museloop.services.event_bus import bus
    from museloop.services.log_writer import log_writer
    from museloop.services.status_monitor import status_monitor

    bus.set_loop(asyncio.get_running_loop())
    status_task = asyncio.create_task(status_monitor.run())
    log_task = asyncio.create_task(log_writer.run())
    try:
        return await flow_service.execute_flow(name)
    finally:
        status_task.cancel()
        log_task.cancel()
        await asyncio.gather(status_task, log_task, return_exceptions=True)


@schedule.command()
@click.argument("name")
def run(name):
    """手动运行一个工作流。"""
    init_db()
    try:
        # 在事件驱动架构里 execute_flow 是异步的（它要 await 异步的 create_terminal）；
        # 这个同步命令在引导好事件流水线之后把它跑到结束（见 _run_flow_with_pipeline）。
        executed = asyncio.run(_run_flow_with_pipeline(name))
        if executed:
            click.echo(f"工作流 '{name}' 执行完成")
        else:
            click.echo(f"工作流 '{name}' 已跳过（execute=false）")
    except Exception as e:
        raise click.ClickException(str(e))


@click.group(name="flow", hidden=True)
def flow():
    """【已弃用】'museloop schedule' 的别名。"""
    click.secho(
        "警告：'museloop flow' 已弃用，请改用 'museloop schedule'。",
        fg="yellow",
        err=True,
    )


# 共用同一批子命令对象，保证别名行为完全一致（issue #378）。
for _cmd in schedule.commands.values():
    flow.add_command(_cmd)
