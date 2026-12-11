"""本地决策设置与不含内容的记录管理。"""

import json
from typing import Any, Callable, Sequence

import click

from museloop.decisions import operator, packages, settings
from museloop.decisions.types import POINTS, ROUTE_POINTS, SWITCHES
from museloop.services.model_tiers import TIERS


def _run(action: Callable[[], Any]) -> Any:
    try:
        result = action()
        click.echo(json.dumps(result if result is not None else {"success": True}, indent=2))
        return result
    except (ValueError, OSError, RuntimeError) as error:
        raise click.ClickException(str(error)) from error


@click.group(help="管理本地启动决策。" + settings.SAME_USER + " " + packages.CONSENT_SAME_USER)
def decisions() -> None:
    pass


@decisions.command()
def status() -> None:
    """显示当前生效的本地设置。

    同时显示每个决策器的最后一次结果，以及它按原因统计的 24 小时计数，从数据库读出，
    不改动数据。运行中服务里生效的开关在这里看不到；服务会在启动时和设置变化时把生效
    配置写进日志。
    """
    _run(operator.status)


@decisions.command(name="set")
@click.argument("point", type=click.Choice(SWITCHES))
@click.argument("state", type=click.Choice(settings.STATES))
@click.option("--decider", default=None, help="安装在位的决策器名称")
def set_point(point: str, state: str, decider: str | None) -> None:
    """设置某个决策点的状态，可选地设置它的决策器名称。

    把状态设为 shadow 或 on 也会解除正在生效的中止。解除中止需要操作者上下文：这条
    命令，或者运行 operations 服务、且没有 MUSELOOP_TERMINAL_ID 的 MCP 宿主。operations 的
    MCP 工具对任何已绑定 MUSELOOP 终端的调用都会拒绝，即使是持有 @museloop-ops-mcp-server 的
    终端也一样。
    """
    # 姿态是显式声明的，不是默认的：``set_point`` 默认用受限姿态，这样忘记传的调用方
    # 无法解除中止（#1062）。
    _run(lambda: operator.set_point(point, state, decider, posture=settings.CallerPosture.OPERATOR))


@decisions.command()
@click.argument("provider")
@click.argument("tier", type=click.Choice(TIERS))
@click.argument("model", required=False)
@click.option("--unset", is_flag=True, help="删除现有的档位映射")
def tier(provider: str, tier: str, model: str | None, unset: bool) -> None:
    """把某个 provider 的档位映射到模型，或删除这条映射。"""
    if (model is None) == (not unset):
        raise click.UsageError("给一个模型或 --unset，二者只能选一个")
    _run(lambda: settings.set_tier(provider, tier, None if unset else model))


@decisions.command()
@click.argument("point", type=click.Choice(ROUTE_POINTS))
@click.option("--profile", default=None, help="按配置档设置答案")
@click.option("--role", default=None, help="按角色设置答案")
@click.argument("option")
def table(point: str, profile: str | None, role: str | None, option: str) -> None:
    """设置固定表里某个配置档或角色的答案。"""
    _run(lambda: settings.set_table(point, option, profile=profile, role=role))


@decisions.command()
@click.option("--add", default=None, help="把配置档加入排除名单")
@click.option("--remove", default=None, help="把配置档移出排除名单")
def exclude(add: str | None, remove: str | None) -> None:
    """把已安装的配置档钉在它现有的模型解析结果上。"""
    _run(lambda: settings.set_exclusions(add=add, remove=remove))


@decisions.command()
@click.option(
    "--on-timeout-ms", type=click.IntRange(*settings.ON_TIMEOUT_MS_RANGE), help="超时毫秒数"
)
# FloatRange 会放过 `nan`（它的比较恒为假）；`settings.tune()` 会拒绝它，所以 `nan` 以 1
# 退出，而 `inf` 和其它越界值在这里以 2 退出。
@click.option("--threshold", type=click.FloatRange(*settings.THRESHOLD_RANGE), help="置信度阈值")
@click.option(
    "--retention-days", type=click.IntRange(*settings.RETENTION_DAYS_RANGE), help="记录保留天数"
)
def tune(on_timeout_ms: int | None, threshold: float | None, retention_days: int | None) -> None:
    """调整超时、置信度阈值或记录保留期。"""
    if all(value is None for value in (on_timeout_ms, threshold, retention_days)):
        raise click.UsageError("至少给一个调优参数")
    _run(
        lambda: settings.tune(
            on_timeout_ms=on_timeout_ms, threshold=threshold, retention_days=retention_days
        )
    )


