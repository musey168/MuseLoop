# Herdr 集成现代化实施计划

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

> **给 agentic worker 的说明：** 必需子技能：使用 superpowers:subagent-driven-development（推荐）或 superpowers:executing-plans 逐任务执行本计划。步骤用复选框（`- [ ]`）语法跟踪。

**目标：** 通过采用 herdr 0.7.x 的能力，删除 museloop 在 herdr 0.6.x 时代的防御性代码 —— 广播式事件订阅、单次调用的 `api snapshot` 对账，以及原生 `--env` 注入。

**架构：** 三条互相独立的工作流，分别针对 `services/herdr_inbox_service.py`（R1 订阅、R2 对账）与 `backends/herdr_backend.py`（R3 env），随后是一项依赖性的清理工作（R4），在 R2 的 snapshot 重建证明 ID 稳定之后删除 pane-ID 解析机制。R5（kiro）是一个决策而非代码。E 阶段（env 存活）以一次调研为前置条件。

**技术栈：** Python 3.12、asyncio、pytest（`uv run pytest`）、herdr 0.7.5 socket API（协议 17）。测试位于 `test/backends/`（backend 与 inbox-service 两套）。

---

## 本计划所依赖的已验证事实

全部在开发机上针对 herdr 0.7.5 亲手实测：

- **广播式 `pane.updated`（不带 `pane_id`）可用**，其载荷把 pane 包在 `data.pane` 下，含 `agent_status`、`pane_id`、`terminal_id`。线路上的事件名是 `pane_updated`（下划线）。
- **`pane.agent_status_changed` 仍然需要 `pane_id`** —— 无法做成广播；广播源是 `pane.updated`。
- **在同一条连接上第二次 `events.subscribe` 在 0.7.5 里仍会重置它** —— 「每条连接只能订阅一次」依然是硬性要求。
- **`herdr --session <s> api snapshot`** 返回 `result.snapshot`，其中有 `panes[]`（每个含 `pane_id`、`terminal_id`、`agent_status`、`tab_id`、`workspace_id`）、`tabs[]`（每个含 `tab_id`、`label`、`workspace_id`）、`workspaces[]`（每个含 `workspace_id`、`label`）。
- **公开 ID 在关闭兄弟标签页后依然稳定**（只有完整重启服务端才会压缩它们）。
- **`herdr tab create --env KEY=VALUE` 会被接受**；env 无法跨服务端重启存活（E 阶段）。

## 文件结构

| 文件 | 职责 | 工作流 |
|---|---|---|
| `src/museloop/services/herdr_inbox_service.py` | socket 订阅 + 对账 | R1、R2、R4 |
| `src/museloop/backends/herdr_backend.py` | env 注入、参数白名单、pane-id 解析 | R3、R4 |
| `test/backends/test_herdr_inbox_service.py` | inbox-service 单元测试 | R1、R2、R4 |
| `test/backends/test_herdr_backend.py` | backend 单元测试 | R3、R4 |

测试辅助函数（两套测试中都已存在）：`def _run_async(coro): return asyncio.run(coro)`。

---

## 阶段 1 —— R1：单次广播订阅

### 任务 1：把订阅切换为广播式 pane.updated

**文件：**
- 修改：`src/museloop/services/herdr_inbox_service.py:486-517`（`_subscribe_all_events`）
- 测试：`test/backends/test_herdr_inbox_service.py`

- [ ] **步骤 1：把已有的两个订阅测试替换为广播式断言**

在 `test/backends/test_herdr_inbox_service.py` 中，把 `test_subscribe_all_events_sends_single_combined_message`（第 155-180 行）与 `test_subscribe_all_events_with_no_panes_still_includes_lifecycle`（第 182-198 行）替换为：

```python
    def test_subscribe_all_events_sends_single_broadcast_message(self):
        """One events.subscribe with broadcast pane.updated + lifecycle, NO pane_id.

        herdr 0.7.5 resets the connection on a second events.subscribe, so this
        must stay a single call. pane.updated is a broadcast (no pane_id) that
        carries agent_status for every pane, so per-pane subscriptions are gone.
        """
        service = HerdrInboxService(socket_path="/tmp/test.sock")
        service._writer = AsyncMock()
        service._pane_to_terminal = {"w1:p1": "tid1", "w1:p2": "tid2"}

        _run_async(service._subscribe_all_events())

        service._writer.write.assert_called_once()
        msg = json.loads(service._writer.write.call_args[0][0].decode().strip())
        assert msg["method"] == "events.subscribe"
        types = {s["type"] for s in msg["params"]["subscriptions"]}
        assert types == {"pane.updated", "pane.closed", "workspace.closed"}
        # Broadcast subscriptions carry no pane_id.
        assert all("pane_id" not in s for s in msg["params"]["subscriptions"])
```

