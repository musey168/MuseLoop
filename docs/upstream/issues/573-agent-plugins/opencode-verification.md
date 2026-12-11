# OpenCode MCP 禁用机制 —— 验证记录

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**摘要。** `enabled: false` 确实能阻止 OpenCode 为 `type: "local"` 的 MCP server 派生
子进程 —— 既通过了对随包产物的**源码**阅读**确认**，也通过了一次带阳性对照的**实证**
运行**确认**。因此方案 3（写 `enabled: false` 而不是删除条目 —— 见 `design.md`
§10a）是安全的。本文记录下这些证据，以便在锁定的 OpenCode 版本变化时这条偏离仍可复核。

---

## 环境与配置隔离

- **版本：** `opencode --version` → `1.18.15`
- **二进制（源码证据目标）：** `/opt/homebrew/bin/opencode` →
  `/opt/homebrew/Cellar/opencode/1.18.15/libexec/lib/node_modules/opencode-ai/bin/opencode.exe`
  （一个 143 MB 的 Bun 编译 Mach-O arm64 二进制；JS/TS 以压缩形式嵌在 `bunfs` 包里 ——
  与 `.../node_modules/opencode-darwin-arm64/bin/opencode` 是同一批字节）。
- **隔离（绝不触碰真实用户配置）：** 这是从包自带的路径解析器中确定的，不是猜的。
  OpenCode 把它的配置目录解析为 `$XDG_CONFIG_HOME/opencode`（home 走
  `OPENCODE_TEST_HOME`，否则走 `homedir()`）。每次探测都加载环境文件
  `/tmp/opencode-probe/env.sh`，把 `HOME`、`OPENCODE_TEST_HOME`、`XDG_CONFIG_HOME`、
  `XDG_DATA_HOME`、`XDG_STATE_HOME`、`XDG_CACHE_HOME` 全部设在 `/tmp/opencode-probe/`
  之下，另加 `OPENCODE_DISABLE_PROJECT_CONFIG=1`、`OPENCODE_DISABLE_AUTOUPDATE=1`、
  `OPENCODE_DISABLE_MODELS_FETCH=1` 和 `--pure`（不加载外部 plugin）。没有设置任何
  凭据；也不需要模型调用，因为 `opencode mcp list` 不调用模型就能构造 MCP 状态。
- **隔离已通过 `opencode debug paths --pure` 实证验证**：

  ```
  home       /tmp/opencode-probe/home
  data       /tmp/opencode-probe/xdg/data/opencode
  config     /tmp/opencode-probe/xdg/config/opencode
  state      /tmp/opencode-probe/xdg/state/opencode
  cache      /tmp/opencode-probe/xdg/cache/opencode
  ```

  真实的 `~/.config/opencode/opencode.json` **运行前不存在，事后也从未被创建**
  （运行前检查过；museloop 仓库的 `git status` 显示没有 `.opencode/` 或 `.gitignore`
  之类的残留 —— 只有本来就未跟踪的 `AGENTS.md`）。所有探测配置都放在
  `/tmp/opencode-probe/xdg/config/opencode/opencode.json` —— 这正是 OpenCode 读取全局
  `opencode.json` 的相对位置，也就是真实的代码路径，只是换了个地方。
- **触发命令：** `opencode mcp list` —— 它会调用 `MCP.status()`，而后者会强制惰性的
  `MCP.state` 构造出来，这正是派生已启用 server 的动作。已确认不需要模型/鉴权。

探测配置用的正是 **museloop 写出的精确形状**
（`opencode_config.py:translate_mcp_server_config`）：
`{"type": "local", "command": [...], "enabled": <bool>}`。

---

## `enabled: false` 能阻止子进程被派生

### 源码证据

下面所有片段都取自上述二进制内嵌的服务端 **MCP 模块**（通过 `strings` 提取；该模块
可通过它的状态结构标识符 `MCPStatusConnected/Disabled/Failed/NeedsAuth` 辨认）。禁用
哨兵值只定义了一次：

