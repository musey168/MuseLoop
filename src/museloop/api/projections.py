"""常驻状态服务：只读投影与写入路由（P0-064、P0-056）。

装配方式：T04 的 ``api/app.py`` 调 ``建投影路由(连接供值)`` 拿到路由，
再 ``app.include_router(路由)``。库路径由调用方算好传进来 —— 本模块不自己算。

路径口径照 ``docs/规格-接口.md`` 第 2.1 节「健康与事件」：

| 方法 | 路径 | 作用 |
|---|---|---|
| GET | ``/api/health`` | 健康检查，返回 200 与版本、依赖可用性 |
| GET | ``/api/root`` | 只读投影：目标、待办、阻塞项总览 |
| GET | ``/api/events`` | 全局事件推送（SSE），支持续读 |
| GET | ``/api/events/{seq}`` | 按顺序号读一条事件 |
| POST | ``/api/events`` | 写入路由：往权威事件流追加一条事件 |

``POST /api/events`` 规格表里没有单列，它属于「全局事件推送」这一族的写入面，
按这一族最近的一条取的。写入必带准确的计划版本号，版本不符则拒绝。

路径里的占位名用 ASCII（``{seq}`` / ``{aggregate_type}``）：Starlette 的路径
模板只认 ASCII 参数名，中文占位名会被当字面量，路由永远匹配不上。
URL 形状与规格表一致，参数名只影响模板。

鉴权挂载点用 FastAPI 的 ``Depends``：传进来的依赖挂到每条路由上。
T23 的 ``require_capability(...)`` 直接就是这种依赖。
"""

from __future__ import annotations

import asyncio
import json
import sqlite3
from typing import Any, Callable, Iterator

from fastapi import APIRouter, Depends, Query, Request
from fastapi.responses import JSONResponse, StreamingResponse
from pydantic import BaseModel, Field

from museloop.core.projection.readers import (
    写入器,
    投影读取器,
    sqlite3事件流,
    sqlite3证据检查,
    校验推广,
    校验计划版本,
    校验租约,
    缺评审证据,
    计划版本不符,
    租约已移交,
)
from museloop.events.store import EventStore

连接供值 = Callable[[], sqlite3.Connection]

# SSE 轮询间隔：秒。事件落在单一真相库里，跨进程也能读到。
轮询间隔 = 0.2

# SSE 心跳：空轮询到一定次数发一条注释行，防止中间代理掐断长连接。
心跳间隔 = 15


def _取版本() -> str:
    """取服务版本号。包还没装好就如实说不知道，不编。"""
    try:
        from museloop import __version__

        return str(__version__)
    except Exception:
        return "未知"


def _错误体(错误码: str, 说明: str, 状态码: int) -> JSONResponse:
    """统一的错误体：``{"错误码": ..., "说明": ...}``（规格第 0 节）。"""
    return JSONResponse(
        status_code=状态码,
        content={"错误码": 错误码, "说明": 说明},
    )


class 写入请求(BaseModel):
    """写入路由的请求体。"""

    事件类型: str = Field(..., description="事件类型，形如 `任务.创建`")
    聚合根: str = Field(..., description="聚合根类型，中文，如 `任务`")
    聚合号: str = Field(..., description="聚合根 id")
    计划版本号: int = Field(..., description="写入方看到的当前版本号")
    载荷: dict[str, Any] = Field(default_factory=dict, description="事件载荷")
    租约令牌: str | None = Field(default=None, description="持有租约时的令牌")
    评审证据: list[str] = Field(default_factory=list, description="推广要带的评审证据号")
    会话号: str | None = None
    项目号: str | None = None
    操作者: str = "系统"


class sqlite3写入器:
    """把事件写进权威事件流（``events`` 表，只追加）。

    实现 :class:`museloop.core.projection.readers.写入器` 契约。
    连接由调用方传进来，本类不开库、不算路径。
    """

    def __init__(self, 连接: sqlite3.Connection) -> None:
        self._连接 = 连接

    def publish(
        self,
        event_type: str,
        aggregate_type: str,
        aggregate_id: str,
        payload: dict[str, Any] | None = None,
        session_id: str | None = None,
        project_id: str | None = None,
        actor: str = "系统",
        ts: int | None = None,
        event_id: str | None = None,
    ) -> Any:
        """追加一条事件，返回带 ``seq`` 的事件。"""
        return EventStore(self._连接).append(
            event_type=event_type,
            aggregate_type=aggregate_type,
            aggregate_id=aggregate_id,
            payload=payload,
            session_id=session_id,
            project_id=project_id,
            actor=actor,
            ts=ts,
            event_id=event_id,
        )