- [ ] **步骤 2：运行测试，确认它失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k subscribe_all_events_sends_single_broadcast -v`
预期：FAIL —— 当前代码按 pane 逐个发出 `pane.agent_status_changed`，因此 `types` 不会等于广播集合。

- [ ] **步骤 3：把 `_subscribe_all_events` 改写为广播式**

把 `_subscribe_all_events` 的函数体（第 500-517 行）替换为：

```python
        subscriptions = [
            {"type": "pane.updated"},
            {"type": "pane.closed"},
            {"type": "workspace.closed"},
        ]
        message = {
            "id": "sub_all",
            "method": "events.subscribe",
            "params": {"subscriptions": subscriptions},
        }
        await self._send(message)
        logger.info(
            "Subscribed to broadcast pane.updated + lifecycle events "
            "in one events.subscribe call"
        )
```

同时更新方法 docstring（第 487-499 行）：订阅现在是广播式的，且与 `_pane_to_terminal` 无关；「每条连接只能订阅一次」的规则仍然保留，因为第二次订阅重置的问题在 0.7.5 中依然存在。

- [ ] **步骤 4：运行测试，确认它通过**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k subscribe -v`
预期：PASS

- [ ] **步骤 5：提交**

```bash
git add src/museloop/services/herdr_inbox_service.py test/backends/test_herdr_inbox_service.py
git commit -m "feat(herdr): broadcast pane.updated subscription instead of per-pane"
```

### 任务 2：在 _event_loop 中解析 pane.updated 的载荷结构

**文件：**
- 修改：`src/museloop/services/herdr_inbox_service.py:563-565`（`_event_loop` 中的载荷提取）
- 测试：`test/backends/test_herdr_inbox_service.py`

- [ ] **步骤 1：写出会失败的测试**

在 `test/backends/test_herdr_inbox_service.py` 的 `TestHerdrInboxServiceEventParsing` 类中添加：

```python
    def test_event_loop_reads_pane_updated_nested_pane(self):
        """pane.updated wraps the pane object under data.pane; extraction must
        read pane_id/agent_status from there and deliver for a managed pane."""
        service = HerdrInboxService(socket_path="/tmp/test.sock")
        callback = MagicMock()
        service._delivery_callback = callback
        service._pane_to_terminal = {"w1:p1": "tid1"}

        frame = {
            "event": "pane_updated",
            "data": {"pane": {"pane_id": "w1:p1", "agent_status": "idle"}},
        }
        reader = AsyncMock()
        reader.readline.side_effect = [
            (json.dumps(frame) + "\n").encode(),
            b"",  # EOF ends the loop
        ]
        service._reader = reader
        try:
            _run_async(service._event_loop())
        except ConnectionError:
            pass  # EOF raises ConnectionError("Socket closed") — expected

        callback.assert_called_once_with("tid1")

    def test_event_loop_ignores_pane_updated_for_unmanaged_pane(self):
        """Broadcast now delivers events for ALL panes; the managed-pane filter
        must drop events for panes museloop does not track."""
        service = HerdrInboxService(socket_path="/tmp/test.sock")
        callback = MagicMock()
        service._delivery_callback = callback
        service._pane_to_terminal = {"w1:p1": "tid1"}

        frame = {
            "event": "pane_updated",
            "data": {"pane": {"pane_id": "w9:p9", "agent_status": "idle"}},
        }
        reader = AsyncMock()
        reader.readline.side_effect = [(json.dumps(frame) + "\n").encode(), b""]
        service._reader = reader
        try:
            _run_async(service._event_loop())
        except ConnectionError:
            pass

        callback.assert_not_called()
```

- [ ] **步骤 2：运行，确认它失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k pane_updated -v`
预期：FAIL —— 当前提取逻辑在顶层读 `data.get("pane_id")`，而嵌套的 `pane.updated` 结构里没有这一层，于是 `terminal_id` 为 None，回调永远不会被调用。

- [ ] **步骤 3：把提取逻辑改为解包 data.pane**

在 `_event_loop` 中，把第 563-565 行：

```python
            data = event.get("data", {})
            pane_id = data.get("pane_id", "")
            status = data.get("agent_status", "")
```

替换为：

```python
            data = event.get("data", {})
            # pane.updated wraps the pane object under data.pane; agent-status
            # events put fields at the top of data. Handle both.
            pane_obj = data.get("pane", data)
            pane_id = pane_obj.get("pane_id", "")
            status = pane_obj.get("agent_status", "")
```

生命周期分支（第 558-561 行）与受管 pane 守卫（第 568 行）保持不变。

- [ ] **步骤 4：运行，确认它通过**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k "pane_updated or event_loop" -v`
预期：PASS（新测试加上已有的 data 包装测试）

- [ ] **步骤 5：提交**

```bash
git add src/museloop/services/herdr_inbox_service.py test/backends/test_herdr_inbox_service.py
git commit -m "feat(herdr): parse nested data.pane from broadcast pane.updated events"
```

### 任务 3：去掉 register_terminal 上的强制重连

**文件：**
- 修改：`src/museloop/services/herdr_inbox_service.py:99-127`（`register_terminal`），删除 `_force_reconnect`（519-534）
- 测试：`test/backends/test_herdr_inbox_service.py`（移除过时的重连测试）

- [ ] **步骤 1：写断言「注册不重连」的测试**

