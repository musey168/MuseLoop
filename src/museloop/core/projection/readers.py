"""只读投影：由权威事件流重放得出的协调状态（P0-038）。

投影不是查表得来的：把事件流按 ``seq`` 顺序重放一遍归约出来就是投影。
重放是幂等的 —— 同一批事件重放几次，结果一样。

这一层只管读。事件流由调用方注入（见下面的协议），库路径由调用方算好再传进来，
本模块不自己开库、不自己找路径。

事件类型命名统一 ``聚合根.动作``，聚合根用中文（``会话`` / ``任务`` / ``流程运行`` …）。
"""

from __future__ import annotations

import json
import sqlite3
import time
from typing import Any, Callable, Iterator, Protocol

from museloop.domain.errors import MuseloopError


# ----------------------------------------------------------------------
# 领域错误
# ----------------------------------------------------------------------


class 投影错误(MuseloopError):
    """只读投影这一层的错误基类。"""

    code = "投影错误"


class 计划版本不符(投影错误):
    """写入带的计划版本号与当前版本对不上。"""

    code = "计划版本不符"


class 租约已移交(投影错误):
    """租约移交或释放之后，旧持有者再写入。"""

    code = "租约已移交"


class 缺评审证据(投影错误):
    """推广要评审证据，没有就不许推广。"""

    code = "缺评审证据"


# ----------------------------------------------------------------------
# 接口契约：由调用方注入，本模块不 import 别的票的代码
# ----------------------------------------------------------------------


class 事件(Protocol):
    """一条事件。字段与 ``events`` 表一致（见 ``docs/规格-数据表.md``）。"""

    seq: int
    id: str
    event_type: str
    aggregate_type: str
    aggregate_id: str
    payload: dict[str, Any]
    session_id: str | None
    project_id: str | None
    actor: str
    ts: int


class 事件流(Protocol):
    """只读事件流：按 ``seq`` 顺序给事件。"""

    def iter_all(self, after_seq: int = 0) -> Iterator[事件]:
        """取 ``seq`` 大于 ``after_seq`` 的事件，按 ``seq`` 升序。"""
        ...


class 写入器(Protocol):
    """事件写入面：把一条事件追加进权威事件流。"""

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
        ...


class 证据检查(Protocol):
    """评审证据查询：给证据号，返回它的状态。"""

    def 状态(self, 证据号列表: list[str]) -> dict[str, str]:
        """返回 ``{证据号: 状态}``。查不到的证据号不出现在结果里。"""
        ...


# ----------------------------------------------------------------------
# 归约规则：事件怎么变成状态
# ----------------------------------------------------------------------

# (聚合根, 动作) -> (投影字段, 固定值)
# 固定值是 ``None`` 时，取事件载荷里的同名键。
# 动作名对齐 ``docs/规格-v1.md`` 第 7.1 节的挂载点全集。
状态规则: dict[tuple[str, str], tuple[str, Any]] = {
    ("会话", "创建"): ("状态", "运行中"),
    ("会话", "暂停"): ("状态", "暂停"),
    ("会话", "恢复"): ("状态", "运行中"),
    ("会话", "关闭"): ("状态", "已结束"),
    ("会话", "目标启动"): ("目标启停状态", "运行中"),
    ("会话", "目标暂停"): ("目标启停状态", "已暂停"),
    ("会话", "目标完成"): ("目标启停状态", "未启动"),
    ("任务", "创建"): ("状态", "待认领"),
    ("任务", "认领"): ("状态", "进行中"),
    ("任务", "提交"): ("状态", "已提交"),
    ("任务", "结算"): ("状态", "已结算"),
    ("任务", "取消"): ("状态", "已取消"),
    ("任务", "阻塞"): ("状态", "卡住"),
    ("任务", "解除阻塞"): ("状态", "进行中"),
    ("目标", "创建"): ("状态", "进行中"),
    ("目标", "达成"): ("状态", "已达成"),
    ("目标", "搁置"): ("状态", "已搁置"),
    ("流程运行", "启动"): ("状态", "运行中"),
    ("流程运行", "步骤推进"): ("当前步骤键", "步骤键"),
    ("流程运行", "结束"): ("状态", "已完成"),
    ("流程运行", "失败"): ("状态", "已失败"),
    ("流程运行", "取消"): ("状态", "已取消"),
    ("审批", "请求"): ("状态", "待批"),
    # 审批结论放行还是拒绝，看载荷里的「状态」字段。
    ("审批", "结论"): ("状态", None),
    ("审批", "拒绝"): ("状态", "已拒绝"),
    ("智能体", "登记"): ("状态", "待命"),
    ("智能体", "开工"): ("状态", "工作中"),
    ("智能体", "结束"): ("状态", "已结束"),
}

