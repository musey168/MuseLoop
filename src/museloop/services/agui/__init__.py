"""AG-UI L2 construct library.

Re-exports the foundation layer: the base construct ABC, the emitter family,
the stream reader, the apply_json_patch_strict helper, the lifecycle tracker,
and the L2 fold-based constructs (supervisor dashboard, session timeline,
cross-provider sync, handoff approval), plus the run plane.
"""

from __future__ import annotations

from museloop.services.agui.base import (
    AguiConstruct,
    HttpUiEmitter,
    InProcessUiEmitter,
    RecordingUiEmitter,
    UiEmitter,
    apply_json_patch_strict,
)
from museloop.services.agui.cross_provider_sync import CrossProviderStateSync
from museloop.services.agui.handoff_approval import (
    AgentHandoffWithApproval,
    ApprovalDecision,
    Interrupt,
    classify_reason,
)
from museloop.services.agui.lifecycle_tracker import ToolCallLifecycleTracker
from museloop.services.agui.run_plane import AG_UI_AVAILABLE, run_plane_stream
from museloop.services.agui.session_timeline import (
    MultiAgentSessionTimeline,
    TimelineEntry,
)
from museloop.services.agui.stream_reader import AguiStreamReader
from museloop.services.agui.supervisor_dashboard import (
    SupervisorDashboardStream,
)

__all__ = [
    "AG_UI_AVAILABLE",
    "AgentHandoffWithApproval",
    "AguiConstruct",
    "AguiStreamReader",
    "ApprovalDecision",
    "CrossProviderStateSync",
    "HttpUiEmitter",
    "InProcessUiEmitter",
    "Interrupt",
    "MultiAgentSessionTimeline",
    "RecordingUiEmitter",
    "SupervisorDashboardStream",
    "TimelineEntry",
    "ToolCallLifecycleTracker",
    "UiEmitter",
    "apply_json_patch_strict",
    "classify_reason",
    "run_plane_stream",
]