把 `test_register_while_connected_triggers_reconnect_not_second_subscribe`（第 72 行起）替换为：

```python
    def test_register_while_connected_does_not_touch_socket(self):
        """With broadcast subscription, a newly registered pane's events already
        arrive — registration must NOT close the socket or write anything."""
        service = HerdrInboxService(socket_path="/tmp/test.sock")
        writer = MagicMock()
        service._writer = writer
        service._connected = True
        service._loop = asyncio.new_event_loop()

        service.register_terminal("tid1", "w1:p1", is_kiro=False)

        assert service._pane_to_terminal["w1:p1"] == "tid1"
        writer.close.assert_not_called()
        writer.write.assert_not_called()
        service._loop.close()
```

- [ ] **步骤 2：运行，确认它失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k register_while_connected -v`
预期：FAIL —— 当前 `register_terminal` 会调度 `_force_reconnect`，而后者会调用 `writer.close()`。

- [ ] **步骤 3：从 register_terminal 中移除重连代码块**

删除 `register_terminal` 的第 114-127 行（注释块加上 `if self._connected and self._loop is not None: asyncio.run_coroutine_threadsafe(self._force_reconnect(), self._loop)`）。该方法在 `logger.info(...)` 注册那一行之后结束。然后删除整个 `_force_reconnect` 方法（第 519-534 行）。更新模块 docstring（第 7-11 行）：订阅是广播式的；新 pane 不需要重连。

- [ ] **步骤 4：确认没有遗留引用**

运行：`grep -n "_force_reconnect" src/ test/`
预期：无输出。

- [ ] **步骤 5：运行范围内的测试集**

运行：`uv run pytest --no-cov -p no:cacheprovider -q test/backends/test_herdr_inbox_service.py`
预期：PASS（全部测试）

- [ ] **步骤 6：实机检查（真实 herdr，不是 mock）**

在 herdr backend 上运行 `museloop-server`，在一个会话里启动两个 agent。确认服务端日志只有一行「Subscribed to broadcast」，且第二个 agent 注册时没有重连循环。

- [ ] **步骤 7：提交**

```bash
git add src/museloop/services/herdr_inbox_service.py test/backends/test_herdr_inbox_service.py
git commit -m "feat(herdr): drop force-reconnect on register — broadcast covers new panes"
```

---

## 阶段 2 —— R2：会话 snapshot 对账

### 任务 4：新增 _fetch_snapshot 辅助方法

**文件：**
- 修改：`src/museloop/services/herdr_inbox_service.py`（在 `_reconcile` 附近新增方法）
- 测试：`test/backends/test_herdr_inbox_service.py`

- [ ] **步骤 1：写出会失败的测试**

新增一个测试类：

```python
class TestHerdrInboxSnapshot:
    """_fetch_snapshot returns the parsed snapshot dict from `api snapshot`."""

    @patch("museloop.services.herdr_inbox_service.subprocess.run")
    def test_fetch_snapshot_parses_result(self, mock_run):
        service = HerdrInboxService(socket_path="/tmp/test.sock", herdr_session="museloop")
        snap = {
            "result": {
                "snapshot": {
                    "panes": [
                        {"pane_id": "w1:p1", "terminal_id": "term_a",
                         "agent_status": "idle", "tab_id": "w1:t1", "workspace_id": "w1"}
                    ],
                    "tabs": [{"tab_id": "w1:t1", "label": "conductor", "workspace_id": "w1"}],
                    "workspaces": [{"workspace_id": "w1", "label": "sess-a"}],
                }
            }
        }
        mock_run.return_value = MagicMock(returncode=0, stdout=json.dumps(snap), stderr="")

        result = service._fetch_snapshot()

        assert [p["pane_id"] for p in result["panes"]] == ["w1:p1"]
        assert result["workspaces"][0]["label"] == "sess-a"
        # Invoked `api snapshot` for the configured session.
        args = mock_run.call_args[0][0]
        assert args[:2] == ["herdr", "--session"]
        assert args[-2:] == ["api", "snapshot"]

    @patch("museloop.services.herdr_inbox_service.subprocess.run")
    def test_fetch_snapshot_returns_none_on_failure(self, mock_run):
        service = HerdrInboxService(socket_path="/tmp/test.sock")
        mock_run.return_value = MagicMock(returncode=1, stdout="", stderr="boom")
        assert service._fetch_snapshot() is None
```

- [ ] **步骤 2：运行，确认它失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k fetch_snapshot -v`
预期：FAIL —— `_fetch_snapshot` 不存在（AttributeError）。

- [ ] **步骤 3：实现 `_fetch_snapshot`**

在 `_reconcile`（第 281 行）之前添加：

