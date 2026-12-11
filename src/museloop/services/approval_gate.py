"""Refuse an unapproved script-tier run (issue #583 Bolt 2, unit ``approval-gate``).

FR-8's enforcement half. ``approval_store`` can say whether a ``plan_id`` is approved and
``manifest_freeze`` computes that ``plan_id`` at run start; this module is the first code in Bolt 2
that can actually STOP a run, and both freeze call sites already carry the written promise that
something will — "writes NULL and fails CLOSED at the approval gate".

ENFORCEMENT DEFAULTS **ON** SINCE BOLT 3 (``approval-enforcement-default``). It defaulted OFF in
Bolt 2, and the reason was specific rather than timid: ``manifest_freeze.build_manifest_json`` is
total, so it returns ``None`` on any failure, which writes a NULL manifest, which refuses here. Each
of those is individually right. Composed under an always-on gate they meant a TRANSIENT freeze
failure refused a run with nothing wrong with it, and there was no in-product way to grant approval
until Bolt 3.

Both halves of that reasoning are now addressed, which is what licenses the flip. The freeze failure
is no longer indistinguishable from a missing approval: it raises
:class:`PlanIdentityUnavailableError` and the API transports it as **503** (cause-specific guidance; retry only when it can help),
while a genuinely unapproved plan stays **403** (approve this identifier). And Bolt 3 ships the
authoring sequence that presents a plan and takes approval BEFORE running. Left opt-in, FR-8's
guarantee would simply never apply in a default installation.

THE GATE REPORTS; IT DOES NOT FORM AN OPINION ABOUT WHETHER AN APPROVAL EXISTS.
``approval_store`` is the sole authority. The gate consults it through ONE call —
``approval_store.approval_state`` — and maps its three answers: APPROVED proceeds, ABSENT refuses as
``PlanApprovalRequiredError`` (403), and UNKNOWN (the store faulted) refuses as
``PlanApprovalUnavailableError`` (503, issue #696). A store fault stays fail-closed exactly as before
— it never admits a run — but it is no longer collapsed into "not approved", because telling an
operator whose database is unreadable to approve a plan names a remedy that cannot work. A second
opinion here would be the copy that drifts, so the gate reads the store once and routes on that.

IT SITS BEFORE THE FIRST IRREVERSIBLE ACT ON BOTH PATHS, and the two placements are not symmetric
because what they protect is not the same thing:

* **start** — before the ``workflow_run`` INSERT. A refused start leaves NO row: a run row is a
  record of a run, and every first run of every new plan is refused by design, so recording them
  would durably record runs that never happened.
* **resume** — as a fifth check in ``resume_script_run``'s admission ladder, AFTER its existing four
  (absent / live / not-resumable / corrupt) and BEFORE the generation bump. The bump fences out any
  still-live process for that run, so bumping and then refusing would kill a possibly-healthy run on
  behalf of a resume that was itself rejected. Two losses from one refusal.

YAML RUNS ARE OUTSIDE THIS GATE BY CONSTRUCTION, not by a check that could pass for the wrong reason:
the tier is already recorded on every run (``insert_run``'s ``tier: str = "yaml"``, with script runs
passing ``"script"`` explicitly), so C-1 is met structurally.

THIS IS A SAME-USER LOCAL CONTROL, NOT A PRIVILEGE BOUNDARY. MUSELOOP runs as the invoking user and a
workflow script runs as that same user, so a script could edit ``settings.json`` or write to
``workflow_plan_approval`` directly. That is inherent to a local single-user tool. What the gate does
provide is that a plan cannot execute UNNOTICED under an approval granted for a different plan, which
is FR-8's property and is worth having on its own terms. Documenting it as stronger than it is would
be the actual defect.
"""

import json
import logging
from typing import Optional

from museloop.services import approval_store
from museloop.services.settings_service import is_workflow_approval_required
from museloop.utils.git_baseline import normalize_unavailable_reason

logger = logging.getLogger(__name__)

SCRIPT_TIER = "script"