@decisions.command(name="list")
@click.option("--point", type=click.Choice(tuple(POINTS)), help="只看某个决策点")
@click.option("--since", default=None, help="只显示这个时间之后的记录")
@click.option("--limit", type=click.IntRange(1, 10000), default=100, help="最多显示多少条")
def list_records(point: str | None, since: str | None, limit: int) -> None:
    """列出不含内容的记录，最新的在前。"""
    _run(lambda: operator.records(point=point, since=since, limit=limit))


@decisions.command()
@click.option("--before", default=None, help="删除这个时间之前的记录")
@click.option("--all", "all_records", is_flag=True, help="删除全部记录")
@click.option("--rotate-key", is_flag=True, help="同时作废消息哈希密钥")
def purge(before: str | None, all_records: bool, rotate_key: bool) -> None:
    """清理记录，可选地作废消息哈希密钥。"""
    if (before is None) == (not all_records):
        raise click.UsageError("--before 与 --all 必须且只能给一个")
    _run(lambda: operator.purge(before=before, all_records=all_records, rotate=rotate_key))


@decisions.command()
def off() -> None:
    """中止所有决策点，并等待外部请求结束。"""
    result = _run(operator.off)
    if not result["success"]:
        click.echo(result["message"], err=True)
        raise click.exceptions.Exit(1)


def _dispatch(name: str, action: str, extra: tuple[str, ...]) -> None:
    try:
        code = packages.dispatch(name, action, extra)
    except ValueError as error:
        raise click.UsageError(str(error)) from error
    except (OSError, RuntimeError) as error:
        raise click.ClickException(str(error)) from error
    raise click.exceptions.Exit(code)


@decisions.command(context_settings={"ignore_unknown_options": True})
@click.argument("name")
@click.argument("extra", nargs=-1, type=click.UNPROCESSED)
def enable(name: str, extra: tuple[str, ...]) -> None:
    """运行已安装决策器的授权命令。

    授权需要在交互式终端里进行。
    """
    _dispatch(name, "consent", extra)


@decisions.command(context_settings={"ignore_unknown_options": True})
@click.argument("name")
@click.argument("extra", nargs=-1, type=click.UNPROCESSED)
def disable(name: str, extra: tuple[str, ...]) -> None:
    """运行已安装决策器的撤销命令。"""
    _dispatch(name, "revoke", extra)


@decisions.command(context_settings={"ignore_unknown_options": True})
@click.argument("name")
@click.argument("extra", nargs=-1, type=click.UNPROCESSED)
def show(name: str, extra: tuple[str, ...]) -> None:
    """运行已安装决策器的状态命令。"""
    _dispatch(name, "status", extra)


# #1199（暂定）：本地模型目录 decisions.match。这里只有只读动词：要改就由使用者直接编辑
# settings.json。这里不询问任何决策器，也不创建哈希密钥。


@decisions.group(name="match")
def match_group() -> None:
    """查看、校验并解释本地模型目录。

    目录就是 settings.json 里的 decisions.match。它从不发给任何决策器，记录里只带它的
    带密钥哈希。
    """


def _hash_line(catalog: Any) -> tuple[str | None, str | None]:
    from museloop.constants import DB_DIR
    from museloop.decisions import catalog as cat

    key = cat.read_hash_key(DB_DIR / "decision-hash.key")
    digest = cat.catalog_hash(catalog, key) if key is not None else None
    return digest if digest is not None else (None, None)