# 租约的状态单独归约：它决定谁能写、谁不能写。
租约动作规则: dict[str, str] = {
    "获取": "持有中",
    "续租": "持有中",
    "移交": "持有中",
    "释放": "已释放",
    "过期": "已过期",
}

# 投影里算「待办」的状态集合
待办状态 = ("待认领", "进行中")
# 投影里算「等待放行」的状态集合
等待放行状态 = ("待批",)


def _新投影(一条事件: 事件) -> dict[str, Any]:
    """一个聚合根刚出现时的投影。"""
    return {
        "聚合根": 一条事件.aggregate_type,
        "聚合号": 一条事件.aggregate_id,
        "版本": 0,
        "状态": None,
        "摘要": {},
        "最近事件类型": None,
        "最近时间": 一条事件.ts,
        "租约": None,
    }


def _应用租约(
    投影: dict[str, Any],
    一条事件: 事件,
    动作: str,
) -> None:
    """把一条租约事件归约成租约状态。"""
    载荷 = 一条事件.payload or {}
    租约 = 投影.get("租约")
    if not 租约:
        租约 = {"租约号": 一条事件.aggregate_id, "状态": None, "令牌": None, "持有者": None}
        投影["租约"] = 租约
    租约["租约号"] = 一条事件.aggregate_id
    新状态 = 租约动作规则.get(动作)
    if 新状态 is not None:
        租约["状态"] = 新状态
    if 载荷.get("令牌") is not None:
        租约["令牌"] = 载荷["令牌"]
    if 载荷.get("持有者") is not None:
        租约["持有者"] = 载荷["持有者"]
    if 载荷.get("到期时间") is not None:
        租约["到期时间"] = 载荷["到期时间"]
    # 租约挂在哪个任务上，靠载荷里的任务号。
    任务号 = 载荷.get("任务号")
    if 任务号:
        租约["任务号"] = 任务号


def 应用事件(投影: dict[str, Any], 一条事件: 事件) -> None:
    """把一条事件应用到投影上。

    版本号是「已应用的事件条数」，也就是写入时要带的计划版本号。
    """
    投影["版本"] = int(投影.get("版本", 0)) + 1
    投影["摘要"] = dict(一条事件.payload or {})
    投影["最近事件类型"] = 一条事件.event_type
    投影["最近时间"] = 一条事件.ts
    if 一条事件.aggregate_type == "租约":
        _应用租约(投影, 一条事件, _动作(一条事件.event_type))
        return
    规则 = 状态规则.get((一条事件.aggregate_type, _动作(一条事件.event_type)))
    if 规则 is None:
        return
    字段, 值 = 规则
    if 值 is None:
        值 = (一条事件.payload or {}).get(字段)
    投影[字段] = 值


def _动作(事件类型: str) -> str:
    """取事件类型里的动作部分。"""
    if "." not in 事件类型:
        return ""
    return 事件类型.split(".", 1)[1]


# ----------------------------------------------------------------------
# 投影读取器
# ----------------------------------------------------------------------


