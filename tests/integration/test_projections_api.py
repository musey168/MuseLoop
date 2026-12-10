"""P0-064、P0-056：常驻状态服务的只读投影、写入路由、健康检查与事件推送。

集成层连真身：真 SQLite 临时库、真 FastAPI 应用、真 HTTP 请求（ADR-0001）。
不写桩后端替代真身。
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "src"))

from museloop.api.projections import 建投影路由  # noqa: E402
from museloop.adapters.db.connection import open_db  # noqa: E402
from museloop.adapters.db.migrator import migrate  # noqa: E402
from museloop.domain.ids import new_id  # noqa: E402
from museloop.domain.time import now_ms  # noqa: E402
from museloop.events.store import EventStore  # noqa: E402


@pytest.fixture()
def 服务(tmp_path: Path):
    """真起一个 FastAPI 应用，后面接真 SQLite 临时库。"""
    库路径 = tmp_path / "museloop.db"
    建库连接 = open_db(库路径)
    migrate(建库连接, 库路径)
    建库连接.close()

    def 连接供值():
        """每次请求开一条新连接：SQLite 连接不跨线程共用。"""
        return open_db(库路径)

    应用 = FastAPI()
    应用.include_router(建投影路由(连接供值))
    客户端 = TestClient(应用)
    yield 客户端, 库路径
    客户端.close()


def 追加事件(库路径: Path, 事件类型: str, 聚合根: str, 聚合号: str, 载荷: dict | None = None) -> None:
    """往真库里追加一条事件。"""
    连接 = open_db(库路径)
    try:
        EventStore(连接).append(
            event_type=事件类型,
            aggregate_type=聚合根,
            aggregate_id=聚合号,
            payload=载荷 or {},
        )
    finally:
        连接.close()


def test_健康检查返回200(服务) -> None:
    """P0-056：健康检查返回 200，带版本与依赖可用性。"""
    客户端, _ = 服务

    响应 = 客户端.get("/api/health")

    assert 响应.status_code == 200
    assert 响应.json()["状态"] == "正常"
    assert 响应.json()["数据库"] == "可用"


def test_根路径返回只读投影(服务) -> None:
    """P0-064：根路径返回只读投影总览。"""
    客户端, 库路径 = 服务
    追加事件(库路径, "目标.创建", "目标", new_id())
    追加事件(库路径, "任务.创建", "任务", new_id())

    响应 = 客户端.get("/api/root")

    assert 响应.status_code == 200
    体 = 响应.json()
    assert 体["计数"]["目标"] == 1
    assert 体["计数"]["待办"] == 1


def test_按聚合根读只读投影(服务) -> None:
    """按聚合根读投影，条目里有重放出来的状态。"""
    客户端, 库路径 = 服务
    任务号 = new_id()
    追加事件(库路径, "任务.创建", "任务", 任务号)
    追加事件(库路径, "任务.认领", "任务", 任务号)

    响应 = 客户端.get("/api/projections/任务")

    assert 响应.status_code == 200
    条目 = 响应.json()["条目"]
    assert len(条目) == 1
    assert 条目[0]["聚合号"] == 任务号
    assert 条目[0]["状态"] == "进行中"


def test_投影由事件流重放得出(服务) -> None:
    """P0-038：投影是事件流重放出来的，跟权威事件流对得上。"""
    客户端, 库路径 = 服务
    任务号 = new_id()
    追加事件(库路径, "任务.创建", "任务", 任务号, {"标题": "写一篇文档"})
    追加事件(库路径, "任务.认领", "任务", 任务号, {"智能体": "智能体一"})

    响应 = 客户端.get("/api/projections/任务")

    assert 响应.status_code == 200
    条目 = 响应.json()["条目"]
    assert len(条目) == 1
    投影 = 条目[0]
    assert 投影["状态"] == "进行中"
    # 版本号是已应用的事件条数：创建 + 认领 = 2
    assert 投影["版本"] == 2
    assert 投影["最近事件类型"] == "任务.认领"


def test_写入后投影跟着变(服务) -> None:
    """写入走路由，投影跟着重放出新状态。"""
    客户端, _ = 服务
    任务号 = new_id()

    写入 = 客户端.post(
        "/api/events",
        json={
            "事件类型": "任务.创建",
            "聚合根": "任务",
            "聚合号": 任务号,
            "计划版本号": 0,
            "载荷": {"标题": "写一篇文档"},
        },
    )
    assert 写入.status_code == 201

    响应 = 客户端.get("/api/projections/任务")
    条目 = 响应.json()["条目"]
    assert len(条目) == 1
    assert 条目[0]["聚合号"] == 任务号
    assert 条目[0]["状态"] == "待认领"
    assert 条目[0]["版本"] == 1


def test_写入需带准确的计划版本号(服务) -> None:
    """P0-064：写入带对版本号就成，版本数随之加一。"""
    客户端, _ = 服务

    响应 = 客户端.post(
        "/api/events",
        json={
            "事件类型": "任务.创建",
            "聚合根": "任务",
            "聚合号": new_id(),
            "计划版本号": 0,
            "载荷": {"标题": "写一件事"},
        },
    )

    assert 响应.status_code == 201
    assert 响应.json()["版本"] == 1


def test_版本不符的写入被拒(服务) -> None:
    """P0-064：版本号不符则拒绝，并说明当前版本。"""
    客户端, _ = 服务

    响应 = 客户端.post(
        "/api/events",
        json={
            "事件类型": "任务.创建",
            "聚合根": "任务",
            "聚合号": new_id(),
            "计划版本号": 7,
            "载荷": {},
        },
    )

    assert 响应.status_code == 409
    体 = 响应.json()
    assert 体["错误码"] == "计划版本不符"
    assert "当前版本是 0" in 体["说明"]


def test_租约移交后旧持有者写入被拒(服务) -> None:
    """P0-038：租约移交后，旧持有者写入被拒。"""
    客户端, 库路径 = 服务
    任务号 = new_id()
    追加事件(库路径, "任务.创建", "任务", 任务号)
    追加事件(
        库路径,
        "租约.获取",
        "租约",
        "租约甲",
        {"任务号": 任务号, "令牌": "旧令牌", "持有者": "智能体一"},
    )
    追加事件(
        库路径,
        "租约.移交",
        "租约",
        "租约甲",
        {"任务号": 任务号, "令牌": "新令牌", "持有者": "智能体二"},
    )

    响应 = 客户端.post(
        "/api/events",
        json={
            "事件类型": "任务.提交",
            "聚合根": "任务",
            "聚合号": 任务号,
            "计划版本号": 1,
            "载荷": {},
            "租约令牌": "旧令牌",
        },
    )

    assert 响应.status_code == 409
    assert 响应.json()["错误码"] == "租约已移交"


def test_租约不在时先报租约错(服务) -> None:
    """租约没了就报租约错，别让版本号把真正原因盖住。"""
    客户端, 库路径 = 服务
    任务号 = new_id()
    追加事件(库路径, "任务.创建", "任务", 任务号)
    追加事件(
        库路径,
        "租约.获取",
        "租约",
        "租约甲",
        {"任务号": 任务号, "令牌": "旧令牌", "持有者": "智能体一"},
    )
    追加事件(
        库路径,
        "租约.移交",
        "租约",
        "租约甲",
        {"任务号": 任务号, "令牌": "新令牌", "持有者": "智能体二"},
    )

    响应 = 客户端.post(
        "/api/events",
        json={
            "事件类型": "任务.提交",
            "聚合根": "任务",
            "聚合号": 任务号,
            "计划版本号": 99,
            "载荷": {},
            "租约令牌": "旧令牌",
        },
    )

    assert 响应.status_code == 409
    assert 响应.json()["错误码"] == "租约已移交"


def test_新持有者写入放行(服务) -> None:
    """租约移交后，新持有者带对令牌就放行。"""
    客户端, 库路径 = 服务
    任务号 = new_id()
    追加事件(库路径, "任务.创建", "任务", 任务号)
    追加事件(
        库路径,
        "租约.获取",
        "租约",
        "租约甲",
        {"任务号": 任务号, "令牌": "旧令牌", "持有者": "智能体一"},
    )
    追加事件(
        库路径,
        "租约.移交",
        "租约",
        "租约甲",
        {"任务号": 任务号, "令牌": "新令牌", "持有者": "智能体二"},
    )

    响应 = 客户端.post(
        "/api/events",
        json={
            "事件类型": "任务.提交",
            "聚合根": "任务",
            "聚合号": 任务号,
            "计划版本号": 1,
            "载荷": {},
            "租约令牌": "新令牌",
        },
    )

    assert 响应.status_code == 201


def test_只读模式下写入被拒(服务) -> None:
    """``museloop serve --只读``：写入一律拒绝。"""
    from fastapi import FastAPI

    客户端, 库路径 = 服务
    应用 = FastAPI()
    应用.include_router(建投影路由(lambda: open_db(库路径), 只读=True))
    只读客户端 = TestClient(应用)
    try:
        响应 = 只读客户端.post(
            "/api/events",
            json={
                "事件类型": "任务.创建",
                "聚合根": "任务",
                "聚合号": new_id(),
                "计划版本号": 0,
                "载荷": {},
            },
        )
    finally:
        只读客户端.close()

    assert 响应.status_code == 403
    assert 响应.json()["错误码"] == "只读模式"


def test_推广缺评审证据被拒(服务) -> None:
    """P0-038：推广要评审证据，没证据就拒。"""
    客户端, 库路径 = 服务
    运行号 = new_id()
    追加事件(库路径, "流程运行.启动", "流程运行", 运行号)

    响应 = 客户端.post(
        "/api/events",
        json={
            "事件类型": "流程运行.推广",
            "聚合根": "流程运行",
            "聚合号": 运行号,
            "计划版本号": 1,
            "载荷": {},
            "评审证据": [],
        },
    )

    assert 响应.status_code == 409
    assert 响应.json()["错误码"] == "缺评审证据"


def test_推广带通过的评审证据放行(服务) -> None:
    """P0-038：评审证据通过了，推广才放行。"""
    客户端, 库路径 = 服务
    运行号 = new_id()
    证据号 = new_id()
    追加事件(库路径, "流程运行.启动", "流程运行", 运行号)
    连接 = open_db(库路径)
    try:
        连接.execute(
            "INSERT INTO evidence (id, kind, statement, verification_status, "
            "created_at, updated_at) VALUES (?, '结论', '跑通了', '通过', ?, ?)",
            (证据号, now_ms(), now_ms()),
        )
    finally:
        连接.close()

    响应 = 客户端.post(
        "/api/events",
        json={
            "事件类型": "流程运行.推广",
            "聚合根": "流程运行",
            "聚合号": 运行号,
            "计划版本号": 1,
            "载荷": {},
            "评审证据": [证据号],
        },
    )

    assert 响应.status_code == 201


def test_事件接口持续推送事件(服务) -> None:
    """P0-056：事件接口能持续推送事件（SSE）。"""
    客户端, 库路径 = 服务
    追加事件(库路径, "任务.创建", "任务", new_id())

    with 客户端.stream("GET", "/api/events") as 流:
        assert 流.status_code == 200
        assert 流.headers["content-type"].startswith("text/event-stream")
        收到 = ""
        for 块 in 流.iter_text():
            收到 += 块
            if "data:" in 收到:
                break

    assert "data:" in 收到
    数据行 = [行 for 行 in 收到.splitlines() if 行.startswith("data:")][0]
    事件 = json.loads(数据行[len("data:"):].strip())
    assert 事件["事件类型"] == "任务.创建"
    assert 事件["聚合根"] == "任务"


def test_事件接口支持续读(服务) -> None:
    """带顺序号续读，只推后面的事件。"""
    客户端, 库路径 = 服务
    追加事件(库路径, "任务.创建", "任务", new_id())
    追加事件(库路径, "任务.认领", "任务", new_id())

    with 客户端.stream("GET", "/api/events", params={"自序号": 1}) as 流:
        收到 = ""
        for 块 in 流.iter_text():
            收到 += 块
            if 收到.count("data:") >= 1:
                break

    数据行 = [行 for 行 in 收到.splitlines() if 行.startswith("data:")]
    assert len(数据行) == 1
    事件 = json.loads(数据行[0][len("data:"):].strip())
    assert 事件["序号"] == 2


def test_按序号读事件(服务) -> None:
    """按顺序号读一条事件。"""
    客户端, 库路径 = 服务
    追加事件(库路径, "任务.创建", "任务", new_id())

    响应 = 客户端.get("/api/events/1")

    assert 响应.status_code == 200
    assert 响应.json()["事件类型"] == "任务.创建"


def test_按序号读不存在的事件返回404(服务) -> None:
    """读不存在的顺序号返回 404。"""
    客户端, _ = 服务

    响应 = 客户端.get("/api/events/999")

    assert 响应.status_code == 404


def test_真起后端健康检查与根路径(服务) -> None:
    """真起 uvicorn 后端：健康检查 200，根路径返回只读投影。

    走真 socket、真 HTTP 客户端，不走 TestClient 的内存通道。
    """
    import socket
    import threading
    import time

    import httpx
    import uvicorn

    客户端, 库路径 = 服务

    with socket.socket() as 探测:
        探测.bind(("127.0.0.1", 0))
        端口 = 探测.getsockname()[1]

    应用 = FastAPI()
    应用.include_router(建投影路由(lambda: open_db(库路径)))
    配置 = uvicorn.Config(应用, host="127.0.0.1", port=端口, log_level="warning")
    后端 = uvicorn.Server(配置)
    线程 = threading.Thread(target=后端.run, daemon=True)
    线程.start()
    try:
        截止 = time.time() + 10
        while not 后端.started and time.time() < 截止:
            time.sleep(0.05)
        assert 后端.started, "后端没起来"

        with httpx.Client(base_url="http://127.0.0.1:{}".format(端口), timeout=10) as 真客户端:
            健康 = 真客户端.get("/api/health")
            根路径 = 真客户端.get("/api/root")
    finally:
        后端.should_exit = True
        线程.join(timeout=10)

    assert 健康.status_code == 200
    assert 健康.json()["状态"] == "正常"
    assert 根路径.status_code == 200
    assert "计数" in 根路径.json()


def test_真起后端持续推送事件(服务) -> None:
    """真起 uvicorn 后端：SSE 连上后，新事件持续推过来。"""
    import socket
    import threading
    import time

    import httpx
    import uvicorn

    客户端, 库路径 = 服务

    with socket.socket() as 探测:
        探测.bind(("127.0.0.1", 0))
        端口 = 探测.getsockname()[1]

    应用 = FastAPI()
    应用.include_router(建投影路由(lambda: open_db(库路径)))
    配置 = uvicorn.Config(应用, host="127.0.0.1", port=端口, log_level="warning")
    后端 = uvicorn.Server(配置)
    线程 = threading.Thread(target=后端.run, daemon=True)
    线程.start()
    try:
        截止 = time.time() + 10
        while not 后端.started and time.time() < 截止:
            time.sleep(0.05)
        assert 后端.started, "后端没起来"

        with httpx.Client(
            base_url="http://127.0.0.1:{}".format(端口), timeout=10
        ) as 真客户端:
            with 真客户端.stream("GET", "/api/events") as 流:
                assert 流.status_code == 200
                assert 流.headers["content-type"].startswith("text/event-stream")

                # SSE 是长连接：``iter_text`` 会等整个响应体结束，SSE 不结束，
                # 所以只能按行读（``iter_lines``）。追加事件要另起线程，
                # 不然主线程堵在读行上，事件没人写。
                数据行 = None
                def 写事件():
                    time.sleep(0.3)
                    追加事件(库路径, "任务.创建", "任务", new_id())

                写线程 = threading.Thread(target=写事件, daemon=True)
                写线程.start()
                for 行 in 流.iter_lines():
                    if 行.startswith("data:"):
                        数据行 = 行
                        break
                写线程.join(timeout=5)
    finally:
        后端.should_exit = True
        线程.join(timeout=10)

    assert 数据行 is not None, "没收到事件推送"
    事件 = json.loads(数据行[len("data:"):].strip())
    assert 事件["事件类型"] == "任务.创建"


def test_真起后端续读只推新事件(服务) -> None:
    """真起 uvicorn 后端：带 ``自序号`` 续读，只推之后的新事件。"""
    import socket
    import threading
    import time

    import httpx
    import uvicorn

    客户端, 库路径 = 服务
    追加事件(库路径, "任务.创建", "任务", new_id())

    with socket.socket() as 探测:
        探测.bind(("127.0.0.1", 0))
        端口 = 探测.getsockname()[1]

    应用 = FastAPI()
    应用.include_router(建投影路由(lambda: open_db(库路径)))
    配置 = uvicorn.Config(应用, host="127.0.0.1", port=端口, log_level="warning")
    后端 = uvicorn.Server(配置)
    线程 = threading.Thread(target=后端.run, daemon=True)
    线程.start()
    try:
        截止 = time.time() + 10
        while not 后端.started and time.time() < 截止:
            time.sleep(0.05)
        assert 后端.started, "后端没起来"

        def 写事件():
            time.sleep(0.3)
            追加事件(库路径, "任务.结算", "任务", new_id())

        with httpx.Client(
            base_url="http://127.0.0.1:{}".format(端口), timeout=10
        ) as 真客户端:
            写线程 = threading.Thread(target=写事件, daemon=True)
            写线程.start()
            with 真客户端.stream(
                "GET", "/api/events", params={"自序号": 1}
            ) as 流:
                数据行 = None
                for 行 in 流.iter_lines():
                    if 行.startswith("data:"):
                        数据行 = 行
                        break
            写线程.join(timeout=5)
    finally:
        后端.should_exit = True
        线程.join(timeout=10)

    assert 数据行 is not None, "没收到续读事件"
    事件 = json.loads(数据行[len("data:"):].strip())
    assert 事件["事件类型"] == "任务.结算"
    assert 事件["序号"] == 2