```python
    def _fetch_snapshot(self) -> Optional[dict]:
        """Return herdr's full live session snapshot in one socket call.

        `herdr api snapshot` returns result.snapshot with panes[]/tabs[]/
        workspaces[]. Each pane carries pane_id, terminal_id, agent_status,
        tab_id, workspace_id; each tab carries tab_id, label, workspace_id;
        each workspace carries workspace_id, label. Replaces the former
        pane-list + workspace-list + tab-list subprocess fan-out.
        """
        result = subprocess.run(
            ["herdr", "--session", self._herdr_session, "api", "snapshot"],
            capture_output=True,
            text=True,
            timeout=10,
        )
        if result.returncode != 0:
            logger.warning(f"Snapshot: `api snapshot` failed: {result.stderr}")
            return None
        try:
            return json.loads(result.stdout)["result"]["snapshot"]
        except (json.JSONDecodeError, KeyError) as e:
            logger.warning(f"Snapshot: failed to parse: {e}")
            return None
```

- [ ] **步骤 4：运行，确认它通过**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k fetch_snapshot -v`
预期：PASS

- [ ] **步骤 5：提交**

```bash
git add src/museloop/services/herdr_inbox_service.py test/backends/test_herdr_inbox_service.py
git commit -m "feat(herdr): add _fetch_snapshot helper over `api snapshot`"
```

### 任务 5：改写 _reconcile 以消费 snapshot

**文件：**
- 修改：`src/museloop/services/herdr_inbox_service.py:281-479`（`_reconcile`）
- 测试：`test/backends/test_herdr_inbox_service.py`（调整已有的 reconcile 测试）

- [ ] **步骤 1：采集一份真实的 snapshot 固定数据**

运行（独立会话，之后拆除）：
```bash
herdr --session museloop-fix server &   # then create a labeled workspace + tab
herdr --session museloop-fix api snapshot > /tmp/herdr_snapshot_fixture.json
```
把 `result.snapshot` 对象作为字面量写进测试（**不要**提交原始文件）。确认字段名与任务 4 的结构一致。

- [ ] **步骤 2：把已有的 reconcile 测试改写为只喂一次 snapshot 调用**

当前的 reconcile 测试（`test_reconcile_prunes_stale_pane`、`test_reconcile_no_op_when_all_panes_live`、`test_reconcile_continues_on_pane_list_failure` 以及数据库交叉核对测试）都 mock 了三次独立的 `subprocess.run` 调用。把每一个都改成通过 `_fetch_snapshot` mock 一次 `api snapshot` 返回。空操作场景的例子：

```python
    @patch.object(HerdrInboxService, "_fetch_snapshot")
    def test_reconcile_no_op_when_all_panes_live(self, mock_snap):
        service = HerdrInboxService(socket_path="/tmp/test.sock")
        service._pane_to_terminal = {"w1:p1": "tid1"}
        service._terminal_to_pane = {"tid1": "w1:p1"}
        mock_snap.return_value = {
            "panes": [{"pane_id": "w1:p1", "terminal_id": "tid1",
                       "agent_status": "idle", "tab_id": "w1:t1", "workspace_id": "w1"}],
            "tabs": [{"tab_id": "w1:t1", "label": "conductor", "workspace_id": "w1"}],
            "workspaces": [{"workspace_id": "w1", "label": "sess-a"}],
        }
        _run_async(service._reconcile())
        assert service._pane_to_terminal == {"w1:p1": "tid1"}
```

保留「剔除陈旧 pane」与「幽灵数据库项」测试的断言；只有 mock 来源变了（一次 `_fetch_snapshot` 取代三次 `subprocess.run`）。

- [ ] **步骤 3：运行，确认它们失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k reconcile -v`
预期：FAIL —— `_reconcile` 仍直接调用 `subprocess.run`，无视 `_fetch_snapshot` 的 mock。

- [ ] **步骤 4：改写 `_reconcile`，全部数据来自一次 snapshot**

把三段 subprocess 代码（第 293-371 行）替换为一次 `_fetch_snapshot()` 调用，并从它推导三份数据结构。已有的「剔除陈旧」「删除幽灵数据库项」与「工作区拆除」逻辑（第 373-479 行）原封不动保留 —— 只有数据来源变了：

```python
        snapshot = self._fetch_snapshot()
        if snapshot is None:
            logger.warning("Reconcile: no snapshot, skipping")
            return

        panes = snapshot.get("panes", [])
        live_pane_ids = {p["pane_id"] for p in panes}

        # workspace_id -> label (= museloop session name)
        self._workspace_to_session = {
            ws["workspace_id"]: ws["label"] for ws in snapshot.get("workspaces", [])
        }

        # workspace_id -> set of live tab labels (= museloop window names)
        live_tabs_by_workspace: Dict[str, set] = {}
        for tab in snapshot.get("tabs", []):
            ws_id = tab.get("workspace_id", "")
            label = tab.get("label", "")
            if ws_id and label:
                live_tabs_by_workspace.setdefault(ws_id, set()).add(label)
```

然后逐字保留现有的数据库交叉核对循环（`from ...database import delete_terminal, list_terminals_by_session` 那一段与幽灵删除循环）以及其下的陈旧 pane 逻辑。

