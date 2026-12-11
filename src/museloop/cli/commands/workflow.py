"""CLI Agent Orchestrator CLI 的工作流编写命令（issue #312, N2）。

四个编写动词 —— ``validate`` / ``list`` / ``get`` / ``delete`` —— 各自是针对运行中的
museloop-server 上 ``/workflows`` 端点的瘦 HTTP 客户端（单一集成接缝，B2-BR-10）。本模块
从不直接 import ``workflow_spec_service`` 或 ``database``（项目禁止规则）。

运行生命周期动词 —— ``run`` / ``runs`` / ``status`` / ``wait`` / ``result`` / ``resume``
/ ``step`` / ``cancel`` —— 是针对 ``/workflows/runs`` 引擎端点的瘦 HTTP 客户端
（N5 + issue #505 + issue #640），沿用编写动词的风格。裸 ``run`` 经
``POST /workflows/runs:submit`` 异步提交，然后通过轮询 ``GET /workflows/runs/{id}``
跟随运行直到终态；``--wait`` 是在保留的 ``POST /workflows/runs`` 路径上的显式阻塞逃生口，
``--detach`` 提交后不跟随。``step`` 重新执行已记录运行中的单个步骤，不重跑整个工作流。
本模块从不直接 import ``workflow_service`` / ``script_runner`` / ``workflow_journal`` /
``database``（项目禁止规则 + issue #505 C-2，CI 导入守卫）—— 每个动词都只通过 REST 面
取数据。
"""

import json as _json
import os
import pathlib
import re
import sys
import time
from pathlib import Path
from urllib.parse import quote

import click

from museloop.constants import (
    API_BASE_URL,
    MCP_REQUEST_TIMEOUT,
    WORKFLOW_EVENTS_CONNECT_TIMEOUT,
    WORKFLOW_EVENTS_MAX_RECONNECTS,
    WORKFLOW_EVENTS_READ_TIMEOUT,
    WORKFLOW_FORMAT_VERSION,
    WORKFLOW_NAME_RE,
    WORKFLOW_POLL_INTERVAL_SECONDS,
    WORKFLOW_RUN_REQUEST_TIMEOUT,
    WORKFLOW_STEP_REQUEST_TIMEOUT,
)
from museloop.utils import api_http
from museloop.utils.workflow_events import SseFrame, parse_sse_frames


def _attach_terminal_caller(payload: dict) -> None:
    """当 CLI 运行在某个终端内时，在工作流请求上标出调用终端。

    智能体可能在自己的 shell 里运行 ``museloop workflow run`` 而非 MCP 工具；设置了
    ``MUSELOOP_TERMINAL_ID`` 时，服务器会按该终端记录的委托上限
    （``RunRecord.caller_id``、``utils/delegation.py``）限制运行创建的每个步骤，与 MCP
    ``workflow_run`` 工具一致。操作者 shell（无 id）不发送任何内容，请求与之前逐字节相同。
    """
    caller = os.environ.get("MUSELOOP_TERMINAL_ID")
    if caller:
        payload["caller_id"] = caller


# Whole-run states that end the follow/poll loop (mirror ``RunState``'s terminal
# members without importing the engine model — C-2 keeps this a thin HTTP client).
_TERMINAL_RUN_STATES = frozenset({"completed", "failed", "cancelled"})


def _authentication_failure_detail(
    response: api_http.Response,
    auth_headers: dict[str, str] | None,
) -> str | None:
    """解释 401，且不暴露已配置的凭据。"""
    if response.status_code != 401:
        return None
    if auth_headers:
        return "museloop-server 拒绝了已配置的本地认证凭据；请用有效 token 替换 MUSELOOP_AUTH_LOCAL_TOKEN"
    return "museloop-server 要求认证；请配置 MUSELOOP_AUTH_LOCAL_TOKEN，填入本服务器的 token"


def _render_lint_findings(findings: object) -> str:
    """把 422 响应的 ``findings`` 体渲染成每个问题一行人类可读文本。

    ``LintFinding`` 的四个字段全部输出，因为 ``line`` 是必需的、从 1 起算的锚点（FR-2.3），
    丢掉它就等于丢掉这个问题存在的意义。

    绝不回显源码。``_echo_spec_result`` 记下了理由，这里原样适用：「规格里可能含有操作者
    误粘贴的凭据，而终端输出是最容易泄漏它的地方。」问题用行号定位，让作者自己去看 ——
    问题负责定位，作者负责阅读。

    与 ``utils/orchestration.py::_render_lint_findings`` 刻意重复。``render_findings`` 返回
    ``List[dict]`` 而不是字符串，也没有可复用的共享渲染器，要统一就得让 CLI import
    orchestration 内部或新增模块，而这只为两处调用点。合并的触发条件是第三个调用方，
    而不是第二个 —— 与 Bolt 2 对其永不抛错的 git 包装器所做的判断相同。
    """
    if not isinstance(findings, list):
        return ""
    lines = []
    for finding in findings:
        if not isinstance(finding, dict):
            continue
        lines.append(
            f"{finding.get('severity', '?')} {finding.get('rule_id', '?')} "
            f"at line {finding.get('line', '?')}: {finding.get('message', '')}"
        )
    return "; ".join(lines)


def _approval_refusal_envelope(response: api_http.Response) -> dict | None:
    """若存在审批拒绝，返回其 MCP 兼容的 JSON 信封。"""
    try:
        body = response.json()
    except ValueError:
        return None
    if not isinstance(body, dict):
        return None
    detail = body.get("detail")
    if not isinstance(detail, dict):
        return None

    kind = detail.get("kind")
    if kind not in ("approval_required", "plan_identity_unavailable"):
        return None
    message = detail.get("message")
    refusal = {
        "ok": False,
        "class": kind,
        "plan_id": detail.get("plan_id"),
        "error": (
            message if isinstance(message, str) and message else f"status {response.status_code}"
        ),
    }
    if kind == "approval_required" and refusal["plan_id"]:
        refusal["error"] = _approval_refusal_message(refusal)
    return refusal


def _approval_refusal_message(refusal: dict) -> str:
    """把审批拒绝转成指明下一步动作的消息；若不是审批拒绝则返回 ""。

    Issue #583 Bolt 3（``authoring-sequence``）—— FR-10 序列中的 APPROVE 步骤。这里的 403
    不是要升级处理的权限问题：``plan_id`` 在运行开始时计算，所以新计划或变更计划的首次
    运行是被设计拒绝的，补救办法是人工执行一条命令。

    两种类别对应不同补救办法，绝不能混为一谈：

    * ``approval_required`` -> 把标识符和命令作为人工操作者的动作呈现，然后停止。这里
      刻意不做重试：围绕人工授权闸门的循环等于靠重复绕过它。
    * ``plan_identity_unavailable`` -> MUSELOOP 没能完成自身的冻结。此时没有可批准的标识符，
      弹出审批提示会让人去找一个并不存在、也不该授予的计划，正确动作是重试。

    响应体不是审批拒绝时返回 ""，让调用方回落到常规错误路径 —— 对仍返回字符串
    ``detail`` 的旧版服务器同样成立。
    """
    kind = refusal["class"]
    message = refusal["error"]
    if kind == "plan_identity_unavailable":
        return (
            f"{message}\n无法计算计划标识符，因此没有可批准的对象。上面给出的原因说明了需要改什么。"
        )
    if kind == "approval_required":
        plan_id = refusal["plan_id"]
        if not plan_id:
            return ""
        command = f"museloop workflow approve {plan_id}"
        if (
            command not in message
            or "human approval" not in message
            or "Approve it with" in message
        ):
            message = (
                f"计划 '{plan_id}' 需要人工审批后才能运行："
                + f"由操作者用 `{command}` 批准，然后再次运行。"
            )
        footer = "审批是人的决策；智能体不得代行授权。"
        if not message.endswith(footer):
            message += "\n" + footer
        return str(message)
    return ""


def _extract_detail(response: api_http.Response, fallback: str) -> str:
    """从 FastAPI 错误响应中取出人类可读消息。

    在这个 API 上 ``detail`` 不总是字符串，对象分支就是本函数在 issue #583 Bolt 3
    （``authoring-sequence``）改动的原因。对象形状共有两种，且集合是封闭的 —— 加第三种之前
    先看 ``api/main.py``，因为第三种形状就是第三份响应体契约：

    * ``{kind, plan_id, message}`` —— 审批拒绝（403）或冻结失败（503）。升级路由的 409 是同一
      形状但没有 ``plan_id``（``{message, kind}``）。
    * ``{findings: [...]}`` —— 运行路径上的 422 lint 失败。

    之前的版本返回 ``str(body["detail"])``，遇到对象就向人打印 Python dict 的 repr。这是两个
    读取器里更刺眼的一种失败；MCP 服务端的等价实现则落入自己的 fallback，静默丢掉了标识符。

    字符串分支是永久的，不是遗留 —— 删掉它不算清理。这个 API 的大部分仍然返回字符串
    ``detail``；只有三条路由携带对象，各自对应一种情况。

    ``list`` 会落入 fallback，而该形状是真实存在的而非假想：FastAPI 自己的请求校验错误会产生
    ``{"detail": [{"loc": ..., "msg": ...}]}``。用字符串键去下标它会上抛，所以这串
    ``isinstance`` 判断让陌生形状变成 fallback 而不是 traceback。
    """
    try:
        body = response.json()
    except ValueError:
        return fallback
    if not isinstance(body, dict):
        return fallback
    detail = body.get("detail")
    if isinstance(detail, dict):
        message = detail.get("message")
        if isinstance(message, str) and message:
            return message
        rendered = _render_lint_findings(detail.get("findings"))
        return rendered or fallback
    if isinstance(detail, str) and detail:
        return detail
    return fallback


