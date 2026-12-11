"""``museloop plugin`` —— 管理智能体插件（可移植的开放规范）。

结构与 ``cli/commands/skills.py`` 平级对称：同样的 ``click.group()`` 形状、同样的
``raise click.ClickException(str(exc))`` 约定，以及同样的改动后刷新内置智能体提示词。

**动词选择即决策 M1。** design.md 记为方案 A（用 ``museloop plugin`` 而不是
``museloop agent-plugin``），由 issue 作者在 #573 签核。``docs/upstream/plugins.md`` 曾为*事件*插件
承诺过 ``museloop plugin list/info/enable/disable``，占用这个名词就等于撤回那个承诺。这套
界面已经建好，但在毕业（#1244）之前不对最终用户发布；那道门槛卡的是发布，不是构建，
而换动词只需要改 ``cli/main.py`` 的一行加上本分组的名字。
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import List, Literal, Optional

import click

from museloop.agent_plugins.gate import agent_plugins_surface_enabled
from museloop.agent_plugins.git_source import git_clone_target
from museloop.agent_plugins.installer import (
    PluginInstallError,
    affected_sessions,
    install,
    uninstall,
)
from museloop.agent_plugins.models import (
    AffectedSession,
    Finding,
    PluginSource,
    Severity,
)
from museloop.agent_plugins.projection import sweep_dangling_projections
from museloop.agent_plugins.store import InstalledPluginStore
from museloop.agent_plugins.validation import validate_plugin

UNTRUSTED_CONTENT_WARNING = (
    "安装智能体插件会运行来自该来源的不可信代码和内容："
    "它的技能会变成注入到你的智能体提示词里的指令。"
    "museloop 对智能体插件没有信任模型、签名和来源校验 —— "
    "Agent Plugins 规范把这三项都留待以后再定。"
)

_SEVERITY_LABEL = {
    Severity.FATAL: "FATAL",
    Severity.SKIPPED: "SKIPPED",
    Severity.WARNING: "WARNING",
    Severity.INFO: "INFO",
}


def _looks_like_git(location: str) -> bool:
    """判断一个来源字符串是否应按代码仓库解析。

    刻意只看语法：URL scheme、``scp`` 形式的 SSH 目标，或 ``.git`` 后缀。显式本地路径优先，
    包括给本来有歧义的名字加 ``./`` 前缀。区分它们不需要探测文件系统，而一个字面名为
    ``github.com`` 的目录仍按本地处理。

    ``git+`` 位置在这里算作 git 形状，即使 museloop 会拒绝它。答「不是」比拒绝更糟：来源会落到
    路径解析器，操作者被告知他们的 ``git+file://...`` URL 是一个不存在的目录。
    ``_make_source`` 改为拒绝它，并在消息里点明可用的形式。
    """
    candidate = location.strip()
    if candidate.startswith(("./", "../", "/", "~")):
        return False
    if candidate.startswith(("http://", "https://", "git://", "ssh://", "git+")):
        return True
    if candidate.endswith(".git"):
        return True
    user_host, separator, _ = candidate.partition(":")
    return bool(separator) and "@" in user_host and "/" not in user_host and "\\" not in user_host


def _make_source(location: str, ref: Optional[str], subdir: Optional[str]) -> PluginSource:
    """给来源字符串分类，并拒绝解析器克隆不了的 ``git+`` 形式。

    拒绝发生在分类阶段而非克隆时，并且来自解析器所调用的同一个 :func:`git_clone_target`——
    于是「被判定为 git」不再能声称一种会在子进程里死掉的形式。

    Raises:
        UnsupportedGitSourceError: ``location`` 是不受支持的 ``git+`` 形式。
    """
    kind: Literal["path", "git"] = "git" if _looks_like_git(location) else "path"
    if kind == "git":
        # 返回值被丢弃：解析器会用同一个函数重新算出来。把归一化后的字符串记到
        # PluginSource 上反而会改写使用者在安装记录的来源里写的原文，而重放一条记录时
        # 必须显示当初给出的来源。
        git_clone_target(location)
    return PluginSource(
        kind=kind,
        location=location,
        ref=ref,
        subdir=subdir,
    )


def _echo_findings(findings: List[Finding]) -> None:
    """按严重级别顺序输出检查项，每条都标注它引用的规范条款。"""
    if not findings:
        return
    order = [Severity.FATAL, Severity.SKIPPED, Severity.WARNING, Severity.INFO]
    for severity in order:
        for finding in (f for f in findings if f.severity is severity):
            location = f" [{finding.path}]" if finding.path else ""
            click.echo(
                f"  {_SEVERITY_LABEL[severity]:<8} {finding.spec_ref} "
                f"{finding.code}{location}: {finding.message}"
            )


def _echo_affected(affected: List[AffectedSession]) -> None:
    click.echo("下面这些还在运行的会话引用了本插件提供的技能：")
    for session in affected:
        click.echo(
            f"  会话 {session.session_name}  终端 {session.terminal_id}  "
            f"配置档 {session.profile_name}  技能：{', '.join(session.skill_names)}"
        )
    click.echo("现在删除它，可能让正在干活的智能体握着一个已经解析不了的旧技能引用。")


# 两道独立的门，管两件不同的事。``hidden=True`` 让这个动词在界面毕业（#1244）之前
# 不出现在 ``museloop --help`` 里；下面的分组回调是*执行*门，因为只隐藏帮助文本不动分派，
# 每个子命令照样能跑。
# Click 没有内建的「禁用分组」，所以用回调 —— Click 在任何子命令之前调用它。界面毕业时，
# ``hidden`` 翻转、门的默认值翻转；这是两个独立决定。
@click.group("plugin", hidden=True)
def agent_plugin() -> None:
    """管理智能体插件（Agent Plugins 1.0.0）。

    不要和 museloop 的事件插件系统混淆（见 docs/upstream/plugins.md），后者响应 museloop 的生命周期事件，
    另行管理。

    在毕业（#1244）之前，它不出现在 ``museloop --help`` 里，并且除非设置了
    ``MUSELOOP_AGENT_PLUGINS_ENABLED`` 否则拒绝执行。动词选择是决策 M1，由 issue 作者在
    #573 记录。
    """
    if not agent_plugins_surface_enabled():
        raise click.ClickException(
            "智能体插件界面尚未发布（等待毕业，#1244；动词选择是决策 M1，由 issue 作者在 "
            "#573 记录）。设置 MUSELOOP_AGENT_PLUGINS_ENABLED=1 可启用。"
        )


@agent_plugin.command("add")
@click.argument("source")
@click.option("--ref", default=None, help="要克隆的 git 分支或标签（仅 git 来源有效）。")
@click.option("--subdir", default=None, help="来源中存放插件根目录的子目录。")
@click.option("--force", is_flag=True, help="替换已安装的同名插件。")
@click.option("--dry-run", is_flag=True, help="只解析和校验，什么都不安装。")
@click.option("--json", "as_json", is_flag=True, help="输出机器可读的报告。")
def add(
    source: str,
    ref: Optional[str],
    subdir: Optional[str],
    force: bool,
    dry_run: bool,
    as_json: bool,
) -> None:
    """从本地路径或 git URL 安装一个智能体插件。"""
    try:
        if not as_json and not dry_run:
            click.echo(f"警告：{UNTRUSTED_CONTENT_WARNING}", err=True)

        outcome = install(_make_source(source, ref, subdir), force=force, dry_run=dry_run)
    except PluginInstallError as exc:
        raise click.ClickException(str(exc)) from exc
    except Exception as exc:
        raise click.ClickException(str(exc)) from exc

    if as_json:
        click.echo(json.dumps(outcome.to_dict(), indent=2))
    else:
        report = outcome.report
        name = report.manifest.name if report.manifest else source
        if dry_run:
            click.echo(f"{name}：{'可加载' if report.loadable else '不可加载'}")
        elif outcome.installed:
            projected = outcome.record.projected_skill_names if outcome.record else ()
            click.echo(
                f"智能体插件 '{name}' 已安装"
                + (f"（已投影 {len(projected)} 个技能）" if projected else "")
            )
        else:
            click.echo(f"智能体插件 '{name}' 未安装", err=True)
        _echo_findings(list(outcome.findings))

    # 加载不了的插件要给出非零结果：CI 和集群的完成判定都会按退出状态分支。
    if not outcome.report.loadable:
        raise SystemExit(1)


@agent_plugin.command("list")
@click.option("--json", "as_json", is_flag=True, help="输出机器可读的报告。")
def list_command(as_json: bool) -> None:
    """列出已安装的智能体插件。"""
    try:
        store = InstalledPluginStore()
        # 列清单也是 museloop 在库被带外改动后做整理的时候。它从不抛异常，所以不会让命令失败。
        sweep = sweep_dangling_projections(store)
        records = store.list_installed()
    except Exception as exc:
        raise click.ClickException(str(exc)) from exc

    # `--json` 是稳定的机器契约，不新增键。但给人看的时候，不能在整理没跑的情况下说
    # 库已经干净：清扫遇到安装在进行时会直接放弃，而不是排队等（评审 4 第 1 项）。
    if as_json:
        click.echo(json.dumps([record.to_dict() for record in records], indent=2))
        return

    if sweep.skipped_busy:
        click.echo(
            "注意：另一个智能体插件操作正在进行，所以这次跳过了悬空投影的整理。"
            "下次 list 时会再跑一次。"
        )

    if not records:
        click.echo("没有已安装的智能体插件")
        return

    click.echo(f"{'名称':<32} {'版本':<12} {'技能'}")
    click.echo("-" * 100)
    for record in records:
        skills = ", ".join(record.projected_skill_names) or "-"
        click.echo(f"{record.name:<32} {record.version or '-':<12} {skills}")

        unprojected = set(record.skill_names) - set(record.projected_skill_names)
        if unprojected:
            click.echo(f"{'':<32} {'':<12} 未投影：{', '.join(sorted(unprojected))}")


@agent_plugin.command("validate")
@click.argument("path", type=click.Path(path_type=Path))
@click.option("--json", "as_json", is_flag=True, help="输出机器可读的报告。")
def validate(path: Path, as_json: bool) -> None:
    """校验一个候选插件目录，不安装任何东西。"""
    report = validate_plugin(path)

    if as_json:
        click.echo(json.dumps(report.to_dict(), indent=2))
    else:
        name = report.manifest.name if report.manifest else str(path)
        click.echo(f"{name}：{'可加载' if report.loadable else '不可加载'}")
        if report.skills:
            click.echo(f"  技能：{', '.join(report.skill_names)}")
        if report.mcp_present:
            click.echo("  mcp.json：存在")
        _echo_findings(list(report.findings))

    if not report.loadable:
        raise SystemExit(1)


@agent_plugin.command("remove")
@click.argument("name")
@click.option("--purge-data", is_flag=True, help="连插件的持久数据一起删除。")
@click.option("--yes", is_flag=True, help="跳过后台会话的确认提示。")
def remove(name: str, purge_data: bool, yes: bool) -> None:
    """删除一个已安装的智能体插件。

    当某个还在运行的会话的配置档引用了本插件提供的技能时给出警告 —— 但从不拒绝。
    因为任何会话在跑就阻塞删除，会让库在长会话期间永远清不掉，而且使用者完全可能
    就是想要这个插件消失。
    """
    try:
        store = InstalledPluginStore()
        if store.get(name) is None and not store.is_installed(name):
            raise click.ClickException(f"智能体插件 '{name}' 没有安装。")

        affected = affected_sessions(name, store=store)
        if affected and not yes:
            _echo_affected(affected)
            click.confirm("仍然要删除吗？", abort=True)

        outcome = uninstall(name, purge_data=purge_data)
    except click.Abort:
        raise
    except click.ClickException:
        raise
    except PluginInstallError as exc:
        raise click.ClickException(str(exc)) from exc
    except Exception as exc:
        raise click.ClickException(str(exc)) from exc

    click.echo(f"智能体插件 '{name}' 已删除")
    if purge_data:
        click.echo("它的持久数据目录已一并删除")
    _echo_findings(list(outcome.projection_findings))
