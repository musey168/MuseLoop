"""museloop 的启动命令。"""

import os

import click

from museloop.backends.registry import get_backend
from museloop.constants import (
    API_BASE_URL,
    DEFAULT_PROVIDER,
    PROVIDERS,
    SERVER_HOST,
    SERVER_PORT,
)
from museloop.models.terminal import TerminalStatus
from museloop.services.install_service import (
    kiro_install_predates_native_enforcement,
)
from museloop.services.settings_service import get_server_settings
from museloop.utils import api_http
from museloop.utils.enforcement import (
    NATIVE,
    describe_enforcement,
    enforcement_for,
    is_install_time,
    is_restricted,
    native_providers,
)
from museloop.utils.forwarded_env import (
    ForwardedEnvError,
    validate_forwarded_env,
)
from museloop.utils.init_allowance import (
    init_allowance,
    synchronous_create_timeout,
)
from museloop.utils.orchestration import _extract_error_detail
from museloop.utils.terminal import (
    poll_until_done,
    sync_backend_from_server,
    wait_for_initial_delivery,
    wait_until_terminal_status,
)

# 需要工作区目录访问权限的 provider
PROVIDERS_REQUIRING_WORKSPACE_ACCESS = {
    "antigravity_cli",
    "claude_code",
    "codex",
    "copilot_cli",
    "cursor_cli",
    "grok_cli",
    "hermes",
    "kimi_cli",
    "qwen_cli",
    "kiro_cli",
    "mcode",
    "opencode_cli",
    "omp",
}

# Validation constraints for ``--env`` forwarded vars live in
# ``utils.forwarded_env`` (shared with the ops-MCP ``launch_session`` tool so
# the two client paths cannot drift) and are mirrored server-side in
# ``TmuxClient._merge_extra_env``. See issue #248.

# How long the non-headless path waits for the provider to settle before
# attaching (advisory; see the attach block below).
_READINESS_WAIT_TIMEOUT = 120

# How long the agent gets to finish MESSAGE on the headless non-async path.
# This budget starts only once the server has CONFIRMED delivery of MESSAGE
# (``wait_for_initial_delivery``), never while the provider is still
# initializing -- otherwise a legitimately slow init consumed the task's time
# and a client deadline could fire while the server went on to run the task,
# so a retry duplicated the work (PR #566 review, haofeif).
_HEADLESS_TASK_TIMEOUT = 300


def _init_allowance(agent_profile: str, settings: dict) -> int:
    """客户端对「服务端初始化 provider + 确认送达」预留的等待额度。

    从服务端将使用的同一个值推导：配置档声明了 ``provider_init_timeout`` 就用它
    （``BaseProvider.get_init_timeout`` 优先取它），否则用服务端设置。此处加载不了的配置档
    会回落到服务端默认值，而不是让启动失败——真正的配置档由服务端自己解析，这里只决定等多久。

    是 ``utils.init_allowance`` 的薄包装，阶段计数与送达确认余量都在那里，好让每个客户端侧
    对服务端初始化的等待额度都按同一套推导（issue #710）。
    """
    return init_allowance(agent_profile, settings)


def _is_waiting_on_user(terminal_id: str) -> bool:
    """终端当前状态是 WAITING_USER_ANSWER 时返回 True。

    单独读取，是因为 ``wait_until_terminal_status`` 只报告是否到达某个目标状态、而不报告是
    哪一个，而 attach 前的轮询接受三种状态。

    刻意做成尽力而为：它只决定 attach 前打印哪一行提示，所以一次传输抖动绝不能把成功的启动
    变成 ``ClickException``。因此用局部 except，而不是让它落到调用方的 ``RequestException``
    处理器（那会报告「无法连接 museloop-server」——此处并不成立，因为上面的轮询刚和它通过话）。

    *无法解析*的响应体也被这个 except 覆盖：``requests.exceptions.JSONDecodeError`` 自
    requests 2.27 起是 ``RequestException``（以及 ``ValueError``）的子类，低于本项目
    ``requests>=2.32.0`` 的下限。能解析但不是对象的响应体则不是——``[].get`` 抛出
    ``AttributeError``，那不是任何 ``RequestException``——所以这里检查形状而不是假定。
    没有这个检查，一个携带 JSON 数组、字符串或 ``null`` 的 200 会逃到调用方的通用处理器，
    并在会话已存在之后以 ``exit 1`` 中止启动，把它遗留在 tmux 里成为孤儿：这正是本函数的
    局部 except 要防止的失败。
    """
    try:
        resp = api_http.get(f"{API_BASE_URL}/terminals/{terminal_id}", timeout=5.0)
        if resp.status_code == 200:
            payload = resp.json()
            if isinstance(payload, dict):
                # bool(): ``payload.get`` is Any, so the comparison is too, and
                # this function is annotated ``-> bool``.
                return bool(payload.get("status") == TerminalStatus.WAITING_USER_ANSWER.value)
    except api_http.exceptions.RequestException:
        pass
    return False