class 投影读取器:
    """把事件流重放成只读投影。

    每次读都重新重放一遍，所以重放幂等这件事是结构上成立的，
    不依赖调用方记得清缓存。
    """

    def __init__(self, 事件流: 事件流) -> None:
        self._事件流 = 事件流

    def 重放全部(self) -> dict[str, dict[str, dict[str, Any]]]:
        """重放整条事件流，返回 ``{聚合根: {聚合号: 投影}}``。"""
        投影集: dict[str, dict[str, dict[str, Any]]] = {}
        全部事件: list[事件] = []
        for 一条事件 in self._事件流.iter_all(0):
            全部事件.append(一条事件)
            聚合根 = 一条事件.aggregate_type
            聚合号 = 一条事件.aggregate_id
            聚合集 = 投影集.setdefault(聚合根, {})
            投影 = 聚合集.get(聚合号)
            if 投影 is None:
                投影 = _新投影(一条事件)
                聚合集[聚合号] = 投影
            应用事件(投影, 一条事件)
        self._挂租约(投影集)
        return 投影集

    def 读聚合(self, 聚合根: str, 聚合号: str) -> dict[str, Any] | None:
        """读一个聚合根的投影。读不到返回 ``None``。"""
        投影集 = self.重放全部()
        return 投影集.get(聚合根, {}).get(聚合号)

    def 读总览(self) -> dict[str, Any]:
        """只读投影总览：目标、待办、阻塞项与几个计数。"""
        投影集 = self.重放全部()
        目标 = _列(投影集, "目标")
        阻塞项 = [
            条
            for 条 in _列(投影集, "任务")
            if 条["状态"] == "卡住" or 条["摘要"].get("阻塞")
        ]
        阻塞号 = {条["聚合号"] for 条 in 阻塞项}
        待办 = [
            条
            for 条 in _列(投影集, "任务")
            if 条["状态"] in 待办状态 and 条["聚合号"] not in 阻塞号
        ]
        等待放行 = [
            条
            for 条 in _列(投影集, "审批")
            if 条["状态"] in 等待放行状态
        ]
        进行中智能体 = [
            条 for 条 in _列(投影集, "智能体") if 条["状态"] == "工作中"
        ]
        计数 = {
            "目标": len(目标),
            "待办": len(待办),
            "阻塞项": len(阻塞项),
            "等待放行": len(等待放行),
            "进行中智能体": len(进行中智能体),
            "会话": len(投影集.get("会话", {})),
        }
        return {
            "版本": sum(
                int(条["版本"])
                for 聚合集 in 投影集.values()
                for 条 in 聚合集.values()
            ),
            "生成时间": int(time.time() * 1000),
            "目标": 目标,
            "待办": 待办,
            "阻塞项": 阻塞项,
            "等待放行": 等待放行,
            "进行中智能体": 进行中智能体,
            "计数": 计数,
        }

    def _挂租约(self, 投影集: dict[str, dict[str, dict[str, Any]]]) -> None:
        """把租约挂到它持有的任务上。"""
        租约集 = 投影集.get("租约", {})
        for 租约投影 in 租约集.values():
            租约 = 租约投影.get("租约")
            if not 租约:
                continue
            任务号 = 租约.get("任务号")
            if not 任务号:
                continue
            任务投影 = 投影集.get("任务", {}).get(任务号)
            if 任务投影 is not None:
                任务投影["租约"] = dict(租约)


def _列(投影集: dict[str, dict[str, dict[str, Any]]], 聚合根: str) -> list[dict[str, Any]]:
    """列出一个聚合根下的所有投影条目。"""
    条目 = []
    for 投影 in 投影集.get(聚合根, {}).values():
        条目.append(
            {
                "聚合号": 投影["聚合号"],
                "状态": 投影.get("状态"),
                "版本": 投影.get("版本"),
                "摘要": 投影.get("摘要") or {},
                "最近时间": 投影.get("最近时间"),
                "租约": 投影.get("租约"),
            }
        )
    条目.sort(key=lambda 条: (条["最近时间"] or 0, 条["聚合号"]), reverse=True)
    return 条目


# ----------------------------------------------------------------------
# 写入前的校验：版本、租约、推广证据
# ----------------------------------------------------------------------


def 校验计划版本(投影: dict[str, Any] | None, 计划版本号: int) -> None:
    """写入带的计划版本号必须与当前版本一致，否则拒绝并说明当前版本。"""
    当前版本 = int((投影 or {}).get("版本", 0))
    if int(计划版本号) != 当前版本:
        raise 计划版本不符(
            "计划版本号不符：当前版本是 {}，你带的是 {}".format(当前版本, 计划版本号)
        )


def 校验租约(投影: dict[str, Any] | None, 租约令牌: str | None) -> None:
    """租约持有中时，写入必须带当前租约令牌。

    租约移交或释放之后，旧持有者带的令牌对不上，写入被拒。
    """
    租约 = (投影 or {}).get("租约")
    if not 租约:
        return
    if 租约.get("状态") != "持有中":
        raise 租约已移交(
            "租约{}了，写入被拒：租约号 {}".format(
                租约.get("状态") or "失效", 租约.get("租约号")
            )
        )
    if 租约令牌 != 租约.get("令牌"):
        raise 租约已移交(
            "租约已移交，写入被拒：租约号 {}".format(租约.get("租约号"))
        )


