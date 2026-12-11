"""CLI Agent Orchestrator CLI 的记忆命令。"""

import asyncio
import dataclasses
import json
import logging
import os
import re
import shutil
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

import click

from museloop.constants import MEMORY_ARCHIVE_DEFAULT_FORMAT, MEMORY_BASE_DIR
from museloop.models.memory import MemoryScope, MemoryType
from museloop.services.memory_service import MemoryDisabledError, MemoryService
from museloop.services.settings_service import is_non_accessing_inspection_enabled

logger = logging.getLogger(__name__)


def _get_memory_service() -> MemoryService:
    return MemoryService()


def _cwd_context() -> dict:
    """从当前工作目录构建终端上下文，用于解析作用域。"""
    return {"cwd": os.path.realpath(os.getcwd())}


def _run_async(coro):
    """同步运行异步协程。"""
    return asyncio.run(coro)


_VALID_KEY_RE = re.compile(r"^[a-z0-9\-]+$")
_MAX_KEY_LENGTH = 60  # mirrors MemoryService._sanitize_key


def _validate_key(key: str) -> str:
    """校验记忆键。只允许 [a-z0-9-]，最长 60 字符（与服务层一致）。"""
    if not _VALID_KEY_RE.match(key):
        raise click.BadParameter(
            f"键 '{key}' 无效。键只能包含小写字母、数字和连字符。",
            param_hint="'KEY'",
        )
    if len(key) > _MAX_KEY_LENGTH:
        raise click.BadParameter(
            f"键 '{key}' 超出 {_MAX_KEY_LENGTH} 字符上限。",
            param_hint="'KEY'",
        )
    return key


@click.group()
def memory():
    """管理 MUSELOOP 记忆。"""


@dataclasses.dataclass(frozen=True)
class _FixtureFinding:
    path: Path
    shapes: tuple[str, ...]
    audit_events: int = 0
    audit_bytes: int = 0
    report_only: bool = False


_TOPIC_FIXTURE_KEYS = frozenset({"topic-x", "topic-y"})
_TOPIC_FIXTURE_LINES = frozenset({"alpha", "beta"})
_RETROSPECTOR_FIXTURE_KEY = "lesson"
_RETROSPECTOR_FIXTURE_TEXT = "Use X. Applies when: transforming Y."
_EDGE_FIXTURE_KEY_RE = re.compile(r"\b(?:source_key|target_key)=b-[0-9a-f]{8}\b")
_PROJECT_EDGE_RE = re.compile(r"\bscope_id=project(?:\s|$)")
_TRANSFORMER_PROMOTION_RE = re.compile(r"\bprofile=transformer(?:\s|$)")


def _fixture_audit_shape(line: str) -> str | None:
    if "[relationship_mutation]" in line and (
        _EDGE_FIXTURE_KEY_RE.search(line) or _PROJECT_EDGE_RE.search(line)
    ):
        return "fixture_relationship_audit"
    if "[instruction_promotion]" in line and _TRANSFORMER_PROMOTION_RE.search(line):
        return "transformer_promotion_audit"
    return None


def _scan_fixture_file(base_dir: Path, path: Path) -> _FixtureFinding | None:
    """在不跟随符号链接的前提下归类单个普通 Markdown 文件。"""
    if path.is_symlink() or not path.is_file():
        return None
    try:
        path.resolve().relative_to(base_dir.resolve())
        relative = path.relative_to(base_dir)
    except (OSError, ValueError):
        return None
    if ".quarantine" in relative.parts:
        return None

    shapes: set[str] = set()
    audit_events = 0
    audit_bytes = 0
    if relative.parts[:2] == ("logs", "memory"):
        try:
            with path.open("r", encoding="utf-8", errors="replace") as handle:
                for line in handle:
                    shape = _fixture_audit_shape(line)
                    if shape is None:
                        continue
                    shapes.add(shape)
                    audit_events += 1
                    audit_bytes += len(line.encode("utf-8"))
        except OSError:
            return None
    else:
        try:
            content = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return None
        content_lines = {line.strip() for line in content.splitlines()}
        if path.stem in _TOPIC_FIXTURE_KEYS and _TOPIC_FIXTURE_LINES <= content_lines:
            shapes.add("fixture_topic_key")
        if path.stem == _RETROSPECTOR_FIXTURE_KEY and _RETROSPECTOR_FIXTURE_TEXT in content_lines:
            shapes.add("retrospector_fixture_text")

    if not shapes:
        return None
    return _FixtureFinding(
        path=path,
        shapes=tuple(sorted(shapes)),
        audit_events=audit_events,
        audit_bytes=audit_bytes,
        report_only=relative.parts[:2] == ("logs", "memory"),
    )


def _fixture_findings(base_dir: Path) -> list[_FixtureFinding]:
    if not base_dir.is_dir():
        return []
    return [
        finding
        for path in sorted(base_dir.rglob("*.md"))
        if (finding := _scan_fixture_file(base_dir, path)) is not None
    ]


def _fixture_memory_identity(base_dir: Path, path: Path) -> tuple[str, str | None, str] | None:
    """返回规范 topic 路径所编码的原生记忆标识。"""
    try:
        relative = path.relative_to(base_dir)
    except ValueError:
        return None
    parts = relative.parts
    if len(parts) < 4 or parts[1] != "wiki":
        return None
    scope = parts[2]
    if scope not in {item.value for item in MemoryScope}:
        return None
    scope_id: Optional[str]
    if scope in {  # subset-ok: only session and agent paths include scope IDs
        MemoryScope.SESSION.value,
        MemoryScope.AGENT.value,
    }:
        if len(parts) != 5:
            return None
        scope_id, filename = parts[3], parts[4]
    else:
        if len(parts) != 4:
            return None
        scope_id = parts[0] if scope == MemoryScope.PROJECT.value else None
        filename = parts[3]
    key = Path(filename).stem
    service = MemoryService(base_dir=base_dir)
    if service.get_wiki_path(scope, scope_id, key).resolve() != path.resolve():
        return None
    return scope, scope_id, key


def _prepare_fixture_backup(base_dir: Path, backup: Path, findings: list[_FixtureFinding]) -> None:
    try:
        backup.resolve().relative_to(base_dir.resolve())
    except ValueError:
        pass
    else:
        raise click.ClickException("--backup 必须位于记忆目录之外")
    if backup.exists() and (not backup.is_dir() or any(backup.iterdir())):
        raise click.ClickException("--backup 必须指向新建或为空的目录")

    # Finish every copy before moving the first source. A backup failure leaves
    # the memory home unchanged.
    for finding in findings:
        relative = finding.path.relative_to(base_dir)
        destination = backup / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(finding.path, destination, follow_symlinks=False)


