"""集成层测试的公共设置。

集成层连真身：真 SQLite 临时库、真 herdr-core、真 codex，不写桩后端（ADR-0001）。

``features`` 与 ``verification_runs`` 两张表的建表语句归 T02（``src/museloop/adapters/db/``），
本票不自己写 CREATE TABLE。
"""

import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "src"))
