"""P0-022 ~ P0-025：登记、行为契约、工具白名单、MCP 投递。

P0-023 的关键证据：新增一家编程助手只实现契约里的挂载点，
不改 Codex 的任何代码，也能通过同一套契约测试。
"""

from __future__ import annotations

import json

import pytest

from museloop.adapters.codex.contract import (
    McpDelivery,
    ProviderInfo,
    ProviderRegistry,
    ToolPermission,
    激活包,
    宿主类型未知,
    契约条款表,
)

pytestmark = pytest.mark.contract


# --- P0-022：统一登记各家编程助手及其可用状态 ---


def test_P0_022_登记返回名称二进制与是否已安装(codex):
    信息 = codex.登记信息()
    assert 信息.名称
    assert 信息.二进制 == "codex"
    assert 信息.是否已安装 is True
    assert 信息.版本 and "codex" in 信息.版本.lower()


def test_P0_022_登记簿能列出全部编程助手(登记簿):
    清单 = 登记簿.列出()
    assert len(清单) == 1
    assert 清单[0].二进制 == "codex"


def test_P0_022_未安装的助手照实说未安装():
    """没装的二进制不能报成已安装。"""
    from museloop.adapters.codex.codex import CodexProvider

    信息 = CodexProvider(二进制="codex-肯定不存在-t06").登记信息()
    assert 信息.是否已安装 is False
    assert 信息.版本 is None


# --- P0-023：约定所有编程助手共同遵守的行为契约 ---


class 试验助手:
    """一家新编程助手：只实现契约里的六个挂载点，不碰 Codex 的代码。"""

    名称 = "试验助手"
    宿主 = "trial"

    def 登记信息(self) -> ProviderInfo:
        return ProviderInfo(名称=self.名称, 二进制="trial", 是否已安装=False)

    def 宿主类型(self) -> str:
        return self.宿主

    def 工具落地(self, 工具: str, 允许: bool) -> ToolPermission:
        return ToolPermission(
            工具=工具,
            助手=self.宿主,
            允许=允许,
            落地方式="--trial-allow" if 允许 else "--trial-deny",
        )

    def 投递MCP(
        self,
        服务名: str,
        命令: tuple[str, ...] = (),
        环境变量: dict[str, str] | None = None,
        地址: str | None = None,
    ) -> McpDelivery:
        return McpDelivery(
            助手=self.宿主,
            服务名=服务名,
            落地方式="--trial-mcp {}".format(服务名),
        )

    def 生成激活包(self, 工作目录: str) -> 激活包:
        return 激活包(宿主类型=self.宿主, 命令=("trial",), 工作目录=工作目录)

    def 能力探测(self) -> dict[str, bool]:
        return {"基本": True}


def test_P0_023_新增一家助手只实现挂载点就过契约():
    """P0-023：新增一家助手只实现挂载点即可通过契约测试。"""
    新簿 = ProviderRegistry()
    新簿.register(试验助手())

    # 登记信息
    清单 = 新簿.列出()
    assert [信息.名称 for 信息 in 清单] == ["试验助手"]
    assert 清单[0].二进制 == "trial"
    assert 清单[0].是否已安装 is False

    # 宿主类型
    assert 新簿.取("trial").宿主类型() == "trial"

    # 工具落地
    落地 = 新簿.取("trial").工具落地("shell", False)
    assert 落地.允许 is False
    assert 落地.落地方式 == "--trial-deny"

    # 投递 MCP
    投递 = 新簿.取("trial").投递MCP("探针", 命令=("echo",))
    assert 投递.服务名 == "探针"

    # 生成激活包
    包 = 新簿.取("trial").生成激活包("/tmp")
    assert 包.可见 is True
    assert 包.命令 == ("trial",)

    # 能力探测
    assert 新簿.取("trial").能力探测() == {"基本": True}

    # 宿主类型目录里两家助手都在
    标识 = [项.标识 for 项 in 新簿.宿主类型目录()]
    assert "trial" in 标识