@memory.command(name="doctor")
@click.option(
    "--fixtures",
    is_flag=True,
    help="查找已知的合成记忆测试残留。",
)
@click.option(
    "--apply",
    "do_apply",
    is_flag=True,
    help="备份并把匹配的 topic 文件移入 memory/.quarantine/。",
)
@click.option(
    "--backup",
    type=click.Path(path_type=Path),
    default=None,
    help="--apply 所需的备份目录。",
)
def doctor_cmd(fixtures: bool, do_apply: bool, backup: Path | None) -> None:
    """检查记忆卫生状况。测试残留清理默认试运行。"""
    if not fixtures:
        raise click.UsageError("请选择一项 doctor 检查；当前可用：--fixtures。")
    if do_apply and backup is None:
        raise click.UsageError("--apply 需要 --backup PATH。")
    if backup is not None and not do_apply:
        raise click.UsageError("--backup 需要 --apply。")

    base_dir = Path(MEMORY_BASE_DIR)
    findings = _fixture_findings(base_dir)
    audit_events = sum(finding.audit_events for finding in findings)
    audit_bytes = sum(finding.audit_bytes for finding in findings)
    mode = "执行" if do_apply else "试运行"
    click.echo(
        f"{mode} fixture_files={len(findings)} "
        f"audit_events={audit_events} audit_bytes={audit_bytes}"
    )
    for finding in findings:
        disposition = "仅报告" if finding.report_only else "隔离"
        click.echo(
            f"{disposition} {','.join(finding.shapes)} "
            f"{finding.path.relative_to(base_dir).as_posix()}"
        )
    if not do_apply or not findings:
        return

    movable_findings = [finding for finding in findings if not finding.report_only]
    if not movable_findings:
        click.echo("moved=0")
        return

    assert backup is not None
    _prepare_fixture_backup(base_dir, backup, movable_findings)
    service = MemoryService(base_dir=base_dir)
    quarantine = (
        base_dir
        / ".quarantine"
        / f"fixtures-{datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')}"
    )
    moved = 0
    for finding in movable_findings:
        relative = finding.path.relative_to(base_dir)
        identity = _fixture_memory_identity(base_dir, finding.path)
        destination = quarantine / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(finding.path), str(destination))
        if identity is not None:
            scope, scope_id, key = identity
            index_path = service.get_index_path(scope, scope_id)
            if index_path.exists():
                timestamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
                service._update_index(scope, scope_id, key, "", "", "", timestamp, "remove")
            service._delete_metadata(key, scope, scope_id)
        moved += 1
        click.echo(f"已移动 {relative.as_posix()} -> {destination.relative_to(base_dir).as_posix()}")
    click.echo(f"moved={moved} backup={backup}")


@memory.command(name="repair")
@click.option(
    "--apply",
    "do_apply",
    is_flag=True,
    default=False,
    help="应用元数据与索引修复。默认是纯读试运行。",
)
@click.option(
    "--receipt",
    "receipt_id",
    default=None,
    help="为指定的单个迁移回执规划或执行回滚。",
)
@click.option(
    "--add-headings",
    is_flag=True,
    default=False,
    help="配合 --apply，备份并给回退日期类型的 topic 补上规范标题。",
)
def repair_cmd(do_apply, receipt_id, add_headings):
    """把 topic 归并进 SQLite 与 index.md。

    归并仍存活的规范 topic。除非给 --apply，否则试运行。
    """
    from museloop.services.memory_reconciliation import (
        MemoryReconciliationError,
        MemoryReconciliationService,
        MigrationReceiptNotFoundError,
    )

    service = MemoryReconciliationService()

    def render_report(report):
        click.echo(report.summary_text())
        for record in report.records:
            identity = record.identity
            label = (
                f"{identity.scope}:{identity.scope_id or '-'}:{identity.key}"
                if identity is not None
                else record.file_path
            )
            actions = ",".join(action.value for action in record.actions)
            detail = f": {record.finding.message}" if record.finding is not None else ""
            click.echo(f"{record.status} {label} [{actions}]{detail}")

    try:
        if add_headings:
            report = service.reconcile(
                apply=do_apply,
                receipt_id=receipt_id,
                add_headings=True,
            )
        else:
            report = service.reconcile(apply=do_apply, receipt_id=receipt_id)
    except MemoryReconciliationError as exc:
        report = exc.report
        render_report(report)
        raise click.ClickException(str(exc))
    except MigrationReceiptNotFoundError as exc:
        raise click.ClickException(
            "未找到迁移回执；先运行 `museloop memory vault status`，"
            "再用有效的回执 ID 重试"
        ) from exc
    except Exception as exc:
        raise click.ClickException(
            f"记忆修复失败：{type(exc).__name__}；请运行 `museloop memory repair --apply`"
        ) from exc

    render_report(report)
    if report.has_unresolved:
        raise click.exceptions.Exit(1)


def _vault_config():
    """加载已配置的 release-one 知识库，失败时抛出 CLI 可见的错误。"""
    from cli_agent_orchestrator.services.settings_service import get_vault_config

    try:
        config = get_vault_config()
    except Exception as exc:
        raise click.ClickException(f"知识库配置不可用：{exc}") from exc
    if not config.enabled:
        raise click.ClickException("记忆知识库已被配置禁用")
    if not config.vaults:
        raise click.ClickException("记忆知识库未配置任何知识库")
    return config


def _configured_vault():
    """校验配置后返回唯一的 release-one 知识库。"""
    config = _vault_config()
    return config, config.vaults[0]


def _vault_scope_binding(scope: str, scope_id: str | None):
    """解析迁移所需的已配置可写知识库映射。"""
    from cli_agent_orchestrator.services.vault.binding import VaultBinding, resolve

    config, vault = _configured_vault()
    binding = resolve(scope, scope_id, vault_config=config)
    if not isinstance(binding, VaultBinding):
        raise click.ClickException(
            f"作用域 '{scope}' 未映射到已配置的知识库；迁移需要知识库绑定"
        )
    if binding.vault_id != vault.id:
        raise click.ClickException(f"作用域 '{scope}' 解析到了非预期的知识库绑定")
    if not binding.writable:
        raise click.ClickException(f"作用域 '{scope}' 的知识库映射不可写")
    return vault, binding


def _render_vault_payload(value, out_format: str) -> None:
    """以一致的方式渲染不含内容的知识库操作结果。"""
    payload = dataclasses.asdict(value)
    if out_format == "json":
        click.echo(json.dumps(payload, indent=2, default=str, sort_keys=True))
        return
    for key, item in payload.items():
        if isinstance(item, list):
            item = ", ".join(f"{name}={count}" for name, count in item) if item else "-"
        click.echo(f"{key}: {item}")


@memory.group(name="vault")
def vault():
    """检查并维护已配置的 Obsidian 知识库。"""