- [ ] **步骤 5：运行，确认它们通过**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k reconcile -v`
预期：PASS

- [ ] **步骤 6：提交**

```bash
git add src/museloop/services/herdr_inbox_service.py test/backends/test_herdr_inbox_service.py
git commit -m "feat(herdr): reconcile from single api snapshot, not 3 subprocess calls"
```

### 任务 6：改写 _startup_db_cleanup 以使用 snapshot

**文件：**
- 修改：`src/museloop/services/herdr_inbox_service.py:154-231`（`_startup_db_cleanup`）
- 测试：`test/backends/test_herdr_inbox_service.py`

- [ ] **步骤 1：把启动清理测试改为 mock `_fetch_snapshot`**

找到已有的 `_startup_db_cleanup` 测试（它们 mock 了 `workspace list` + `tab list`）。把它们改成 mock 一次 `_fetch_snapshot` 返回，并保留幽灵删除断言。如果没有专门测试，就添加：

```python
    @patch("museloop.services.herdr_inbox_service.delete_terminal")
    @patch("museloop.services.herdr_inbox_service.list_terminals_by_session")
    @patch.object(HerdrInboxService, "_fetch_snapshot")
    def test_startup_cleanup_deletes_ghost_from_snapshot(self, mock_snap, mock_list, mock_del):
        service = HerdrInboxService(socket_path="/tmp/test.sock")
        mock_snap.return_value = {
            "panes": [], "workspaces": [{"workspace_id": "w1", "label": "sess-a"}],
            "tabs": [{"tab_id": "w1:t1", "label": "live-win", "workspace_id": "w1"}],
        }
        mock_list.return_value = [
            {"id": "ghost", "tmux_window": "dead-win"},
            {"id": "keep", "tmux_window": "live-win"},
        ]
        _run_async(service._startup_db_cleanup())
        mock_del.assert_called_once_with("ghost")
```

按 `_startup_db_cleanup` 导入 `delete_terminal` / `list_terminals_by_session` 的方式调整 `@patch` 目标（模块级导入还是局部导入 —— 查看第 154-231 行并据此修改）。

- [ ] **步骤 2：运行，确认它失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k startup_cleanup -v`
预期：FAIL —— 当前代码为 workspace/tab 列表调用 `subprocess.run`。

- [ ] **步骤 3：把 `_startup_db_cleanup` 改写为使用 `_fetch_snapshot`**

把它内部的 `workspace list` + `tab list` subprocess 调用换成一次 `_fetch_snapshot()`，按任务 5 的方式构建 `workspace_to_session` 与 `live_tabs_by_workspace`，然后保留已有的幽灵删除循环。

- [ ] **步骤 4：运行，确认它通过**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_inbox_service.py -k startup_cleanup -v`
预期：PASS

- [ ] **步骤 5：运行完整的 inbox-service 测试集**

运行：`uv run pytest --no-cov -p no:cacheprovider -q test/backends/test_herdr_inbox_service.py`
预期：PASS

- [ ] **步骤 6：提交**

```bash
git add src/museloop/services/herdr_inbox_service.py test/backends/test_herdr_inbox_service.py
git commit -m "feat(herdr): startup DB cleanup from api snapshot"
```

---

## 阶段 3 —— R3：原生 --env 注入

### 任务 7：允许在 herdr 参数清洗器中使用 --env

**文件：**
- 修改：`src/museloop/backends/herdr_backend.py:53-62`（`_HERDR_ALLOWED_FLAGS`）
- 测试：`test/backends/test_herdr_backend.py`

- [ ] **步骤 1：写出会失败的测试**

在 `test/backends/test_herdr_backend.py` 中（靠近已有的 `_sanitize_herdr_args` 测试）添加：

```python
from museloop.backends.herdr_backend import _sanitize_herdr_args

def test_sanitize_allows_env_flag():
    args = ["tab", "create", "--workspace", "w1", "--env", "MUSELOOP_TERMINAL_ID=term_x"]
    assert _sanitize_herdr_args(args) == args

def test_sanitize_rejects_env_value_with_newline():
    import pytest
    with pytest.raises(ValueError):
        _sanitize_herdr_args(["tab", "create", "--env", "K=line1\nline2"])
```

- [ ] **步骤 2：运行，确认它失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_backend.py -k "allows_env or rejects_env" -v`
预期：`test_sanitize_allows_env_flag` FAIL —— `--env` 不在 `_HERDR_ALLOWED_FLAGS` 中，因此会抛 ValueError。

- [ ] **步骤 3：把 --env 加入白名单**

在 `_HERDR_ALLOWED_FLAGS`（第 53-62 行）中，向该 frozenset 添加 `"--env",`。

