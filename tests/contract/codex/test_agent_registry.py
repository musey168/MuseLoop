"""P0-026、P0-027、P1-004：智能体注册与绑定、宿主类型解析、能力与游标。

智能体状态落在真 SQLite 临时库（ADR-0003），不落文件、不用桩后端。
"""

from __future__ import annotations

import json

import pytest

from museloop.adapters.codex.agent import (
    智能体已存在,
    智能体未知,
    绑定冲突,
    开智能体目录,
)
from museloop.adapters.codex.contract import (
    ProviderRegistry,
    宿主类型未知,
    宿主类型歧义,
)

pytestmark = pytest.mark.contract


@pytest.fixture
def 目录(tmp_path, 登记簿):
    """一个真 SQLite 临时库上的智能体目录。"""
    return 开智能体目录(tmp_path / "museloop.db", 登记簿)


# --- P0-026：注册智能体，把宿主会话绑到智能体上 ---


def test_P0_026_注册后目录可见(目录):
    条目 = 目录.登记("主力", "codex", "会话-1")
    assert [项.名字 for 项 in 目录.列出()] == ["主力"]
    assert 条目.宿主类型 == "codex"
    assert 条目.状态 == "待命"


def test_P0_026_绑定后按会话号能解析到同一目标(目录):
    条目 = 目录.登记("主力", "codex", "会话-1")
    解析 = 目录.解析会话("会话-1")
    assert 解析.编号 == 条目.编号
    assert 解析.名字 == "主力"
    assert 解析.会话号 == "会话-1"


def test_P0_026_注册后状态落在真库里(目录):
    """状态落单一 SQLite 库（ADR-0003），并且追加了事件。"""
    目录.登记("主力", "codex", "会话-1")
    行 = 目录.连接.execute("SELECT * FROM agents").fetchall()
    assert len(行) == 1
    assert 行[0]["name"] == "主力"
    assert 行[0]["host_type"] == "codex"
    assert 行[0]["session_id"] == "会话-1"

    事件 = 目录.连接.execute("SELECT * FROM events").fetchall()
    assert any(项["event_type"] == "智能体.注册" for 项 in 事件)


def test_P0_026_同名智能体被拒(目录):
    目录.登记("主力", "codex", "会话-1")
    with pytest.raises(智能体已存在):
        目录.登记("主力", "codex", "会话-2")


def test_P0_026_一个会话绑两个智能体被拒(目录):
    目录.登记("主力", "codex", "会话-1")
    with pytest.raises(绑定冲突):
        目录.登记("副手", "codex", "会话-1")


def test_P0_026_查不到智能体时报错(目录):
    with pytest.raises(智能体未知):
        目录.解析会话("没绑过的会话")


def test_P0_026_解绑后不再解析得到(目录):
    目录.登记("主力", "codex", "会话-1")
    目录.解绑("会话-1")
    with pytest.raises(智能体未知):
        目录.解析会话("会话-1")


# --- P0-027：通用 worker 桥接与宿主类型解析 ---


def test_P0_027_能列出全部宿主类型(目录):
    标识 = [项.标识 for 项 in 目录.宿主类型目录()]
    assert "codex" in 标识
    assert "manual" in 标识
    assert "other-agent" in 标识


def test_P0_027_歧义输入被拒(tmp_path):
    """两个宿主类型共享前缀时，前缀输入必须被拒。"""
    from museloop.adapters.codex.contract import ProviderInfo

    class 试验助手:
        def __init__(self, 宿主: str) -> None:
            self.宿主 = 宿主

        def 登记信息(self) -> ProviderInfo:
            return ProviderInfo(名称="试验", 二进制=self.宿主, 是否已安装=False)

        def 宿主类型(self) -> str:
            return self.宿主

        def 工具落地(self, 工具, 允许):
            raise NotImplementedError

        def 投递MCP(self, 服务名, 命令=(), 环境变量=None, 地址=None):
            raise NotImplementedError

        def 生成激活包(self, 工作目录):
            raise NotImplementedError

        def 能力探测(self):
            return {}

    多家簿 = ProviderRegistry()
    多家簿.register(试验助手("trial-a"))
    多家簿.register(试验助手("trial-b"))
    多家目录 = 开智能体目录(tmp_path / "museloop.db", 多家簿)

    with pytest.raises(宿主类型歧义):
        多家目录.解析宿主类型("trial")
    with pytest.raises(宿主类型未知):
        多家目录.解析宿主类型("根本不存在的助手")


def test_P0_027_按前缀能解析出唯一宿主类型(目录):
    assert 目录.解析宿主类型("cod") == "codex"
    assert 目录.解析宿主类型("codex") == "codex"
    assert 目录.解析宿主类型("codex-cli") == "codex"


def test_P0_027_通用worker桥接可见但不可登记(目录):
    from museloop.adapters.codex.agent import 通用worker桥接

    桥接 = 通用worker桥接("manual")
    assert 桥接 is not None
    assert 桥接.标识 == "manual"
    assert 桥接.可登记 is False
    assert 通用worker桥接("压根没有的桥接") is None


# --- P1-004：探测宿主能力，用执行器跑并读会话游标 ---


def test_P1_004_能力缺失时判定降级(codex):
    能力 = codex.能力探测()
    assert 能力["非交互执行"] is True
    assert 能力["事件流抽取"] is True
    降级 = 能力.判定降级(("非交互执行", "根本不存在的能力"))
    assert 降级 == ["根本不存在的能力"]


def test_P1_004_游标能续读会话(codex):
    """真跑一轮 codex，再从 rollout 游标续读。"""
    结果 = codex.执行("只回答两个字：收到", 超时秒=300)
    assert 结果.退出码 == 0, 结果.失败原因
    会话号 = 结果.会话号
    assert 会话号

    路径 = codex.找rollout(会话号)
    if 路径 is None:
        pytest.skip("本机没落 rollout 文件，续读没得测")
    事件, 游标 = codex.读rollout(路径, 0)
    assert 游标 > 0
    assert any(项.get("type") == "session_meta" for 项 in 事件)
    assert codex.rollout最终答复(事件) is not None

    续读, 新游标 = codex.读rollout(路径, 游标)
    assert 新游标 == 游标, "读到末尾，游标不该往前跳"
    assert 续读 == []

    半截, 半截游标 = codex.读rollout(路径, 游标 // 2)
    assert 半截游标 == 游标
    assert 半截, "从中间续读应该拿到事件"
    assert json.dumps(半截[0], ensure_ascii=False)


def test_P1_004_游标续读能拿到最终答复(codex):
    结果 = codex.执行("只回答三个字：已收到", 超时秒=300)
    assert 结果.退出码 == 0, 结果.失败原因
    路径 = codex.找rollout(结果.会话号)
    if 路径 is None:
        pytest.skip("本机没落 rollout 文件，续读没得测")
    事件, _ = codex.读rollout(路径, 0)
    答复 = codex.rollout最终答复(事件)
    assert 答复 is not None
    assert "已收到" in 答复