@match_group.command(name="show")
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出。")
def match_show(as_json: bool) -> None:
    """显示校验过的目录、它的警告和它的哈希。"""
    from cli_agent_orchestrator.decisions import catalog as cat

    # 警告只在下面打印一次；加载过程不重复记日志。
    with cat.problems_printed_by_caller():
        loaded = settings.load_settings().match_catalog
    digest, key_id = _hash_line(loaded)
    if as_json:
        click.echo(
            json.dumps(
                {
                    "valid": loaded.valid,
                    "invalid": loaded.invalid,
                    "version": loaded.version,
                    "long_context_tokens": loaded.long_context_tokens,
                    "ignore_features": list(loaded.ignore_features),
                    "models": {
                        provider: {
                            model: {
                                "context_tokens": facts.context_tokens,
                                "cost": facts.cost,
                                "good_for": list(facts.good_for),
                            }
                            for model, facts in entries.items()
                        }
                        for provider, entries in loaded.models.items()
                    },
                    "warnings": list(loaded.warnings),
                    "catalog_hash": digest,
                    "hash_key_id": key_id,
                },
                indent=2,
            )
        )
        return
    if not loaded.valid:
        click.echo(f"目录无效：{loaded.invalid}。所有启动都不做模型匹配，按现状照旧启动。")
        return
    ignored = ", ".join(loaded.ignore_features) or "无"
    click.echo(
        f"目录 v{loaded.version} · {loaded.model_count()} 个模型 · long_context_tokens "
        f"{loaded.long_context_tokens} · ignore_features：{ignored}"
    )
    click.echo(
        f"哈希 hmac:{digest}（密钥 {key_id}）"
        if digest
        else "哈希不可用：还没有记录密钥（第一条决策记录会创建它）"
    )
    rows = [
        (provider, model, str(facts.context_tokens), facts.cost, ",".join(facts.good_for) or "-")
        for provider, entries in loaded.models.items()
        for model, facts in entries.items()
    ]
    _table([("provider", "模型", "上下文", "成本", "适合")] + rows)
    if loaded.warnings:
        click.echo("警告：")
        for warning in loaded.warnings:
            click.echo(f"  {warning}")


def _table(rows: Sequence[Sequence[str]]) -> None:
    widths = [max(len(row[i]) for row in rows) for i in range(len(rows[0]))]
    for row in rows:
        click.echo("  ".join(cell.ljust(width) for cell, width in zip(row, widths)).rstrip())


@match_group.command(name="check")
def match_check() -> None:
    """把目录和 model_tiers 对照检查一遍。

    同时会和能力表对照。目录无效、条目被丢弃、声明无法满足时以 1 退出。
    """
    from museloop.decisions import catalog as cat
    from museloop.utils.ephemeral_capabilities import ephemeral_providers

    # 每个问题只在下面作为 WARN 或错误行打印一次；加载过程不重复记日志。
    with cat.problems_printed_by_caller():
        snapshot = settings.load_settings()
    lines, problems = cat.check(snapshot.match_catalog, snapshot.model_tiers, ephemeral_providers())
    for level, text in lines:
        click.echo(f"{level:<5} {text}")
    if problems:
        raise click.exceptions.Exit(1)


def _words(value: str | None, allowed: tuple[str, ...], what: str) -> tuple[str, ...]:
    items = tuple(item for item in (value or "").split(",") if item)
    unknown = [item for item in items if item not in allowed]
    if unknown:
        raise click.UsageError(f"未知的 {what}：{unknown[0]}（允许：{', '.join(allowed)}）")
    if len(set(items)) != len(items):
        raise click.UsageError(f"{what} 不能重复")
    return items


