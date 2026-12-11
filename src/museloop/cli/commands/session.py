"""CLI Agent Orchestrator 的会话命令。"""

import json
import sys
import time
from urllib.parse import quote

import click

from museloop.constants import API_BASE_URL
from museloop.models.terminal import TerminalStatus
from museloop.utils import api_http
from museloop.utils.terminal import poll_until_done

# 同步发送的默认轮询超时（秒）。用 --timeout 覆盖。
_DEFAULT_SEND_TIMEOUT = 300


def _get_sessions():
    response = api_http.get(f"{API_BASE_URL}/sessions")
    response.raise_for_status()
    return response.json()


def _get_terminals(session_name):
    response = api_http.get(f"{API_BASE_URL}/sessions/{quote(session_name, safe='')}/terminals")
    response.raise_for_status()
    return response.json()


def _get_terminal(terminal_id):
    response = api_http.get(f"{API_BASE_URL}/terminals/{terminal_id}")
    response.raise_for_status()
    return response.json()


def _get_terminal_output(terminal_id):
    response = api_http.get(
        f"{API_BASE_URL}/terminals/{terminal_id}/output", params={"mode": "last"}
    )
    response.raise_for_status()
    return response.json()


def _resolve_conductor(session_name):
    """返回某个会话的（主持节点, 全部终端）。

    下标 0 是该会话现存最老的终端 —— 通常就是主持节点 —— 顺序由
    ``GET /sessions/{name}/terminals`` 保证；说明见该接口的描述，包括为什么这只是尽力
    而为而不是身份标识。
    """
    terminals = _get_terminals(session_name)
    if not terminals:
        raise click.ClickException(f"会话 '{session_name}' 里没有终端")
    return terminals[0], terminals


def _format_launch_model(terminal):
    """把存下的启动模型状态渲染成给使用者看的文字。"""
    honored = terminal.get("model_honored")
    if honored is None:
        return "未知", "未知"
    return terminal.get("model") or "provider 默认值", "是" if honored else "否"


def _format_kept_until(value) -> str:
    """把被保留的工作节点的窗口结束时间（接口给的 ISO 时间）格式化成 ``YYYY-MM-DD HH:MM``。"""
    if not value:
        return "-"
    text = str(value).replace("T", " ")
    return text[:16] + (" UTC" if text.endswith(("Z", "+00:00")) else "")


@click.group()
def session():
    """管理 MUSELOOP 会话。

    需要 museloop-server 正在运行。

    \b
    示例：
      museloop session list
      museloop session status museloop-1a2b3c4d --workers
      museloop session send museloop-1a2b3c4d "汇报一下你的进展" --timeout 600
    """


@session.command("list")
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出")
def list_sessions(as_json):
    """列出所有活跃的 MUSELOOP 会话。

    需要 museloop-server 正在运行。
    """
    try:
        sessions = _get_sessions()
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"Failed to connect to museloop-server: {e}")

    if not sessions:
        if as_json:
            click.echo("[]")
        else:
            click.echo("没有活跃的会话")
        return

    rows = []
    for s in sessions:
        try:
            terminals = _get_terminals(s["name"])
            # 下标 0 是主持节点 —— 见 _resolve_conductor。
            conductor = terminals[0] if terminals else None
            if conductor:
                conductor = _get_terminal(conductor["id"])
            rows.append((s["name"], conductor, len(terminals)))
        except api_http.exceptions.RequestException:
            continue

    if as_json:
        result = []
        for name, conductor, terminal_count in rows:
            result.append(
                {
                    "session": name,
                    "conductor": (
                        {
                            "id": conductor["id"],
                            "agent_profile": conductor.get("agent_profile"),
                            "provider": conductor.get("provider"),
                            "status": conductor.get("status"),
                        }
                        if conductor
                        else None
                    ),
                    "terminal_count": terminal_count,
                }
            )
        click.echo(json.dumps(result, indent=2))
    else:
        click.echo(f"{'会话':<25} {'主持节点':<12} {'状态':<15} {'终端数':<10}")
        click.echo("-" * 65)
        for name, conductor, terminal_count in rows:
            conductor_id = conductor["id"] if conductor else "无"
            status = conductor.get("status", "无") if conductor else "无"
            click.echo(f"{name:<25} {conductor_id:<12} {status:<15} {terminal_count:<10}")


