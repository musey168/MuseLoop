"""单元层测试的公共设置。

pyproject.toml 归 T03 管，pytest 的 ``pythonpath`` 配置还没落地，
这里先把 ``src`` 挂上，保证 ``import museloop`` 能用。
"""

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "src"))


@pytest.fixture()
def 安全上下文(conn):
    """安全上下文：真 SQLite 临时库上的令牌、审计、指标、设置、工具白名单。"""
    from museloop.core.security.context import SecurityContext

    return SecurityContext.from_connection(conn)