_IDENTITY_PREFIX = (
    "MUSELOOP 无法为本次运行计算计划标识，因此没有可审批的内容。"
)
_IDENTITY_MESSAGES = {
    "untracked_too_large": "工作目录里未被 gitignore 忽略的未跟踪文件超过 64 MiB，超出 MUSELOOP 的指纹范围。请忽略或提交它们，或换个工作目录运行。重复运行不会有帮助。",
    "untracked_unsupported": "它的未跟踪文件里包含无法读取或不支持的条目（FIFO、套接字、设备文件，或符号链接目录下的路径）。请删除或忽略它。重复运行不会有帮助。",
    "repository_unreadable": "Git 无法读取该处的仓库。可能还没有任何提交，或 git 拒绝访问（例如 safe.directory 检查）。请确认在该目录里 `git rev-parse HEAD` 能成功。重复运行不会有帮助。",
    "git_unavailable": "无法在工作目录里运行 Git（git 缺失，或服务端读不到该目录）。重复运行不会有帮助。",
    "git_timeout": "那里的 git 命令 10 秒内没有完成。请重试一次；若仍失败，请换一个更小的工作目录运行。",
    "changed_during_snapshot": "MUSELOOP 读取文件期间文件发生了变化。请重试。",
    "internal": "这是 MUSELOOP 侧的问题。请重试；若再次出现，请查看服务器日志。",
    "no_recorded_identity": "本次运行启动时没有记录计划标识（审批强制生效之前启动的，或来自旧版 MUSELOOP），因此在强制审批期间无法恢复。请重新开始一次运行。",
    "profiles_unreadable": "无法读取本次脚本运行的智能体配置档集合，因此无法绑定它的审批。",
}


def _identity_message(reason: str) -> str:
    reason = normalize_unavailable_reason(reason)
    if reason == "profiles_unreadable":
        return _IDENTITY_MESSAGES[reason]
    return _IDENTITY_PREFIX + _IDENTITY_MESSAGES[reason]


class PlanApprovalRequiredError(Exception):
    """A script-tier run was refused because its ``plan_id`` has no approval.

    DELIBERATELY NOT A ``ValueError``. The API's resume handler ends with ``except ValueError -> 400``,
    so subclassing it would silently transport this as a bad request. It is also deliberately NOT
    ``ResumeNotAllowedError`` (409): that means "this run cannot be resumed" — a fact about the run —
    whereas this is a fact about the PLAN, and the operator's next action is entirely different
    (approve a ``plan_id`` versus investigate a stuck run). ``unit-of-work.md`` names this seam: the
    failure must be "distinguishable from an ordinary execution error so a caller can tell 'needs
    approval' from 'the run broke'". Transported as 403.

    ``plan_id`` is carried explicitly because it is the operator's ONLY handle on what to approve. It
    is ``None`` only when the manifest was absent or unparseable, and the message says so.
    """

    def __init__(self, message: str, plan_id: Optional[str] = None) -> None:
        super().__init__(message)
        self.plan_id = plan_id


class PlanIdentityUnavailableError(PlanApprovalRequiredError):
    """No plan identifier could be read from the run's frozen manifest (issue #583 Bolt 3).

    THE CALLER DID NOTHING WRONG, WHICH IS THE WHOLE REASON THIS TYPE EXISTS. A NULL or unparseable
    manifest means ``manifest_freeze.build_manifest_json`` failed — MUSELOOP could not complete its own
    freeze. Reporting that as 403 asserts the caller lacked permission and sends an operator looking
    for an approval to grant, when the message must explain the cause and whether retrying can help. The API transports this as **503**
    and its parent as 403, so the difference is visible to every HTTP client without parsing prose.

    DELIBERATELY A SUBCLASS OF :class:`PlanApprovalRequiredError`, so the change is additive: every
    existing ``except PlanApprovalRequiredError`` site keeps catching this condition and no path can
    start returning an unhandled 500. The corollary is an ORDERING REQUIREMENT at each handler — the
    narrow clause must precede the broad one, because Python matches ``except`` clauses in order and
    the wrong order silently returns 403, which READS AS CORRECT rather than failing.

    ``plan_id`` is inherited and is ALWAYS ``None`` for this type, by definition of the condition:
    the identifier that is the operator's only handle on what to approve is exactly what could not
    be read. The attribute is kept rather than removed because narrowing a parent's contract in a
    subclass would be the worse trade.
    """

    def __init__(
        self, message: str, plan_id: Optional[str] = None, *, reason: str = "internal"
    ) -> None:
        super().__init__(message, plan_id=None)
        self.reason = normalize_unavailable_reason(reason)