- [ ] **步骤 4：运行，确认两个测试都通过**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_backend.py -k "allows_env or rejects_env" -v`
预期：PASS —— `--env KEY=VALUE` 被允许；含换行的取值仍被 `_SAFE_ARG_RE` 拒绝（该正则排除控制字符）。如果换行测试没有按预期失败，说明正则放行了换行，必须收紧；记录下来并停下。

- [ ] **步骤 5：提交**

```bash
git add src/museloop/backends/herdr_backend.py test/backends/test_herdr_backend.py
git commit -m "feat(herdr): allow --env flag in arg sanitizer"
```

### 任务 8：在创建 tab/workspace 时原生注入 env

**文件：**
- 修改：`src/museloop/backends/herdr_backend.py` —— `create_window:337-366`、`create_session:242-288`，替换 `_inject_env_vars:714-770`，保留 `_build_extra_env_exports` 的逻辑但改名为构建键值对
- 测试：`test/backends/test_herdr_backend.py`

- [ ] **步骤 1：写一个构建 --env 参数的辅助方法并测试它**

在 `test/backends/test_herdr_backend.py` 中添加测试：

```python
def test_build_env_args_includes_identity_and_filters_blocked():
    from museloop.backends.herdr_backend import HerdrBackend
    backend = HerdrBackend.__new__(HerdrBackend)  # no __init__ (avoids server spawn)
    pairs = backend._build_env_args(
        terminal_id="term_x",
        session_name="sess-a",
        extra_env={"AWS_REGION": "us-west-2"},
    )
    # Flattened --env KEY=VALUE pairs.
    assert "--env" in pairs
    joined = " ".join(pairs)
    assert "MUSELOOP_TERMINAL_ID=term_x" in joined
    assert "MUSELOOP_SESSION_NAME=sess-a" in joined
    assert "AWS_REGION=us-west-2" in joined
```

- [ ] **步骤 2：运行，确认它失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_backend.py -k build_env_args -v`
预期：FAIL —— `_build_env_args` 不存在。

- [ ] **步骤 3：实现 `_build_env_args` 并删除发送文本的路径**

添加：

```python
    def _build_env_args(
        self,
        terminal_id: str,
        session_name: str,
        extra_env: Optional[Dict[str, str]] = None,
    ) -> List[str]:
        """Build `--env KEY=VALUE` argument pairs for a create command.

        museloop identity vars first, then operator-forwarded vars filtered with the
        same policy TmuxClient applies to its -e argv (blocked prefixes, byte
        cap). Native --env replaces the former shell `export` injection, which
        removes the command-line injection surface CodeQL flagged.
        """
        from museloop.clients.tmux import TmuxClient

        env: Dict[str, str] = {
            "MUSELOOP_TERMINAL_ID": terminal_id,
            "MUSELOOP_SESSION_NAME": session_name,
        }
        for key, value in (extra_env or {}).items():
            if TmuxClient._is_blocked_env_key(key):
                logger.warning("Dropping forwarded env var with blocked prefix: %s", key)
                continue
            if len(value.encode("utf-8")) >= TmuxClient._MAX_ENV_VALUE_BYTES:
                logger.warning("Dropping forwarded env var %s -- exceeds byte cap", key)
                continue
            env[key] = value

        args: List[str] = []
        for key, value in env.items():
            args.extend(["--env", f"{key}={value}"])
        return args
```

然后在 `create_window`（第 354 行构建处）把 `self._build_env_args(terminal_id, session_name, extra_env)` 追加到 `args`，位置在 `self._run_herdr(args)` **之前**，并**删除** `self._inject_env_vars(...)` 调用（第 363-366 行）。在 `create_session` 中做同样的事（第 255 行构建，删除第 283-285 行的 inject 调用）。最后删除已不再使用的 `_inject_env_vars`（714-770）与 `_build_extra_env_exports`（772-801）方法。如果 `_inject_env_vars` 是 `self._pane_cache[terminal_id]` 的唯一写入方，就改为在 `create_window`/`create_session` 中直接用创建响应的 `new_pane_id` 填充缓存（一行：`if new_pane_id: self._pane_cache[terminal_id] = (new_pane_id, time.time())`）。

- [ ] **步骤 4：确认没有遗留引用，并运行 backend 测试集**

运行：`grep -n "_inject_env_vars\|_build_extra_env_exports" src/`
预期：无输出。
运行：`uv run pytest --no-cov -p no:cacheprovider -q test/backends/test_herdr_backend.py`
预期：PASS（把任何断言旧式「发送文本注入」的测试改掉 —— 它们现在应断言创建参数里出现了 `--env`）。

- [ ] **步骤 5：实机检查 env 是否真的到达子进程**

在 herdr backend 上，用 `museloop launch --env MUSELOOP_PROBE=hi` 启动一个终端，然后在该 pane 里执行 `echo $MUSELOOP_PROBE`。预期：`hi`。（读的是进程环境，不是回滚历史。）

- [ ] **步骤 6：提交**

```bash
git add src/museloop/backends/herdr_backend.py test/backends/test_herdr_backend.py
git commit -m "feat(herdr): inject env via native --env, remove shell-export path"
```

---

## 阶段 4 —— R4：删除 ID 解析机制（依赖 R2；最后做）

### 任务 9：让 get_pane_id 走基于 snapshot 的持久映射

**文件：**
- 修改：`src/museloop/backends/herdr_backend.py` —— `get_pane_id:609`，新增持久映射 + snapshot 刷新
- 测试：`test/backends/test_herdr_backend.py`

- [ ] **步骤 1：写出会失败的测试**