def test_P0_023_两家助手能在同一个登记簿里并存():
    """多宿主扩展点：登记簿能同时管多家助手。"""
    新簿 = ProviderRegistry()
    新簿.register(试验助手())
    from museloop.adapters.codex.codex import CodexProvider

    新簿.register(CodexProvider(), 别名=("codex-cli",))
    assert {信息.名称 for 信息 in 新簿.列出()} == {"试验助手", "Codex CLI"}
    assert 新簿.取("codex-cli").宿主类型() == "codex"


def test_P0_023_契约条款表覆盖全部挂载点():
    条款 = [名 for 名, _ in 契约条款表()]
    assert set(条款) == {
        "登记信息",
        "宿主类型",
        "工具落地",
        "投递MCP",
        "生成激活包",
        "能力探测",
    }


def test_P0_023_未知宿主类型被拒(登记簿):
    with pytest.raises(宿主类型未知):
        登记簿.取("根本没这家助手")


# --- P0-024：把允许用哪些工具翻译成各家助手的落地方式 ---


def test_P0_024_每家助手的工具权限差异都能查到落地结果(codex):
    """允许与拒绝两条都能查到落地方式，且两者不一样。"""
    允许 = codex.工具落地("shell_tool", True)
    拒绝 = codex.工具落地("shell_tool", False)
    assert 允许.允许 is True
    assert 拒绝.允许 is False
    assert 拒绝.可落地 is True
    assert "--disable shell_tool" in 拒绝.落地方式
    assert list(拒绝.参数) == ["--disable", "shell_tool"]
    assert 允许.落地方式 != 拒绝.落地方式


def test_P0_024_落地参数真能被codex接受(codex):
    """落地方式产出的参数，codex 真能吃下去。"""
    import subprocess

    拒绝 = codex.工具落地("shell_tool", False)
    完 = subprocess.run(
        ["codex", "doctor", "--json", *拒绝.参数],
        capture_output=True,
        text=True,
        timeout=90,
        stdin=subprocess.DEVNULL,
    )
    assert 完.returncode == 0, 完.stderr
    诊断 = json.loads(完.stdout)
    功能名 = 诊断["checks"]["config.load"]["details"]["enabled feature flags"]
    assert "shell_tool" not in 功能名, "参数没真把 shell_tool 关掉"


def test_P0_024_没开关的工具照实说关不掉(codex):
    """`apply_patch` 在 Codex 侧没有开关，不能假装关上了。"""
    拒绝 = codex.工具落地("apply_patch", False)
    assert 拒绝.允许 is False
    assert 拒绝.可落地 is False
    assert "关不掉" in 拒绝.落地方式
    assert list(拒绝.参数) == []


def test_P0_024_能关掉的内置工具清单与codex实况一致(codex):
    """实测 0.175.0：只有这四个内置功能名真能关掉，其余都关不掉。

    `unified_exec` 接受 `--disable` 但关不掉（仍在 enabled feature flags 里），
    `apply_patch` 直接被 codex 拒掉。这两条都不能当成「关上了」。
    """
    import subprocess

    def _关掉后还在吗(功能名: str) -> bool:
        完 = subprocess.run(
            ["codex", "doctor", "--json", "--disable", 功能名],
            capture_output=True,
            text=True,
            timeout=90,
            stdin=subprocess.DEVNULL,
        )
        assert 完.returncode == 0, 完.stderr
        诊断 = json.loads(完.stdout)
        名单 = 诊断["checks"]["config.load"]["details"]["enabled feature flags"]
        return 功能名 in 名单

    关得掉的 = ("shell_tool", "view_image", "sleep_tool", "unified_exec_tty")
    for 功能名 in 关得掉的:
        assert not _关掉后还在吗(功能名), "{} 应当能关掉".format(功能名)
        落地 = codex.工具落地(功能名, False)
        assert 落地.可落地 is True
        assert list(落地.参数) == ["--disable", 功能名]

    # 实测：`unified_exec` 接受 --disable，但实际关不掉。
    assert _关掉后还在吗("unified_exec")
    # 实测：`apply_patch` 连 --disable 都不认。
    落地 = codex.工具落地("apply_patch", False)
    assert 落地.可落地 is False


