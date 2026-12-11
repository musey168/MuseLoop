"""CLI Agent Orchestrator 的安装命令。"""

import re
from pathlib import Path
from typing import Optional, Tuple

import click

from museloop.constants import (
    MUSELOOP_ENV_FILE,
    DEFAULT_PROVIDER,
    PROVIDERS,
)
from museloop.services.install_service import install_agent, parse_env_assignment

# 配置档名会当作文件系统路径片段使用；这里与 install_service.py 内部更严格的校验
# 一致（故意重复 —— CLI 该给服务层干净的输入，而不是反过来）。
_PROFILE_NAME_RE = re.compile(r"^[A-Za-z0-9_-]{1,64}$")


def _read_local_profile(agent_source: str) -> Optional[Tuple[str, str]]:
    """如果 ``agent_source`` 是本地 ``.md`` 文件，返回它的 ``(主干名, 文本)``。

    输入不是文件路径形态时返回 ``None``（调用方应把 ``agent_source`` 当作裸名字或
    URL 直接传下去）。

    这里不写任何东西。文本作为 ``profile_content`` 交给 ``install_agent``，只有在归属
    校验通过之后才进入本地存储，所以被拒绝的导入无法用被拒内容覆盖同名主干名之前
    存下的配置档（#493 第 6 轮评审）。

    文件操作故意放在 CLI 而不是 ``install_service``：只有 CLI 拥有正当的文件系统信任，
    把 ``Path(用户输入)`` 挡在可被 HTTP 触达的服务层之外，才能关掉安装接口上的
    CodeQL ``py/path-injection`` 污染流。
    """
    # 根本不是文件路径形态 —— 交给服务层当作名字或 URL 处理。
    if agent_source.startswith(("http://", "https://")):
        return None
    if not agent_source.endswith(".md"):
        return None

    source_path = Path(agent_source).expanduser()
    if not source_path.exists():
        # 用户打了一个 `.md` 结尾的字符串，但文件不存在。这里直接报错，而不是悄悄
        # 转给按名字处理的分支 —— 这样错误信息更清楚。
        raise click.ClickException(f"文件不存在：{agent_source}")

    stem = source_path.stem
    if not _PROFILE_NAME_RE.fullmatch(stem):
        raise click.ClickException(
            f"配置档文件名的主干 '{stem}' 必须匹配 [A-Za-z0-9_-]{{1,64}}。"
        )

    # 传校验过的主干名，而不是 source_path.name，这样用户给的字符串不会有任何部分
    # 进入目标路径。
    return stem, source_path.read_text(encoding="utf-8")


@click.command()
@click.argument("agent_source")
@click.option(
    "--provider",
    type=click.Choice(PROVIDERS),
    default=None,
    help=(
        "要使用的 provider。优先级：本参数 > 配置档前置元数据里的 "
        f"'provider:' 键 > 默认值（{DEFAULT_PROVIDER}）。"
    ),
)
@click.option(
    "--env",
    "env_vars",
    multiple=True,
    help=(
        "在安装智能体之前设置环境变量。值存在 "
        "~/.aws/cli-agent-orchestrator/.env 里，可以在配置档里用 ${VAR} 引用。"
        "可重复：--env KEY=VALUE。示例：--env API_TOKEN=my-secret-token。"
    ),
)
@click.option(
    "--engine",
    type=click.Choice(["v2", "v3", "kas"], case_sensitive=True),
    default=None,
    help=(
        "所安装的智能体文件面向的 Kiro 引擎（仅 kiro_cli 有效；'kas' 是 'v3' 的别名）。"
        "'v3' 写一个通用文件：v2 的字段加上 v3 的工具排除项和权限规则。'v2' 只写 v2 "
        "格式的文件。默认：取配置档自己的引擎，否则按已安装文件的格式。"
    ),
)
def install(
    agent_source: str, provider: Optional[str], env_vars: tuple[str, ...], engine: Optional[str]
) -> None:
    """
    按名称、文件路径或 URL 安装智能体。

    名称会依次在本地智能体库和内置库里查找。

    \b
    AGENT_SOURCE 可以是：
    - 智能体名称（例如 'developer'、'code_supervisor'）
    - 文件路径（例如 './my-agent.md'、'/path/to/agent.md'）
    - URL（例如 'https://example.com/agent.md'）

    配置档可以在前置元数据或 markdown 内容里用 ${VAR} 占位符引用
    ~/.aws/cli-agent-orchestrator/.env 中的值。用 `museloop env set KEY VALUE` 单独管理
    这些值，或者在安装时用 `--env KEY=VALUE` 让它们在配置档加载前就写进去。

    \b
    示例：
      museloop install developer
      museloop install ./service-agent.md --provider claude_code --env API_TOKEN=my-secret-token
      museloop install reviewer --provider kiro_cli --engine v3
    """
    try:
        parsed_env = dict(parse_env_assignment(env_assignment) for env_assignment in env_vars)
    except ValueError as exc:
        raise click.BadParameter(str(exc), param_hint="--env") from exc

    # 文件路径形态在 CLI 里处理。如果是本地 .md 文件，服务层收到的是裸主干名
    # （install_agent() 通过它安全的 "name" 分支接受）加上校验通过后要存入的文件文本。
    local_profile = _read_local_profile(agent_source)
    if local_profile is not None:
        stem, content = local_profile
        result = install_agent(
            stem, provider, parsed_env or None, profile_content=content, engine=engine
        )
    else:
        result = install_agent(agent_source, provider, parsed_env or None, engine=engine)

    if not result.success:
        # 和其它 CLI 命令一样，往 stderr 打「错误：<消息>」并以 1 退出，这样脚本能
        # 区分安装失败和成功（#1270）。
        raise click.ClickException(result.message)

    if local_profile is not None:
        click.echo("✓ 已把智能体从文件复制到本地库")
    elif result.source_kind == "url":
        click.echo("✓ 已把智能体从 URL 下载到本地库")
    click.echo(f"✓ 智能体 '{result.agent_name}' 安装完成")
    if env_vars:
        click.echo(f"✓ 已在 {MUSELOOP_ENV_FILE} 中设置 {len(env_vars)} 个环境变量")
    if result.unresolved_vars:
        click.echo(
            f"⚠ 配置档里有未解析的环境变量：{', '.join(result.unresolved_vars)}。"
            "用 `museloop env set` 设置，或安装时传 --env KEY=VALUE。",
            err=True,
        )
    if result.context_file:
        click.echo(f"✓ 上下文文件：{result.context_file}")
    if result.agent_file:
        # 服务层按 参数 > 前置元数据 > 默认值 解析；result.provider 是最终胜出的那个
        # （老的 mock 可能没有这个字段，所以留了兜底）。
        click.echo(
            f"✓ {result.provider or provider or DEFAULT_PROVIDER} 智能体文件：{result.agent_file}"
        )