class PlanApprovalUnavailableError(Exception):
    """Approval could not be checked because the store is unavailable.

    Refuse the run with HTTP 503 so callers can distinguish a database fault from
    a missing approval (403). Neither condition permits execution.
    """

    def __init__(self, message: str, plan_id: Optional[str] = None) -> None:
        super().__init__(message)
        self.plan_id = plan_id


def plan_id_from_manifest(manifest_json: Optional[str]) -> Optional[str]:
    """Extract ``plan_id`` from a frozen manifest, or ``None`` if it cannot be read.

    Total by design: a malformed manifest is an expected condition here, not an error. Every way this
    can answer ``None`` converges on a refusal at :func:`ensure_plan_approved`, so absence never
    becomes permission.

    NEVER RECOMPUTES the identifier. On resume, recomputation would re-read the script from disk, so a
    source edit between start and resume would produce a different ``plan_id`` and refuse a run whose
    approval is perfectly valid for what it actually froze. Rejecting a stale source hash is a
    separate mechanism, deferred to Bolt 3. Using one extraction on both paths also means the start
    and resume gates cannot disagree about what the identifier is.
    """
    if not manifest_json:
        return None
    try:
        document = json.loads(manifest_json)
    except (ValueError, TypeError):
        return None
    if not isinstance(document, dict):
        return None
    plan_id = document.get("plan_id")
    return plan_id if isinstance(plan_id, str) and plan_id else None


def ensure_plan_approved(
    *, tier: str, manifest_json: Optional[str], unavailable_reason: Optional[str] = None
) -> None:
    """Refuse missing approval or an unavailable approval store before execution.

    Returns ``None`` on every permitted path. Called from three places — the async start arm, the
    blocking start arm, and resume admission — as ONE function rather than three inline checks,
    because three copies of an authorisation check is three chances for one to drift, and both start
    arms must agree or a run's approvability would depend on which route started it.

    Raises :class:`PlanIdentityUnavailableError` when the manifest carries no readable identifier,
    :class:`PlanApprovalRequiredError` when the identifier is unapproved, and
    :class:`PlanApprovalUnavailableError` when the approval store cannot be read.

    Two independent gates on applicability, both kept on purpose. The tier check is structural and
    the setting is operational; either alone would satisfy C-1's letter. THE FLIP OF THE DEFAULT HAS
    NOW HAPPENED (Bolt 3, ``approval-enforcement-default``) and the tier check is why it did not
    start gating YAML — which is exactly what keeping both was for.
    """
    if tier != SCRIPT_TIER:
        return
    if not is_workflow_approval_required():
        # Explicitly disabled in settings; do not consult the approval store.
        return

    plan_id = plan_id_from_manifest(manifest_json)
    if plan_id is None:
        # Fail closed, exactly as both freeze call sites already promise in writing. A freeze that
        # failed wrote NULL, and NULL is indistinguishable from a YAML run at the column level — but
        # not here, because the tier already told us this is a script run.
        logger.warning(
            "workflow approval gate: refusing a script run with no readable plan_id in its "
            "frozen manifest (approval is required by settings)"
        )
        reason = normalize_unavailable_reason(unavailable_reason)
        raise PlanIdentityUnavailableError(_identity_message(reason), reason=reason)

    state = approval_store.approval_state(plan_id)
    if state == approval_store.APPROVED:
        return

    if state == approval_store.UNKNOWN:
        logger.error("workflow approval store unavailable for plan_id %s", plan_id)
        raise PlanApprovalUnavailableError(
            f"无法读取计划 '{plan_id}' 的审批存储。"
            "本次运行已被拒绝。请恢复数据库访问后重试。",
            plan_id=plan_id,
        )

    # state == ABSENT — a genuine absence of approval.
    # A control that refuses without saying which plan cannot be operated. plan_id is an opaque
    # digest, so logging it adds nothing sensitive.
    logger.warning("workflow approval gate: refusing unapproved plan_id %s", plan_id)
    raise PlanApprovalRequiredError(
        f"计划 '{plan_id}' 需要人工审批后才能运行："
        + f"操作员用 `museloop workflow approve {plan_id}` 批准后再运行一次。"
        + "plan_id 在运行开始时计算，因此新计划或变更过的计划"
        + "第一次运行按设计会被拒绝。",
        plan_id=plan_id,
    )