```js
J = { status: { status: "disabled" } }
```

**闸门 #1 —— 状态构造循环（`MCP.state`）。** 它遍历 `config.mcp`，对任何
`enabled === false` 的条目记录一个 `disabled` 状态，并在调用创建/派生函数 `w` **之前**
就 `return`：

```js
// A = Instance.state("MCP.state"): builds runtime state, spawning enabled servers
let Z = V.mcp ?? {};                                  // Z = config.mcp
return yield* $.forEach(Object.entries(Z), ([I, E]) => $.gen(function*() {
  if (!j1(E)) {                                        // j1 = "is object with a 'type'"
    yield* $.logError("Ignoring MCP config entry without type", { key: I });
    return;
  }
  if (E.enabled === !1) {                              // enabled === false
    N.status[I] = { status: "disabled" };              // mark disabled...
    return;                                            // ...and STOP. w() never called.
  }
  let k = yield* w(I, E);                              // else: create -> spawn
  if (N.status[I] = k.status, k.mcpClient) { /* store client */ }
}), { concurrency: "unbounded" });
```

**闸门 #2 —— 创建函数 `w`（`MCP.create`），纵深防御。** 即使走到了这里，它也会在
派发到 remote/local 连接之前，先在 `enabled === false` 上短路：

```js
w = $.fn("MCP.create")(function*(V, F) {
  if (F.enabled === !1) return J;                      // J = { status: { status: "disabled" } }
  let { client: Z, status: N } = F.type === "remote"
      ? yield* B(V, F)                                 // connectRemote
      : yield* K(V, F);                                // connectLocal  <-- the only spawn path
  ...
});
```

**派生动作本身只存在于 `connectLocal`（`K`）里** —— 子进程用 Bun 的派生器 `j2` 构造，
而这段代码**只有**在 `enabled !== false` 时才可达（经由 `w`，经由状态循环）：

```js
K = $.fn("MCP.connectLocal")(function*(V, F) {
  let [Z, ...N] = F.command,                           // Z = command[0], N = args
      I = yield* X0.directory,
      E = F.cwd ? N5.resolve(I, F.cwd) : I,
      k = new j2({ stderr: "pipe", command: Z, args: N, cwd: E,
                   env: { ...process.env, ...(Z === "opencode" ? { BUN_BE_BUN: "1" } : {}), ...F.environment } });
  return yield* W(k, F.timeout ?? UD).pipe(
    $.map((m) => ({ client: m, status: { status: "connected" } })),
    $.catch((m) => $.succeed({ client: void 0,           // spawn/connect failure is CAUGHT...
                               status: { status: "failed", error: <msg> } })) // ...-> "failed", NOT fatal
  );
});
```

结论（源码层面）：`enabled` 上的 `false` 值在两个彼此独立的位置以严格的 `=== false`
做了检查，两者都在 `connectLocal` 运行之前返回，所以 `new j2({command, args, ...})`
这个子进程永远不会被构造出来。

### 实证证据（带阳性对照）

配置（两个条目在同一个文件里，形状与 museloop 完全一致）：

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "probe-enabled":  { "type": "local", "command": ["/tmp/opencode-probe/wrap_enabled.sh",  "hello-enabled"],  "enabled": true  },
    "probe-disabled": { "type": "local", "command": ["/tmp/opencode-probe/wrap_disabled.sh", "hello-disabled"], "enabled": false }
  }
}
```

每个包装脚本在操作系统执行它时向一个哨兵文件追加 `pid/ppid/time/argv`，然后退出
（我们证明的是*派生*，不是讲 MCP）。运行的命令：

```
opencode mcp list --pure --print-logs --log-level INFO
```

原始结果：

```
┌  MCP Servers
... level=WARN message="server unavailable" key=probe-enabled type=local status=failed
●  ✗ probe-enabled failed
│      MCP error -32000: Connection closed
│      /tmp/opencode-probe/wrap_enabled.sh hello-enabled
●  ○ probe-disabled disabled
│      /tmp/opencode-probe/wrap_disabled.sh hello-disabled
└  2 server(s)