def _parse_env_pairs(pairs):
    """把重复的 ``KEY=VALUE`` 条目解析成校验过的字典。

    拆分每个 ``KEY=VALUE`` 字符串（以及后者覆盖前者的重复处理）是 CLI 特有的，但每条校验规则
    都委托给共享的 ``validate_forwarded_env``，好让 ``--env`` 与 ops-MCP 的 ``launch_session``
    工具永不漂移。每条共享消息都以 ``env `` 开头；加上 ``--`` 前缀即可精确复现历史上的
    ``--env ...`` CLI 消息。
    """
    parsed: dict[str, str] = {}
    for raw in pairs:
        if "=" not in raw:
            raise click.ClickException(
                f"--env 要求 KEY=VALUE 形式（收到的是 {raw!r}），是不是漏了 '='？"
            )
        key, value = raw.split("=", 1)
        parsed[key] = value  # last-wins on a duplicate key
    try:
        return validate_forwarded_env(parsed)
    except ForwardedEnvError as exc:
        raise click.ClickException(f"--{exc}") from exc


@click.command()
@click.argument("message", required=False, default=None)
@click.option("--agents", required=True, help="要启动的智能体配置档")
@click.option("--session-name", help="会话名称（默认：自动生成）")
@click.option("--headless", is_flag=True, help="以分离模式启动")
@click.option(
    "--provider",
    default=None,
    help=f"要使用的 provider（默认：配置档指定的 provider 或 {DEFAULT_PROVIDER}）",
)
@click.option(
    "--engine",
    "engine",
    type=click.Choice(["v2", "v3", "kas"], case_sensitive=True),
    default=None,
    help="显式指定 Kiro 引擎（默认：配置档指定的引擎或 v2；'kas' 是 'v3' 的别名）。",
)
@click.option(
    "--allowed-tools",
    multiple=True,
    help="覆盖 allowedTools（museloop 格式：execute_bash、fs_read、@museloop-mcp-server）。可重复。",
)
@click.option(
    "--async",
    "is_async",
    is_flag=True,
    help="发出消息后立即返回，不等它完成",
)
@click.option(
    "--auto-approve",
    is_flag=True,
    help=(
        "跳过确认提示。不改变工具策略；该策略是否真的生效取决于 provider（见 Enforcement 那一行）。"
    ),
)
@click.option(
    "--yolo",
    is_flag=True,
    help="【危险】工具访问不受限，且跳过确认提示。智能体可以执行任何命令，包括 aws、rm、curl。",
)
@click.option(
    "--working-directory",
    default=None,
    help="会话的工作目录（默认：当前目录）",
)
@click.option(
    "--memory",
    "memory",
    is_flag=True,
    help="同时启动一个上下文管理（memory_manager）终端，用于注入整理过的记忆。",
)
@click.option(
    "--env",
    "env_pairs",
    multiple=True,
    metavar="KEY=VALUE",
    help="把一个环境变量转发给主持智能体，以及同一会话里之后创建的所有工作节点。"
    "可重复。取值走请求体而不是 URL。会被拒绝的：provider 前缀（CLAUDE/CODEX_/"
    "__MISE_）、加载器、shell、解释器和 AWS 配置相关的启动键，以及大于等于 2048 "
    "字节的取值。",
)
@click.option(
    "--resume-session-id",
    "resume_session_id",
    default=None,
    metavar="SESSION_ID",
    help="在启动的主持智能体里恢复之前的 Claude Code 对话"
    "（claude --resume <id>）。仅 claude_code provider 有效。",
)
def launch(
    message,
    agents,
    session_name,
    headless,
    is_async,
    provider,
    engine,
    allowed_tools,
    auto_approve,
    yolo,
    working_directory,
    memory,
    env_pairs,
    resume_session_id,
):
    """用指定的智能体配置档启动 museloop 会话。

    不加 --headless 时，会把你的终端挂到新会话上。加 --headless 且带 MESSAGE 时，会等
    provider 启动并确认送达，然后最多等 300 秒取结果；--async 在送达确认后立即返回。

    需要 museloop-server 正在运行。

    \b
    示例：
      museloop launch --agents developer
      museloop launch --agents developer --headless --auto-approve "跑一遍测试"
    """
    try:
        display_dir = working_directory or os.path.realpath(os.getcwd())
        explicit_provider = provider is not None  # True only when --provider was passed
        forwarded_env = _parse_env_pairs(env_pairs) if env_pairs else {}

        # Resolve allowedTools: --yolo > --allowed-tools CLI > profile/role defaults
        from museloop.agent_plugins.mcp_delivery import grantable_server_names
        from museloop.utils.agent_profiles import load_agent_profile
        from museloop.utils.tool_mapping import (
            copilot_tool_rules,
            format_tool_summary,
            get_disallowed_tools,
            resolve_allowed_tools,
        )

        resolved_allowed_tools = None
        no_role_set = False
        launch_profile = None
        if yolo:
            resolved_allowed_tools = ["*"]
        elif allowed_tools:
            resolved_allowed_tools = list(allowed_tools)
        else:
            # Load profile to get role-based defaults
            try:
                profile = load_agent_profile(agents)
                launch_profile = profile
                mcp_server_names = grantable_server_names(profile)
                no_role_set = not profile.role and not profile.allowedTools
                resolved_allowed_tools = resolve_allowed_tools(
                    profile.allowedTools, profile.role, mcp_server_names
                )
            except (FileNotFoundError, RuntimeError):
                # Profile not found — use developer defaults (backward compatible)
                no_role_set = True
                resolved_allowed_tools = resolve_allowed_tools(None, None, None)
        # The delegation ceiling the server will record for this terminal (what
        # it may grant to workers it assigns/hands off to); see
        # docs/upstream/tool-restrictions.md "Delegation ceiling".
        from museloop.utils.delegation import resolve_delegate_tools

        resolved_delegate_tools = resolve_delegate_tools(
            getattr(launch_profile, "delegateTools", None),
            getattr(launch_profile, "role", None),
            resolved_allowed_tools,
        )

        # Honour profile.provider whenever the user did not pass --provider
        # explicitly. This runs regardless of which permission-resolution
        # branch above fired — provider selection ("which CLI runs this
        # agent?") is orthogonal to tool restrictions ("what is the agent
        # allowed to do?"). Previously this lookup lived inside the ``else``
        # branch and ``--yolo`` / ``--allowed-tools`` silently bypassed the
        # profile's ``provider:`` field, breaking heterogeneous-panel
        # workflows. See issue #239. ``resolve_provider`` falls back to
        # ``DEFAULT_PROVIDER`` when the profile is missing or has no
        # ``provider`` key, so the trailing fallback is no longer needed.
        if provider is None:
            from museloop.utils.agent_profiles import resolve_provider

            provider = resolve_provider(agents, DEFAULT_PROVIDER)

        # Validate provider
        if provider not in PROVIDERS:
            raise click.ClickException(
                f"非法的 provider '{provider}'。可用 provider：{', '.join(PROVIDERS)}"
            )
        # Confirmation / warning prompts
        if provider in PROVIDERS_REQUIRING_WORKSPACE_ACCESS:
            if yolo:
                # --yolo: warn but don't block
                click.echo(click.style("\n【警告】已启用 --yolo 模式", fg="yellow", bold=True))
                click.echo(
                    f"  智能体 '{agents}' 将在 {provider} 上以不受限方式启动。\n"
                    f"  它可以执行任何命令（aws、rm、curl、读取凭据）。\n"
                    f"  目录：{display_dir}\n"
                )
                if provider == "kiro_cli":
                    # The kiro-cli TUI blocks on an interactive "Yes, I accept"
                    # consent dialog when --trust-all-tools is set. museloop answers
                    # it automatically after launch (the provider verifies the
                    # dialog first), so no --legacy-ui suppression is needed —
                    # and --legacy-ui must not be used, because it selects the
                    # v1 engine, which serves the agent no MCP tools.
                    click.echo(
                        "  注意：kiro_cli 的 --trust-all-tools 授权对话框会在启动时自动应答。\n"
                    )
                    # --trust-all-tools only suppresses prompts. What the agent
                    # can use is the installed agent JSON's `tools`, written by
                    # `museloop install` from the profile, so --yolo cannot widen it.
                    click.echo(
                        click.style(
                            "  注意：--yolo 不会放宽 kiro_cli 的工具集。\n"
                            "  能用哪些工具取决于已安装智能体的 `tools` 列表，它在\n"
                            "  museloop install 时就定下了。要不受限访问，请在配置档里设\n"
                            "  'allowedTools: [\"*\"]' 并重新运行 'museloop install'。\n",
                            fg="yellow",
                        )
                    )
                elif provider == "opencode_cli":
                    # OpenCode's `--auto` is not passed: v2's `opencode mini`
                    # rejects it, on v1 museloop does not pass it, and on neither
                    # does it override the install-time deny rules. So
                    # permissions are install-time only (docs/upstream/opencode-cli.md).
                    click.echo(
                        click.style(
                            "  注意：--yolo 对 opencode_cli 运行时没有效果。\n"
                            "  权限在 museloop install 时就定下了。要不受限访问，请在配置档里设\n"
                            "  'allowedTools: [\"*\"]' 并重新运行 'museloop install'。\n"
                            "  详见 docs/upstream/opencode-cli.md。\n",
                            fg="yellow",
                        )
                    )
            else:
                # Normal launch: show tool summary and confirm
                tool_summary = format_tool_summary(resolved_allowed_tools)
                blocked = get_disallowed_tools(provider, resolved_allowed_tools)
                if provider == "copilot_cli":
                    # The names that the provider's flags block: a shell grant
                    # keeps `url` and hides the web_fetch tool instead.
                    denied, excluded, builtin_mcps_off = copilot_tool_rules(resolved_allowed_tools)
                    blocked = sorted(denied + excluded)
                    if builtin_mcps_off:
                        blocked.append("built-in MCP servers")
                blocked_summary = ", ".join(blocked) if blocked else "（无）"
                level = enforcement_for(provider)
                if is_install_time(provider):
                    # opencode enforces the permission block, and kiro the
                    # `tools` list, that `museloop install` wrote from the profile;
                    # both ignore the list resolved here. Say where the policy
                    # lives rather than printing a deny list next to a native
                    # promise that the installed file may not keep.
                    blocked_summary = (
                        "（安装时由已安装智能体的策略确定；这里不展示，--allowed-tools 也改不了它）"
                    )
                    if provider == "kiro_cli" and kiro_install_predates_native_enforcement(
                        agents, resolved_allowed_tools
                    ):
                        click.echo(
                            click.style(
                                f"\n  警告：已安装的 Kiro 智能体 '{agents}' 的 "
                                'tools 是 ["*"]：它在 museloop 把工具策略写进 `tools` 之前\n'
                                "  就安装了，所以这个限制并没有生效。请重新运行：\n"
                                f"    museloop install {agents} --provider kiro_cli\n",
                                fg="yellow",
                            )
                        )
                elif level != NATIVE and is_restricted(resolved_allowed_tools) and not blocked:
                    # Providers with no TOOL_MAPPING entry return an empty
                    # deny list; "(none)" would read as "nothing is blocked
                    # because nothing needs to be", which is the opposite of
                    # what is true here.
                    blocked_summary = "（该 provider 未做转换）"

                click.echo(
                    f"\n智能体 '{agents}' 即将在 {provider} 上启动：\n"
                    f"  允许：    {tool_summary}\n"
                    f"  禁止：    {blocked_summary}\n"
                    f"  可下派：  {format_tool_summary(resolved_delegate_tools)}\n"
                    f"  生效方式：{describe_enforcement(provider, resolved_allowed_tools)}\n"
                    f"  目录：    {display_dir}\n"
                )
                if level != NATIVE and is_restricted(resolved_allowed_tools):
                    click.echo(
                        click.style(
                            "  警告：该 provider 不会强制执行「禁止」列表，"
                            "智能体可以使用任何工具。\n"
                            f"  需要真正生效的限制，请改用："
                            f"{', '.join(native_providers())}。\n",
                            fg="yellow",
                        )
                    )
                if no_role_set:
                    click.echo(
                        "  注意：没有设置 role 或 allowedTools —— 按 'developer' 处理。\n"
                        "  在智能体配置档里加上 'role' 或 'allowedTools' 即可控制工具访问。\n"
                        "  文档：https://github.com/musey168/museloop/blob/main/docs/upstream/tool-restrictions.md\n"
                    )
                click.echo(
                    "  下次不想看到这个提示，加 --auto-approve 重新启动\n"
                    "  想去掉所有限制，加 --yolo 重新启动\n"
                )
                if not auto_approve and not click.confirm("继续吗？", default=True):
                    raise click.ClickException("启动已被用户取消")

        # Call API to create session — pass working_directory only if explicitly
        # provided. When omitted, the server defaults to its own CWD.
        url = f"http://{SERVER_HOST}:{SERVER_PORT}/sessions"
        params = {
            "agent_profile": agents,
            "working_directory": working_directory or os.getcwd(),
        }
        if explicit_provider:
            params["provider"] = provider
        if engine is not None:
            params["engine"] = engine
        if session_name:
            params["session_name"] = session_name
        if resolved_allowed_tools:
            # Pass as comma-separated string for query param
            params["allowed_tools"] = ",".join(resolved_allowed_tools)
        if memory:
            params["memory_manager"] = "true"
        if resume_session_id:
            params["resume_session_id"] = resume_session_id

        # Hand MESSAGE to the server rather than sending it ourselves.
        # ``initial_message`` on ``POST /sessions`` puts the initial terminal on
        # the existing deferred-init path (``session_service.create_session`` ->
        # ``create_terminal(defer_init=True)``): the server responds as soon as
        # the terminal record exists, then finishes provider init, delivers the
        # message, and confirms/re-submits if the TUI swallowed it.
        #
        # The CLI used to create the session and then issue a SEPARATE
        # ``POST /terminals/{id}/input``. Because ``POST /sessions`` ran the
        # provider's full ``initialize()`` inline, a slow cold start outlived
        # the client's read timeout: ``requests`` raised ``ReadTimeout``,
        # ``launch`` reported "Failed to connect to museloop-server", and that second
        # request never happened — MESSAGE was silently dropped even though the
        # session, the terminal and a healthy idle TUI all existed server-side,
        # and nothing retried because from the server's point of view the launch
        # had succeeded. Server-side delivery closes the window for every
        # provider at once; ``museloop launch`` was the last client still doing its
        # own create-then-send (mcp_server and ops_mcp_server already pass
        # ``initial_message``).
        #
        # Headless only: that is the path that used to send MESSAGE. A
        # non-headless launch attaches instead and has never delivered MESSAGE,
        # and deferring init there would make the pre-attach readiness poll
        # below race the agent's first turn.
        server_delivers_message = bool(message) and headless

        # Forwarded env vars travel in the JSON body so values (which may
        # contain secrets) don't end up in museloop-server's HTTP access log.
        # MESSAGE rides in the body for the same reason, plus URL-length. See
        # issue #248 and ``CreateSessionBody``.
        settings = get_server_settings()
        # Two different waits behind one POST, so two different budgets (issue
        # #710). With ``initial_message`` in the body the server returns BEFORE
        # init starts, so this is an ordinary request and stays on
        # ``mcp_request_timeout`` -- widening it there would only slow down
        # reporting a dead server. Without it (the non-headless path, which
        # attaches instead of sending) ``POST /sessions`` initializes
        # synchronously and does not answer until ``provider.initialize()``
        # returns; 30s against a 60s-and-up init budget meant a successful
        # launch surfaced as a ReadTimeout while museloop-server went on building the
        # session -- see the Codex login-menu case in
        # ``providers/codex.py``. The synchronous budget is derived from the
        # profile's own ``provider_init_timeout``, and only its READ half is
        # widened, so connect failures still report in 5s.
        create_timeout = (
            settings["mcp_request_timeout"]
            if server_delivers_message
            else synchronous_create_timeout(agents, settings)
        )
        post_kwargs: dict = {"params": params, "timeout": create_timeout}
        body: dict = {}
        if forwarded_env:
            body["env_vars"] = forwarded_env
        if server_delivers_message:
            body["initial_message"] = message
        else:
            # This launch has no museloop-delivered first message: non-headless
            # launches attach instead, and a no-message headless launch has no
            # task to deliver. Ask the server to use the provider's start-prompt
            # seam for memory. Other create callers default to the first-message
            # route because the request field itself defaults to false.
            body["inject_memory_at_start"] = True
        if body:
            post_kwargs["json"] = body

        response = api_http.post(url, **post_kwargs)
        try:
            response.raise_for_status()
        except api_http.exceptions.HTTPError as exc:
            # The server answered, so this is a refusal and not a connection
            # failure: show its reason (a 400's ``detail``, e.g. an unavailable
            # Kiro engine) instead of the generic "Failed to connect" arm below.
            detail = _extract_error_detail(response, str(exc))
            raise click.ClickException(
                f"museloop-server 拒绝了这次启动（{response.status_code}）：{detail}"
            ) from exc

        terminal = response.json()

        click.echo(f"会话已创建：{terminal['session_name']}")
        click.echo(f"终端已创建：{terminal['name']}")

        # --memory-manager: the sidecar is bounded by the primary's recorded
        # delegation ceiling, and under a narrow primary the server refuses it.
        # The refusal rides on the response (``memory_manager``) so it is said
        # here, where the operator is, instead of only in the server log; the
        # primary itself launched.
        sidecar = terminal.get("memory_manager") if isinstance(terminal, dict) else None
        if memory and isinstance(sidecar, dict) and sidecar.get("state") == "refused":
            click.echo(
                click.style(
                    "  警告：memory_manager 边车没有启动。\n"
                    f"  {sidecar.get('detail') or '服务端拒绝了它'}\n"
                    "  见 docs/upstream/tool-restrictions.md（`museloop launch --memory` 要求主智能体的"
                    "下派上限覆盖 @museloop-mcp-server、fs_read、fs_list）。\n",
                    fg="yellow",
                )
            )

        # Launch notes (#1167, provisional): today only a Kiro v3 launch that the
        # operator's kiro.v3_allow_unverified_versions opt-in admitted on a
        # kiro-cli version still pending verification. Said where the operator is.
        notes = terminal.get("launch_notes") if isinstance(terminal, dict) else None
        if isinstance(notes, list):
            for note in notes:
                if isinstance(note, str) and note:
                    click.echo(click.style(f"  警告：{note}", fg="yellow"))

        # Attach to tmux session unless headless. Wait for the provider to
        # finish initializing first — otherwise tmux attach races with the
        # TUI's input handler wiring, resizes the pty mid-init, and the TUI
        # silently drops keystrokes. See issue #220. The wait is advisory:
        # if it times out we still attach so the user can inspect the
        # half-initialized session rather than orphan it in tmux.
        #
        # WAITING_USER_ANSWER counts as settled here, not as a stall. A provider
        # can finish initializing on a screen that legitimately needs the
        # operator — Codex's first-run login menu is the case that forced this —
        # and such a screen never becomes IDLE on its own, so waiting for IDLE
        # burned the full ``_READINESS_WAIT_TIMEOUT`` and then blamed init for a
        # pane that was simply waiting for a human. Safe because non-headless
        # ``POST /sessions`` initializes synchronously (no ``initial_message``,
        # see ``server_delivers_message`` above), so by the time this poll runs
        # every provider's startup handler has already returned: a
        # WAITING_USER_ANSWER here is a settled prompt, not a dialog caught
        # mid-dismissal. If non-headless init is ever deferred, this poll would
        # race the startup handler and attaching early would resize the pty
        # mid-init — issue #220 again — so that change must gate attach on init
        # completion rather than reuse this set.
        if not headless:
            # Align the CLI's backend singleton with the running server.
            # Without this, ``museloop-server --terminal herdr`` + no config.json
            # entry causes the CLI to default to tmux. See issue #308.
            sync_backend_from_server()
            ready = wait_until_terminal_status(
                terminal["id"],
                {
                    TerminalStatus.IDLE,
                    TerminalStatus.COMPLETED,
                    TerminalStatus.WAITING_USER_ANSWER,
                },
                timeout=_READINESS_WAIT_TIMEOUT,
            )
            if not ready:
                click.echo(
                    click.style(
                        f"  警告：{terminal['id']} 在 {_READINESS_WAIT_TIMEOUT} 秒内"
                        "没有进入空闲状态 —— 仍然挂上去，但在初始化完成前输入可能不可靠。",
                        fg="yellow",
                    )
                )
            elif _is_waiting_on_user(terminal["id"]):
                click.echo(
                    click.style(
                        f"  {terminal['id']} 正在面板里等待回答"
                        "（比如首次登录）—— 挂上去之后再完成它。",
                        fg="yellow",
                    )
                )
            get_backend().attach_session(terminal["session_name"])
        elif message:
            # Nothing to send: the server took MESSAGE in the create body above
            # and owns init, delivery and re-submission. What the CLI waits for
            # is the server's DURABLE verdict on that delivery, not a status
            # sample: ``initial_delivery`` on the terminal row goes pending ->
            # delivered once the worker has been observed working on MESSAGE
            # (post-dispatch evidence), or -> failed with the reason (init error,
            # task never started, worker parked on a prompt, server restarted
            # before confirmation). Waiting on it here restores the contract the
            # client-side send had -- ``--async`` exits 0 only once the message
            # is known to have reached the agent, and non-zero with the reason
            # otherwise -- without reintroducing the request that raced init.
            # The allowance is sized from the provider's real init path, not a
            # flat 120s (see ``_init_allowance``).
            wait_for_initial_delivery(terminal["id"], timeout=_init_allowance(agents, settings))
            if is_async:
                click.echo(f"消息已送达 {terminal['name']}，正在后台运行。")
                return
            # The task budget starts HERE, at confirmed delivery, so a slow but
            # successful init cannot eat into it. The terminal is no longer
            # masked, so ``poll_until_done``'s own working-then-idle gate judges
            # completion on the task's activity only. No generation floor is
            # passed: the message was dispatched by the server at creation, so
            # there is no client-side dispatch boundary, and delivery was just
            # confirmed on a status EARNED AFTER that dispatch
            # (``_wait_for_post_dispatch_start``), so the latch already describes
            # this turn and the previous frame cannot be read here (#735).
            # staleness-ok: delivery confirmed server-side on a post-dispatch stamp
            poll_until_done(terminal["id"], timeout=_HEADLESS_TASK_TIMEOUT)
            output_resp = api_http.get(
                f"{API_BASE_URL}/terminals/{terminal['id']}/output",
                params={"mode": "last"},
                timeout=settings["mcp_request_timeout"],
            )
            output_resp.raise_for_status()
            output = output_resp.json().get("output", "")
            if output:
                click.echo(output)

    except api_http.exceptions.RequestException as e:
        raise click.ClickException(f"连接 museloop-server 失败：{str(e)}")
    except click.ClickException:
        raise
    except Exception as e:
        raise click.ClickException(str(e))
