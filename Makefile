#!/usr/bin/env make -f
# museloop —— 维护类目标。
#
# 离线固化上游 MCP Apps 构建器技能（modelcontextprotocol/ext-apps），
# 见 skills/vendor/ext-apps/README.md。

.PHONY: refresh-ext-apps-skills check-ext-apps-skills

# 从固定 tag 重新固化 ext-apps 构建器技能，并重写 NOTICE。
# 要跟到更新的上游版本，先改 scripts/vendor_ext_apps_skills.py 里的
# PINNED_REF/PINNED_SHA，再跑这个目标。
refresh-ext-apps-skills:
	uv run python scripts/vendor_ext_apps_skills.py

# 校验磁盘上的固化副本仍与固定版本一致（CI / pre-commit 用）。
# 退出码 0 = 一致，1 = 漂移，2 = 需要联网无法校验。
check-ext-apps-skills:
	uv run python scripts/vendor_ext_apps_skills.py --check