=== SENTINELS ===
-- enabled.spawned --
ENABLED spawned pid=89700 ppid=89619 time=1786315312.258211000 argv=[hello-enabled]
-- disabled.spawned --
MISSING (expected)
```

- **阳性对照命中：** `enabled.spawned` **存在** —— 说明这套探针能够、也确实观测到了一次
  派生。（`probe-enabled` 显示 `✗ failed / Connection closed`，只是因为包装脚本退出时
  没完成 MCP 握手；但进程确实被派生出来了，这正是要点。）
- **`disabled.spawned` 缺失** —— `enabled: false` 阻止了派生。
- OpenCode 自己给 `probe-disabled` 的状态是 `○ disabled`，与源码里的
  `{ status: "disabled" }` 一致。

**结论：`enabled: false` 阻止子进程派生 —— 方案 3 成立。**

---

## 带不存在的 `command` 的禁用条目不会引发配置错误

这是卸载之后的真实状态：一个被禁用、其 `PLUGIN_ROOT`（以及可执行文件本身）已被删除
的条目。配置：

```json
{ "mcp": { "gone-plugin-srv": { "type": "local",
  "command": ["/tmp/opencode-probe/does-not-exist-ever", "--serve"], "enabled": false } } }
```

（已确认 `/tmp/opencode-probe/does-not-exist-ever` 不存在。）

```
$ opencode mcp list --pure --print-logs --log-level INFO      # EXIT=0
┌  MCP Servers
●  ○ gone-plugin-srv disabled
│      /tmp/opencode-probe/does-not-exist-ever --serve
└  1 server(s)

$ opencode debug config --pure                                 # EXIT=0
{ "$schema": "...", "mcp": { "gone-plugin-srv": { "type": "local",
  "command": ["/tmp/opencode-probe/does-not-exist-ever", "--serve"], "enabled": false } },
  "agent": {}, "mode": {}, "plugin": [], "command": {}, "username": "plau" }
```

- `mcp list` 退出码 **0**；`debug config` 退出码 **0**。配置解析和解析路径都干净利落；
  该条目被报告为 `○ disabled`。
- 没有发生任何派生尝试（`disabled.spawned` 不存在）—— 那条不存在的路径根本没被碰过，
  正如源码所预测的。

**结论：指向已删除可执行文件的禁用条目是无害的 —— OpenCode 正常启动，也不报配置错误。**

---

## `enabled: true` 但命令缺失：每次启动都「failed」派生，不崩溃

这正是「之前」状态 Finding 1 所描述的。配置与上一种情况相同，只是 `enabled: true`：

```json
{ "mcp": { "gone-plugin-srv": { "type": "local",
  "command": ["/tmp/opencode-probe/does-not-exist-ever", "--serve"], "enabled": true } } }