@vault.command(name="status")
@click.option(
    "--format",
    "out_format",
    type=click.Choice(["table", "json"], case_sensitive=False),
    default="table",
    show_default=True,
)
def vault_status(out_format):
    """显示持久化的知识库投影状态与配置告警。"""
    from cli_agent_orchestrator.services.vault.status import get_vault_status

    config = _vault_config()
    for item in get_vault_status(config):
        payload = dataclasses.asdict(item)
        # A CLI invocation is a fresh process. Do not present this observation
        # as durable status retained from earlier processes.
        payload["process_local_unmapped_project_writes"] = (
            "进程内；全新的 CLI 进程里不可用"
        )
        payload["process_local_unmapped_project_identities"] = (
            "进程内；全新的 CLI 进程里不可用"
        )
        payload["process_local_non_writable_write_refusals"] = (
            "进程内；全新的 CLI 进程里不可用"
        )
        payload["process_local_secret_gate_write_refusals"] = (
            "进程内；全新的 CLI 进程里不可用"
        )
        payload["process_local_boundary_write_refusals"] = (
            "进程内；全新的 CLI 进程里不可用"
        )
        if out_format == "json":
            click.echo(json.dumps(payload, indent=2, sort_keys=True))
            continue
        click.echo(f"vault_id: {payload['vault_id']}")
        for name in (
            "status_counts",
            "finding_counts",
            "recall_counters",
            "migration_receipts",
            "secret_acceptances",
        ):
            counts = payload[name]
            click.echo(f"{name}: " + (", ".join(f"{key}={value}" for key, value in counts) or "-"))
        for label, residual_rows in payload["inert_mappings"]:
            click.echo(f"映射：{label}；residual_rows={residual_rows}")
        for warning in payload["warnings"]:
            click.echo(f"告警：{warning}")
        click.echo(
            "process_local_unmapped_project_writes: "
            "全新的 CLI 进程里不可用（非常驻状态）"
        )
        click.echo(
            "process_local_unmapped_project_identities: "
            "全新的 CLI 进程里不可用（非常驻状态）"
        )
        click.echo(
            "process_local_non_writable_write_refusals: "
            "全新的 CLI 进程里不可用（非常驻状态）"
        )
        click.echo(
            "process_local_secret_gate_write_refusals: "
            "全新的 CLI 进程里不可用（非常驻状态）"
        )
        click.echo(
            "process_local_boundary_write_refusals: "
            "全新的 CLI 进程里不可用（非常驻状态）"
        )


@vault.command(name="scan")
@click.option(
    "--fingerprints",
    is_flag=True,
    default=False,
    help=(
        "打印每条被扫描笔记中每个凭据形态片段的模式名和 SHA-256，"
        "即 museloop.secret_ok 接受所需的值。只在终端显示；不写入任何内容。"
    ),
)
@click.option(
    "--dry-run",
    is_flag=True,
    default=False,
    help="为显式评审流程保留；扫描始终只读。",
)
def vault_scan(fingerprints, dry_run):
    """扫描知识库笔记（只读）。

    扫描已配置知识库的笔记，不改动文件，也不改动派生行。
    加 --fingerprints 时，每个凭据形态片段按其模式名和 SHA-256 列出，这两个值
    正是该笔记 frontmatter 中逐条 museloop.secret_ok 接受所需的。标了 inside=<pattern>
    的片段位于另一个匹配之内，如 NAME_TOKEN=value 里取值的处境；只有两个指纹
    都被接受，它才会原样输出。指纹只在这里显示，绝不存储。
    """
    from museloop.services.secret_gate import redact_secrets_with_acceptances
    from museloop.services.vault.parser import secret_scan_text
    from museloop.services.vault.scan import scan_vault

    _config, configured_vault = _configured_vault()
    report = scan_vault(configured_vault)
    if fingerprints:
        for note in report.notes:
            if note.parsed is None:
                continue
            _text, matches = redact_secrets_with_acceptances(
                secret_scan_text(note.parsed.region), ()
            )
            for match in matches:
                # A span inside another match (the value inside NAME_TOKEN=value)
                # passes raw only when both fingerprints are accepted.
                inside = f" inside={match.enclosed_by}" if match.enclosed_by else ""
                click.echo(
                    f"指纹：{note.vault_relpath} pattern={match.pattern} "
                    f"sha256={match.sha256}{inside}"
                )
    click.echo(
        f"已扫描 {len(report.notes)} 条笔记；{report.total_bytes_scanned} 字节 "
        f"（上限 {report.max_total_bytes}）。"
    )
    for note in report.notes:
        click.echo(f"{note.status}: {note.vault_relpath}")


@vault.command(name="reconcile")
@click.option(
    "--apply",
    "do_apply",
    is_flag=True,
    default=False,
    help="应用派生状态投影。默认试运行。",
)
@click.option(
    "--format",
    "out_format",
    type=click.Choice(["table", "json"], case_sensitive=False),
    default="table",
    show_default=True,
)
def vault_reconcile(do_apply, out_format):
    """把扫描到的知识库笔记归并进派生状态。"""
    from cli_agent_orchestrator.services.vault.reconcile import reconcile

    _config, configured_vault = _configured_vault()
    _render_vault_payload(reconcile(configured_vault, apply=do_apply), out_format)


@vault.command(name="rebuild")
@click.option(
    "--apply",
    "do_apply",
    is_flag=True,
    default=False,
    help="必填：删除并重新派生知识库状态，同时重置知识库访问计数。",
)
def vault_rebuild(do_apply):
    """删除并重新派生知识库状态。

    需要 --apply；知识库访问计数按设计会被重置。
    """
    from museloop.services.vault.reconcile import rebuild

    if not do_apply:
        raise click.ClickException(
            "--apply 是必需的，因为知识库重建会删除并重新派生派生状态"
        )
    _config, configured_vault = _configured_vault()
    _render_vault_payload(rebuild(configured_vault), "table")


@vault.command(name="migrate")
@click.option(
    "--scope",
    type=click.Choice(["global", "project", "agent"], case_sensitive=False),
    required=True,
    help="要迁移的原生记忆作用域。",
)
@click.option("--scope-id", default=None, help="project 或 agent 的显式作用域标识。")
@click.option(
    "--apply",
    "do_apply",
    is_flag=True,
    default=False,
    help="写入受管笔记。默认输出试运行报告。",
)
@click.option(
    "--delete-source",
    is_flag=True,
    default=False,
    help="迁移成功后删除原生来源；需要两个确认开关同时给出。",
)
@click.option(
    "--confirm-delete-source",
    is_flag=True,
    default=False,
    help="配合 --delete-source 的第二次确认。",
)
def vault_migrate(scope, scope_id, do_apply, delete_source, confirm_delete_source):
    """把原生记忆迁移进知识库。

    写入受管的知识库目录。除非给 --apply，否则试运行。
    """
    from museloop.services.vault.migrate import migrate_scope

    if delete_source and not do_apply:
        raise click.ClickException("--delete-source 需要 --apply")
    if delete_source and not confirm_delete_source:
        raise click.ClickException("--delete-source 需要 --confirm-delete-source")

    service = _get_memory_service()
    if scope != MemoryScope.GLOBAL.value and scope_id is None:
        scope_id = service.resolve_scope_id(scope, _cwd_context())
        if scope_id is None:
            raise click.ClickException(f"无法为作用域 '{scope}' 解析 scope_id")
    if scope == MemoryScope.GLOBAL.value and scope_id is not None:
        raise click.ClickException("--scope global 下不允许使用 --scope-id")

    configured_vault, binding = _vault_scope_binding(scope, scope_id)
    report = migrate_scope(
        service,
        configured_vault,
        binding,
        scope=scope,
        scope_id=scope_id,
        apply=do_apply,
        delete_source=delete_source,
        confirm_delete_source=confirm_delete_source,
    )
    _render_vault_payload(report, "table")


