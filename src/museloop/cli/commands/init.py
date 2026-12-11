"""museloop 的初始化命令。"""

import errno
import filecmp
import hashlib
import logging
import shutil
from importlib import resources
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Dict, FrozenSet, List, Optional

import click

from museloop.clients.database import init_db
from museloop.constants import SKILLS_DIR
from museloop.services.memory_reconciliation import reconcile_memory_startup

logger = logging.getLogger(__name__)


# 改名一个随包发布的技能本身不可迁移。``seed_default_skills`` 会跳过已存在的目标
# 目录，并且从不删除，所以改名之后升级安装会同时留下新目录和旧目录 —— 每个智能体的
# 技能目录里出现两个描述几乎相同的技能，互相抢激活。
#
# 这张表是让改名成为可能的一次性退役步骤。它把 ``museloop-plugin`` 指向
# ``museloop-event-plugin``（决策 M4），这样事件插件编写技能就不再和 agent-plugin 的请求
# 抢位置。新增一次改名需要在这里加一条数据，同时改技能目录、它的 ``name:`` 前置
# 元数据、``scripts/sync_skills.py`` 里的 ``SHIPPED_SKILLS``、贡献者包在
# ``scripts/build_agent_plugin.py`` 里的允许清单，以及下面
# ``SKILL_RENAME_SHIPPED_DIGESTS`` 里旧技能的条目。
SKILL_RENAMES: Dict[str, str] = {
    "museloop-plugin": "museloop-event-plugin",
    # The de-brand rename (upstream ``museloop-*`` to ``museloop-*``). The old folders
    # belong to installations seeded before the rename; no released digest is
    # recorded for them, so a folder that differs from the current skill is kept
    # with a warning rather than deleted.
    
    "museloop-agent-plugin-audit": "museloop-agent-plugin-audit",
    
    "museloop-agent-plugin-creator": "museloop-agent-plugin-creator",
    
    "museloop-agent-routing": "museloop-agent-routing",
    
    "museloop-contributing": "museloop-contributing",
    
    "museloop-event-plugin": "museloop-event-plugin",
    
    "museloop-learning": "museloop-learning",
    
    "museloop-mcp-apps": "museloop-mcp-apps",
    
    "museloop-memory": "museloop-memory",
    
    "museloop-provider": "museloop-provider",
    
    "museloop-session-liveness": "museloop-session-liveness",
    
    "museloop-session-management": "museloop-session-management",
    
    "museloop-supervisor-protocols": "museloop-supervisor-protocols",
    
    "museloop-worker-protocols": "museloop-worker-protocols",
    
    "museloop-workflow": "museloop-workflow",
}

# ``SKILL_RENAMES`` 里每个旧名字下曾随某个版本发布过的目录树的摘要
# （``_skill_tree_digest``）。``seed_default_skills`` 从不刷新已存在的目录，所以
# 一次安装保留的是当初首次播种它的那个版本的文本，而那份文本通常不是今天的。
# 摘要出现在这里的目录，说明它是某个版本发布过、没人改过的副本，可以像与当前技能
# 一致的目录一样退役。其它情况可能含有使用者的改动，就地保留。用
# ``python scripts/skill_rename_digests.py`` 生成这些条目（它遍历发布标签）；
# ``test_naming_migration.py`` 会把它们固定住。
SKILL_RENAME_SHIPPED_DIGESTS: Dict[str, FrozenSet[str]] = {
    "museloop-plugin": frozenset(
        {
            # v2.3.0、v2.4.0、v2.4.1、v2.5.0、v2.5.1、v2.5.2、v2.5.3、v2.5.4
            # （git tree 99f6dbd）
            "28f1086f18e4f27759d4b0b79a7531c78b857e0f85d665533b381163da68ab42",
            # v2.5.5 (git tree 904a55c)
            "1e795b3964a4b6663526368f6bdfe3f2a02e9df01df4c2a3623e861608c90a81",
        }
    ),
    # No release shipped the pre-rename ``cao-*`` folders under a recorded
    # digest, so an old folder that differs from the current skill is kept with
    # a warning rather than deleted.
    **{name: frozenset() for name in SKILL_RENAMES if name.startswith("cao-")},
}


def _retire_renamed_skills() -> List[str]:
    """删除因改名而作废的旧技能目录。从不抛异常。

    只有新目录存在、且旧目录是没人改过的副本时才退役：它和新目录一模一样，或者它的
    摘要属于某次发布（``SKILL_RENAME_SHIPPED_DIGESTS``）。两种比较都只忽略前置元数据
    里的 ``name:`` 那一行。其它目录可能含有使用者的改动，就地保留并给出警告：为了
    让技能目录更整洁而静默删掉这些改动，比多留一条记录更糟，而警告会明确告诉他们
    该怎么做。

    返回真正退役掉的名字，用于汇报。
    """
    retired: List[str] = []

    for old_name, new_name in SKILL_RENAMES.items():
        old_dir = SKILLS_DIR / old_name
        new_dir = SKILLS_DIR / new_name
        if not old_dir.is_dir() or not new_dir.is_dir():
            continue

        try:
            shipped = SKILL_RENAME_SHIPPED_DIGESTS.get(old_name, frozenset())
            if _trees_differ(old_dir, new_dir) and _skill_tree_digest(old_dir) not in shipped:
                logger.warning(
                    "技能 '%s' 已改名为 '%s'，但旧目录既不等于当前技能，也不等于任何已"
                    "发布过的副本，可能含有本地改动，已就地保留。在你删除 %s 之前，"
                    "两个技能都会出现在智能体的技能目录里。",
                    old_name,
                    new_name,
                    old_dir,
                )
                continue
            shutil.rmtree(old_dir)
            retired.append(old_name)
        except OSError as exc:
            logger.warning("无法退役改名后的旧技能 '%s'：%s", old_name, exc)

    return retired


