"""CLI Agent Orchestrator 的更新命令（issue #26）。"""

import re
import shlex
import shutil
import subprocess
from pathlib import Path
from typing import List, Optional, Sequence, Tuple

import click

try:  # Python 3.11+
    import tomllib
except ModuleNotFoundError:  # Python 3.10 — tomli is a declared dependency there
    import tomli as tomllib  # type: ignore[no-redef]

# MUSELOOP 在 uv tool 下安装用的包名。
_PACKAGE = "cli-agent-orchestrator"

# _classify_source 返回的安装来源类型。安装方式决定了 `museloop update` 如何（以及能否）
# 把 MUSELOOP 推进到更新的版本。
_GIT = "git"  # uv 按记录的 git 来源升级
_REGISTRY = "registry"  # 未固定版本的 PyPI —— `uv tool upgrade` 就能推进
_REGISTRY_CONSTRAINED = "registry_constrained"  # 带任意版本约束 —— 用 @latest 解绑
_DIRECTORY = "directory"  # 本地源码树 —— 需要使用者自己更新后重装
_PATH = "path"  # 本地 wheel/产物 —— 需要使用者重建后重装
_EDITABLE = "editable"  # 本地可编辑副本 —— 需要使用者用 --editable 重装

# 本地来源类型没有远端可推进；`museloop update` 只打印指引。
_LOCAL_KINDS = (_DIRECTORY, _PATH, _EDITABLE)

# 安装回执 ``[tool.options]`` 里表示包从哪儿解析的键。
_INDEX_OPTIONS = ("index", "index-url", "extra-index-url", "find-links", "no-index")

# 把各类回执条目转成 uv 参数的说明表。
# 用 URL 而不是仓库路径：从 PyPI 安装的包没有 ``docs/`` 目录。
_RUNBOOK = (
    "https://github.com/musey168/museloop/blob/main/docs/"
    "ephemeral-agents-agent-setup.md#3-install-the-decider-into-the-servers-python"
)

# 可以安全放在 ``git+<url>@<ref>`` 里 ``@`` 之后的 git ref。uv 会把 ``feature/x``
# 这类分支里的 ``/`` 记成 ``%2F``，并接受这种形式传回去，所以允许这一个转义，ref 按
# 记录原样打印。
_GIT_REF = re.compile(r"[A-Za-z0-9](?:[A-Za-z0-9._/-]|%2[Ff])*")