@memory.command(name="list")
@click.option(
    "--scope",
    type=click.Choice([s.value for s in MemoryScope], case_sensitive=False),
    default=None,
    help="按作用域过滤（global、project、session、agent、federated）。",
)
@click.option(
    "--type",
    "memory_type",
    type=click.Choice([t.value for t in MemoryType], case_sensitive=False),
    default=None,
    help="按记忆类型过滤（user、feedback、project、reference）。",
)
@click.option(
    "--all",
    "scan_all",
    is_flag=True,
    default=False,
    help="显示所有项目的记忆，而不只是当前工作目录的记忆。",
)
@click.option("--query", default=None, help="--explain 相关性诊断所用的查询。")
@click.option(
    "--explain",
    is_flag=True,
    default=False,
    help="比较默认召回与相关性召回，且不记录访问；需要 --query。",
)
@click.option(
    "--limit",
    type=click.IntRange(1, 100),
    default=10,
    show_default=True,
    help="--explain 的结果数量上限。",
)
@click.option(
    "--format",
    "output_format",
    type=click.Choice(["table", "json"]),
    default="table",
    show_default=True,
    help="--explain 的输出格式。",
)
def list_memories(scope, memory_type, scan_all, query, explain, limit, output_format):
    """列出已存储的记忆。

    默认显示全局记忆和当前工作目录的记忆。
    用 --all 显示所有项目的记忆。
    """
    if explain and (not query or not query.strip()):
        raise click.UsageError("--explain 需要 --query。")
    if query is not None and not explain:
        raise click.UsageError("--query 需要 --explain。")
    if not explain:
        context = click.get_current_context()
        for parameter, flag in (("limit", "--limit"), ("output_format", "--format")):
            if context.get_parameter_source(parameter) is click.core.ParameterSource.COMMANDLINE:
                raise click.UsageError(f"{flag} 需要 --explain。")
    if explain:
        from museloop.services.settings_service import is_memory_enabled

        if not is_memory_enabled():
            raise click.ClickException("记忆已被禁用（memory.enabled=false）。")
        try:
            diagnostic = _run_async(
                _get_memory_service().recall_explain(
                    query=query,
                    scope=scope,
                    memory_type=memory_type,
                    limit=limit,
                    terminal_context=_cwd_context(),
                    scan_all=scan_all,
                )
            )
        except Exception as e:
            logger.debug("Memory explain failed: %s", e, exc_info=True)
            debug = os.environ.get("MUSELOOP_LOG_LEVEL", "").strip().upper() == "DEBUG"
            if debug:
                click.echo(f"诊断详情（{type(e).__name__}）：{e}", err=True)
            hint = "见上方详情" if debug else "设置 MUSELOOP_LOG_LEVEL=DEBUG 重跑以查看详情"
            raise click.ClickException(f"诊断失败（{type(e).__name__}）；{hint}") from e
        if diagnostic is None:
            raise click.ClickException("诊断已被禁用（memory.explain_enabled=false）。")
        if output_format == "json":
            click.echo(json.dumps(diagnostic))
        else:
            _print_explain_table(diagnostic)
        return

    svc = _get_memory_service()
    try:
        terminal_context = {"cwd": os.path.realpath(os.getcwd())}
        memories = _run_async(
            svc.recall(
                scope=scope,
                memory_type=memory_type,
                limit=100,
                terminal_context=terminal_context,
                scan_all=scan_all,
                record_access=not is_non_accessing_inspection_enabled(),
            )
        )
    except Exception as e:
        raise click.ClickException(str(e))

    if not memories:
        click.echo("未找到记忆。")
        return

    # Table header
    header = f"{'键':<30} {'作用域':<10} {'类型':<12} {'标签':<20} {'更新时间'}"
    click.echo(header)
    click.echo("-" * len(header))

    for mem in memories:
        updated = mem.updated_at.strftime("%Y-%m-%d %H:%M")
        tags = mem.tags if mem.tags else ""
        marker = f"  [{mem.lifecycle_status}]" if mem.lifecycle_status is not None else ""
        click.echo(
            f"{mem.key:<30} {mem.scope:<10} {mem.memory_type:<12} {tags:<20} {updated}{marker}"
        )


def _print_explain_table(diagnostic: dict) -> None:
    """只渲染尽量少暴露内容的诊断字段。"""
    click.echo(f"查询：{diagnostic['query']}")
    click.echo(
        f"池：{diagnostic['pool_size']}  每来源候选数：{diagnostic['candidate_limit']}"
    )
    header = f"{'键':<30} {'作用域':<10} {'来源':<8} {'层级':<10} {'词法':>6} {'时效×':>6} {'相关':>6} {'相关#':>5} {'默认#':>5} {'恢复':>5} {'取代':>5} {'注入':>9}"
    click.echo(header)
    click.echo("-" * len(header))
    for row in diagnostic["candidates"]:
        rel_rank = row["relevance_rank"] if row["relevance_rank"] is not None else "-"
        def_rank = row["recency_rank"] if row["recency_rank"] is not None else "-"
        click.echo(
            f"{row['key']:<30} {row['scope']:<10} {row['source_kind']:<8} {row['tier']:<10} "
            f"{row['lexical']:>6.4f} {row['recency_factor']:>6.4f} {row['relevance']:>6.4f} "
            f"{rel_rank!s:>5} {def_rank!s:>5} {str(row['recovered']):>5} {str(row['superseded']):>5} {row['injection']:>9}"
        )
    click.echo(
        f"词法退化：{str(bool(diagnostic.get('lexical_degenerate', False))).lower()}"
    )


@memory.command()
@click.argument("key")
@click.option(
    "--scope",
    type=click.Choice([s.value for s in MemoryScope], case_sensitive=False),
    default=None,
    help="在哪个作用域搜索。省略则搜索所有作用域。",
)
def show(key, scope):
    """显示一条记忆的完整内容。"""
    _validate_key(key)
    svc = _get_memory_service()
    try:
        match = _run_async(
            svc.read_exact_key(
                key,
                scope=scope,
                terminal_context=_cwd_context(),
                scan_all=True,
                record_access=not is_non_accessing_inspection_enabled(),
            )
        )
    except Exception as e:
        raise click.ClickException(str(e))

    if not match:
        raise click.ClickException(f"未找到记忆 '{key}'。")

    click.echo(f"键:     {match.key}")
    click.echo(f"作用域: {match.scope}")
    click.echo(f"类型:   {match.memory_type}")
    click.echo(f"标签:   {match.tags or '（无）'}")
    click.echo(f"创建:   {match.created_at.strftime('%Y-%m-%d %H:%M:%S')}")
    click.echo(f"更新:   {match.updated_at.strftime('%Y-%m-%d %H:%M:%S')}")
    if match.lifecycle_status is not None:
        click.echo(f"状态:   {match.lifecycle_status}")
    click.echo(f"文件:   {match.file_path}")
    click.echo()
    click.echo(match.content)