```

```
$ opencode mcp list --pure --print-logs --log-level INFO      # EXIT=0  (opencode itself does NOT crash)
┌  MCP Servers
... level=WARN message="server unavailable" key=gone-plugin-srv type=local status=failed
●  ✗ gone-plugin-srv failed
│      ENOENT: no such file or directory, posix_spawn '/tmp/opencode-probe/does-not-exist-ever'
│      /tmp/opencode-probe/does-not-exist-ever --serve
└  1 server(s)
```

- 可观测症状：server 状态为 `✗ failed`，带
  `ENOENT: no such file or directory, posix_spawn '/tmp/opencode-probe/does-not-exist-ever'`，
  外加一行 `level=WARN message="server unavailable" ... status=failed` 日志。
- `opencode mcp list` 仍然以 **0** 退出 —— 这个失败被捕获了
  （`connectLocal` 里的 `$.catch → { status: "failed" }`），对 OpenCode 不是致命的。

**结论：一个 `enabled: true` 且命令被删除的条目，会在每次启动时产生一次失败的
`posix_spawn`（ENOENT）和一条 "server unavailable" 警告 —— 也就是一种永久性的、
每次启动都会重试的失败派生。这恰恰就是 Finding 1 记录的危害，也恰恰是方案 3 消除掉的
东西。**

---

## 惰性命令回退（`command: ["true"]`）—— 不需要

这个回退方案原本**只在 `enabled: false` 没能阻止派生时**才会被启用。上面的结果表明它
确实能阻止，所以这个回退是不必要的，也没有被启用过。（备案一下：假设真的走到
`command: ["true"]` 的源码路径，它仍然会派生 `true`，后者立即以 0 退出，于是会像已启用
的阳性对照那样报告 `failed`/"Connection closed" —— 也就是说它严格劣于
`enabled: false`，后者给出一个干净的 `disabled` 状态，且完全没有派生。）

---

## 对修复方案的影响

- **方案 3 如推荐那样是安全的。** 在 museloop 投递的 `type: "local"` 条目上设置
  `"enabled": false`（JSON 布尔值）能阻止 OpenCode 1.18.15 派生它 —— 源码层面已验证
  （派生前有两道严格的 `=== false` 闸门），实证层面也已验证（阳性对照命中；禁用条目
  从未被派生）。它同时也消除了 Q3 的危害：卸载后的状态变成一个干净的 `disabled`，
  而不是每次启动都来一次 `ENOENT posix_spawn` 失败。

- **移除后的检查应该是观察式的，而不是回读配置。** 执行 `museloop plugin remove`
  之后，要断言的是 OpenCode 的运行时视图：`opencode mcp list` 把 museloop/plugin 的
  server 报告为 **`disabled`（○）**，而不是 `connected`/`failed`，并且没有为它派生任何
  子进程。这比重新读一遍刚写下的 JSON 更有说服力，而且也不需要模型。（注意跨 provider
  的注意事项依然成立：「彻底消失」只对 Kiro/Copilot 成立；对 OpenCode 正确的断言是
  「显示为 disabled / 不派生」。）

- **需要明确记录的偏离（就像 Kiro 的 `pathlib`-vs-`glob` 拆分那样）：方案 3 会留下用户
  可见的惰性垃圾。** 禁用条目并没有被移除 —— `opencode mcp list` 仍然会列出它（显示为
  `○ disabled`），并打印它那条已经悬空的命令行。这只是表面问题，但用户检查自己的 MCP
  server 时，会看到残留的 museloop/plugin 条目在安装/移除循环中不断堆积。后续的方案 1
  （记录投递过的名字并清理它们）或方案 2（`x-museloop-plugin` 标记加清理）仍然是最终的
  清理路径。#1154 实现了方案 1 的记录那一半（在 `museloop-grants.json` 里为每个投递
  条目存一个指纹）；清理那部分仍然没做。

- **对实现者的正确性约束：必须写 JSON 布尔值 `false`，绝不能是字符串/数字。**
  这个闸门是严格的 `enabled === false`。`"false"`、`0` 或 `null` 在这个用途上全都是
  真值，OpenCode **会**派生。museloop 的辅助函数在 `opencode_config.py:124`
  （`"enabled": True`）已经输出的是真布尔值，所以通过 `json.dumps` 把它翻成 `False`
  是正确的；只是别把它字符串化。

- **优先用 `enabled: false`，而不是去掉条目的 `type`。** OpenCode 的 `j1` 守卫会忽略
  任何缺少 `type` 的条目，并且**每次**启动都记录
  `logError("Ignoring MCP config entry without type")`。`enabled: false` 给出一个
  干净的 `disabled` 状态且没有错误日志，所以它是更好的惰性状态。

- **museloop 侧的测试无法捕捉这里未来可能出现的 OpenCode 行为变化** —— 这是压缩包里的
  第三方行为。要在偏离记录里锁定观察到的版本（**针对 OpenCode 1.18.15 验证过**），
  这样将来升级版本时就是一个需要重新验证的提示。这条结论**不**涉及 Finding 2
  （安装侧静默覆盖用户手写条目）；那个仍然需要单独的安装侧「名字已存在且不是 museloop
  放进去的」守卫。