#: HTTP status -> the refusal class carried in the ``--json`` error envelope for the authoring verbs
#: (issue #583 Bolt 3, ``authoring-cli-verbs``). A CLOSED set: the classes exist so a script can branch
#: without parsing prose, which is why exit codes stay uniform at 1 rather than growing a private
#: taxonomy the other thirteen verbs do not have.
_AUTHORING_ERROR_CLASSES = {
    400: "invalid_request",
    404: "not_found",
}


def _emit_json_failure(envelope: dict) -> None:
    """向 stdout 写出且只写出一个 JSON 失败文档，然后保留退出码 1。"""
    click.echo(_json.dumps(envelope, indent=2))
    raise click.exceptions.Exit(1)


def _quoted_workflow_name(name: str, as_json: bool) -> str:
    """校验裸工作流名，并返回其 URL 安全的路径段。"""
    if re.fullmatch(WORKFLOW_NAME_RE, name):
        return quote(name, safe="")

    message = f"工作流名 '{name}' 非法：必须匹配 [A-Za-z0-9_-]{{1,64}}"
    if as_json:
        _emit_json_failure(
            {
                "ok": False,
                "class": "invalid_request",
                "message": message,
            }
        )
    raise click.ClickException(message)


def _authoring_failure(
    response: api_http.Response,
    as_json: bool,
    fallback: str,
    operation: str,
    auth_headers: dict[str, str] | None = None,
) -> "click.ClickException":
    """构造编写调用被拒时的异常，并遵循 ``--json``。

    所有类别的退出码都是 1（与其它每个 ``museloop workflow`` 动词一致）；机器可读的区分放在信封里。
    create 与 update 使用与 MCP 相同的词表：分别是 ``already_exists`` 和 ``stale_hash``。lint 失败
    以 400 invalid-request 响应到达；编写侧没有活跃的 422 分支。
    """
    envelope = _authoring_envelope(response, fallback, operation, auth_headers)
    if not as_json:
        return click.ClickException(envelope["message"])
    _emit_json_failure(envelope)
    raise AssertionError("unreachable")


def _authoring_envelope(
    response: api_http.Response,
    fallback: str,
    operation: str,
    auth_headers: dict[str, str] | None = None,
) -> dict:
    """编写调用被拒时的 ``--json`` 失败文档（由 ``_authoring_failure`` 使用）。"""
    detail = _authentication_failure_detail(response, auth_headers) or _extract_detail(
        response, fallback
    )
    error_class = _AUTHORING_ERROR_CLASSES.get(response.status_code, "error")
    if response.status_code == 409:
        error_class = "already_exists" if operation == "create" else "stale_hash"
        if operation == "upgrade":
            # The upgrade routes say which 409 it is; only stale_hash is fixed by retrying.
            error_class = _detail_kind(response) or error_class
    return {
        "ok": False,
        "class": error_class,
        "status": response.status_code,
        "message": detail,
    }


def _detail_kind(response: api_http.Response) -> str | None:
    """对象形式 ``detail`` 的 ``kind``（例如升级 409 的），没有则返回 None。"""
    try:
        body = response.json()
    except ValueError:
        return None
    detail = body.get("detail") if isinstance(body, dict) else None
    kind = detail.get("kind") if isinstance(detail, dict) else None
    return kind if isinstance(kind, str) and kind else None


def _usage_failure(message: str, as_json: bool) -> None:
    """在任何请求之前拒绝不合法的参数组合，并遵循 ``--json``。"""
    if as_json:
        _emit_json_failure({"ok": False, "class": "invalid_request", "message": message})
    raise click.ClickException(message)


def _auth_not_configured(
    exc: api_http.AuthNotConfiguredError, as_json: bool
) -> "click.ClickException":
    """报告认证拒绝，而不把它说成服务器不可达。"""
    if as_json:
        _emit_json_failure({"ok": False, "class": "auth_not_configured", "message": str(exc)})
    return click.ClickException(str(exc))


def _unreachable(exc: Exception, as_json: bool) -> "click.ClickException":
    """传输失败不是拒绝，也不得读起来像拒绝。

    操作者的动作完全不同 —— 启动服务器 versus 修规格 —— 所以这里带自己的类别，而不揉进上面的
    拒绝集合。
    """
    if not as_json:
        return click.ClickException(f"无法连接 museloop-server：{exc}")
    _emit_json_failure(
        {"ok": False, "class": "unreachable", "message": f"无法连接 museloop-server：{exc}"}
    )
    raise AssertionError("unreachable")


def _echo_spec_result(record: dict, as_json: bool, verb: str) -> None:
    """报告一次成功的 create/update。

    ``content_hash`` 是刻意打印的：``update`` 强制要求 ``--expected-hash``，把新哈希交回去
    才能让下一次调用保持一行，而不必中间插一个 ``museloop workflow get``。源码永不回显 —— 规格里可能
    含有操作者误粘贴的凭据，而终端输出是最容易泄漏它的地方。
    """
    if as_json:
        click.echo(_json.dumps({**record, "ok": True}, indent=2))
        return
    click.echo(f"{verb} {record['name']}")
    click.echo(f"  路径: {record.get('path')}")
    click.echo(f"  哈希: {record.get('content_hash')}")
    rendered_findings = _render_lint_findings(record.get("findings"))
    if rendered_findings:
        click.echo(f"  {rendered_findings}")


@click.group()
def workflow():
    """编写与查看 MUSELOOP 工作流规格。"""


