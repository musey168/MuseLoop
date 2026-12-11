"""智能体配置档的生命周期管理命令。

为已安装的 MUSELOOP 智能体配置档提供 list/show/validate/remove/create/templates。
参考：https://github.com/awslabs/cli-agent-orchestrator/issues/340
"""

import json
from pathlib import Path
from typing import Optional

import click
import frontmatter

from museloop.constants import LOCAL_AGENT_STORE_DIR
from museloop.services.profile_store import (
    InvalidProfileNameError,
    ProfileNotFoundError,
    delete_profile,
    store_path,
)
from museloop.services.profile_validator import validate_frontmatter
from museloop.utils.agent_profiles import (
    list_agent_profiles,
)


def _resolve_profile_path(name_or_path: str) -> Optional[Path]:
    """把智能体名称或文件路径解析成本地的 .md 配置档文件。

    文件路径和本地库里的配置档返回解析后的 Path；内置或 provider 托管的配置档
    （改用 _read_profile_text 读取）以及根本找不到的情况返回 None。
    """
    if name_or_path.endswith(".md"):
        p = Path(name_or_path).expanduser().resolve()
        if p.exists():
            return p
        return None

    # 裸名字：用会搜索所有库的共享查找逻辑
    from cli_agent_orchestrator.utils.agent_profiles import _read_agent_profile_source

    try:
        _read_agent_profile_source(name_or_path)
    except (FileNotFoundError, ValueError):
        return None

    # 共享查找已经找到了。现在找出真实路径用于展示。
    # 先看本地库（用户自行安装的配置档最常见的下场）
    try:
        candidate = store_path(name_or_path)
    except InvalidProfileNameError:
        return None
    if candidate.exists():
        return candidate

    # 内置或 provider 的配置档返回 None —— 调用方改用 _read_profile_text。
    return None


def _read_profile_text(name_or_path: str) -> Optional[str]:
    """按名称或路径读取配置档文本。找不到时返回 None。"""
    if name_or_path.endswith(".md"):
        p = Path(name_or_path).expanduser().resolve()
        if p.exists():
            return p.read_text(encoding="utf-8")
        return None

    # 裸名字：用共享查找
    from cli_agent_orchestrator.utils.agent_profiles import _read_agent_profile_source

    try:
        return _read_agent_profile_source(name_or_path)
    except (FileNotFoundError, ValueError):
        return None


def _validate_frontmatter(metadata: dict) -> list[str]:
    """校验前置元数据，并把检查结果渲染成展示字符串。

    这是 :func:`profile_validator.validate_frontmatter` 的薄适配层。服务返回带严重级别
    的检查项，这里渲染成 CLI 打印、且 ``validate_cmd`` 退出码所依赖的
    ``[error] 路径: 消息`` 和 ``[warn] 消息`` 形式。

    返回错误/警告消息列表（空列表表示校验通过）。
    """
    rendered: list[str] = []
    for finding in validate_frontmatter(metadata):
        tag = "error" if finding.severity == "error" else "warn"
        if finding.path is not None:
            rendered.append(f"[{tag}] {finding.path}: {finding.message}")
        else:
            rendered.append(f"[{tag}] {finding.message}")
    return rendered


@click.group()
def profile():
    """管理智能体配置档。

    \b
    示例：
      museloop profile list
      museloop profile find "code review" --limit 3
    """


@profile.command("list")
def list_cmd():
    """列出所有可用的智能体配置档。"""
    profiles = list_agent_profiles()
    if not profiles:
        click.echo("没有找到任何智能体配置档。")
        return

    click.echo(f"{'名称':<30} {'来源':<12} {'描述'}")
    click.echo(f"{'─' * 30} {'─' * 12} {'─' * 40}")

    for p in sorted(profiles, key=lambda x: x.get("name", "")):
        name = p.get("name", "?")
        source = p.get("source", "?")
        desc = (p.get("description") or "")[:108]
        click.echo(f"{name:<30} {source:<12} {desc}")

    click.echo(f"\n共找到 {len(profiles)} 个配置档。")


