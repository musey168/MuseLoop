"""CLI Agent Orchestrator 的技能管理命令。"""

import contextlib
import shutil
from pathlib import Path

import click

from museloop.agent_plugins import installer
from museloop.agent_plugins.projection import (
    MARKER_FILENAME,
    ProjectionClaimError,
    projection_owner,
    release_projection_claim,
)
from museloop.agent_plugins.store import InstalledPluginStore
from museloop.constants import SKILLS_DIR
from museloop.utils.skill_injection import refresh_all_museloop_managed_agents
from museloop.utils.skills import (
    list_skills,
    validate_skill_folder,
    validate_skill_name,
)

#: 使用者在已有插件操作进行中最多等多久，之后被告知重试。用具名常量而不是内联，
#: 这样测试只需缩短这一个值就能改掉守卫用的超时，而不用替换真正的 ``flock``。
_LIFECYCLE_LOCK_TIMEOUT_SECONDS = 60.0


@contextlib.contextmanager
def _lifecycle_guard():
    """拿住智能体插件的生命周期锁，拿不到就给一条可重试的提示。

    经由 ``installer._lifecycle`` 而不是 ``store.lifecycle_lock``，这正是 R6 的全部：store 抛的
    是它自己的 ``PluginBusyError``，而 installer 里同名的类是那个错误的*兄弟*（一个继承
    ``PluginInstallError``，另一个继承 ``RuntimeError``）而不是它的父类。因此在直接调用 store
    时捕获 installer 的类永远匹配不上，操作者只会通过命令的兜底看到 store 那句裸的
    「操作进行中」，而不是被告知技能未被改动。``_lifecycle`` 正是为这层转换而存在。

    刻意用无参的 ``InstalledPluginStore()``：这是 CLI，真正的 store 就是目标，锁必须是 installer
    所拿的同一个文件。
    """
    store = InstalledPluginStore()
    acquired = False
    try:
        with installer._lifecycle(store, _LIFECYCLE_LOCK_TIMEOUT_SECONDS):
            acquired = True
            yield
    except installer.PluginBusyError as exc:
        # Only a failure to ACQUIRE means nothing was changed. Once the guard is
        # held the body has begun replacing bytes, so re-labelling a busy error
        # raised in there as "Nothing was changed" would be a false claim -- and now
        # that the copy runs inside the guard, a half-written destination is exactly
        # what it would be lying about.
        if acquired:
            raise
        raise RuntimeError(
            f"拒绝替换该技能：{exc}。没有做任何改动；等智能体插件操作结束后重试。"
        ) from exc


def _install_skill_folder(source_dir: Path, force: bool = False) -> Path:
    """校验技能目录并复制到本地技能库。"""
    metadata = validate_skill_folder(source_dir)
    skill_name = validate_skill_name(metadata.name)

    SKILLS_DIR.mkdir(parents=True, exist_ok=True)
    destination_dir = SKILLS_DIR / skill_name

    # One `copytree` call, entered under the guard exactly when there is something
    # to replace. Previously the copy sat outside the `with` block, so the bytes
    # landed with no lock held (the round-5 residual, R6.3) -- a concurrent
    # `museloop plugin remove` of the claiming plugin could sweep the name mid-copy.
    with contextlib.ExitStack() as stack:
        if destination_dir.exists() or destination_dir.is_symlink():
            if not force:
                raise FileExistsError(f"技能 '{skill_name}' 已存在。要覆盖请加 --force。")

            # Serialized against install/uninstall (review 4 item 1 on #584). This
            # span reads which plugin claims the name, rewrites that record, then
            # replaces the projection on disk -- the same read-then-write shape
            # whose staleness the reviewer's interleaving exploits. A concurrent
            # `museloop plugin remove` of the claiming plugin between the release and
            # the copytree would otherwise sweep the name while the user's own
            # bytes were landing on it.
            stack.enter_context(_lifecycle_guard())

            # A user install that replaces a plugin's projected skill takes
            # ownership of the name. Without this the install record kept claiming
            # it, so a later `museloop plugin remove` deleted the user's directory and
            # any projection rebuild overwrote it with the plugin's copy.
            #
            # Ordering is load-bearing: the transfer must be *committed* before
            # anything on disk is touched. A release that failed used to be
            # indistinguishable from "no plugin held this name", so the install
            # went ahead, unlinked the projection and copied the user's folder into
            # place while the record still claimed the name — and the next
            # rebuild's sweep deleted that folder. `ProjectionClaimError` is the
            # third state; on it the install aborts with nothing changed.
            try:
                released = release_projection_claim(skill_name)
            except ProjectionClaimError as exc:
                raise RuntimeError(
                    f"拒绝安装技能 '{skill_name}'：它当前由某个智能体插件提供，而该插件的"
                    f"安装记录无法更新以放弃占名（{exc}）。没有做任何改动。先解决底层问题"
                    f"（最常见的是插件状态目录不可写或已写满），然后重试。"
                ) from exc
            if released:
                click.echo(
                    f"技能 '{skill_name}' 原本由智能体插件 '{released}' 提供；"
                    f"现在归你所有，后续命名冲突时以你为准。"
                )

            # `shutil.rmtree` refuses a symbolic link, which is exactly what a
            # symlink-mode projection is — so the two cases are removed differently.
            if destination_dir.is_symlink():
                destination_dir.unlink()
            else:
                shutil.rmtree(destination_dir)

        # A user may well point `museloop skills add` at a copied plugin projection. Its
        # `.museloop-projection.json` would still verify against the copied bytes, so
        # carrying it over would make the user's own skill look like a MUSELOOP
        # projection and therefore sweepable. Excluded so what they add is
        # unambiguously theirs.
        shutil.copytree(source_dir, destination_dir, ignore=shutil.ignore_patterns(MARKER_FILENAME))
    return destination_dir