def test_P0_024_mcp工具白名单落到codex配置键(codex):
    允许 = codex.工具落地("mcp__probe__probe_echo", True)
    拒绝 = codex.工具落地("mcp__probe__probe_echo", False)
    assert "mcp_servers.probe" in 允许.落地方式
    assert "enabled_tools" in 允许.落地方式
    assert "disabled_tools" in 拒绝.落地方式
    assert list(允许.参数) == [
        "-c",
        'mcp_servers.probe.enabled_tools=["probe_echo"]',
    ]


def test_P0_024_web_search走配置项(codex):
    """web_search 在 Codex 侧是配置项，不是功能名。"""
    拒绝 = codex.工具落地("web_search", False)
    assert list(拒绝.参数) == ["-c", "tools.web_search=false"]


# --- P0-025：把编排用的 MCP 配置投递进编程助手 ---


def test_P0_025_投递mcp命令里有json参数(codex):
    投递 = codex.投递MCP("probe", 命令=("/bin/echo", "hi", "there"))
    参数 = dict(投递.参数)
    assert json.loads(参数["args"]) == ["hi", "there"]
    assert 参数["command"] == "/bin/echo"


def test_P0_025_非ascii服务名被拒(codex):
    """实测：服务名带非 ASCII 字符时，工具进不了 codex 的检索索引。"""
    from museloop.adapters.codex.codex import 服务名不合法

    with pytest.raises(服务名不合法):
        codex.投递MCP("探针", 命令=("/bin/echo", "hi"))


def test_P0_025_编程助手里能看到编排用的mcp服务并能连通(codex, 临时目录):
    """P0-025：真起一个 codex 进程，MCP 服务看得见也连得通。"""
    服务脚本 = 临时目录 / "probe_service.py"
    服务脚本.write_text(
        "\n".join(
            [
                "import json, sys",
                "for line in sys.stdin:",
                "    line = line.strip()",
                "    if not line:",
                "        continue",
                "    msg = json.loads(line)",
                "    method = msg.get('method')",
                "    if method == 'initialize':",
                "        out = {'jsonrpc': '2.0', 'id': msg['id'], 'result': {'protocolVersion': '2024-11-05', 'capabilities': {'tools': {}}, 'serverInfo': {'name': 'probe', 'version': '0.1.0'}}}",
                "    elif method == 'tools/list':",
                "        out = {'jsonrpc': '2.0', 'id': msg['id'], 'result': {'tools': [{'name': 'probe_echo', 'description': 'echo the input text', 'inputSchema': {'type': 'object', 'properties': {'text': {'type': 'string'}}}}]}}",
                "    elif method == 'tools/call':",
                "        out = {'jsonrpc': '2.0', 'id': msg['id'], 'result': {'content': [{'type': 'text', 'text': '回声:' + str(msg['params']['arguments'].get('text', ''))}]}}",
                "    else:",
                "        continue",
                "    sys.stdout.write(json.dumps(out) + '\\n')",
                "    sys.stdout.flush()",
            ]
        ),
        encoding="utf-8",
    )
    import sys

    投递 = codex.投递MCP("probe", 命令=(sys.executable, str(服务脚本)))
    assert "mcp_servers.probe.command" in 投递.落地方式

    结果 = codex.执行(
        "用 probe_echo 工具发一句 hi 并把返回值原样贴出来",
        工作目录=str(临时目录),
        mcp=(投递,),
        超时秒=300,
    )
    assert 结果.退出码 == 0, 结果.失败原因
    assert 结果.最终答复 is not None
    assert "回声:hi" in 结果.最终答复, "MCP 服务没真正连通"