@profile.command("show")
@click.argument("name_or_path")
def show_cmd(name_or_path: str):
    """查看一个智能体配置档的详情。

    NAME_OR_PATH 可以是配置档名称（在本地库里查找），也可以是 .md 文件路径。
    """
    path = _resolve_profile_path(name_or_path)
    if path is not None:
        profile_text = path.read_text(encoding="utf-8")
        source_display = str(path)
    else:
        profile_text = _read_profile_text(name_or_path)
        if profile_text is None:
            raise click.ClickException(f"找不到配置档 '{name_or_path}'。")
        source_display = f"{name_or_path}（内置或 provider 托管）"

    try:
        post = frontmatter.loads(profile_text)
    except Exception as e:
        raise click.ClickException(f"读取配置档失败：{e}")

    meta = post.metadata

    click.echo(f"配置档：{source_display}")
    click.echo(f"{'─' * 60}")
    click.echo(f"  name:         {meta.get('name', '（缺失）')}")
    click.echo(f"  description:  {(meta.get('description') or '（无）')}")
    click.echo(f"  role:         {meta.get('role', '（无）')}")
    click.echo(f"  provider:     {meta.get('provider', '（无）')}")

    allowed = meta.get("allowedTools")
    if allowed and isinstance(allowed, list):
        click.echo(f"  allowedTools: {', '.join(allowed)}")

    mcp = meta.get("mcpServers")
    if mcp and isinstance(mcp, dict):
        click.echo(f"  mcpServers:   {', '.join(mcp.keys())}")

    model = meta.get("model")
    if model:
        click.echo(f"  model:        {model}")

    body_len = len(post.content) if post.content else 0
    click.echo(f"  prompt:       {body_len} 个字符")


@profile.command("validate")
@click.argument("name_or_path")
def validate_cmd(name_or_path: str):
    """按 MUSELOOP 的结构定义校验一个智能体配置档。

    NAME_OR_PATH 可以是配置档名称（在本地库里查找），也可以是 .md 文件路径。

    \b
    检查项：
    - 必填字段（name）
    - 已弃用字段（autoApproveTools）
    - 未知的前置元数据键
    - 非法的 role 取值
    - 无法识别的 allowedTools 词表
    """
    path = _resolve_profile_path(name_or_path)
    if path is not None:
        profile_text = path.read_text(encoding="utf-8")
    else:
        profile_text = _read_profile_text(name_or_path)
        if profile_text is None:
            raise click.ClickException(f"找不到配置档 '{name_or_path}'。")

    try:
        post = frontmatter.loads(profile_text)
    except Exception as e:
        raise click.ClickException(f"读取配置档失败：{e}")

    messages = _validate_frontmatter(post.metadata)

    if not messages:
        click.echo(f"✓ {name_or_path}：校验通过")
        return

    click.echo(f"✗ {name_or_path}：{len(messages)} 个问题")
    for msg in messages:
        click.echo(f"  {msg}")

    if any(msg.startswith("[error]") for msg in messages):
        raise click.exceptions.Exit(1)


@profile.command("remove")
@click.argument("name")
@click.option("--yes", "-y", is_flag=True, help="跳过确认提示。")
def remove_cmd(name: str, yes: bool):
    """从本地库删除一个智能体配置档。

    只删除 ~/.aws/cli-agent-orchestrator/agent-store/ 里的配置档，
    不影响内置或 provider 托管的配置档。
    """
    try:
        target = store_path(name)
    except InvalidProfileNameError:
        raise click.ClickException(f"非法的配置档名称 '{name}'。")

    if not target.exists():
        raise click.ClickException(
            f"本地库里没有配置档 '{name}'。\n  （查找位置：{LOCAL_AGENT_STORE_DIR}）"
        )

    if not yes:
        click.confirm(f"从本地库删除配置档 '{name}'？", abort=True)

    try:
        delete_profile(name)
    except ProfileNotFoundError as e:  # lost a race with another remover
        raise click.ClickException(str(e))
    click.echo(f"✓ 已从 {LOCAL_AGENT_STORE_DIR} 删除 '{name}'")