def _refresh_installed_agents() -> None:
    """刷新已安装的、由 MUSELOOP 管理的 Q/Copilot 智能体的内置提示词。"""
    try:
        refreshed = refresh_all_museloop_managed_agents()
    except Exception as exc:
        click.echo(f"警告：刷新已安装智能体的提示词失败：{exc}", err=True)
        return

    if refreshed:
        click.echo(f"已刷新 {len(refreshed)} 个已安装的智能体")


@click.group()
def skills():
    """管理已安装的技能。"""


@skills.command("add")
@click.argument("folder_path", type=click.Path(exists=True, path_type=Path))
@click.option("--force", is_flag=True, help="覆盖已安装的同名技能。")
def add(folder_path: Path, force: bool) -> None:
    """从本地目录安装一个技能。"""
    try:
        destination_dir = _install_skill_folder(folder_path, force=force)
        click.echo(f"技能 '{destination_dir.name}' 安装完成")
        _refresh_installed_agents()
    except Exception as exc:
        raise click.ClickException(str(exc)) from exc


@skills.command("remove")
@click.argument("name")
def remove(name: str) -> None:
    """删除一个已安装的技能。

    立即执行，没有确认提示。
    """
    try:
        skill_name = validate_skill_name(name)
        skill_dir = SKILLS_DIR / skill_name

        # `exists()` follows symlinks, so a projection whose target is gone read as
        # absent and the operator was told the skill did not exist while the link
        # sat right there. `is_symlink()` is the lstat question, and it has to come
        # first for the same reason it does below.
        if not skill_dir.is_symlink() and not skill_dir.exists():
            raise FileNotFoundError(f"技能 '{skill_name}' 不存在。")

        # Refuse rather than unlink (design.md §3.2). The skill belongs to a plugin,
        # so deleting it here is the category confusion the projection-ownership
        # work exists to prevent: in symlink mode it silently drops content the
        # plugin still claims, and in copy mode the next `rebuild_projection` puts
        # it straight back, which is a removal the operator was told succeeded and
        # which then quietly undid itself.
        owner = projection_owner(skill_name, skills_dir=SKILLS_DIR)
        if owner is not None:
            raise RuntimeError(
                f"技能 '{skill_name}' 由智能体插件 '{owner}' 提供，不归你删除。没有做任何改动。"
                f"要卸载该插件请运行 `museloop plugin remove {owner}`；要用自己的副本替换它并"
                f"接管这个名字，请运行 `museloop skills add <目录> --force`。"
            )

        # `is_symlink()` before `is_dir()`, because `is_dir()` follows the link and
        # reports True for a projection -- which then reached `shutil.rmtree`, whose
        # refusal to act on a symbolic link surfaced as a bare
        # `[Errno None] None: <path>` with the explanation stripped off.
        if skill_dir.is_symlink():
            skill_dir.unlink()
        elif not skill_dir.is_dir():
            raise ValueError(f"技能路径不是目录：{skill_dir}")
        else:
            shutil.rmtree(skill_dir)

        click.echo(f"技能 '{skill_name}' 已删除")
        _refresh_installed_agents()
    except Exception as exc:
        raise click.ClickException(str(exc)) from exc


@skills.command("list")
def list_command() -> None:
    """列出已安装的技能。"""
    try:
        installed_skills = list_skills()
        if not installed_skills:
            click.echo("没有找到已安装的技能")
            return

        click.echo(f"{'名称':<32} {'描述'}")
        click.echo("-" * 100)
        for skill in installed_skills:
            click.echo(f"{skill.name:<32} {skill.description}")
    except Exception as exc:
        raise click.ClickException(str(exc)) from exc