```python
def test_get_pane_id_uses_snapshot_map_across_restart(monkeypatch):
    from museloop.backends.herdr_backend import HerdrBackend
    backend = HerdrBackend.__new__(HerdrBackend)
    backend._herdr_session = "museloop"
    backend._pane_id_map = {"term_a": "w1:p1"}  # durable map
    # A server restart compacts pane_ids; a refresh rebuilds from snapshot.
    def fake_refresh():
        backend._pane_id_map = {"term_a": "w2:p5"}
    monkeypatch.setattr(backend, "_refresh_pane_id_map", fake_refresh)

    assert backend.get_pane_id("term_a") == "w1:p1"       # hit
    backend._pane_id_map = {}                              # simulate stale/empty
    assert backend.get_pane_id("term_a") == "w2:p5"       # miss -> refresh -> hit
```

- [ ] **步骤 2：运行，确认它失败**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_backend.py -k snapshot_map -v`
预期：FAIL —— `_pane_id_map` / `_refresh_pane_id_map` 不存在。

- [ ] **步骤 3：新增持久映射与刷新，接上 get_pane_id**

在 `__init__` 中加入 `self._pane_id_map: Dict[str, str] = {}`。添加：

```python
    def _refresh_pane_id_map(self) -> None:
        """Rebuild terminal_id -> pane_id from a live `api snapshot`.

        Public IDs are stable except across a full herdr server restart, so this
        only needs to run on a miss (or at reconcile time).
        """
        result = self._run_herdr(["api", "snapshot"], check=False)
        if result.returncode != 0:
            return
        try:
            snap = self._parse_herdr_json(result.stdout)
            snap = snap.get("snapshot", snap)
            self._pane_id_map = {
                p["terminal_id"]: p["pane_id"]
                for p in snap.get("panes", [])
                if p.get("terminal_id")
            }
        except (json.JSONDecodeError, KeyError, AttributeError):
            return