def 校验推广(事件类型: str, 评审证据: list[str], 证据检查面: 证据检查 | None) -> None:
    """推广要评审证据，证据没评审通过就不许推广。"""
    if not 事件类型.endswith(".推广"):
        return
    if not 评审证据:
        raise 缺评审证据("推广要评审证据，没给证据就不许推广")
    if 证据检查面 is None:
        raise 缺评审证据("推广要评审证据，这次没有证据检查通道")
    状态表 = 证据检查面.状态(评审证据)
    没过 = [
        证据号
        for 证据号 in 评审证据
        if 状态表.get(证据号) != "通过"
    ]
    if 没过:
        raise 缺评审证据(
            "推广的评审证据没通过：{}".format("、".join(没过))
        )


# ----------------------------------------------------------------------
# 直接读真库的只读件：给调用方一个省事的入口
# ----------------------------------------------------------------------


class 事件记录:
    """从 ``events`` 表读出来的一条事件。"""

    __slots__ = (
        "seq",
        "id",
        "event_type",
        "aggregate_type",
        "aggregate_id",
        "payload",
        "session_id",
        "project_id",
        "actor",
        "ts",
    )

    def __init__(
        self,
        seq: int,
        id: str,
        event_type: str,
        aggregate_type: str,
        aggregate_id: str,
        payload: dict[str, Any],
        session_id: str | None = None,
        project_id: str | None = None,
        actor: str = "系统",
        ts: int = 0,
    ) -> None:
        self.seq = seq
        self.id = id
        self.event_type = event_type
        self.aggregate_type = aggregate_type
        self.aggregate_id = aggregate_id
        self.payload = payload
        self.session_id = session_id
        self.project_id = project_id
        self.actor = actor
        self.ts = ts


class sqlite3事件流:
    """按 ``seq`` 顺序读 ``events`` 表的只读事件流。

    库连接由调用方传进来，本类不开库、不算路径。
    """

    def __init__(self, 连接: sqlite3.Connection) -> None:
        self._连接 = 连接

    def iter_all(self, after_seq: int = 0) -> Iterator[事件记录]:
        """取 ``seq`` 大于 ``after_seq`` 的事件，按 ``seq`` 升序。"""
        for 行 in self._连接.execute(
            "SELECT seq, id, event_type, aggregate_type, aggregate_id, session_id, "
            "project_id, actor, payload, ts FROM events WHERE seq > ? ORDER BY seq",
            (int(after_seq),),
        ):
            yield 事件记录(
                seq=行[0],
                id=行[1],
                event_type=行[2],
                aggregate_type=行[3],
                aggregate_id=行[4],
                payload=_解析载荷(行[8]),
                session_id=行[5],
                project_id=行[6],
                actor=行[7],
                ts=行[9],
            )


class sqlite3证据检查:
    """查 ``evidence`` 表里证据的评审状态。"""

    def __init__(self, 连接: sqlite3.Connection) -> None:
        self._连接 = 连接

    def 状态(self, 证据号列表: list[str]) -> dict[str, str]:
        """返回 ``{证据号: 验证状态}``。"""
        if not 证据号列表:
            return {}
        结果: dict[str, str] = {}
        for 证据号 in 证据号列表:
            行 = self._连接.execute(
                "SELECT verification_status FROM evidence WHERE id = ?", (证据号,)
            ).fetchone()
            if 行 is not None:
                结果[证据号] = 行[0]
        return 结果


def _解析载荷(原值: Any) -> dict[str, Any]:
    """``events.payload`` 列存的是 JSON 文本；已经是字典就直接用。"""
    if isinstance(原值, dict):
        return 原值
    if not 原值:
        return {}
    return json.loads(原值)


def 取投影读取器(事件流面: 事件流) -> 投影读取器:
    """拿一个投影读取器。"""
    return 投影读取器(事件流面)


def 建总览(事件流面: 事件流) -> dict[str, Any]:
    """直接读一次总览投影。"""
    return 投影读取器(事件流面).读总览()


投影读取器工厂: Callable[[事件流], 投影读取器] = 投影读取器
