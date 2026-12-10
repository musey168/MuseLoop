#!/usr/bin/env make -f
# museloop —— 维护类目标。
#
# 离线固化上游 MCP Apps 构建器技能（modelcontextprotocol/ext-apps），
# 见 skills/vendor/ext-apps/README.md。

.PHONY: refresh-ext-apps-skills check-ext-apps-skills \
        refresh-agent-plugins-schemas check-agent-plugins-schemas \
        agent-plugin agent-plugin-keep-pin check-agent-plugin check-agent-plugin-links \
        record-agui-trace check-agui-trace check-agui-trace-release

# 从固定 tag 重新固化 ext-apps 构建器技能，并重写 NOTICE。
# 要跟到更新的上游版本，先改 scripts/vendor_ext_apps_skills.py 里的
# PINNED_REF/PINNED_SHA，再跑这个目标。
refresh-ext-apps-skills:
	uv run python scripts/vendor_ext_apps_skills.py

# 校验磁盘上的固化副本仍与固定版本一致（CI / pre-commit 用）。
# 退出码 0 = 一致，1 = 漂移，2 = 需要联网无法校验。
check-ext-apps-skills:
	uv run python scripts/vendor_ext_apps_skills.py --check

# --- Agent Plugins 1.0.0 固定 schema ----------------------------------------
# Agent Plugins §5.2 禁止在加载插件时联网取 schema，所以 museloop 只对照
# 提交在本仓库里的字节做校验。见 docs/agent-plugins.md。

# 重新拉取规范的 1.0.0 schema 并重写 PIN.json。需要联网。
refresh-agent-plugins-schemas:
	uv run python scripts/vendor_agent_plugins_schemas.py

# 校验固定的 schema 字节与 PIN.json 的哈希仍一致。故意做成离线——
# 这是每个 PR 都会跑的 CI 守卫。退出码 0 = 一致，1 = 漂移。
check-agent-plugins-schemas:
	uv run python scripts/vendor_agent_plugins_schemas.py --check

# --- museloop 自己的 Agent Plugins 包 ---------------------------------------
# museloop 自己的包（`museloop`、`museloop-contributor`、
# `museloop-agent-plugin-lifecycle`、`museloop-ag-ui-builder`），由规范化的
# skills/ 目录生成并提交。见 docs/agent-plugins.md。

# 按 museloop 的包版本从各自的白名单重新生成所有包。这会移动固定版本；
# 发布流程里的 regenerate-agent-plugin 任务会跑它。
agent-plugin:
	uv run python scripts/build_agent_plugin.py

# 按已提交包固定的版本重新生成所有包。改完某个被包的技能后用这个：
# 它不移动固定版本、不访问 PyPI，且已提交的包彼此不一致时拒绝执行（#1152）。
agent-plugin-keep-pin:
	uv run python scripts/build_agent_plugin.py --keep-committed-pin

# 校验每个已提交的包与其白名单一致，且加载时没有致命发现。
# 每个包独立评估，一处失败不会掩盖另一处。退出码 0 = 一致，1 = 漂移或不合规。
check-agent-plugin:
	uv run python scripts/build_agent_plugin.py --check

# 把每个包构建到独立目录并在**那里**检查 Markdown 链接，一次一个包（#1384）。
# 在仓库里能解析、但装进包后就断掉的链接会失败。离线执行，不在 agent-plugin/ 下写任何东西。
check-agent-plugin-links:
	uv run python scripts/build_agent_plugin.py --check-links

# --- museloop Dojo AG-UI 轨迹（#1116）---------------------------------------
# 见 examples/ag-ui/museloop-dojo/README.md 的「录制轨迹与漂移检查」。
AGUI_TOOLS := examples/ag-ui/museloop-dojo/tools
AGUI_TRACE := examples/ag-ui/museloop-dojo/trace/museloop-dojo-trace.ndjson
AGUI_NODE_DIR := examples/ag-ui/ag-ui-stock-client-live
RECORD_PORT ?= 19899
# 发布路径的检查只用标准库，所以发布工作流用裸 `python`（AGUI_PY=python）跑，不用 uv。
AGUI_PY ?= uv run python

# 从一次真实 Claude Code 运行录制发布用的轨迹。仅限本机：需要 PATH 上已登录的
# `claude` 和干净的检出，会跑两段很短的 haiku 会话（花费见 trace/README.md）。
# 在 RECORD_PORT 上起一个独立的 museloop-server（绝不占用 9889）。
record-agui-trace:
	uv run python $(AGUI_TOOLS)/record_trace.py --live --port $(RECORD_PORT) --out $(AGUI_TRACE)

# 一次跑完离线门禁：泄漏规则、Python 侧的第 1 层、node 侧的第 1 层
# （上游的 enforceEvents + verifyEvents，跑离线抓包，有发布轨迹时也跑它），
# 最后把「需要重新录制」的欠账作为警告。
check-agui-trace:
	uv run pytest test/examples/test_museloop_dojo_trace_leaks.py test/examples/test_museloop_dojo_trace_replay.py test/examples/test_museloop_dojo_trace_recorder.py -q --no-cov
	@if [ ! -d $(AGUI_NODE_DIR)/node_modules ]; then \
		echo "check-agui-trace: 请先在 $(AGUI_NODE_DIR) 里跑 'npm ci'（node 那条线需要固定版本的 @ag-ui/client）" >&2; \
		exit 1; \
	fi
	@set -e; scratch="$$(mktemp -d)"; trap 'rm -rf "$$scratch"' EXIT; \
	uv run python $(AGUI_TOOLS)/record_trace.py --offline --emit "$$scratch/offline.ndjson"; \
	if [ -f $(AGUI_TRACE) ]; then published=$(AGUI_TRACE); else published=; fi; \
	node $(AGUI_NODE_DIR)/verify-trace.mjs "$$scratch/offline.ndjson" $$published
	uv run python $(AGUI_TOOLS)/record_trace.py --check-debt --warn

# 发布路径的检查：发布轨迹缺失、或录制时的结构已过期时阻塞。
# 不需要服务，也不需要凭据。
check-agui-trace-release:
	$(AGUI_PY) $(AGUI_TOOLS)/record_trace.py --check-debt