```

把 `"api"` 加入 `_HERDR_ALLOWED_SUBCOMMANDS`（第 33-40 行），使 `_run_herdr(["api","snapshot"])` 能通过清洗器。改写 `get_pane_id`，优先使用 `self._pane_id_map`，未命中时调用一次 `_refresh_pane_id_map()`，仅当仍然缺失时才回落到现有解析逻辑。暂时保留旧的缓存路径（便于回退）。

- [ ] **步骤 4：运行，确认它通过**

运行：`uv run pytest --no-cov -p no:cacheprovider test/backends/test_herdr_backend.py -k "snapshot_map or pane_id" -v`
预期：PASS

- [ ] **步骤 5：提交**

```bash
git add src/museloop/backends/herdr_backend.py test/backends/test_herdr_backend.py
git commit -m "feat(herdr): snapshot-backed durable pane_id map"
```

### 任务 10：确认没有关闭事件重放，然后删除过时守卫

**文件：**
- 修改：`src/museloop/backends/herdr_backend.py`（移除 `_pane_cache`/`_PANE_CACHE_TTL`）、`services/herdr_inbox_service.py`（若重放消失，移除标签重映射 + `_label_still_live`）
- 测试：`test/backends/` 两套

- [ ] **步骤 1：实机验证 herdr 0.7.5 订阅时不会重放关闭历史**

在独立会话中：打开一个 pane，关闭它，然后新开一条 socket 并 `events.subscribe` 订阅 `pane.closed`。观察已关闭 pane 的 `pane_closed` 是否被重放。把结果记录在本任务里。**如果发生任何重放，停下 —— 保留 `_label_still_live` 并把本任务标记为阻塞。**

- [ ] **步骤 2：删除 TTL 缓存（仅当步骤 1 显示没有重放）**

删除 `_PANE_CACHE_TTL`（第 115 行）以及 `get_pane_id` 改用持久映射之后不再需要的 `_pane_cache` 读写。删除 `_reconcile` 内部基于标签的重映射代码块（“renumbered pane” 再解析那一段，在任务 5 之后的文件里大约是第 394-444 行）—— ID 稳定之后，重新编号映射就是死代码。删除 `_label_still_live` 及其在 `pane.closed` 处理里的调用点。

- [ ] **步骤 3：更新任何断言了被删行为的测试**

移除或调整关于 `_pane_cache` TTL、标签重映射与陈旧重放的测试。对一个确实已消失的 pane 触发 `pane.closed` 仍必须触发清理 —— 保留该测试。

- [ ] **步骤 4：运行两个范围内的测试集**

运行：`uv run pytest --no-cov -p no:cacheprovider -q test/backends/`
预期：PASS。然后 `grep -n "_pane_cache\|_label_still_live\|_PANE_CACHE_TTL" src/` → 无输出。

- [ ] **步骤 5：手工浸泡测试**

在活跃的 museloop+herdr 会话下反复开关兄弟标签页；确认没有活跃终端被删除，也没有「Terminal not found」刷屏。

- [ ] **步骤 6：提交**

```bash
git add src/museloop/backends/herdr_backend.py src/museloop/services/herdr_inbox_service.py test/backends/
git commit -m "refactor(herdr): delete pane-id cache + stale-replay guards (stable IDs)"
```

---

## 阶段 5 —— R5：kiro output_matched（决策）

### 任务 11：做出决策并记录 —— output_matched 还是保留轮询

**文件：**
- 修改：本计划（记录决策），可能还有 `services/herdr_inbox_service.py`

- [x] **步骤 1：记录决策**

`pane.output_matched` 要求每次订阅都带一个 `pane_id`。加上它就会重新引入任务 3 已消除的「逐 pane 订阅 + 注册即重连」的折腾（第二次订阅重置的问题在 0.7.5 里依然存在）。建议：**保留现有的 `_kiro_supplement_loop` 30 秒轮询** —— 它自成一体，也不会扰动广播模型。只有在 kiro 权限等待延迟成为被实测到的抱怨时才去追 `output_matched`，而且那时它的订阅必须折进那唯一一次合并的 `events.subscribe` 里，绝不能是第二次调用。把选定的方案和理由写在这里；如果选「保留轮询」，则无需改代码，本阶段收尾。

**决策（2026-07-23）：保留轮询，不改代码。** 已确认张力是真实存在的：`pane.output_matched` 需要 `pane_id`（schema `required:[type,pane_id]`），因此它无法搭广播订阅的便车 —— 加上它会重新引入 R1（任务 3）刚刚消除的逐 pane 订阅 + 注册即重连的折腾，因为 herdr 0.7.5 在第二次 `events.subscribe` 时仍会重置（本次会话已实测）。`_kiro_supplement_loop` 的 30 秒轮询自包含、与后端无关，也不会扰动广播模型。不值得为一个人都没报过的延迟改善去牺牲 R1 的成果。只有当 kiro 权限提示的延迟成为被实测到的抱怨时才重新审视。阶段 5 收尾。

---

## 阶段 6 —— E：env 跨重启存活（有条件 —— 需前置调研）

### 任务 12：调研 herdr 重启时的重新拉起行为

**文件：** 无（调研）

- [x] **步骤 1：确定是 shell 还是 agent 被重新拉起**

已在隔离的 `museloop-respawn` 会话中实地调研（2026-07-23）：在一个 pane 里启动了一个真实的 `claude` agent（`agent=claude, agent_status=idle`），停止并重启 herdr 服务端，然后重新读取该 pane。

**结果：是全新的 SHELL。** 重启后该 pane 以 `agent=None, agent_status=unknown` 返回，带着一个光秃秃的 `❯` 提示符，重启前的回滚历史被保留为静态文本 —— claude 并未被复活。herdr 持久化的是 pane 的*拓扑与回滚历史*，而不是运行中的进程。（这与更早的发现一致：创建时的 `--env` 同样无法跨重启存活 —— shell 被重新拉起时并不带它。）

- [x] **步骤 2：按结果分支**

走新 shell 路径，但带上调研发现的一个会改变范围的注意事项：

**决策（2026-07-23）：现在**不要**构建 env 存活能力。在当前 herdr 重启语义下价值很低。** 由于 agent 进程本身无法跨 herdr 服务端重启存活（步骤 1），重启后并没有运行中的 agent 在消费这些环境变量 —— 该 pane 在有人重新在其中拉起 agent 之前只是一个惰性 shell，而 museloop 的对账本来就会把「没有 agent 的恢复 pane」当作幽灵清理掉。所以「重启时重新注入 env」等于往一个没人用的 shell 里注入。只有当 herdr 将来支持跨重启复活 agent 会话时，env 存活功能才有意义（0.7.5 没有）。建议：只有在未来某个 herdr 版本会在重启时复活 agent 时才重新审视；到那时 museloop 可以把 env 字典持久化在终端的 SQLite 行里（它本来就存了终端元数据），并在 R2 的 snapshot 对账重建时重新注入。今天不需要动 museloop 代码，也不需要提 herdr 功能请求。阶段 6 收尾。

---

## 排序

- **阶段 1、2、3 互相独立** —— 可按任意顺序实现/合并，也可并行。
- **阶段 4 依赖阶段 2**（需要 `_fetch_snapshot` / snapshot 映射）。最后做 —— 它要删除经过实战检验的代码；任务 9 与任务 10 被拆开，好让「加新路径」排在「删旧路径」之前。
- **阶段 5** 是阶段 1 之后的一个决策。
- **阶段 6** 以任务 12 的调研为前置条件。

推荐的合并顺序：**R1 → R2 → R3**（互相独立、价值高），然后 **R4**，接着 R5/E 随决策落地。

## 测试纪律（见 CLAUDE.md）

- 一次只跑一个 `pytest`；范围内运行串行执行；绝不 `pkill` 掉正在跑的测试。
- 每次运行都要限定范围：这里的 `test/backends/` 覆盖 backend 与 inbox-service 两套。
- 改变线路/子进程行为的步骤必须包含一次**真实 herdr** 检查 —— 过去那一整类 bug 都源于测试使用了线上根本不会出现的伪造线路结构。在写解析代码之前，先把真实的 `api snapshot` / `pane.updated` 帧采集成固定数据。