def _事件转字典(事件: Any) -> dict[str, Any]:
    """事件转成对外的字典，键名中文。"""
    return {
        "序号": 事件.seq,
        "事件号": 事件.id,
        "事件类型": 事件.event_type,
        "聚合根": 事件.aggregate_type,
        "聚合号": 事件.aggregate_id,
        "载荷": 事件.payload,
        "操作者": 事件.actor,
        "时间": 事件.ts,
        "会话号": 事件.session_id,
        "项目号": 事件.project_id,
    }


def _行转事件字典(行: sqlite3.Row) -> dict[str, Any]:
    """``events`` 表的一行转成对外的字典，键名中文。"""
    载荷 = 行[8]
    if not isinstance(载荷, dict):
        载荷 = json.loads(载荷) if 载荷 else {}
    return {
        "序号": 行[0],
        "事件号": 行[1],
        "事件类型": 行[2],
        "聚合根": 行[3],
        "聚合号": 行[4],
        "载荷": 载荷,
        "操作者": 行[7],
        "时间": 行[9],
        "会话号": 行[5],
        "项目号": 行[6],
    }


def 建投影路由(
    连接供值: 连接供值,
    *,
    鉴权: Callable[..., Any] | None = None,
    写入面: Callable[[sqlite3.Connection], 写入器] | None = None,
    只读: bool = False,
) -> APIRouter:
    """建只读投影与写入路由。

    ``连接供值`` 每次请求时给一条真库连接（调用方管连接生命周期）。
    ``鉴权`` 是给 T23 留的挂载点：FastAPI 依赖形式（如 ``require_capability(...)``），
    挂到每条路由上；不传就是本机无鉴权模式。
    ``写入面`` 默认用真事件库实现，测试与替身可以换掉。
    ``只读`` 为真时只开投影，写入一律拒绝（``museloop serve --只读``）。
    """
    路由 = APIRouter(tags=["投影"])
    依赖 = [Depends(鉴权)] if 鉴权 is not None else []
    造写入面 = 写入面 or sqlite3写入器

    def _连接() -> Iterator[sqlite3.Connection]:
        """每条路由拿一条真库连接，用完就关。

        连接由调用方供，生命周期归本函数管 —— 别把连接泄漏在路由里。
        """
        连接 = 连接供值()
        try:
            yield 连接
        finally:
            连接.close()

    def _读取器(连接: sqlite3.Connection) -> 投影读取器:
        return 投影读取器(sqlite3事件流(连接))

    @路由.get("/api/health", summary="健康检查", dependencies=依赖)
    def 健康检查(连接: sqlite3.Connection = Depends(_连接)) -> dict[str, Any]:
        """健康检查：返回 200 与版本、依赖可用性（P0-056）。"""
        事件数 = int(连接.execute("SELECT COUNT(*) FROM events").fetchone()[0])
        return {
            "状态": "正常",
            "版本": _取版本(),
            "数据库": "可用",
            "事件数": 事件数,
        }

    @路由.get("/api/root", summary="只读投影", dependencies=依赖)
    def 只读投影(连接: sqlite3.Connection = Depends(_连接)) -> dict[str, Any]:
        """根路径返回只读投影：目标、待办、阻塞项总览（P0-064）。"""
        return _读取器(连接).读总览()

    @路由.get(
        "/api/projections/{aggregate_type}",
        summary="按聚合根读只读投影",
        dependencies=依赖,
    )
    def 按聚合根读投影(
        aggregate_type: str,
        连接: sqlite3.Connection = Depends(_连接),
    ) -> JSONResponse:
        """读一个聚合根下所有对象的只读投影。"""
        投影集 = _读取器(连接).重放全部()
        条目 = 投影集.get(aggregate_type)
        if 条目 is None:
            return _错误体(
                "没有这种聚合根",
                "投影里没有聚合根「{}」".format(aggregate_type),
                404,
            )
        return JSONResponse(
            status_code=200,
            content={
                "聚合根": aggregate_type,
                "条目": list(条目.values()),
            },
        )

    @路由.get("/api/events/{seq}", summary="按顺序号读一条事件", dependencies=依赖)
    def 按序号读事件(
        seq: int,
        连接: sqlite3.Connection = Depends(_连接),
    ) -> JSONResponse:
        """按顺序号读一条事件。读不到返回 404。"""
        行 = 连接.execute(
            "SELECT seq, id, event_type, aggregate_type, aggregate_id, session_id, "
            "project_id, actor, payload, ts FROM events WHERE seq = ?",
            (seq,),
        ).fetchone()
        if 行 is None:
            return _错误体("没有这条事件", "顺序号 {} 上没有事件".format(seq), 404)
        return JSONResponse(status_code=200, content=_行转事件字典(行))

    @路由.get("/api/events", summary="全局事件推送", dependencies=依赖)
    async def 事件推送(
        request: Request,
        自序号: int | None = Query(default=None, alias="自序号"),
        since: int | None = Query(default=None),
        session: str | None = Query(default=None),
    ) -> StreamingResponse:
        """全局事件推送（SSE）。支持从指定顺序号续读。"""
        起点 = 自序号 if 自序号 is not None else (since or 0)

        async def 生成器():
            最后序号 = 起点
            空轮数 = 0
            连接 = 连接供值()
            try:
                while True:
                    if await request.is_disconnected():
                        break
                    行列表 = 连接.execute(
                        "SELECT seq, id, event_type, aggregate_type, aggregate_id, "
                        "session_id, project_id, actor, payload, ts FROM events "
                        "WHERE seq > ? ORDER BY seq",
                        (最后序号,),
                    ).fetchall()
                    for 行 in 行列表:
                        最后序号 = 行[0]
                        if session and 行[5] != session:
                            continue
                        yield "id: {}\ndata: {}\n\n".format(
                            行["seq"],
                            json.dumps(_行转事件字典(行), ensure_ascii=False),
                        )
                    if 行列表:
                        空轮数 = 0
                        continue
                    空轮数 += 1
                    if 空轮数 % 心跳间隔 == 0:
                        yield ": 心跳\n\n"
                    await asyncio.sleep(轮询间隔)
            finally:
                连接.close()

        return StreamingResponse(
            生成器(),
            media_type="text/event-stream",
            headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
        )

    @路由.post("/api/events", summary="写入路由", dependencies=依赖)
    def 写入事件(
        请求: 写入请求,
        连接: sqlite3.Connection = Depends(_连接),
    ) -> JSONResponse:
        """写入路由：往权威事件流追加一条事件。

        写入要带准确的计划版本号，版本不符则拒绝并说明当前版本；
        租约移交后旧持有者写入被拒；推广要评审证据。
        """
        if 只读:
            return _错误体("只读模式", "服务开了只读，写入一律拒绝", 403)
        if not 请求.事件类型.startswith(请求.聚合根 + "."):
            return _错误体(
                "事件类型与聚合根不符",
                "事件类型「{}」的前缀不是聚合根「{}」".format(
                    请求.事件类型, 请求.聚合根
                ),
                400,
            )
        读取器 = _读取器(连接)
        投影 = 读取器.读聚合(请求.聚合根, 请求.聚合号)
        try:
            # 先查租约再查版本：租约是归属权问题，租约不在了写什么都不该成立，
            # 别让版本号先报错把真正的原因盖住。
            校验租约(投影, 请求.租约令牌)
            校验计划版本(投影, 请求.计划版本号)
            校验推广(请求.事件类型, 请求.评审证据, sqlite3证据检查(连接))
        except 计划版本不符 as 错:
            return _错误体(错.code, 错.message, 409)
        except 租约已移交 as 错:
            return _错误体(错.code, 错.message, 409)
        except 缺评审证据 as 错:
            return _错误体(错.code, 错.message, 409)

        事件 = 造写入面(连接).publish(
            event_type=请求.事件类型,
            aggregate_type=请求.聚合根,
            aggregate_id=请求.聚合号,
            payload=请求.载荷,
            session_id=请求.会话号,
            project_id=请求.项目号,
            actor=请求.操作者,
        )
        新版本 = int((投影 or {}).get("版本", 0)) + 1
        return JSONResponse(
            status_code=201,
            content={
                "序号": 事件.seq,
                "事件号": 事件.id,
                "聚合根": 事件.aggregate_type,
                "聚合号": 事件.aggregate_id,
                "版本": 新版本,
            },
        )

    return 路由


_默认连接供值: 连接供值 | None = None


def 设默认连接供值(供值: 连接供值 | None) -> None:
    """设默认的库连接来源（T04 装配时用一次）。"""
    global _默认连接供值
    _默认连接供值 = 供值


def _默认连接() -> sqlite3.Connection:
    if _默认连接供值 is None:
        raise RuntimeError("还没接上状态库：先调用 设默认连接供值")
    return _默认连接供值()


# 给 T04 直接挂的默认路由：``app.include_router(投影路由)``。
投影路由 = 建投影路由(_默认连接)