@memory.command()
@click.argument("key")
@click.option(
    "--scope",
    type=click.Choice([s.value for s in MemoryScope], case_sensitive=False),
    default="project",
    help="要删除的记忆所在作用域（默认：project）。",
)
@click.option("--yes", "-y", is_flag=True, help="跳过确认提示。")
def delete(key, scope, yes):
    """按键删除一条记忆。"""
    _validate_key(key)
    if not yes:
        click.confirm(f"删除记忆 '{key}'？", abort=True)

    svc = _get_memory_service()
    try:
        deleted = _run_async(svc.forget(key=key, scope=scope, terminal_context=_cwd_context()))
    except Exception as e:
        raise click.ClickException(str(e))

    if deleted.action == "deleted":
        click.echo(f"已删除记忆 '{key}'（作用域：{scope}）。")
    elif deleted.action == "deindexed":
        click.echo(f"已取消索引 '{key}'；文件仍保留在知识库 {deleted.path}。")
    elif deleted.action == "deleted_and_deindexed":
        click.echo(
            f"已删除原生记忆 '{key}'，并取消索引保留的知识库文件 {deleted.path}。"
        )
    else:
        raise click.ClickException(f"作用域 '{scope}' 中未找到记忆 '{key}'。")


@memory.command()
@click.option(
    "--scope",
    type=click.Choice([s.value for s in MemoryScope], case_sensitive=False),
    required=True,
    help="要清空的作用域（必填）。可选：global、project、session、agent、federated。",
)
@click.option("--yes", "-y", is_flag=True, help="跳过确认提示。")
def clear(scope, yes):
    """清空指定作用域下的所有记忆。需要 --scope。"""
    if not yes:
        click.confirm(f"清空 {scope} 作用域下的所有记忆？", abort=True)

    svc = _get_memory_service()
    ctx = _cwd_context()
    try:
        memories = _run_async(svc.recall(scope=scope, limit=1000, terminal_context=ctx))
    except Exception as e:
        raise click.ClickException(str(e))

    if not memories:
        click.echo(f"{scope} 作用域下没有可清空的记忆。")
        return

    deleted_count = 0
    for mem in memories:
        try:
            # Pass scope_id from the recalled memory so session/agent
            # deletes target the nested on-disk path (the CLI cwd
            # context lacks session_name/agent_profile).
            result = _run_async(
                svc.forget(
                    key=mem.key,
                    scope=scope,
                    terminal_context=ctx,
                    scope_id=mem.scope_id,
                )
            )
            if result.action in {"deleted", "deindexed", "deleted_and_deindexed"}:
                deleted_count += 1
        except Exception:
            click.echo(f"警告：删除 '{mem.key}' 失败。", err=True)

    click.echo(f"已清空 {deleted_count} 条 {scope} 作用域记忆。")


@memory.command(name="lint")
@click.option(
    "--scope",
    type=click.Choice([s.value for s in MemoryScope], case_sensitive=False),
    default=None,
    help="只对指定作用域做检查（默认：全部四个）。",
)
@click.option(
    "--format",
    "out_format",
    type=click.Choice(["table", "json"], case_sensitive=False),
    default="table",
    show_default=True,
    help="输出格式。JSON 会为每行带上 ISO-8601 格式的 detected_at。",
)
def lint_cmd(scope, out_format):
    """运行 wiki 检查器并打印发现的问题。

    \b
    退出码：
      0  未发现 error 级问题
      1  发现一个或多个 error 级问题
      2  CLI / 项目解析失败（由 Click 处理）
    """
    import json as _json

    from museloop.services import settings_service
    from museloop.services.wiki_lint import (
        compute_exit_code,
        run_lint,
    )

    is_json = out_format.lower() == "json"
    if not settings_service.is_memory_lint_enabled():
        message = (
            "记忆检查已被配置禁用"
            "（memory.lint_enabled=false 或 MUSELOOP_MEMORY_LINT_ENABLED=false）。"
        )
        click.echo(message, err=is_json)
        if is_json:
            click.echo("[]")
        raise click.exceptions.Exit(0)

    svc = _get_memory_service()
    ctx = _cwd_context()
    try:
        # Resolve project_hash via the same chain `museloop memory list` uses.
        project_hash = svc.resolve_scope_id("project", ctx) or "unknown"
    except Exception as e:
        raise click.ClickException(f"解析项目标识失败：{e}")

    try:
        issues = _run_async(run_lint(project_hash, scope=scope))
    except Exception as e:
        raise click.ClickException(f"检查运行失败：{e}")

    # Emit a top-line completion summary for visibility even when the result
    # list is empty. Routed to stderr under --format json so stdout stays a
    # clean, parseable JSON stream.
    completion = next(
        (
            i.description
            for i in issues
            if i.issue_type == "lint_error" and i.description.startswith("lint_run_completed:")
        ),
        "lint_run_completed: 0/5",
    )
    click.echo(completion, err=is_json)

    # The completion summary is echoed above; drop it from the rendered
    # payload/table and the exit-code computation so it isn't duplicated and
    # the "No lint issues found." branch can still fire on a clean run.
    issues = [
        i
        for i in issues
        if not (i.issue_type == "lint_error" and i.description.startswith("lint_run_completed:"))
    ]

    if is_json:
        payload = [
            {
                "issue_type": i.issue_type,
                "key": i.key,
                "related_key": i.related_key,
                "description": i.description,
                "severity": i.severity,
                "detected_at": i.detected_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
            }
            for i in issues
        ]
        click.echo(_json.dumps(payload, indent=2))
    else:
        if not issues:
            click.echo("未发现问题。")
            raise click.exceptions.Exit(compute_exit_code(issues))
        header = f"{'严重度':<8} {'类型':<18} {'键':<30} {'检测时间':<22} 描述"
        click.echo(header)
        click.echo("-" * len(header))
        for i in issues:
            ts = i.detected_at.strftime("%Y-%m-%d %H:%M:%SZ")
            click.echo(f"{i.severity:<8} {i.issue_type:<18} {i.key:<30} {ts:<22} {i.description}")

    raise click.exceptions.Exit(compute_exit_code(issues))