def _receipt_path() -> Optional[Path]:
    """MUSELOOP 的 uv 安装回执路径，找不到时返回 None。

    ``uv tool dir`` 打印 tools 根目录；每个工具都有一个 ``<名称>/uv-receipt.toml``
    记录它是怎么安装的。
    """
    if shutil.which("uv") is None:
        return None
    try:
        out = subprocess.run(["uv", "tool", "dir"], capture_output=True, text=True, check=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    tools_dir = out.stdout.strip()
    if not tools_dir:
        return None
    receipt = Path(tools_dir) / _PACKAGE / "uv-receipt.toml"
    return receipt if receipt.is_file() else None


def _cao_requirement(receipt: Path) -> Optional[dict]:
    """从回执里取出 MUSELOOP 的 requirement 映射，取不到时返回 None。

    对损坏或未来格式的回执保持防御：任何解析错误或意外形状（``tool`` 不是表、``requirements``
    不是列表、某条 requirement 不是映射）都返回 None，让调用方回落到已记录的兜底，而不是在
    畸形文件上抛错。
    """
    for req in _requirements(receipt) or []:
        if isinstance(req, dict) and req.get("name") == _PACKAGE:
            return req
    return None


def _tool_table(receipt: Path) -> Optional[dict]:
    """返回回执里的 ``[tool]`` 表，缺失或格式不对时返回 None。"""
    try:
        data = tomllib.loads(receipt.read_text())
    except (OSError, ValueError):
        return None
    # tomllib always returns a dict at the root, so `data` is a mapping here.
    tool = data.get("tool")
    return tool if isinstance(tool, dict) else None


def _requirements(receipt: Path) -> Optional[list]:
    """返回回执里的 requirement 列表，缺失或格式不对时返回 None。"""
    tool = _tool_table(receipt)
    requirements = tool.get("requirements") if tool else None
    return requirements if isinstance(requirements, list) else None


def _index_options(receipt: Path) -> List[str]:
    """回执在 ``[tool.options]`` 里记录的 ``_INDEX_OPTIONS`` 键。"""
    tool = _tool_table(receipt)
    options = tool.get("options") if tool else None
    if not isinstance(options, dict):
        return []
    return [key for key in _INDEX_OPTIONS if key in options]


def _str_field(req: dict, key: str) -> Optional[str]:
    """只有 req[key] 是非空字符串时才返回它（否则返回 None）。

    防止非字符串的来源字段（例如布尔型的 ``directory``）流入命令构造或 ``shlex.quote``。
    """
    value = req.get(key)
    return value if isinstance(value, str) and value else None


def _classify_source(receipt: Optional[Path]) -> Tuple[str, Optional[str]]:
    """判断 MUSELOOP 的安装方式，返回 ``(类型, 细节)``。

    - ``(_GIT, "git+<url>[@rev]")`` —— 用于状态输出的 git 来源字符串。
    - ``(_DIRECTORY, path)`` / ``(_PATH, path)`` / ``(_EDITABLE, path)`` —— 本地安装位置。
    - ``(_REGISTRY_CONSTRAINED, "<spec>")`` —— 携带任意版本约束（``==``、``<``、``~=`` 等）、
      可能被压低于最新版本的 registry 安装；需要 ``@latest`` 解绑路径。
    - ``(_REGISTRY, None)`` —— 无约束/未知的 registry 安装（默认值，也是回执缺失/无法解析/
      形状不对时的兜底）。
    """
    if receipt is None:
        return (_REGISTRY, None)
    req = _museloop_requirement(receipt)
    if req is None:
        return (_REGISTRY, None)

    git_url = _str_field(req, "git")
    if git_url:
        # A ref may be recorded separately or already carried as a ``...@rev``
        # (or ``?rev=``) suffix in the URL. Preserve an explicit separate rev,
        # otherwise let uv resolve whatever the URL encodes / the default branch.
        rev = _str_field(req, "rev") or _str_field(req, "tag") or _str_field(req, "branch")
        if rev and "@" not in git_url.rsplit("/", 1)[-1] and "?" not in git_url:
            return (_GIT, f"git+{git_url}@{rev}")
        return (_GIT, f"git+{git_url}")

    directory = _str_field(req, "directory")
    if directory:
        return (_DIRECTORY, directory)
    path = _str_field(req, "path")
    if path:
        return (_PATH, path)
    editable = _str_field(req, "editable")
    if editable:
        return (_EDITABLE, editable)

    # ANY specifier (not just ``==``) can hold the install below the latest
    # release — ``<2.4``, ``~=2.3``, combined constraints — and `uv tool upgrade`
    # honours it and reports "Nothing to upgrade". Route every constraint through
    # the ``@latest`` unpin path so `museloop update` reaches the latest release.
    specifier = _str_field(req, "specifier")
    if specifier:
        return (_REGISTRY_CONSTRAINED, specifier)
    return (_REGISTRY, None)


def _extras(req: dict) -> Optional[List[str]]:
    """``req["extras"]`` 是非空字符串列表时返回它（缺失时返回 ``[]``），否则返回 None。"""
    extras = req.get("extras", [])
    if not isinstance(extras, list) or not all(isinstance(e, str) and e for e in extras):
        return None
    return extras


def _with_requirement(req: object) -> Optional[str]:
    """重装回执里某条附加依赖所需的 ``--with`` 值，无法重建时返回 None。

    覆盖 uv 为 ``<name>[extras]<specifier>`` 需求、wheel 的 ``path`` 以及 ``directory``
    记录的形状（后两者为 ``<name> @ <location>``）。其它形状——git 或 URL 来源、可编辑安装、
    marker——都返回 None。
    """
    if not isinstance(req, dict):
        return None
    name = _str_field(req, "name")
    if name is None:
        return None
    if "path" in req or "directory" in req:
        if set(req) not in ({"name", "path"}, {"name", "directory"}):
            return None
        location = _str_field(req, "path") or _str_field(req, "directory")
        # With the name, uv refuses a wheel or directory that now holds a
        # different project. A bare path would install whatever is there.
        return f"{name} @ {location}" if location else None
    if set(req) - {"name", "extras", "specifier"}:
        return None
    extras = _extras(req)
    specifier = req.get("specifier", "")
    if extras is None or not isinstance(specifier, str):
        return None
    return name + (f"[{','.join(extras)}]" if extras else "") + specifier


def _missing_location(req: object) -> Optional[str]:
    """某条目的 ``path``、``directory`` 或 ``editable`` 位置，前提是它已不存在。"""
    if not isinstance(req, dict):
        return None
    location = (
        _str_field(req, "path") or _str_field(req, "directory") or _str_field(req, "editable")
    )
    if location is None or Path(location).exists():
        return None
    return location


def _hand_finish_args(req: object) -> Optional[List[str]]:
    """`museloop update` 无法沿用的条目，需要使用者自己执行的 uv 参数；不需要时返回 None。

    只处理两种原样粘回去会出错的回执形态：可编辑条目需要 ``--with-editable``
    （``--with <路径>`` 只会做一份静态拷贝），而带 ref 的 git 条目被记成
    ``<url>?rev=<ref>``，uv 会忽略它，必须写成 ``git+<url>@<ref>``。其它形态返回 None，
    留作占位符。
    """
    if not isinstance(req, dict):
        return None
    name = _str_field(req, "name")
    if name is None:
        return None
    if set(req) == {"name", "editable"}:
        editable = _str_field(req, "editable")
        return ["--with-editable", editable] if editable else None
    if set(req) == {"name", "git"}:
        git = _str_field(req, "git")
        if git is None:
            return None
        url, query_mark, query = git.partition("?")
        if not query_mark:
            return ["--with", f"{name} @ git+{url}"]
        ref = query[len("rev=") :] if query.startswith("rev=") else ""
        if _GIT_REF.fullmatch(ref):
            return ["--with", f"{name} @ git+{url}@{ref}"]
    return None


def _unpin_args(receipt: Optional[Path]) -> List[str]:
    """``uv tool install`` 之后用来解绑 MUSELOOP、并保住回执其余内容的参数。

    ``uv tool install <pkg>@latest --upgrade`` 会根据它的命令行写出新回执、并不读取旧回执，
    与 ``uv tool upgrade`` 不同。所以回执记录的每样东西都必须再次传入，否则就会丢失：MUSELOOP 自己
    的 extras、每条其它需求（以 ``--with`` 传入）以及 ``[tool.options]`` 下的索引设置。若
    有任何一项无法重建，就在 uv 运行前抛错，点名该回执并打印一条用户可自行收尾的命令。
    """
    museloop = f"{_PACKAGE}@latest"
    with_args: List[str] = []
    problems: List[str] = []
    for req in (_requirements(receipt) if receipt else None) or []:
        if isinstance(req, dict) and req.get("name") == _PACKAGE:
            extras = _extras(req)
            if extras is None or set(req) - {"name", "extras", "specifier"}:
                problems.append("MUSELOOP 自己的 requirement 记录了 extras 和版本之外的东西")
                museloop = f"{_PACKAGE}[<extras>]@latest"
            elif extras:
                museloop = f"{_PACKAGE}[{','.join(extras)}]@latest"
            continue
        value = _with_requirement(req)
        name = _str_field(req, "name") if isinstance(req, dict) else None
        missing = _missing_location(req)
        if value is None:
            label = repr(name) if name else "一个没有名字的 requirement"
            placeholder = ["--with", f"<{name or 'requirement'} 的来源>"]
            hand_finish = _hand_finish_args(req)
            if hand_finish and hand_finish[0] == "--with-editable" and missing is not None:
                # An editable checkout that was moved: the ready-made
                # ``--with-editable <path>`` would only fail in uv.
                problems.append(f"附加包 {label} 记录在 {missing}，但那里已经不存在了")
                with_args += placeholder
                continue
            problems.append(f"附加包 {label} 的来源无法重建")
            with_args += hand_finish or placeholder
            continue
        if missing is not None:
            # uv would fail on the path, and the hint after a uv failure points
            # at the wrong cause. Stop here and name the entry instead.
            problems.append(f"附加包 {name!r} 记录在 {missing}，但那里已经不存在了")
            with_args += ["--with", f"<{name} 的来源>"]
            continue
        with_args += ["--with", value]

    index_keys = _index_options(receipt) if receipt else []
    if index_keys and with_args:
        # Without them uv resolves the extra packages and their dependencies on the
        # default index, which can install a different package that has the same name.
        # A local wheel or directory needs no index itself, but what it requires does.
        problems.append(f"这次安装设置了 {', '.join(index_keys)}，但 uv 不会把它沿用到附加包上")
        with_args.append("把 [tool.options] 里的设置写成 uv 参数")

    args = [museloop, "--upgrade", *with_args]
    if problems:
        if any(arg.startswith("<") for arg in args) or "[<extras>]" in museloop:
            # Pasting a recorded git ``<url>?rev=<ref>`` back makes uv ignore the
            # ref, so the user is sent to the table and not told to copy the file.
            how = f"，把每个 <...> 换掉。{_RUNBOOK} 给出了该文件中每一类条目对应的写法"
        else:
            how = ""
        raise click.ClickException(
            "`museloop update` 无法在丢掉部分安装内容的情况下解绑 MUSELOOP："
            f"{'；'.join(problems)}。安装信息记录在 {receipt}。请手动重装"
            f"{how}：\n  {shlex.join(['uv', 'tool', 'install', *args])}"
        )
    return args


def _build_command(
    kind: str, detail: Optional[str], unpin_args: Optional[Sequence[str]] = None
) -> List[str]:
    """对远端来源的安装类型，推进 MUSELOOP 所需的 uv 调用。

    - git：``uv tool upgrade <pkg> --reinstall`` 让 uv 复用回执，包括 git 修订和额外需求。
      重装也会刷新 ``@main`` 之类的移动引用。
    - registry（无约束）：``uv tool upgrade`` 重新解析到最新。
    - registry（有约束）：``uv tool upgrade`` 尊重该约束，可能报告「没有可升级项」；
      ``uv tool install <pkg>@latest --upgrade`` 解绑到最新发布版本。那会替换回执，所以
      ``unpin_args``（来自 ``_unpin_args``）携带回执记录的内容。

    本地（directory/path/editable）类型没有可推进的远端，由命令在到达这里之前处理。
    """
    if kind == _GIT and detail:
        return ["uv", "tool", "upgrade", _PACKAGE, "--reinstall"]
    if kind == _REGISTRY_CONSTRAINED:
        if unpin_args is None:
            unpin_args = [f"{_PACKAGE}@latest", "--upgrade"]
        return ["uv", "tool", "install", *unpin_args]
    return ["uv", "tool", "upgrade", _PACKAGE]


def _local_fix_hint(kind: str, location: str) -> str:
    """给本地（directory/path/editable）安装的修复指引。"""
    quoted = shlex.quote(location)
    if kind == _EDITABLE:
        # Preserve the editable install rather than converting it to a regular one.
        return (
            f"先更新本地源码再重装："
            f"uv tool install --editable {quoted} --reinstall "
            f"（如果是 git 检出，先运行 git -C {quoted} pull）"
        )
    if kind == _DIRECTORY:
        # A directory source is not necessarily a git checkout, so show the
        # reinstall as the definite step and `git pull` only as the common case.
        return (
            f"先更新本地源码再重装：uv tool install {quoted} --reinstall "
            f"（如果是 git 检出，先运行 git -C {quoted} pull）"
        )
    return f"先重建产物再重装：uv tool install {quoted} --reinstall"


@click.command()
def update():
    """把 MUSELOOP 更新到最新版本。

    它会（从 uv 的安装回执）判断 MUSELOOP 是怎么装的，然后运行对应的 uv 命令：git 安装按
    记录的 ref 和依赖重装；未固定版本的 registry 安装升级到最新发布版；带版本约束的
    registry 安装解绑到最新版。本地的 directory/path/editable 安装没法远程推进，所以
    命令会打印具体的操作步骤。前提是 MUSELOOP 当初是以 uv tool 安装的。

    立即执行，没有确认提示。
    """
    if shutil.which("uv") is None:
        raise click.ClickException(
            "PATH 里没有 uv。`museloop update` 升级的是 uv tool 安装；"
            "请先安装 uv（https://docs.astral.sh/uv/），或者改用你当初安装 MUSELOOP 时用的"
            "包管理器来更新。"
        )

    receipt = _receipt_path()
    kind, detail = _classify_source(receipt)

    if kind in _LOCAL_KINDS:
        # A local install has no remote to advance from; `uv tool upgrade` would
        # be a silent no-op that then reports success. Tell the user the exact
        # steps instead of pretending to update.
        assert detail is not None  # local kinds always carry a location
        raise click.ClickException(
            f"MUSELOOP 是从本地 {kind} 安装的（{detail}）。"
            f"`museloop update` 无法推进本地安装；{_local_fix_hint(kind, detail)}"
        )

    unpin_args = _unpin_args(receipt) if kind == _REGISTRY_CONSTRAINED else None
    command = _build_command(kind, detail, unpin_args)

    if kind == _GIT:
        source_desc = f"git（{detail}）"
    elif kind == _REGISTRY_CONSTRAINED:
        source_desc = f"registry（从 {detail} 解绑）"
    else:
        source_desc = "registry"
    click.echo(f"正在从 {source_desc} 更新 {_PACKAGE}……")
    # shlex.join so the echoed line is copy-paste-safe (e.g. the `?` in a
    # git ?rev= source would otherwise be a shell glob).
    click.echo(f"$ {shlex.join(command)}")
    try:
        result = subprocess.run(command)
    except OSError as e:
        raise click.ClickException(f"运行 uv 失败：{e}")

    if result.returncode != 0:
        # uv already printed the underlying reason (e.g. "is not installed" when
        # MUSELOOP was installed some other way). Surface a non-zero exit without
        # duplicating uv's message.
        hint = "如果 MUSELOOP 不是用 `uv tool install` 安装的，请改用你当初用的包管理器来更新"
        if any(" @ " in arg for arg in unpin_args or []):
            # uv checks a carried wheel or directory against its recorded name,
            # so a path that now holds another project fails here.
            hint += "；也可能是记录里的某个包来源变了（见上面 uv 的输出）"
        raise click.ClickException(f"uv 以退出码 {result.returncode} 结束。{hint}。")

    click.echo("✓ MUSELOOP 已是最新版本。正在运行的 museloop-server 需要重启才能用上新版本。")