@workflow.command(name="create", short_help="创建 Python 工作流规格。")
@click.argument("name")
@click.option(
    "--from-file",
    "from_file",
    required=True,
    type=click.Path(exists=True, dir_okay=False, readable=True),
    help="新规格的 Python 源文件路径。",
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def create_cmd(name, from_file, as_json):
    """从 Python 源文件创建名为 NAME 的**新**工作流规格。

    拒绝覆盖已有规格 —— 那请用 `museloop workflow update`。只支持 Python；YAML 时代的名称会被拒绝，
    错误消息会指明这一限制。

    源码以**文本**发送，由**服务器**决定它落在哪里：校验、lint 门禁、路径围堵、原子写入与
    索引更新都在那边完成。本命令只打开一个文件 —— 你指定的那个 —— 从不触碰规格目录本身。

    打印新规格的 `content_hash`，也就是接下来 `museloop workflow update` 需要的东西。

    退出码：
      0  已创建
      1  被拒绝，或请求出错（`--json` 会带上机器可读的类别）
    """
    try:
        source = pathlib.Path(from_file).read_text()
    except (OSError, ValueError) as e:
        raise click.ClickException(f"无法读取 {from_file}：{e}")

    auth_headers = api_http.auth_headers_for(API_BASE_URL) or None
    try:
        response = api_http.post(
            f"{API_BASE_URL}/workflows",
            json={"name": name, "source": source},
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise _unreachable(e, as_json)

    if response.status_code not in (200, 201):
        # The server's own message is surfaced verbatim rather than replaced by a generic phrase: the
        # over-cap refusal names the actual byte limit, and the YAML refusal names the restriction.
        # Substituting "invalid request" here would throw away the only actionable part.
        raise _authoring_failure(
            response, as_json, f"status {response.status_code}", "create", auth_headers
        )

    _echo_spec_result(response.json(), as_json, "已创建")


@workflow.command(name="update", short_help="更新 Python 工作流规格。")
@click.argument("name")
@click.option(
    "--from-file",
    "from_file",
    required=True,
    type=click.Path(exists=True, dir_okay=False, readable=True),
    help="替换用的 Python 源文件路径。",
)
@click.option(
    "--expected-hash",
    "expected_hash",
    required=True,
    help="你认为该规格当前持有的 content_hash（见 `museloop workflow get`）。",
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def update_cmd(name, from_file, expected_hash, as_json):
    """替换**已存在**的工作流规格源码，过期的更新一律拒绝。

    拒绝创建 —— 那请用 `museloop workflow create`。

    `--expected-hash` 是必需的，且永远不替你计算，这是刻意的。它是你对「自己要替换什么」的断言，
    而这条断言就是整个机制：从即将被覆盖的文件推出的哈希总会匹配，检查就会无条件通过，而读取与
    写入之间发生并发编辑恰恰就是会溜过去的情况。也没有 `--force`，理由相同 —— 一条无防护的
    路径存在，就一定会被用到。

    当前哈希可从 `museloop workflow get NAME` 取得（在 `Hash:` 行），或取自本命令与 `create` 成功时
    打印的 `hash` 字段。

    退出码：
      0  已更新
      1  被拒绝，或请求出错（`--json` 会带上机器可读的类别）
    """
    quoted_name = _quoted_workflow_name(name, as_json)
    try:
        source = pathlib.Path(from_file).read_text()
    except (OSError, ValueError) as e:
        raise click.ClickException(f"无法读取 {from_file}：{e}")

    auth_headers = api_http.auth_headers_for(API_BASE_URL) or None
    try:
        response = api_http.put(
            f"{API_BASE_URL}/workflows/{quoted_name}",
            json={"source": source, "expected_hash": expected_hash},
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise _unreachable(e, as_json)

    if response.status_code != 200:
        raise _authoring_failure(
            response, as_json, f"status {response.status_code}", "update", auth_headers
        )

    _echo_spec_result(response.json(), as_json, "已更新")


@workflow.command(name="validate")
@click.argument("file")
@click.option(
    "--json", "as_json", is_flag=True, default=False, help="以 JSON 输出 ValidationResult。"
)
def validate_cmd(file, as_json):
    """校验工作流规格文件，**不运行**它。

    需要运行中的 museloop-server。

    \b
    退出码：
      0  规格有效（pass 或 pass_reserved）
      1  规格校验失败、需要升级到当前 YAML 格式（upgrade_required），或请求出错
    """
    auth_headers = api_http.auth_headers_for(API_BASE_URL) or None
    try:
        response = api_http.post(
            f"{API_BASE_URL}/workflows/validate",
            json={"path": file},
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise _unreachable(e, as_json)

    if response.status_code != 200:
        raise _authoring_failure(
            response,
            as_json,
            f"status {response.status_code}",
            "validate",
            auth_headers,
        )

    result = response.json()
    if as_json:
        click.echo(_json.dumps(result, indent=2))
    else:
        status = result.get("status", "fail")
        if status in ("pass", "pass_reserved"):
            click.echo("有效")
            for note in result.get("reserved_notes", []):
                click.echo(f"  提示: {note}")
        elif status == "upgrade_required":
            click.echo(
                f"需要升级：该文件使用 YAML 格式 {result.get('format_version')}。"
                "运行 `museloop workflow upgrade <name>` 升级它。",
                err=True,
            )
            for key in result.get("removed_keys", []):
                click.echo(f"  升级会移除: {key}", err=True)
        else:
            click.echo("无效", err=True)
            for err in result.get("errors", []):
                click.echo(f"  错误: {err}", err=True)

    # Only a valid spec exits 0: a file this MUSELOOP refuses to run must fail a CI gate.
    if result.get("status") not in ("pass", "pass_reserved"):
        raise click.exceptions.Exit(1)


def _list_workflows(as_json, scan_dir=None):
    """GET 工作流索引行，或抛出映射状态码的 ClickException。"""
    params = {}
    if scan_dir is not None:
        params["dir"] = scan_dir
    try:
        response = api_http.get(
            f"{API_BASE_URL}/workflows",
            params=params,
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")
    if response.status_code == 400:
        raise click.ClickException(_extract_detail(response, "请求非法"))
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))
    return response.json()


@workflow.command(name="list")
@click.option("--dir", "scan_dir", default=None, help="扫描规格文件的目录。")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出这些行。")
def list_cmd(scan_dir, as_json):
    """列出已索引的工作流（由磁盘上的规格文件重建）。

    需要运行中的 museloop-server。
    """
    rows = _list_workflows(as_json, scan_dir)
    if as_json:
        click.echo(_json.dumps(rows, indent=2))
        return
    if not rows:
        click.echo("未找到工作流。")
        return
    header = f"{'名称':<30} {'模式':<12} {'步骤':<6} 描述"
    click.echo(header)
    click.echo("-" * len(header))
    for row in rows:
        # A script-tier spec has no static step count (it is determined at run
        # time), so its index row carries ``step_count=None``. Render that as a
        # ``-`` placeholder — formatting ``None`` with the ``:<6`` numeric field
        # would raise a TypeError and crash the whole listing.
        step_count = row.get("step_count")
        steps_cell = "-" if step_count is None else str(step_count)
        click.echo(
            f"{row['name']:<30} {row['mode']:<12} {steps_cell:<6} {row.get('description', '')}"
        )


@workflow.command(name="get")
@click.argument("name")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出规格。")
def get_cmd(name, as_json):
    """展示已索引工作流的已解析、已校验规格。"""
    quoted_name = _quoted_workflow_name(name, as_json)
    auth_headers = api_http.auth_headers_for(API_BASE_URL) or None
    try:
        response = api_http.get(
            f"{API_BASE_URL}/workflows/{quoted_name}",
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    authentication_detail = _authentication_failure_detail(response, auth_headers)
    if authentication_detail:
        raise click.ClickException(authentication_detail)
    if response.status_code == 404:
        raise click.ClickException(f"未知工作流 '{name}'")
    if response.status_code == 400:
        raise click.ClickException(_extract_detail(response, "请求非法"))
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    spec = response.json()
    if as_json:
        click.echo(_json.dumps(spec, indent=2))
        return
    click.echo(f"名称:        {spec['name']}")
    mode = spec.get("mode") or ("script" if "source" in spec else None)
    if mode:
        click.echo(f"模式:        {mode}")
    click.echo(f"描述:        {spec.get('description', '') or '(无)'}")
    steps = spec.get("steps")
    if isinstance(steps, list):
        click.echo(f"步骤:        {len(steps)}")
    # issue #583 Bolt 3 (``authoring-cli-verbs``): ``museloop workflow update`` requires an
    # ``--expected-hash`` and this was the only place a human could have found it — it was in the
    # ``--json`` output all along but absent from the table, so the required flag would have meant
    # piping through jq for the one verb that needs it most. GUARDED rather than unconditional: a
    # body without a content_hash must not print "Hash: None", which would read like a defect.
    # The server sends one for Python specs and, since YAML specs became writable, for YAML specs too.
    content_hash = spec.get("content_hash")
    if content_hash:
        click.echo(f"哈希:        {content_hash}")
    for step in spec.get("steps", []):
        click.echo(f"  - {step['id']} ({step['provider']}/{step['agent']})")


@workflow.command(name="approve")
@click.argument("plan_id")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出审批记录。")
def approve_cmd(plan_id, as_json):
    """批准 PLAN_ID，使其下的运行可以开始。

    计划标识符在运行开始时根据工作流中影响执行的字段计算，所以**新计划或变更过的计划**会先被拒绝
    一次，然后才能批准：先运行它，从拒绝消息里拷出 plan_id，让操作者在这里记录批准，再重新运行。
    脚本类工作流默认开启审批强制，除非操作者已关闭。

    重复批准是无害且不改动任何东西的：最初的批准人与时间戳会被保留并回报，所以「之前已批准」
    与「刚由我批准」可以区分。

    **无法撤销审批**，这是刻意的。一条更新路径可以把已有审批指向变更过的计划，从而让无人评审过
    的工作带着一个真实审批执行。

    记录的批准人是本地 OS 账号。它代表**来源，不是身份** —— 没有人验证它，MUSELOOP 以调用者的身份运行。

    需要运行中的 museloop-server。

    \b
    退出码：
      0  该计划已批准（无论本次调用完成批准还是发现它已批准）
      1  请求被拒绝，或无法连接服务器
    """
    try:
        response = api_http.post(
            f"{API_BASE_URL}/workflows/plans/approve",
            # plan_id rides the BODY, never the path: it contains a ':' and must reach the server
            # verbatim, because a normalisation is how two distinct plans could share one approval.
            json={"plan_id": plan_id},
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 400:
        raise click.ClickException(_extract_detail(response, "请求非法"))
    if response.status_code == 403:
        raise click.ClickException(
            _extract_detail(response, "禁止：批准计划需要 museloop:admin 权限范围")
        )
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    record = response.json()
    if as_json:
        click.echo(_json.dumps(record, indent=2))
        return

    if record.get("changed"):
        click.echo(f"已批准 {record['plan_id']}")
    else:
        click.echo(f"{record['plan_id']} 此前已批准（无变更）")
    click.echo(f"  时间: {record.get('approved_at')}")
    click.echo(f"  批准人: {record.get('approved_by')}  (本地账号；来源，不是身份)")


@workflow.command(name="delete")
@click.argument("name")
@click.option("--yes", "-y", is_flag=True, help="跳过确认提示。")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def delete_cmd(name, yes, as_json):
    """删除工作流的规格文件及其索引行。"""
    quoted_name = _quoted_workflow_name(name, as_json)
    if not yes:
        click.confirm(f"删除工作流 '{name}'？", abort=True)
    auth_headers = api_http.auth_headers_for(API_BASE_URL) or None
    try:
        response = api_http.delete(
            f"{API_BASE_URL}/workflows/{quoted_name}",
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    authentication_detail = _authentication_failure_detail(response, auth_headers)
    if authentication_detail:
        raise click.ClickException(authentication_detail)
    if response.status_code == 404:
        raise click.ClickException(f"未知工作流 '{name}'")
    if response.status_code == 400:
        raise click.ClickException(_extract_detail(response, "请求非法"))
    if response.status_code not in (200, 204):
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))
    if as_json:
        click.echo(_json.dumps({"ok": True, "name": name}, indent=2))
        return
    click.echo(f"已删除 '{name}'")


class _UpgradeFailure(Exception):
    """某个目标的升级调用被拒绝或无法发起。

    ``envelope`` 就是编写动词输出的 ``--json`` 失败文档（``_authoring_envelope``），
    所以 ``upgrade --json`` 报错的形状与 ``create``、``update``、``validate`` 一致。
    ``--all`` 记录它然后继续。
    """

    def __init__(self, envelope: dict) -> None:
        super().__init__(envelope["message"])
        self.envelope = envelope


def _upgrade_call(method, name, fallback, **kwargs):
    """GET 或 POST ``/workflows/{name}/upgrade``；返回响应体，或抛出 _UpgradeFailure。"""
    if not re.fullmatch(WORKFLOW_NAME_RE, name):
        raise _UpgradeFailure(
            {
                "ok": False,
                "class": "invalid_request",
                "message": f"工作流名 '{name}' 非法：必须匹配 [A-Za-z0-9_-]{{1,64}}",
            }
        )
    auth_headers = api_http.auth_headers_for(API_BASE_URL) or None
    try:
        response = method(
            f"{API_BASE_URL}/workflows/{quote(name, safe='')}/upgrade",
            timeout=MCP_REQUEST_TIMEOUT,
            **kwargs,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _UpgradeFailure({"ok": False, "class": "auth_not_configured", "message": str(exc)})
    except api_http.exceptions.RequestException as exc:
        raise _UpgradeFailure(
            {
                "ok": False,
                "class": "unreachable",
                "message": f"无法连接 museloop-server：{exc}",
            }
        )
    if response.status_code != 200:
        if response.status_code == 404:
            fallback = f"未知工作流 '{name}'"
        elif response.status_code not in (400, 409):
            fallback = f"状态 {response.status_code}"
        raise _UpgradeFailure(_authoring_envelope(response, fallback, "upgrade", auth_headers))
    return response.json()


def _preview_upgrade(name):
    """GET 单个工作流的升级，或抛出 _UpgradeFailure。"""
    return _upgrade_call(api_http.get, name, "无法升级")


def _apply_upgrade(name, expected_hash):
    """POST 单个工作流的升级，或抛出 _UpgradeFailure。"""
    return _upgrade_call(api_http.post, name, "无法升级", json={"expected_hash": expected_hash})


def _upgrade_one(target, yes, as_json):
    """预览、展示、确认并写入单个工作流的升级；返回其结果。"""
    preview = _preview_upgrade(target)
    reported = {
        "removed_keys": list(preview.get("removed_keys") or []),
        "has_comments": bool(preview.get("has_comments")),
    }
    if not preview["needs_upgrade"]:
        if not as_json:
            click.echo(f"{target}: 已使用当前格式")
        return {"name": target, "upgraded": False, "reason": "已是当前格式", **reported}
    if not as_json:
        click.echo(f"\n{target}: 格式 {preview['from_version']} -> {preview['to_version']}")
        if reported["removed_keys"]:
            click.echo(f"  移除格式 1 忽略的键: {', '.join(reported['removed_keys'])}")
        if reported["has_comments"]:
            click.echo("  提示: 重写文件后无法保留注释")
        click.echo(_unified_diff(preview["source"], preview["upgraded_source"], target))
    # --json never prompts: upgrade_cmd refuses --json without --yes before any request.
    if not yes and not click.confirm(f"写入 '{target}' 的升级？"):
        return {"name": target, "upgraded": False, "reason": "已放弃", **reported}
    written = _apply_upgrade(target, preview["content_hash"])
    if not as_json:
        click.echo(f"已升级 '{target}'")
    return {
        "name": target,
        "upgraded": True,
        "content_hash": written["content_hash"],
        **reported,
    }


@workflow.command(name="upgrade")
@click.argument("name", required=False)
@click.option("--all", "upgrade_all", is_flag=True, help="升级所有需要升级的工作流。")
@click.option("--yes", "-y", is_flag=True, help="不询问确认直接写入。")
@click.option(
    "--json",
    "as_json",
    is_flag=True,
    default=False,
    help="以 JSON 输出结果。需要 --yes，因为它无法在写入前询问。",
)
def upgrade_cmd(name, upgrade_all, yes, as_json):
    """把 YAML 工作流升级到当前规格格式。

    给出存放在 MUSELOOP 工作流目录里的工作流的 NAME，或用 --all 处理该目录下所有需要升级的
    工作流。先展示 diff，然后 MUSELOOP 在写入前询问，除非给了 --yes。--json 不会询问，所以
    它需要 --yes。使用 --all 时，单个工作流失败不会阻止其它工作流：每个结果都会打印，
    只要有失败，命令就以 1 退出。需要运行中的 museloop-server。
    """
    if upgrade_all == bool(name):
        _usage_failure("给出工作流名，或用 --all，但不能用两个", as_json)
    if as_json and not yes:
        _usage_failure("--json 无法在写入前询问，请加上 --yes 来写入升级", as_json)

    if name is not None:
        try:
            result = _upgrade_one(name, yes, as_json)
        except _UpgradeFailure as exc:
            if as_json:
                _emit_json_failure(exc.envelope)
            raise click.ClickException(str(exc))
        if as_json:
            click.echo(_json.dumps({"upgraded": [result]}, indent=2))
        return

    targets = [
        row["name"]
        for row in _list_workflows(as_json)
        if row.get("format_version") not in (None, WORKFLOW_FORMAT_VERSION)
    ]
    if not targets:
        if as_json:
            click.echo(_json.dumps({"upgraded": [], "message": "没有需要升级的对象"}, indent=2))
        else:
            click.echo("所有工作流都已是当前格式。")
        return

    results = []
    failed = 0
    for target in targets:
        try:
            results.append(_upgrade_one(target, yes, as_json))
        except _UpgradeFailure as exc:
            failed += 1
            results.append({"name": target, "upgraded": False, "error": exc.envelope})
            if not as_json:
                click.echo(f"{target}: 升级失败：{exc}", err=True)

    if as_json:
        document: dict = {"upgraded": results}
        if failed:
            document["ok"] = False
        click.echo(_json.dumps(document, indent=2))
        if failed:
            raise click.exceptions.Exit(1)
        return
    if failed:
        raise click.ClickException(f"{len(targets)} 个工作流中有 {failed} 个升级失败")


def _unified_diff(before, after, name):
    """两份规格文本的 unified diff，用于升级预览。"""
    import difflib

    lines = difflib.unified_diff(
        before.splitlines(),
        after.splitlines(),
        fromfile=f"{name}（现在）",
        tofile=f"{name}（升级后）",
        lineterm="",
    )
    return "\n".join(lines)


def _parse_inputs(pairs):
    """把 ``--input k=v`` 对解析成 inputs 字典，带轻度类型转换。

    每个值都从字符串形式转换：``true``/``false`` -> bool，裸整数 -> int，其余保持字符串。
    这样 CLI 用着顺手，同时引擎仍会按规格声明的 ``InputDecl`` 类型校验每个值
    （与声明类型不一致的转换会以引擎的 400 体现）。
    """
    inputs = {}
    for pair in pairs:
        if "=" not in pair:
            raise click.ClickException(f"--input 必须是 k=v（收到 '{pair}'）")
        key, _, raw = pair.partition("=")
        key = key.strip()
        if not key:
            raise click.ClickException(f"--input 的键为空（收到 '{pair}'）")
        inputs[key] = _coerce(raw)
    return inputs


# The decisions ``museloop workflow resume --decide`` accepts (issue #583, FR-7, BR-10).
# Mirrors ``RecoveryDecision``'s members WITHOUT importing the model, exactly as
# ``_TERMINAL_RUN_STATES`` above mirrors ``RunState`` — C-2 keeps this a thin HTTP
# client. ``test_recovery_decision_intake.py`` pins this tuple against the enum, so a
# rename or a third member fails loudly instead of leaving the CLI rejecting a value
# the server accepts (or worse, accepting one the server rejects).
_RECOVERY_DECISIONS = ("rerun", "skip")


def _parse_decisions(pairs):
    """解析 ``--decide <step_id>=<rerun|skip>`` 对为 decisions 字典（FR-7）。

    本地就拒绝而不往返服务器，所以拼错一个词不花任何请求，操作者也能直接看到可接受的值。
    服务器会重新校验并仍是权威 —— 这个检查只为与它一致，绝不替代它（BR-10）。

    重复的 ``step_id`` 是错误而非后者覆盖：同一步骤两条决策是操作者失误，默默丢掉一条就会
    生效一个操作者并不以为自己在授予的许可。
    """
    decisions = {}
    for pair in pairs:
        if "=" not in pair:
            raise click.ClickException(f"--decide 必须是 <step_id>=<decision>（收到 '{pair}'）")
        step_id, _, raw = pair.partition("=")
        step_id = step_id.strip()
        value = raw.strip()
        if not step_id:
            raise click.ClickException(f"--decide 的步骤 id 为空（收到 '{pair}'）")
        if value not in _RECOVERY_DECISIONS:
            accepted = " | ".join(_RECOVERY_DECISIONS)
            raise click.ClickException(
                f"--decide {step_id}：'{value[:40]}' 不是恢复决策（可接受：{accepted}）"
            )
        if step_id in decisions:
            raise click.ClickException(f"--decide 重复指定了步骤 '{step_id}'")
        decisions[step_id] = value
    return decisions


def _coerce(raw):
    """把原始 ``--input`` 值字符串转换为 bool / int / str。"""
    low = raw.strip().lower()
    if low in ("true", "false"):
        return low == "true"
    try:
        return int(raw)
    except ValueError:
        return raw


def _render_snapshot(snapshot):
    """人类可读地渲染一组状态快照行（运行 id、状态、当前步骤、步骤）。"""
    click.echo(f"运行:     {snapshot.get('run_id')}")
    click.echo(f"状态:     {snapshot.get('state')}")
    click.echo(f"当前:     {snapshot.get('current_step_id') or '(无)'}")
    for step in snapshot.get("steps", []):
        kind = f" [{step['error_kind']}]" if step.get("error_kind") else ""
        click.echo(f"  - {step['id']}: {step['state']}{kind} (尝试={step.get('attempts')})")


def _render_result(result):
    """人类可读地渲染一个终态运行结果（运行 id、状态、每步一行）。

    U5 渲染纯结果；U9 在人读渲染里为失败/取消的运行补充失败信封（``failing_step`` /
    ``attempt`` / ``error_kind`` / ``terminal_reference`` / ``next_command``）。``--json``
    原样输出服务器响应体（信封已在响应体中），所以这些仅限人读的补充永不碰机器契约（NFR-3）。
    """
    click.echo(f"运行:   {result.get('run_id')}")
    click.echo(f"状态:   {result.get('state')}")
    kind = result.get("kind")
    if kind:
        click.echo(f"类型:   {kind}")
    for step in result.get("steps", []):
        click.echo(f"  - {step['id']}: {step['state']} (尝试={step.get('attempts')})")
    _render_failure_envelope(result.get("failure_envelope"))
    if result.get("state") == "failed" and result.get("warnings"):
        click.echo("诊断:")
        for warning in result["warnings"]:
            click.echo(f"  {warning}")


#: The human phrasing of each failure classification (issue #583 Bolt 3, ``failure-classification``).
#: PHRASED AS AN ACTION rather than echoing the enum, because the taxonomy exists to answer "what do I
#: do next" and a human line that makes the reader translate a token has not finished that job. The
#: machine-readable value stays the raw enum in ``--json``, which is what FR-10's criterion and the
#: branch-on-the-field contract require.
#:
#: An UNKNOWN key is deliberately absent from this map, so a future fourth value degrades to silence in
#: the human view while still appearing in ``--json`` — better than printing a token no phrasing was
#: written for.
_CLASSIFICATION_ACTIONS = {
    "transient": "重试 —— 瞬时故障",
    "artifact_defect": "修改规格 —— 产物缺陷",
    "cancelled": "已被人工取消",
}


def _render_failure_envelope(envelope):
    """在失败/取消的结果下方人类可读地渲染 U9 失败信封（FR-7.1）。

    ``envelope`` 不存在时是空操作（完成/非终态的运不携带该信封）。``next_command`` 提示
    把操作者指向诊断命令。

    ``what to do`` 行是 issue #583 的 FR-10 分类，以动作形式渲染。它刻意放在 ``error kind``
    上面：kind 是原因，classification 是下一步动作，而扫视失败信息的操作者想先看后者。
    """
    if not envelope:
        return
    click.echo("失败:")
    action = _CLASSIFICATION_ACTIONS.get(envelope.get("classification"))
    if action:
        click.echo(f"  下一步:             {action}")
    click.echo(f"  失败步骤:           {envelope.get('failing_step') or '(无)'}")
    click.echo(f"  尝试:               {envelope.get('attempt')}")
    click.echo(f"  错误类型:           {envelope.get('error_kind') or '(无)'}")
    click.echo(f"  终端引用:           {envelope.get('terminal_reference')}")
    click.echo(f"  下一条命令:         {envelope.get('next_command')}")


def _exit_for_state(state):
    """退出码契约（U5-EC-1）：``completed`` -> 0，其它任何终态 -> 1。

    在 TTY、非 TTY 以及 ``--json`` 下行为完全一致（EC-2/EC-3）—— 输出**格式**会变，
    但退出码始终镜像终态。
    """
    if state != "completed":
        raise click.exceptions.Exit(1)


def _machine_mode(as_json):
    """异步跟随器是否应输出稳定的机器输出（EC-2/EC-3）。

    设置了 ``--json`` **或** stdout 不是 TTY 时即为机器模式。非 TTY 跟随（管道、CI 日志、
    捕获的子进程）仍会跟随到终态，也仍按终态契约退出，但只输出一个稳定的 JSON 对象，
    而不是交互式的人读进度流 —— 于是自动化消费者拿到可解析结果，必需的非 TTY 退出码
    测试（NFR-2b）无论走哪条渲染路径都成立。
    """
    return bool(as_json) or not sys.stdout.isatty()


def _poll_to_terminal(run_id, as_json):
    """轮询 ``GET /workflows/runs/{run_id}`` 直到运行达到终态。

    ADR-4 Option A：对快照路由做固定间隔轮询（**不是**事件流 —— 那个实时跟随器是 U10、FP-2）。
    除非设置了 ``as_json``（机器消费者只要最终 JSON，不要一串人读行），否则在轮询之间渲染进度。
    进度以 ``(state, current_step_id)`` **这一对**为键，而不是只看运行状态 —— 整个驱动过程中
    运行状态都是 ``running``，只按状态取键会打印一行然后整个运行期都沉默（FP-6）。
    每次轮询用常规的单次调用 ``MCP_REQUEST_TIMEOUT``（FP-4 —— 较长的
    ``WORKFLOW_RUN_REQUEST_TIMEOUT`` 只约束 ``--wait`` 的阻塞调用，绝不约束单次快照读取），
    轮询之间睡 ``WORKFLOW_POLL_INTERVAL_SECONDS``（FP-5）。

    轮询传输错误**不是**运行死亡（FP-3）：一次有界重试后打印「失去联系……运行继续」的提示并
    返回 ``None``，让调用方以 0 退出（丢掉的 socket 绝不能被报成失败的运行）。
    返回终态字符串，失去联系时返回 ``None``。
    """
    transport_failures = 0
    last_state = None
    last_step = None
    while True:
        try:
            response = api_http.get(
                f"{API_BASE_URL}/workflows/runs/{run_id}",
                timeout=MCP_REQUEST_TIMEOUT,
            )
        except api_http.AuthNotConfiguredError as exc:
            raise _auth_not_configured(exc, as_json)
        except api_http.exceptions.RequestException as e:
            transport_failures += 1
            if transport_failures > 1:
                # One bounded retry exhausted — a lost socket is not a failed run.
                click.echo(
                    f"与 museloop-server 失去联系（{e}）；运行 '{run_id}' 继续 —— "
                    f"用 `museloop workflow status {run_id}` 重新连接。",
                    err=True,
                )
                return None
            time.sleep(WORKFLOW_POLL_INTERVAL_SECONDS)
            continue

        if response.status_code == 404:
            raise click.ClickException(f"未知运行 '{run_id}'")
        if response.status_code != 200:
            refusal = _approval_refusal_envelope(response)
            if refusal:
                raise click.ClickException(_approval_refusal_message(refusal))
            raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

        # A successful poll resets the bounded-retry budget.
        transport_failures = 0
        snapshot = response.json()
        state = snapshot.get("state")
        current = snapshot.get("current_step_id") or "(无)"
        # Print on a change of EITHER the run state OR the current step (FP-6). Run
        # state alone is not enough to be a progress display: it is ``running`` for
        # the ENTIRE drive, so a keying-on-state-only loop prints one line and then
        # goes silent until the run finishes — a 10-step, 40-minute workflow looked
        # identical to a hung one. ``current_step_id`` is already in the snapshot and
        # advances per step, so keying on the (state, step) PAIR turns the same poll
        # into real per-step progress with no extra api_http.
        if not as_json and (state, current) != (last_state, last_step):
            click.echo(f"[{state}] 当前: {current}")
            last_state = state
            last_step = current

        if state in _TERMINAL_RUN_STATES:
            return state
        time.sleep(WORKFLOW_POLL_INTERVAL_SECONDS)


@workflow.command(name="run")
@click.argument("name_or_path")
@click.option("--input", "inputs", multiple=True, help="运行输入，k=v（可重复）。")
@click.option("--run-id", "run_id", default=None, help="可选的显式运行 id。")
@click.option(
    "--working-directory",
    type=click.Path(file_okay=False, path_type=str),
    default=None,
    help="脚本执行与审批指纹计算所用的项目根目录。",
)
@click.option(
    "--detach",
    is_flag=True,
    default=False,
    help="提交后立即返回运行 id，不跟随（提交成功则退出 0）。",
)
@click.option(
    "--wait",
    is_flag=True,
    default=False,
    help="在服务端行内阻塞直到运行结束（保留的阻塞路径）。",
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def run_cmd(name_or_path, inputs, run_id, working_directory, detach, wait, as_json):
    """运行一个工作流。

    默认情况下 `run` 异步**提交**运行，立即打印运行 id，然后**跟随**它 —— 轮询状态直到终态。
    跟随期间按 Ctrl-C 会**脱附**（运行仍在服务端继续，绝不被取消）。`--detach` 提交后返回 id，
    不跟随。`--wait` 是显式阻塞逃生口（保留的行内路径）。

    需要运行中的 museloop-server。

    \b
    退出码（TTY、非 TTY 与 `--json` 下一致）：
      0  运行达到 COMPLETED（或 `--detach` 已提交，或 Ctrl-C 脱附）
      1  运行达到 FAILED / CANCELLED，或请求出错
    """
    parsed = _parse_inputs(inputs)
    payload = {
        "name_or_path": name_or_path,
        "inputs": parsed,
        "working_directory": os.path.abspath(working_directory or os.getcwd()),
    }
    if run_id is not None:
        payload["run_id"] = run_id
    _attach_terminal_caller(payload)

    # --- --wait: the retained blocking path (VR-2, FR-4.5). ------------------
    # ``--wait`` blocks on the server inline until the whole workflow finishes, so
    # it keeps the worst-case-covering WORKFLOW_RUN_REQUEST_TIMEOUT — the flat 30s
    # MCP_REQUEST_TIMEOUT would report a still-running run as a failure.
    if wait:
        try:
            response = api_http.post(
                f"{API_BASE_URL}/workflows/runs",
                json=payload,
                timeout=WORKFLOW_RUN_REQUEST_TIMEOUT,
            )
        except api_http.AuthNotConfiguredError as exc:
            raise _auth_not_configured(exc, as_json)
        except api_http.exceptions.RequestException as e:
            raise click.ClickException(f"无法连接 museloop-server：{e}")
        if response.status_code == 404:
            raise click.ClickException(_extract_detail(response, f"未知工作流 '{name_or_path}'"))
        # The APPROVE step of FR-10's sequence: name the identifier and the command, never just 403.
        refusal = _approval_refusal_envelope(response)
        if refusal:
            if as_json:
                _emit_json_failure(refusal)
            raise click.ClickException(_approval_refusal_message(refusal))
        if response.status_code != 200:
            raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))
        result = response.json()
        if as_json:
            click.echo(_json.dumps(result, indent=2))
        else:
            _render_result(result)
        _exit_for_state(result.get("state"))
        return

    # --- default + --detach: submit asynchronously via the :submit spine. ----
    try:
        response = api_http.post(
            f"{API_BASE_URL}/workflows/runs:submit",
            json=payload,
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 404:
        raise click.ClickException(_extract_detail(response, f"未知工作流 '{name_or_path}'"))
    # The APPROVE step of FR-10's sequence: name the identifier and the command, never just 403.
    refusal = _approval_refusal_envelope(response)
    if refusal:
        if as_json:
            _emit_json_failure(refusal)
        raise click.ClickException(_approval_refusal_message(refusal))
    if response.status_code != 202:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    submitted = response.json()
    submitted_run_id = submitted.get("run_id")
    links = submitted.get("links", {})
    machine = _machine_mode(as_json)

    # FP-1: surface the run id IMMEDIATELY on the 202, before any follow loop, so
    # the handle survives a Ctrl-C on the very first poll. In machine mode the id
    # is carried by the final JSON object (and by the interrupt hint on stderr) —
    # a human "Run: id" line here would corrupt the stdout JSON.
    if not machine:
        click.echo(f"运行:   {submitted_run_id}")
        click.echo(f"状态:   {submitted.get('state')}")

    # --- --detach: return right after a successful submit (VR-1, FR-4.4). ----
    if detach:
        if machine:
            click.echo(_json.dumps(submitted, indent=2))
        else:
            for name, href in links.items():
                click.echo(f"  {name}: {href}")
            click.echo(f"已脱附；用 `museloop workflow wait {submitted_run_id}` 跟随")
        return

    # --- bare run: FOLLOW to terminal. Ctrl-C detaches, never cancels (CC-1). -
    try:
        terminal_state = _poll_to_terminal(submitted_run_id, machine)
    except KeyboardInterrupt:
        # CC-1 (load-bearing): a Ctrl-C during the follow DETACHES — it prints the
        # handle + hint (to stderr, so it never corrupts stdout JSON) and exits 0.
        # It MUST NOT POST the cancel route; the run keeps running server-side.
        click.echo(
            f"\n已从 '{submitted_run_id}' 脱附；运行仍在继续 —— "
            f"用 `museloop workflow status {submitted_run_id}` 或 "
            f"`museloop workflow cancel {submitted_run_id}`。",
            err=True,
        )
        return

    # FP-3: lost contact (poll transport error, retry exhausted) is not run death —
    # ``_poll_to_terminal`` already printed the hint and returns None; exit 0.
    if terminal_state is None:
        return

    if machine:
        # EC-2/EC-3: a non-TTY or ``--json`` follow emits ONE stable machine object.
        click.echo(_json.dumps({"run_id": submitted_run_id, "state": terminal_state}, indent=2))
    else:
        click.echo(f"状态: {terminal_state}")

    # EC-1/EC-2: the exit code mirrors the terminal state on every output mode.
    _exit_for_state(terminal_state)


def _resolve_latest_run_id():
    """经 ``GET /workflows/runs?limit=1`` 解析最近开始的运行 id。

    支撑不带 id 的 ``status``（VR-4, FR-4.8）：列表路由按 ``started_at DESC, run_id DESC``
    排序（U1/U4），所以第一行就是最近的。没有任何运行时返回 ``None``（调用方打印
    「未找到运行」）。
    """
    try:
        response = api_http.get(
            f"{API_BASE_URL}/workflows/runs",
            params={"limit": 1},
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, False)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))
    rows = response.json()
    if not rows:
        return None
    return rows[0].get("run_id")


@workflow.command(name="status")
@click.argument("run_id", required=False, default=None)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出快照。")
def status_cmd(run_id, as_json):
    """展示某个运行在某一时刻的状态快照。

    不给 RUN_ID 时，解析最近开始的运行并展示它；运行列表为空则打印 "no runs found" 并以 0 退出。

    需要运行中的 museloop-server。
    """
    if run_id is None:
        run_id = _resolve_latest_run_id()
        if run_id is None:
            click.echo("未找到运行")
            return

    try:
        response = api_http.get(
            f"{API_BASE_URL}/workflows/runs/{run_id}",
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 404:
        raise click.ClickException(f"未知运行 '{run_id}'")
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    snapshot = response.json()
    if as_json:
        click.echo(_json.dumps(snapshot, indent=2))
        return
    _render_snapshot(snapshot)


@workflow.command(name="runs")
@click.option("--state", "state", default=None, help="按运行状态过滤（例如 running、failed）。")
@click.option("--limit", "limit", type=int, default=None, help="最多返回多少行（服务端有上限）。")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出这些行。")
def runs_cmd(state, limit, as_json):
    """列出工作流运行，最新的在前。

    `museloop workflow runs` 展示已提交/已完成的运行及其状态；`museloop workflow list` 展示磁盘上
    已索引的工作流**规格**。可选 `--state` 按运行状态过滤，`--limit` 限制行数。

    需要运行中的 museloop-server。
    """
    params = {}
    if state is not None:
        params["state"] = state
    if limit is not None:
        params["limit"] = limit
    try:
        response = api_http.get(
            f"{API_BASE_URL}/workflows/runs",
            params=params,
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 400:
        raise click.ClickException(_extract_detail(response, "请求非法"))
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    rows = response.json()
    if as_json:
        click.echo(_json.dumps(rows, indent=2))
        return
    if not rows:
        click.echo("未找到运行。")
        return
    header = f"{'运行ID':<28} {'工作流':<24} {'状态':<10} {'层级':<8} 开始时间"
    click.echo(header)
    click.echo("-" * len(header))
    for row in rows:
        click.echo(
            f"{row.get('run_id', ''):<28} {row.get('workflow_name', ''):<24} "
            f"{row.get('state', ''):<10} {row.get('tier', ''):<8} {row.get('started_at', '')}"
        )


@workflow.command(name="wait")
@click.argument("run_id")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出终态。")
def wait_cmd(run_id, as_json):
    """等待一个已有运行结束。

    轮询其状态直到达到终态。

    需要运行中的 museloop-server。

    \b
    退出码（TTY、非 TTY 与 `--json` 下一致）：
      0  运行达到 COMPLETED（或跟随中途与服务器失去联系）
      1  运行达到 FAILED / CANCELLED，或请求出错
    """
    terminal_state = _poll_to_terminal(run_id, as_json)
    # FP-3: lost contact is not run death — the helper printed the hint; exit 0.
    if terminal_state is None:
        return
    if as_json:
        click.echo(_json.dumps({"run_id": run_id, "state": terminal_state}, indent=2))
    else:
        click.echo(f"运行:   {run_id}")
        click.echo(f"状态:   {terminal_state}")
    _exit_for_state(terminal_state)


@workflow.command(name="result")
@click.argument("run_id")
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def result_cmd(run_id, as_json):
    """展示一个运行的保留结果。

    展示已完成或在途运行的完整保留结果。

    需要运行中的 museloop-server。
    """
    try:
        response = api_http.get(
            f"{API_BASE_URL}/workflows/runs/{run_id}/result",
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 404:
        raise click.ClickException(f"未知运行 '{run_id}'")
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    result = response.json()
    if as_json:
        # EC-3 / NFR-3: emit the server body verbatim so it is stable/round-trippable.
        click.echo(_json.dumps(result, indent=2))
        return
    _render_result(result)


@workflow.command(name="resume")
@click.argument("run_id")
@click.option(
    "--decide",
    "decide",
    multiple=True,
    metavar="STEP_ID=DECISION",
    help=(
        "解决一个已挂起的步骤：--decide <step_id>=rerun|skip。'rerun' 授权重新执行它；"
        "'skip' 授权使用它已存的结果。可重复。"
    ),
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def resume_cmd(run_id, decide, as_json):
    """恢复一个崩溃或失败的运行。

    从其持久 journal 重新驱动运行，并阻塞到完成为止。

    脚本类恢复会**从头到尾重新执行脚本**，已完成的步骤**不会**跳过。每个步骤到达时都会被裁定：
    **重放**（返回已存结果，不运行任何东西）、**执行**（再跑一遍）或**挂起**（MUSELOOP 不单独决定，
    运行停在那里等一个 --decide）。同一个键上的脚本已变更的步骤会**分歧**，并使运行失败。

    `--decide` 携带对某个挂起步骤的决策。每条决策只授权**一次**尝试：如果该次尝试在落定前崩溃，
    下一次恢复会重新询问，而不是沿用旧授权继续执行。

    需要运行中的 museloop-server。

    \b
    退出码：
      0  运行达到 COMPLETED
      1  运行达到 FAILED / CANCELLED，或请求出错
    """
    decisions = _parse_decisions(decide)
    try:
        # Resume re-drives the run inline (the server awaits it), so use the
        # worst-case-covering run timeout, not the flat MCP_REQUEST_TIMEOUT.
        # ``json=None`` sends NO body, so a decision-free resume is byte-identical to
        # the pre-#583 request.
        resume_body = {"decisions": decisions} if decisions else {}
        _attach_terminal_caller(resume_body)
        response = api_http.post(
            f"{API_BASE_URL}/workflows/runs/{run_id}/resume",
            json=resume_body or None,
            timeout=WORKFLOW_RUN_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 404:
        raise click.ClickException(f"未知运行 '{run_id}'")
    # A resume is gated too (the fifth check in resume_script_run's admission ladder), so the same
    # actionable refusal applies -- a resume of a run whose plan was never approved is refused.
    refusal = _approval_refusal_envelope(response)
    if refusal:
        if as_json:
            _emit_json_failure(refusal)
        raise click.ClickException(_approval_refusal_message(refusal))
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    result = response.json()
    if as_json:
        click.echo(_json.dumps(result, indent=2))
    else:
        click.echo(f"运行:   {result.get('run_id')}")
        click.echo(f"状态:   {result.get('state')}")
        for step in result.get("steps", []):
            click.echo(f"  - {step['id']}: {step['state']} (尝试={step.get('attempts')})")

    if result.get("state") != "completed":
        raise click.exceptions.Exit(1)


def _render_step_replay(result):
    """人类可读地渲染单步重放：身份、解析后的 prompt、输出。

    解析后的 prompt 会被打印，因为那正是被迭代的对象 —— 一个输出看起来不对的重放，通常是 prompt
    解析得与作者预期不同，而不展示它就看不到。
    """
    click.echo(f"运行:     {result.get('run_id')}")
    click.echo(
        f"步骤:     {result.get('step_id')} ({result.get('provider')}/{result.get('agent')})"
    )
    click.echo(f"终端:     {result.get('terminal_id') or '(无)'}")
    click.echo("提示词：")
    click.echo(result.get("prompt") or "")
    error = result.get("error")
    if error:
        click.echo(f"错误:     {error} (类型: {result.get('error_kind') or '未知'})", err=True)
        return
    output = result.get("output")
    if output is None:
        click.echo("输出:     (无结构化输出)")
    else:
        click.echo(f"输出 (已校验={result.get('validated')}):")
        click.echo(_json.dumps(output, indent=2))
    message = result.get("last_message")
    if message:
        click.echo("消息:")
        click.echo(message)


@workflow.command(name="step")
@click.argument("run_id")
@click.argument("step_id")
@click.option(
    "--prompt-file",
    "prompt_file",
    default=None,
    help="从该文件读取替换用的 prompt（与 --prompt-override 互斥）。",
)
@click.option(
    "--prompt-override",
    "prompt_override",
    default=None,
    help="替换用的 prompt 文本（与 --prompt-file 互斥）。",
)
@click.option("--json", "as_json", is_flag=True, default=False, help="以 JSON 输出结果。")
def step_cmd(run_id, step_id, prompt_file, prompt_override, as_json):
    """重新执行已记录运行中的单个步骤。

    不重跑整个工作流。从**已记录**的运行（journal 中的输入 + 前驱输出）解析该步骤的 prompt，
    实时运行它，并打印解析后的 prompt 与输出。源运行不被改动，所以可以反复重探一步直到
    prompt 调对。仅限 YAML 时代的运行。

    `--prompt-file` / `--prompt-override` 只替换**本次**执行的 prompt **模板**；替换文本里的
    `{{workflow.inputs.*}}` / `{{steps.*.output.*}}` 引用仍会对已记录运行解析。

    需要运行中的 museloop-server。

    \b
    退出码：
      0  该步骤已运行
      1  该步骤失败，或请求出错
    """
    if prompt_file is not None and prompt_override is not None:
        raise click.ClickException("--prompt-file 与 --prompt-override 互斥")
    if prompt_file is not None:
        try:
            prompt_override = Path(prompt_file).read_text(encoding="utf-8")
        except OSError as e:
            raise click.ClickException(f"无法读取 --prompt-file '{prompt_file}'：{e}")
    # Caught here as well as server-side so an empty file costs no round trip and the
    # message can name the flag the operator actually typed.
    if prompt_override is not None and not prompt_override.strip():
        source = (
            f"--prompt-file '{prompt_file}'" if prompt_file is not None else "--prompt-override"
        )
        raise click.ClickException(
            f"{source} 为空；要重跑该步骤已记录的 prompt 就别传它"
            f"（空 prompt 会让该步骤在无任何指令的情况下运行）"
        )

    payload = {}
    if prompt_override is not None:
        payload["prompt_override"] = prompt_override
    _attach_terminal_caller(payload)

    try:
        # A single step still runs an agent inline on the server, so this is a
        # BLOCKING path — never the flat MCP_REQUEST_TIMEOUT (which would report a
        # still-running step as a failure). But it runs at most ONE step, capped
        # server-side at WORKFLOW_STEP_TIMEOUT, so it uses the single-step ceiling
        # rather than the multi-step WORKFLOW_RUN_REQUEST_TIMEOUT: a genuinely hung
        # server surfaces in minutes, not hours.
        response = api_http.post(
            f"{API_BASE_URL}/workflows/runs/{run_id}/steps/{step_id}:replay",
            json=payload,
            timeout=WORKFLOW_STEP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 404:
        raise click.ClickException(_extract_detail(response, f"未知运行 '{run_id}'"))
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    result = response.json()
    if as_json:
        click.echo(_json.dumps(result, indent=2))
    else:
        _render_step_replay(result)

    # A failed step is a 200 with ``error`` set (the server reports it as data), so
    # the exit code comes from the body, not the status line.
    if result.get("error"):
        raise click.exceptions.Exit(1)


@workflow.command(name="cancel")
@click.argument("run_id")
def cancel_cmd(run_id):
    """协作式取消一个运行中的工作流。

    需要运行中的 museloop-server。
    """
    try:
        response = api_http.post(
            f"{API_BASE_URL}/workflows/runs/{run_id}/cancel",
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, False)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 404:
        raise click.ClickException(f"未知运行 '{run_id}'")
    if response.status_code == 409:
        raise click.ClickException(_extract_detail(response, "运行已结束"))
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))
    click.echo(f"正在取消 '{run_id}'")


# ===========================================================================
# events — U10 live-event follower (issue #505, FR-4.9). A CLIENT-SIDE consumer
# of #504's events-follow SSE route (``GET /workflows/runs/{id}/events`` with
# ``Accept: text/event-stream``). Thin HTTP client: it opens the stream, renders
# the DECLARED frames, resumes exactly via ``?after_seq``, and closes on a
# terminal projection state — importing NO engine / journal / event DAL (FR-7.4).
# ===========================================================================
def _open_events_stream(run_id: str, cursor):
    """打开事件路由的 SSE 变体；设置了 ``cursor`` 时从它恢复。

    为实时跟随变体请求 ``Accept: text/event-stream``。存在游标（上次见过的 ``seq``）时，
    它以 ``?after_seq=<cursor>`` 发送（此为权威 —— 契约规定 ``?after_seq`` **胜过**
    ``Last-Event-ID``），并同时镜像到 ``Last-Event-ID`` 头，使恢复精确且不重复投递
    （RS-1/RS-3）。``(connect, read)`` 超时元组避免安静运行在帧之间触发虚假的读超时。
    """
    params = {}
    headers = {"Accept": "text/event-stream"}
    if cursor is not None:
        params["after_seq"] = cursor
        headers["Last-Event-ID"] = str(cursor)
    return api_http.get(
        f"{API_BASE_URL}/workflows/runs/{run_id}/events",
        params=params,
        headers=headers,
        stream=True,
        timeout=(WORKFLOW_EVENTS_CONNECT_TIMEOUT, WORKFLOW_EVENTS_READ_TIMEOUT),
    )


def _events_route_or_run_missing(run_id: str) -> click.ClickException:
    """把事件路由上含义模糊的 404 转成**正确**的错误（CD-1）。

    事件路由（``GET /workflows/runs/{run_id}/events``）随 issue #504 落地。在那之前，对它的
    每个请求都 404 —— 包括对健康的运行 —— 而天真的解读（「未知运行」）会主动误导：它把操作者
    指向自己的运行，而不是那个缺失的能力。

    快照路由在每个构建里都存在，所以用它区分：如果运行在那里**可读**，那 404 来自缺失的路由，
    而不是运行不存在。探测时的传输失败回落到与运行相关的消息，而不断言一个它无法验证的
    服务端能力。
    """
    try:
        probe = api_http.get(
            f"{API_BASE_URL}/workflows/runs/{run_id}",
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, False)
    except api_http.exceptions.RequestException:
        return click.ClickException(f"未知运行 '{run_id}'")
    if probe.status_code == 200:
        return click.ClickException(
            f"这个 museloop-server 没有运行 '{run_id}' 的实时事件流 "
            f"（该构建不提供 GET /workflows/runs/{run_id}/events）；"
            f"运行本身是正常的 —— 用 `museloop workflow wait {run_id}` 跟随它，"
            f"或用 `museloop workflow status {run_id}` 读快照。"
        )
    return click.ClickException(f"未知运行 '{run_id}'")


def _render_event_frame(frame: SseFrame, machine: bool) -> None:
    """按顺序渲染一个普通事件帧（event_type、step_id、state、seq）。

    机器模式每个帧输出一行稳定的 JSON（JSONL 跟随流）；人读渲染是一行进度。
    """
    if machine:
        click.echo(
            _json.dumps(
                {
                    "kind": "event",
                    "seq": frame.seq(),
                    "run_id": frame.data.get("run_id"),
                    "event_type": frame.event,
                    "step_id": frame.data.get("step_id"),
                    "state": frame.data.get("state"),
                    "ts": frame.data.get("ts"),
                }
            )
        )
    else:
        step = frame.data.get("step_id") or "(运行)"
        click.echo(f"[seq {frame.seq()}] {frame.event}: {step} -> {frame.data.get('state')}")


def _render_gap_frame(frame: SseFrame, machine: bool) -> None:
    """原样渲染服务器**声明**的 ``event: gap`` 帧 —— 渲染，不推断。

    是关键逻辑（GD-1）：这里只渲染 gap 帧的数据**声明**的内容
    （``after_seq`` / ``before_seq`` / ``missing_count`` / ``reason``）。它**从不**根据 ``seq``
    算术计算出间隙 —— 屏幕上存在间隙，当且仅当服务器发送了 ``event: gap`` 帧，所以独立的客户端
    推断永远不会与服务端的权威声明相矛盾。
    """
    d = frame.data
    if machine:
        click.echo(
            _json.dumps(
                {
                    "kind": "gap",
                    "after_seq": d.get("after_seq"),
                    "before_seq": d.get("before_seq"),
                    "missing_count": d.get("missing_count"),
                    "reason": d.get("reason"),
                }
            )
        )
    else:
        click.echo(
            f"⚠ 间隙: seq {d.get('after_seq')} 与 {d.get('before_seq')} 之间 "
            f"丢失了 {d.get('missing_count')} 个事件（原因：{d.get('reason')}）"
        )


def _stream_event_frames(run_id: str, cursor):
    """打开一条 SSE 连接并逐帧产出（生成器）。

    404 / 非 200 抛 ``click.ClickException``（硬错误，不重连）。流式 ``iter_lines`` 读取抛出的
    传输错误会传播到调用方，所以调用方在产出帧时在自己的作用域里维护续读游标：连接断开时
    游标已推进到最后一个 ``seq``，重连即可精确续读（``?after_seq=<cursor>``），不重复投递。

    响应在每条退出路径上都经 ``try``/``finally`` 关闭：``stream=True`` 会一直保持连接，而本
    生成器常在未读完时被丢弃（收到终态帧即 ``break``，每次重连都让上一个生成器挂起），没有
    ``finally`` 的话长连接反复重连会不断泄漏 socket。
    """
    response = _open_events_stream(run_id, cursor)
    try:
        if response.status_code == 404:
            # A 404 here is AMBIGUOUS and the two causes need opposite messages (CD-1):
            # the RUN may be unknown, or the events ROUTE may not exist on this server
            # (it ships with issue #504; until that merges, this path 404s for every
            # perfectly healthy run). Reporting "unknown run" for a live run sends the
            # operator hunting a nonexistent problem, so discriminate against the
            # snapshot route — which this build always has — before naming the cause.
            raise _events_route_or_run_missing(run_id)
        if response.status_code != 200:
            raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))
        yield from parse_sse_frames(response.iter_lines(decode_unicode=True))
    finally:
        response.close()


def _final_events_status(run_id: str):
    """只读一次快照路由；返回终态，否则返回 ``None``。

    跟随器的终态兜底：若流在收到终态事件前结束（或重连预算耗尽），用它确认运行是否真的
    终态，而不依赖被吞掉的事件。传输错误或非终态都返回 ``None``——socket 断开绝不当作
    运行失败上报。
    """
    try:
        response = api_http.get(
            f"{API_BASE_URL}/workflows/runs/{run_id}",
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        # A missing credential is not a lost socket: surface it (exit 1) rather
        # than answering "not terminal" and letting the follow end with exit 0.
        raise click.ClickException(str(exc)) from exc
    except api_http.exceptions.RequestException:
        return None
    if response.status_code != 200:
        return None
    state = response.json().get("state")
    return state if state in _TERMINAL_RUN_STATES else None


def _events_batch_read(run_id: str, after_seq, as_json: bool) -> None:
    """一次性批量读取（``--no-follow``）：同一路由的 JSON 变体。

    内容协商：不带 ``Accept: text/event-stream`` 时路由返回批量 EventRow 列表。可选
    ``?after_seq`` 截取 ``seq > n``。仍是轻量消费者——不做流式，不导入引擎。
    """
    params = {}
    if after_seq is not None:
        params["after_seq"] = after_seq
    try:
        response = api_http.get(
            f"{API_BASE_URL}/workflows/runs/{run_id}/events",
            params=params,
            timeout=MCP_REQUEST_TIMEOUT,
        )
    except api_http.AuthNotConfiguredError as exc:
        raise _auth_not_configured(exc, as_json)
    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"无法连接 museloop-server：{e}")

    if response.status_code == 404:
        # Same ambiguity as the follow path (CD-1) — the batch variant lives on the
        # SAME route, so it is equally absent until #504 lands.
        raise _events_route_or_run_missing(run_id)
    if response.status_code != 200:
        raise click.ClickException(_extract_detail(response, f"状态 {response.status_code}"))

    rows = response.json()
    if as_json:
        click.echo(_json.dumps(rows, indent=2))
        return
    if not rows:
        click.echo("无事件")
        return
    for row in rows:
        step = row.get("step_id") or "(运行)"
        click.echo(f"[seq {row.get('seq')}] {row.get('event_type')}: {step} -> {row.get('state')}")


@workflow.command(name="events")
@click.argument("run_id")
@click.option(
    "--follow/--no-follow",
    "follow",
    default=True,
    help="实时推送 SSE 进度（默认）。--no-follow 改为一次性批量读取。",
)
@click.option(
    "--after-seq",
    "after_seq",
    type=int,
    default=None,
    help="严格从该运行内 seq 之后续读（精确、不重复）。",
)
@click.option("--json", "as_json", is_flag=True, default=False, help="每一帧以 JSON 输出。")
def events_cmd(run_id, follow, after_seq, as_json):
    """跟随一次运行的实时事件流。

    从服务端 events-follow SSE 路由渲染每次运行的有序进度。普通帧渲染为一行进度
    （`--json` / 非 TTY 下渲染为一行 JSON）；服务端声明的 `event: gap` 帧原样渲染
    （间隙是服务端发来的数据，跟随器从不按 seq 自行计算）。连接中断时自动重连，
    通过 `?after_seq=<最后已见 seq>` 精确续读，不重复投递。Ctrl-C 会脱离跟随
    （打印句柄和提示，退出 0，绝不取消运行）。

    需要运行中的 museloop-server。

    \b
    退出码（TTY、非 TTY、`--json` 下一致）：
      0  运行到达 COMPLETED——或 Ctrl-C 脱离，或流在无终态下结束（最终状态检查确认
         运行尚未终态）
      1  运行到达 FAILED / CANCELLED
    """
    if not follow:
        _events_batch_read(run_id, after_seq, as_json)
        return

    machine = _machine_mode(as_json)
    cursor = after_seq
    reconnects = 0
    terminal_state = None

    try:
        while True:
            saw_terminal = False
            try:
                for frame in _stream_event_frames(run_id, cursor):
                    if frame.is_gap:
                        _render_gap_frame(frame, machine)
                        # A gap frame carries no ``id:``: it never advances the
                        # cursor and is never terminal — the stream continues.
                        continue
                    _render_event_frame(frame, machine)
                    seq = frame.seq()
                    if seq is not None:
                        # Advance the cursor in THIS scope so a mid-stream drop
                        # reconnects exactly after the last seen seq (RS-1/RS-3).
                        cursor = seq
                    if frame.is_terminal:
                        terminal_state = frame.terminal_state
                        saw_terminal = True
                        break
            except api_http.AuthNotConfiguredError as exc:
                # Not a dropped connection: the server wants a bearer and this
                # shell has none to send. Retrying cannot change that, and the
                # final status read would swallow it into ``stream_ended`` with
                # exit 0. Fail loudly with the actionable message instead.
                raise click.ClickException(str(exc)) from exc
            except api_http.exceptions.RequestException:
                # A dropped connection is not run death — reconnect from the last
                # seen seq (exact resume), bounded so a flapping stream cannot spin
                # forever. Budget exhausted -> fall through to the final status read.
                reconnects += 1
                if reconnects > WORKFLOW_EVENTS_MAX_RECONNECTS:
                    break
                time.sleep(WORKFLOW_POLL_INTERVAL_SECONDS)
                continue
            # A clean drain (terminal frame or the server closing the stream)
            # resets the reconnect budget and ends the follow loop.
            reconnects = 0
            if saw_terminal:
                break
            # The stream ended with no terminal frame — stop and let the final
            # status check (below) settle the outcome.
            break
    except KeyboardInterrupt:
        # CC-1 (consistent with U5's follow): Ctrl-C DETACHES — print the handle +
        # hint to stderr (so it never corrupts stdout JSON) and exit 0. It MUST NOT
        # POST cancel; the run keeps running server-side.
        click.echo(
            f"\n已脱离 '{run_id}'；运行仍在继续——"
            f"用 `museloop workflow status {run_id}` 查看，或用 `museloop workflow cancel {run_id}` 取消。",
            err=True,
        )
        return

    # F-1 terminal guard: the follow must not hang on a swallowed terminal EVENT.
    # If no terminal frame arrived (stream ended / reconnect budget spent), a final
    # snapshot read closes the follow on the true terminal state.
    if terminal_state is None:
        terminal_state = _final_events_status(run_id)

    if terminal_state is None:
        # Stream gone AND the run is not (yet) terminal — report the stream ended;
        # never a false failure (exit 0).
        if machine:
            click.echo(_json.dumps({"kind": "stream_ended", "run_id": run_id, "state": None}))
        else:
            click.echo(
                f"流已结束；运行 '{run_id}' 尚未终态——"
                f"用 `museloop workflow events {run_id}` 重新连接，"
                f"或用 `museloop workflow status {run_id}` 查看状态。",
                err=True,
            )
        return

    if machine:
        click.echo(_json.dumps({"kind": "terminal", "run_id": run_id, "state": terminal_state}))
    else:
        click.echo(f"状态：{terminal_state}")
    # EC-1: the exit code mirrors the terminal state on every output mode.
    _exit_for_state(terminal_state)