@memory.command(name="compact")
@click.option(
    "--scope",
    type=click.Choice([s.value for s in MemoryScope], case_sensitive=False),
    default="global",
    show_default=True,
    help="要压缩的作用域。",
)
@click.option(
    "--key",
    default=None,
    help="无条件压缩单个 topic（默认：所有过期的 topic）。",
)
def compact_cmd(scope, key):
    """用 LLM 编译器压缩 wiki topic（修复清扫）。

    编译自上次编译以来正文有变化的每个 topic —— 兜住被丢弃、超时或在并发竞争
    中落空的后台编译。调用本地安装的编程助手 CLI（claude / codex / kiro-cli），
    不需要 API 密钥。编译逐个进行，每个可能要一两分钟。

    立即执行；没有确认提示。
    """
    if key is not None:
        key = _validate_key(key)

    svc = _get_memory_service()
    ctx = _cwd_context()
    scope_id = None
    if scope != MemoryScope.GLOBAL.value:
        scope_id = svc.resolve_scope_id(scope, ctx)
        if scope_id is None:
            raise click.ClickException(f"无法为作用域 '{scope}' 解析 scope_id")

    try:
        results = _run_async(svc.compact(scope=scope, scope_id=scope_id, key=key))
    except Exception as e:
        raise click.ClickException(f"压缩失败：{e}")

    summary = results.pop("_summary", {})
    if not results:
        click.echo("无需压缩 —— 所有 topic 都已是最新。")
        return
    for topic_key, status in sorted(results.items()):
        click.echo(f"{status:<22} {topic_key}")
    click.echo(f"\n汇总：{summary}")


@memory.command(name="heal")
@click.option(
    "--scope",
    # Only global/project are resolvable from cwd context here; session/agent
    # need a session_name/agent_profile that this CLI path cannot derive, so
    # offering them would only ever raise "could not resolve scope_id".
    type=click.Choice([MemoryScope.GLOBAL.value, MemoryScope.PROJECT.value], case_sensitive=False),
    default="project",
    show_default=True,
    help="要修复的作用域（global 或 project）。",
)
@click.option(
    "--apply",
    "do_apply",
    is_flag=True,
    default=False,
    help="应用变更。不加此开关只打印试运行方案。",
)
@click.option(
    "--aggressive",
    is_flag=True,
    default=False,
    help="启用破坏性的 poison_frequency 修复（同样需要 --apply）。",
)
@click.option(
    "--issue-type",
    "issue_type",
    type=click.Choice(
        ["orphan_page", "contradiction", "stale_claim", "poison_frequency"],
        case_sensitive=False,
    ),
    default=None,
    help="只修复单一问题类型。",
)
@click.option(
    "--format",
    "out_format",
    type=click.Choice(["table", "json"], case_sensitive=False),
    default="table",
    show_default=True,
    help="输出格式。",
)
def heal_cmd(scope, do_apply, aggressive, issue_type, out_format):
    """修复 wiki 检查发现的问题。

    覆盖孤岛页、矛盾和陈旧断言。
    默认试运行 —— 只打印将要变更的内容。加 --apply 才会改动。
    poison_frequency 修复额外需要 --aggressive。
    graph_density 只作为标记，永不改动。
    """
    import json as _json

    from museloop.services import settings_service, wiki_healer
    from museloop.services.wiki_lint import run_lint

    is_json = out_format.lower() == "json"
    if not settings_service.is_memory_lint_enabled():
        message = (
            "记忆检查已被配置禁用"
            "（memory.lint_enabled=false 或 MUSELOOP_MEMORY_LINT_ENABLED=false）。"
        )
        if is_json:
            click.echo(message, err=True)
            click.echo(_json.dumps({"disabled": True, "message": message}, indent=2))
        else:
            click.echo(message)
        return

    svc = _get_memory_service()
    ctx = _cwd_context()

    scope_id = None
    if scope != MemoryScope.GLOBAL.value:
        scope_id = svc.resolve_scope_id(scope, ctx)
        if scope_id is None:
            raise click.ClickException(f"无法为作用域 '{scope}' 解析 scope_id")

    project_hash = scope_id or "unknown"

    try:
        issues = _run_async(run_lint(project_hash, scope=scope))
    except Exception as e:
        raise click.ClickException(f"检查运行失败：{e}")

    if issue_type is not None:
        issues = [i for i in issues if i.issue_type == issue_type]

    try:
        report = _run_async(
            wiki_healer.heal(
                issues,
                scope=scope,
                scope_id=scope_id,
                apply=do_apply,
                aggressive=aggressive,
            )
        )
    except wiki_healer.HealConflictError as e:
        raise click.ClickException(str(e))
    except Exception as e:
        raise click.ClickException(f"修复失败：{e}")

    if is_json:
        payload = {
            "scope": report.scope,
            "scope_id": report.scope_id,
            "apply": report.apply,
            "aggressive": report.aggressive,
            "dry_run_summary": report.dry_run_summary,
            "truncated_by_type": report.truncated_by_type,
            "truncated_run_level": report.truncated_run_level,
            "total_suppressed": report.total_suppressed,
            "actions": [
                {
                    "issue_type": a.issue_type,
                    "key": a.key,
                    "related_key": a.related_key,
                    "description": a.description,
                    "status": a.status,
                }
                for a in report.actions
            ],
        }
        click.echo(_json.dumps(payload, indent=2))
        return

    if report.dry_run_summary:
        click.echo(report.dry_run_summary)
    if not report.actions:
        click.echo("无需修复。")
        return
    header = f"{'状态':<10} {'类型':<22} {'键':<30} 描述"
    click.echo(header)
    click.echo("-" * len(header))
    for a in report.actions:
        click.echo(f"{a.status:<10} {a.issue_type:<22} {a.key:<30} {a.description}")
    if report.total_suppressed:
        click.echo(
            f"\n{report.total_suppressed} 个动作被上限抑制 "
            f"（按类型：{report.truncated_by_type}，整体运行：{report.truncated_run_level}）。"
        )


# ---------------------------------------------------------------------------
# Archive export/import (#345 D6) — direct MemoryService calls like siblings
# ---------------------------------------------------------------------------

_PRIVATE_SCOPES = (MemoryScope.SESSION.value, MemoryScope.AGENT.value)


def _resolve_export_scope_id(svc: MemoryService, scope: str) -> "str | None":
    """解析导出所用的 scope_id。project 绑定到 CLI 的当前工作目录（D5）。"""
    if scope == MemoryScope.PROJECT.value:
        scope_id = svc.resolve_scope_id(scope, _cwd_context())
        if scope_id is None:
            raise click.ClickException(f"无法为作用域 '{scope}' 解析 scope_id")
        return scope_id
    return None