@session.command()
@click.argument("session_name")
@click.option("--terminal", "terminal_id", help="指定某个终端 ID")
@click.option(
    "--workers",
    is_flag=True,
    help="显示所有非主持节点的终端（指定 --terminal 时忽略）",
)
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出")
def status(session_name, terminal_id, workers, as_json):
    """显示会话主持节点（或指定终端）的状态。

    需要 museloop-server 正在运行。
    """
    try:
        if terminal_id:
            target = _get_terminal(terminal_id)
            all_terminals = []
        else:
            conductor_raw, all_terminals = _resolve_conductor(session_name)
            target = _get_terminal(conductor_raw["id"])
            if workers:
                # 会话列表里是存下的元数据，不是实时状态。
                # 工作节点也走和主持节点同一个详情接口来读。
                all_terminals[1:] = [_get_terminal(t["id"]) for t in all_terminals[1:]]
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"Failed to connect to museloop-server: {e}")

    try:
        output_data = _get_terminal_output(target["id"])
        last_output = output_data.get("output")
    except api_http.exceptions.RequestException:
        last_output = None

    if as_json:
        result = {
            "session": session_name,
            "conductor": {
                "id": target["id"],
                "agent_profile": target.get("agent_profile"),
                "provider": target.get("provider"),
                "model": target.get("model"),
                "model_honored": target.get("model_honored"),
                "status": target.get("status"),
                "ephemeral": target.get("ephemeral") is True,
                "last_output": last_output,
            },
        }
        if workers and not terminal_id:
            result["workers"] = [
                {
                    "id": t["id"],
                    "agent_profile": t.get("agent_profile"),
                    "provider": t.get("provider"),
                    "model": t.get("model"),
                    "model_honored": t.get("model_honored"),
                    "status": t.get("status"),
                    "ephemeral": t.get("ephemeral") is True,
                    # #1225: only for a kept worker, so the output is unchanged otherwise.
                    **({"kept_until": t["kept_until"]} if t.get("kept_until") else {}),
                }
                for t in all_terminals[1:]
            ]
        click.echo(json.dumps(result, indent=2))
        return

    click.echo(f"会话：    {session_name}")
    click.echo(f"终端：    {target['id']}")
    click.echo(f"智能体：  {target.get('agent_profile', '无')}")
    click.echo(f"Provider：{target.get('provider', '无')}")
    target_model, target_honored = _format_launch_model(target)
    click.echo(f"模型：    {target_model}")
    click.echo(f"已采用：  {target_honored}")
    click.echo(f"状态：    {target.get('status', '无')}")
    if target.get("ephemeral") is True:
        click.echo("临时节点：是")

    if last_output:
        lines = last_output.splitlines()
        truncated = lines[:20]
        click.echo("\n最后一次回复：")
        click.echo("\n".join(truncated))
        if len(lines) > 20:
            click.echo(f"……（还有 {len(lines) - 20} 行）")
    else:
        click.echo("\n没有可显示的最后回复")

    if workers and not terminal_id:
        worker_terminals = all_terminals[1:]
        if worker_terminals:
            # #1225：只有存在被保留的工作节点时才加一列「保留至」，这样在关闭「保留
            # 已完成的智能体」功能时表格形状不变。
            any_kept = any(t.get("kept_until") for t in worker_terminals)
            any_ephemeral = any(t.get("ephemeral") is True for t in worker_terminals)
            ephemeral_header = f" {'临时':<9}" if any_ephemeral else ""
            kept_header = f" {'保留至':<20}" if any_kept else ""
            click.echo(
                f"\n{'ID':<12} {'智能体':<20} {'PROVIDER':<15} "
                f"{'模型':<20} {'已采用':<8} {'状态':<15}{ephemeral_header}{kept_header}"
            )
            click.echo("-" * ((116 if any_kept else 95) + (10 if any_ephemeral else 0)))
            for t in worker_terminals:
                worker_model, worker_honored = _format_launch_model(t)
                ephemeral_cell = (
                    f" {'是' if t.get('ephemeral') is True else '':<9}" if any_ephemeral else ""
                )
                kept_cell = f" {_format_kept_until(t.get('kept_until')):<20}" if any_kept else ""
                click.echo(
                    f"{t['id']:<12} {t.get('agent_profile', '无'):<20} "
                    f"{t.get('provider', '无'):<15} "
                    f"{worker_model:<20} "
                    f"{worker_honored:<8} {t.get('status', '无'):<15}{ephemeral_cell}{kept_cell}"
                )
        else:
            click.echo("\n没有工作节点终端")