@profile.command("templates")
def templates_cmd():
    """列出可用于生成新配置档的智能体模板。"""
    from cli_agent_orchestrator.services.agent_scaffold import list_templates

    templates = list_templates()
    if not templates:
        click.echo("没有找到模板。")
        return

    click.echo(f"{'模板':<30} {'描述'}")
    click.echo(f"{'─' * 30} {'─' * 50}")
    for t in templates:
        click.echo(f"{t['name']:<30} {t['description'][:108]}")

    click.echo(f"\n共 {len(templates)} 个可用模板。")
    click.echo("用法：museloop profile create --template <名称> --config <文件>")


@profile.command("create")
@click.option(
    "--template",
    "-t",
    required=True,
    help="模板名称（例如 'aws/stepfunction'）。运行 'museloop profile templates' 查看列表。",
)
@click.option(
    "--config",
    "-c",
    "config_path",
    required=True,
    type=click.Path(exists=True),
    help="含用户取值的 config.json 路径。",
)
@click.option(
    "--output-dir",
    "-o",
    "output_dir",
    type=click.Path(),
    default=".",
    help="生成的配置档输出目录（默认：当前目录）。",
)
def create_cmd(template: str, config_path: str, output_dir: str):
    """用模板生成一个智能体配置档。

    用你 config.json 里的值渲染 Jinja2 模板，产出可直接安装的 .md 智能体配置档。

    示例：

        museloop profile create --template aws/stepfunction --config my-config.json

        museloop profile create -t aws/sqs-monitor -c config.json -o ./agents/
    """
    from museloop.services.agent_scaffold import (
        render_template,
    )

    # 读取配置
    config_file = Path(config_path)
    try:
        config = json.loads(config_file.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        raise click.ClickException(f"{config_path} 里的 JSON 非法：{e}")

    # 渲染模板（内部会校验配置）
    try:
        rendered = render_template(template, config)
    except FileNotFoundError as e:
        raise click.ClickException(str(e))
    except ValueError as e:
        raise click.ClickException(str(e))

    # 由模板名决定输出文件名
    template_basename = template.split("/")[-1]
    output_filename = f"{template_basename}-agent.md"
    output_path = Path(output_dir) / output_filename

    # 写出结果
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(rendered, encoding="utf-8")

    click.echo(f"✓ 已生成：{output_path}")
    click.echo(f"  模板：{template}")
    click.echo(f"  配置：{config_path}")
    click.echo(f"\n安装命令：museloop install {output_path}")


@profile.command("find")
@click.argument("query")
@click.option("--limit", default=None, type=int, help="最多返回多少条结果。[默认：10]")
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出结果。")
def find_cmd(query: str, limit: Optional[int], as_json: bool):
    """按关键字查找智能体配置档。

    会搜索名称、描述、标签和能力。

    示例：

        museloop profile find "monitor sqs"

        museloop profile find dynamodb --limit 3 --json
    """
    import json as json_mod

    from museloop.services.profile_search import DEFAULT_LIMIT, search_profiles

    if limit is None:
        limit = DEFAULT_LIMIT

    try:
        results = search_profiles(query, limit=limit)
    except Exception as e:
        raise click.ClickException(f"配置档搜索失败：{e}")

    if as_json:
        click.echo(json_mod.dumps(results, indent=2))
        return

    if not results:
        click.echo(f"没有匹配 '{query}' 的配置档。")
        return

    click.echo(f"{'名称':<30} {'得分':<8} {'标签':<24} {'描述'}")
    click.echo(f"{'─' * 30} {'─' * 8} {'─' * 24} {'─' * 40}")
    for r in results:
        tags = ",".join(r.get("tags") or [])
        if len(tags) > 24:
            tags = tags[:21] + "..."
        desc = (r.get("description") or "")[:108]
        click.echo(f"{r['name']:<30} {r['score']:<8} {tags:<24} {desc}")

    click.echo(f"\n共匹配到 {len(results)} 个配置档。")