@memory.command(name="export")
@click.option(
    "--format",
    "fmt",
    default=MEMORY_ARCHIVE_DEFAULT_FORMAT,
    show_default=True,
    help="归档格式（由注册表支持；目前为 'okf'）。",
)
@click.option(
    "--scope",
    type=click.Choice([s.value for s in MemoryScope], case_sensitive=False),
    required=True,
    help="要导出的作用域（每个作用域一个包）。",
)
@click.option(
    "-o",
    "--output",
    "output",
    required=True,
    help="目标目录，或 .tar.gz 文件路径。",
)
@click.option(
    "--include-private",
    is_flag=True,
    default=False,
    help="导出私有的 session/agent 作用域时必须给出。",
)
@click.option("--include-history", is_flag=True, default=False, help="生成 history/<key>.md 文件。")
@click.option(
    "--redact",
    is_flag=True,
    default=False,
    help="对命中密钥的内容做脱敏，而不是跳过该 topic。",
)
@click.option(
    "--prune",
    is_flag=True,
    default=False,
    help="删除目标端已不在该作用域中的 topic（仅目录输出）。",
)
def export_cmd(fmt, scope, output, include_private, include_history, redact, prune):
    """把记忆作用域导出为归档包。

    默认格式为 OKF 目录。
    """
    # Private-scope gate (D5): whole-command error BEFORE any write.
    if scope in _PRIVATE_SCOPES and not include_private:
        raise click.ClickException(
            f"作用域 '{scope}' 存放私有工作状态；导出它需加 --include-private"
        )

    svc = _get_memory_service()
    scope_id = _resolve_export_scope_id(svc, scope)

    try:
        if output.endswith(".tar.gz"):
            from museloop.services.memory_archive import get_backend
            from museloop.services.memory_archive.okf import export_bundle_to_tar

            backend = get_backend(fmt)(svc)
            report = export_bundle_to_tar(
                backend,
                scope,
                scope_id,
                Path(output),
                include_history=include_history,
                redact=redact,
            )
        else:
            report = svc.export_memories(
                fmt,
                scope,
                scope_id,
                Path(output),
                include_history=include_history,
                redact=redact,
                prune=prune,
            )
    except ValueError as e:
        raise click.ClickException(str(e))

    click.echo(f"已导出作用域 '{scope}' 到 {output}")
    click.echo(
        f"  已导出: {report.exported}  未变化: {report.unchanged}  "
        f"跳过（密钥）: {report.skipped_secret}  已脱敏: {report.redacted}  "
        f"已清理: {report.pruned}  丢弃链接: {report.links_dropped}"
    )
    for key, patterns in sorted(report.skip_reasons.items()):
        click.echo(f"  已跳过 '{key}'：命中 {', '.join(patterns)}")


@memory.command(name="import")
@click.argument("path")
@click.option(
    "--format",
    "fmt",
    default=MEMORY_ARCHIVE_DEFAULT_FORMAT,
    show_default=True,
    help="归档格式（由注册表支持；目前为 'okf'）。",
)
@click.option(
    "--scope",
    # D5: global/project/federated only — agent is banned outright and
    # session is not offered (bulk-writing a private tier is the exact
    # cross-scope contamination store()'s guard prevents).
    type=click.Choice(
        [MemoryScope.GLOBAL.value, MemoryScope.PROJECT.value, MemoryScope.FEDERATED.value],
        case_sensitive=False,
    ),
    required=True,
    help="目标作用域（必填 —— 包本身不带作用域）。",
)
@click.option(
    "--conflict",
    type=click.Choice(["skip", "replace", "merge"], case_sensitive=False),
    default="skip",
    show_default=True,
    help="目标作用域中键已存在时的处理策略。",
)
@click.option(
    "--dry-run",
    is_flag=True,
    default=False,
    help="完整跑解析/校验/密钥流水线，只报告 —— 不写入。",
)
def import_cmd(path, fmt, scope, conflict, dry_run):
    """把归档包目录导入到某个记忆作用域。

    --conflict replace 会覆盖目标作用域中已存在的键。

    立即执行；没有确认提示。
    """
    svc = _get_memory_service()
    try:
        report = svc.import_memories(
            fmt,
            Path(path),
            target_scope=scope,
            conflict_policy=conflict,
            dry_run=dry_run,
            terminal_context=_cwd_context(),
        )
    except (ValueError, MemoryDisabledError, PermissionError) as e:
        raise click.ClickException(str(e))

    mode = "试运行 —— 未写入" if report.dry_run else "已导入"
    dest = report.target_scope + (
        f" (scope_id: {report.target_scope_id})" if report.target_scope_id else ""
    )
    click.echo(f"{mode}：{path} -> 作用域 {dest}")
    click.echo(
        f"  已导入: {report.imported}  已替换: {report.replaced}  "
        f"已合并: {report.merged}  跳过（冲突）: {report.skipped_conflict}  "
        f"已拒绝: {report.rejected}"
    )
    click.echo(
        f"  丢弃 see-also 链接: {report.see_also_dropped}  "
        f"转义的正文: {report.bodies_escaped}  "
        f"钳制的时间戳: {report.timestamps_clamped}"
    )
    for rel, reason in sorted(report.errors.items()):
        click.echo(f"  已拒绝 '{rel}'：{reason}")


def _resolve_profile_path(agent_name: str) -> Path:
    """定位 ``agent_name`` 的可写配置档 .md 文件。

    在已配置的 agent 目录中查找（平铺的 ``<name>.md`` 与嵌套的
    ``<name>/agent.md`` 布局，顺序与配置档加载一致）。内置包存储刻意不查：
    提升会改动文件，而安装包的内容不是可写存储 —— 请先把配置档复制到某个
    agent 目录。
    """
    from museloop.utils import agent_profiles

    if agent_profiles.routes_to_ephemeral_store(agent_name):
        raise click.ClickException(f"保留的临时配置档名称：{agent_name}")

    from museloop.services.settings_service import (
        get_extra_agent_dirs,
        usable_agent_dirs,
    )

    # usable_agent_dirs, not get_agent_dirs: promotion writes to the file it
    # finds, and a blank or relative setting would make the working directory a
    # search root (see settings_service.usable_agent_dirs).
    search_dirs = list(dict.fromkeys(usable_agent_dirs().values())) + list(get_extra_agent_dirs())
    for dir_path in search_dirs:
        base = Path(dir_path)
        for candidate in (base / f"{agent_name}.md", base / agent_name / "agent.md"):
            if candidate.is_file():
                return candidate
    raise click.ClickException(
        f"在已配置的 agent 目录中找不到智能体 '{agent_name}' 的可写配置档。"
        "不能提升进内置配置档 —— 请先把配置档复制到某个 agent 目录。"
    )


def _reject_builtin_profile_path(path: Path) -> None:
    """拒绝把提升写进内置包的 agent 存储。

    默认查找（``_resolve_profile_path``）从不返回内置配置档，但
    ``--profile-path`` 接受任何已存在的文件 —— 没有这项检查时，显式路径可能
    改动随包分发的配置档，而它不是可写存储（改动会被所有会话共享，并在升级
    时静默丢失）。
    """
    import museloop.agent_store as _agent_store_pkg

    try:
        # __path__ covers namespace/multiplexed layouts where
        # ``str(resources.files(...))`` is not a usable filesystem path.
        store_roots = [Path(p).resolve() for p in _agent_store_pkg.__path__]
    except Exception:  # pragma: no cover — non-filesystem package layouts
        return
    resolved = path.resolve()
    for store_root in store_roots:
        try:
            resolved.relative_to(store_root)
        except ValueError:
            continue
        raise click.ClickException(
            f"拒绝提升进内置包配置档：{path}。"
            "内置配置档不是可写存储 —— 请先把配置档复制到某个 agent 目录。"
        )