@match_group.command(name="explain")
@click.option("--needs", default="", help="逗号分隔：long_context,deep_reasoning,read_only。")
@click.option("--size", required=True, type=click.Choice(TIERS), help="规模档答案。")
@click.option("--options", default=None, help="逗号分隔：这次启动可以跑的 CLI。")
@click.option("--fallback", default=None, help="发起方的 CLI（默认：第一个选项）。")
@click.option("--tier-auto", is_flag=True, help="档位可以按规模上浮到 ephemeral.max_tier。")
@click.option("--json", "as_json", is_flag=True, help="以 JSON 输出。")
def match_explain(
    needs: str,
    size: str,
    options: str | None,
    fallback: str | None,
    tier_auto: bool,
    as_json: bool,
) -> None:
    """显示候选和最终选择，不询问任何人。

    用的是你当前生效的设置。想把某次启动的记录复现一遍，就传它的 match_needs、它的规模
    （match_from 或该次启动的档位）、它的选项和它的 fallback；选中的结果、规则、
    平手规则和哈希都会一致。
    """
    from museloop.decisions.match import band, explain_rows, match_launch
    from museloop.decisions.types import ROUTING_FEATURES
    from museloop.services import settings_service
    from museloop.utils.ephemeral_capabilities import (
        enforcement_label,
        ephemeral_providers,
    )

    if "needs_network" in (needs or "").split(","):
        raise click.UsageError("needs_network 只是提示，不参与路由")
    wanted = _words(needs, ROUTING_FEATURES, "need")
    supported = ephemeral_providers()
    listed = _words(options, supported, "option") or _words(fallback, supported, "fallback")
    if not listed:
        raise click.UsageError("请给 --options 或 --fallback")
    ordered = tuple(provider for provider in supported if provider in listed)
    chosen = fallback or listed[0]
    if chosen not in ordered:
        raise click.UsageError("--fallback 必须是 --options 里的一个")
    snapshot = settings.load_settings()
    try:
        ephemeral = settings_service.get_ephemeral_settings()
    except settings_service.SettingsUnreadableError as error:
        raise click.ClickException(str(error)) from error
    floor, ceiling = ephemeral.get("min_tier"), ephemeral.get("max_tier")
    tiers = band(size, floor, ceiling, raise_allowed=tier_auto)
    labels = {provider: enforcement_label(provider) for provider in ordered}
    # 与引擎完全相同的一次调用，用的也是同一份校验过的目录（AC16）。
    result = match_launch(snapshot, ordered, labels, chosen, tiers, size, frozenset(wanted))
    digest, key_id = _hash_line(snapshot.match_catalog)
    rows = explain_rows(result)
    if as_json:
        click.echo(
            json.dumps(
                {
                    "rule": result.rule,
                    "needs": list(result.needs),
                    "covered": list(result.covered),
                    "tiebreak": result.tiebreak,
                    "pick": result.pick_label(),
                    "runs": f"{result.provider}/{result.tier}",
                    "catalog_version": snapshot.match_catalog.version,
                    "catalog_hash": digest,
                    "hash_key_id": key_id,
                    "options": list(ordered),
                    "labels": labels,
                    "fallback": chosen,
                    "tiers": list(tiers),
                    "candidates": rows,
                },
                indent=2,
            )
        )
        return
    loaded = snapshot.match_catalog
    head = f"目录 v{loaded.version}" if loaded.valid else f"目录无效：{loaded.invalid}"
    click.echo(
        f"{head} · 哈希 hmac:{digest or '不可用'} · long_context_tokens "
        f"{loaded.long_context_tokens}"
    )
    band_text = f"{tiers[0]}..{tiers[-1]}" if len(tiers) > 1 else str(tiers[0])
    click.echo(
        "选项："
        + ", ".join(f"{p} ({labels[p]})" for p in ordered)
        + f" · 档位：{band_text}（规模 {size}，上限 {ceiling or '无'}） · fallback {chosen}"
    )
    click.echo("")
    if rows:
        header = ("候选", "模型", "上下文", "成本", *result.needs, "")
        body = [
            (
                row["candidate"],
                row["model"],
                str(row["context_tokens"]) if row["context_tokens"] is not None else "-",
                row["cost"] or "-",
                *("是" if row["covers"][need] else "-" for need in result.needs),
                "◄ 选中" if row["pick"] else "",
            )
            for row in rows
        ]
        _table([header, *body])
        click.echo("")
    if result.picked:
        click.echo(
            f"规则：已覆盖（{', '.join(result.covered)}） · 平手规则：{result.tiebreak} · "
            f"选中：{result.pick_label()}"
        )
    else:
        click.echo(f"规则：{result.rule} · 按默认值运行：{result.provider}/{result.tier}")