@session.command()
@click.argument("session_name")
@click.argument("message")
@click.option("--terminal", "terminal_id", help="发给指定的终端 ID")
@click.option("--async", "is_async", is_flag=True, help="发出去就立即返回，不等结果")
@click.option(
    "--timeout",
    "timeout",
    type=int,
    default=None,
    help=f"超时秒数（默认 {_DEFAULT_SEND_TIMEOUT} 秒；与 --async 一起用时不生效）",
)
def send(session_name, message, terminal_id, is_async, timeout):
    """给会话的主持节点（或指定终端）发一条消息。

    需要 museloop-server 正在运行。
    """
    try:
        if terminal_id:
            target_id = terminal_id
        else:
            conductor, _ = _resolve_conductor(session_name)
            target_id = conductor["id"]

        status_resp = api_http.get(f"{API_BASE_URL}/terminals/{target_id}")
        status_resp.raise_for_status()
        status_payload = status_resp.json()
        status_payload = status_payload if isinstance(status_payload, dict) else {}
        current_status = status_payload.get("status")
        # "completed" 是合法的发送前状态：终端已结束上一个任务，随时可以接收新消息。
        if current_status not in (TerminalStatus.IDLE, TerminalStatus.COMPLETED):
            raise click.ClickException(
                f"终端 {target_id} 当前状态是 {current_status}。等它结束后再发。"
            )

        response = api_http.post(
            f"{API_BASE_URL}/terminals/{target_id}/input",
            params={"message": message},
        )
        response.raise_for_status()
        # 发送边界标出我们刚刚开启的这一轮，下面的等待据此拒绝在此之前拿到的状态 ——
        # 否则上一轮的 COMPLETED 还留在屏幕上，会立刻结束等待，我们就打印了它的答案或者
        # 画到一半的画面（#735）。更老的 museloop-server 不返回这个字段，那时退回固定 sleep
        # 加基于画面的等待。
        input_payload = response.json()
        input_payload = input_payload if isinstance(input_payload, dict) else {}
        boundary = input_payload.get("dispatch_boundary")
        boundary = boundary if isinstance(boundary, int) else None
    except (api_http.exceptions.RequestException, ValueError) as e:
        raise click.ClickException(f"连接 museloop-server 失败：{e}")

    if is_async:
        click.echo(f"消息已发给终端 {target_id}")
        return

    if boundary is None:
        time.sleep(3)
    effective_timeout = timeout if timeout is not None else _DEFAULT_SEND_TIMEOUT
    interrupted = False
    try:
        poll_until_done(target_id, effective_timeout, min_generation=boundary)
    except KeyboardInterrupt:
        interrupted = True

    try:
        output_resp = api_http.get(
            f"{API_BASE_URL}/terminals/{target_id}/output",
            params={"mode": "last"},
        )
        output_resp.raise_for_status()
        output = output_resp.json().get("output", "")
        if output:
            click.echo(output)
    except api_http.exceptions.RequestException as exc:
        if not interrupted:
            raise click.ClickException(f"获取智能体回复失败：{exc}") from exc

    if interrupted:
        sys.exit(130)