@memory.command(name="promote")
@click.argument("agent_name")
@click.option(
    "--apply",
    "do_apply",
    is_flag=True,
    default=False,
    help="应用提升。不加此开关只打印试运行方案。",
)
@click.option(
    "--min-recalls",
    type=click.IntRange(min=1),
    default=None,
    help="经验入选所需的最小召回次数（默认：3）。",
)
@click.option(
    "--profile-path",
    type=click.Path(path_type=Path),
    default=None,
    help="显式的配置档 .md 路径（覆盖 agent 目录查找）。",
)
def promote_cmd(agent_name, do_apply, min_recalls, profile_path):
    """提升 AGENT_NAME 被反复强化的经验。

    读取 agent 作用域中被召回至少 --min-recalls 次的记忆（feedback/project 类型），
    以分条条目写入配置档的 '## Learned Patterns' 限定区块。默认试运行 —— 加
    --apply 才会改动。需要 memory.instruction_promotion_enabled=true。
    """
    from museloop.services.learned_patterns import MAX_LESSONS
    from museloop.services.promotion_service import (
        DEFAULT_MIN_ACCESS_COUNT,
        PromotionDisabledError,
        PromotionService,
    )

    target = profile_path if profile_path is not None else _resolve_profile_path(agent_name)
    if not target.is_file():
        raise click.ClickException(f"未找到配置档文件：{target}")
    # The default lookup never returns built-in profiles; enforce the same
    # refusal on the explicit --profile-path route.
    _reject_builtin_profile_path(target)

    svc = PromotionService()
    plan = svc.plan(
        agent_profile=agent_name,
        profile_path=target,
        min_access_count=min_recalls if min_recalls is not None else DEFAULT_MIN_ACCESS_COUNT,
    )

    if plan.empty:
        click.echo(f"'{agent_name}' 没有可提升的经验（配置档：{target}）。")
        return

    click.echo(f"'{agent_name}' 的提升方案 -> {target}：")
    for cand in plan.candidates:
        click.echo(f"  [{cand.action}] {cand.key}（召回 {cand.access_count} 次）")
        click.echo(f"      {cand.text}")

    if not do_apply:
        click.echo("\n试运行 —— 未写入。加 --apply 才会提升。")
        return

    try:
        report = svc.apply(plan)
    except PromotionDisabledError as e:
        raise click.ClickException(str(e))

    click.echo(
        f"\n已提升: 新增={len(report.added)} 更新={len(report.updated)} "
        f"跳过={len(report.skipped)}"
    )
    if report.skipped:
        click.echo(f"  已跳过（达到 {MAX_LESSONS} 条经验上限）：{', '.join(report.skipped)}")


# --------------------------------------------------------------------------- #
# Relationship review surface (issue #511, U7). Thin adapter over the single
# MemoryRelationshipService — list proposals, inspect endpoints + provenance,
# promote/reject. No SQL here (FR-2.1). Content-free output (NFR-1.7).
# --------------------------------------------------------------------------- #


def _relationship_service():
    from museloop.services.memory_relationship_service import (
        MemoryRelationshipService,
    )

    return MemoryRelationshipService()


def _resolve_cli_scope_id(svc, scope: str):
    """从当前终端上下文解析 scope_id（与其它记忆命令一致）。
    global/federated 返回 None。"""
    terminal_context = {"cwd": os.path.realpath(os.getcwd())}
    try:
        return svc.resolve_scope_id(scope, terminal_context=terminal_context)
    except Exception:
        return None


@memory.group(name="relationships")
def relationships():
    """检查并整理带类型的记忆关系。"""


@relationships.command(name="list")
@click.option("--scope", default="global", help="作用域（默认：global）。")
@click.option("--scope-id", default=None, help="显式的 scope_id（否则从当前工作目录解析）。")
@click.option("--source-key", default=None, help="只保留某个来源记忆键。")
@click.option(
    "--status", "status_filter", default=None, help="按状态过滤（默认：仅 active）。"
)
@click.option("--stale", is_flag=True, default=False, help="只保留陈旧的边。")
@click.option("--format", "out_format", type=click.Choice(["table", "json"]), default="table")
def relationships_list(scope, scope_id, source_key, status_filter, stale, out_format):
    """列出关系（默认：active）。用 --status proposal 查看提案队列。"""
    import json as _json

    msvc = _get_memory_service()
    sid = scope_id if scope_id is not None else _resolve_cli_scope_id(msvc, scope)
    rsvc = _relationship_service()
    dtos = rsvc.list_relationships(
        scope,
        sid,
        source_key,
        status=status_filter,
        stale_only=stale,
        include_non_active=status_filter is not None,
    )
    if out_format == "json":
        click.echo(_json.dumps([d.to_dict() for d in dtos], indent=2))
        return
    if not dtos:
        click.echo("未找到关系。")
        return
    click.echo(f"{'ID':36}  {'类型':13}  {'来源':18}  {'状态':9}  陈旧  来源 -> 目标")
    for d in dtos:
        click.echo(
            f"{d.id:36}  {d.type:13}  {d.origin:18}  {d.status:9}  "
            f"{'是' if d.stale else '否':5}  {d.source_key} -> {d.target_key}"
        )


@relationships.command(name="inspect")
@click.argument("relationship_id")
@click.option("--format", "out_format", type=click.Choice(["table", "json"]), default="table")
def relationships_inspect(relationship_id, out_format):
    """完整显示一条关系。

    打印它的两端、来源、状态与时间戳。
    """
    import json as _json

    rsvc = _relationship_service()
    dto = rsvc.get(relationship_id)
    if dto is None:
        raise click.ClickException(f"未找到关系：{relationship_id}")
    if out_format == "json":
        click.echo(_json.dumps(dto.to_dict(), indent=2))
        return
    for k, v in dto.to_dict().items():
        click.echo(f"{k:18}: {v}")


@relationships.command(name="promote")
@click.argument("relationship_id")
def relationships_promote(relationship_id):
    """把提案提升为 active。"""
    rsvc = _relationship_service()
    try:
        dto = rsvc.promote(relationship_id)
    except ValueError as e:
        raise click.ClickException(str(e))
    click.echo(f"{dto.id}: 状态 -> {dto.status}")


@relationships.command(name="reject")
@click.argument("relationship_id")
def relationships_reject(relationship_id):
    """拒绝一个提案。"""
    rsvc = _relationship_service()
    try:
        dto = rsvc.reject(relationship_id)
    except ValueError as e:
        raise click.ClickException(str(e))
    click.echo(f"{dto.id}: 状态 -> {dto.status}")