def _trees_differ(left: Path, right: Path) -> bool:
    """递归比较两个技能目录，判断是否有任何文件不同。

    改名之后 ``name:`` 前置元数据必然不同（技能的目录名必须等于它前置元数据里的
    名字），所以比较 ``SKILL.md`` 时会把那一行归一化掉 —— 否则每次改名都看起来像本地
    改动，什么也退役不了。
    """
    left_files = {p.relative_to(left) for p in left.rglob("*") if p.is_file()}
    right_files = {p.relative_to(right) for p in right.rglob("*") if p.is_file()}
    if left_files != right_files:
        return True

    for rel in left_files:
        if rel == Path("SKILL.md"):
            if _normalized_skill_md(left / rel) != _normalized_skill_md(right / rel):
                return True
        elif not filecmp.cmp(left / rel, right / rel, shallow=False):
            return True
    return False


def _normalized_skill_md(path: Path) -> str:
    """去掉前置元数据 ``name:`` 行之后的 ``SKILL.md`` 文本。

    只在 YAML 前置元数据区间（首行的起始 ``---`` 与下一个 ``---`` 之间）里查找。
    正文里的 ``name:`` 行（比如 YAML 示例里的那种）属于内容，改它就算一次编辑。

    文本由 ``splitlines()`` 重新拼成，所以换行风格（CRLF 或 LF）和结尾换行也不算差异。
    """
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return f"<unreadable:{path.name}>"
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return "\n".join(lines)
    kept = [lines[0]]
    in_frontmatter = True
    for line in lines[1:]:
        if in_frontmatter and line.strip() == "---":
            in_frontmatter = False
        elif in_frontmatter and line.startswith("name:"):
            continue
        kept.append(line)
    return "\n".join(kept)


def _skill_tree_digest(folder: Path) -> Optional[str]:
    """对技能目录里的文件算 SHA-256，其中 ``SKILL.md`` 先做归一化。

    每个文件按路径排序，贡献出它的 POSIX 相对路径和字节内容；``SKILL.md`` 贡献的是
    ``_normalized_skill_md`` 的结果，所以摘要不依赖目录名。有文件读不出时返回
    ``None``，它与任何已记录的摘要都不相等。``scripts/skill_rename_digests.py`` 用
    同一个函数算出那些已记录的摘要。
    """
    digest = hashlib.sha256()
    try:
        files = sorted(
            (p.relative_to(folder).as_posix(), p) for p in folder.rglob("*") if p.is_file()
        )
        for rel, path in files:
            if rel == "SKILL.md":
                data = _normalized_skill_md(path).encode("utf-8")
            else:
                data = path.read_bytes()
            digest.update(rel.encode("utf-8") + b"\0")
            digest.update(str(len(data)).encode("ascii") + b"\0")
            digest.update(data)
    except OSError:
        return None
    return digest.hexdigest()


def seed_default_skills() -> int:
    """把随包发布的内置技能播种到本地技能库。"""
    SKILLS_DIR.mkdir(parents=True, exist_ok=True)
    bundled_skills = resources.files("museloop.skills")
    seeded_count = 0

    for skill_dir in bundled_skills.iterdir():
        if not skill_dir.is_dir() or not (skill_dir / "SKILL.md").is_file():
            continue

        destination_dir = SKILLS_DIR / skill_dir.name
        if destination_dir.exists():
            continue

        with resources.as_file(skill_dir) as source_dir:
            with TemporaryDirectory(
                prefix=f".{skill_dir.name}.",
                dir=SKILLS_DIR,
            ) as staging_root:
                staged_dir = Path(staging_root) / skill_dir.name
                shutil.copytree(Path(source_dir), staged_dir)
                try:
                    staged_dir.rename(destination_dir)
                except OSError as exc:
                    if exc.errno in (errno.EEXIST, errno.ENOTEMPTY) and destination_dir.exists():
                        continue
                    raise
        seeded_count += 1

    # 放在播种之后而不是之前：只有替代品真的到位了，改名才退役。
    _retire_renamed_skills()

    return seeded_count


@click.command()
def init():
    """初始化 museloop 的数据库。"""
    try:
        init_db()
        repair_report = reconcile_memory_startup()
        seeded_count = seed_default_skills()
        if repair_report is not None:
            click.echo(repair_report.summary_text())
        click.echo(
            f"museloop 初始化完成，"
            f"已播种 {seeded_count} 个内置技能。"
        )
    except Exception as e:
        raise click.ClickException(str(e))
