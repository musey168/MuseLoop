# 双数据源：CAO 为主，herdr-core 补能力

App 同时接两个后端：编排、会话、状态和终端画面走 CAO 的 HTTP 路由与终端 WebSocket；herdr-core 独有的能力（机器管理、exec、文件读写、模板、keep）走 `hc connect` 子进程的 OpenRPC。一个 **terminal** 在 App 里只有一条记录，CAO 的 terminal 标识与 herdr-core 的地址一一对应。

## Considered Options

- 换 CAO + tmux 拿单一数据源。弃用：tmux 后端没有 **原生状态** 和事件收件箱，状态判定退回解析屏幕内容；herdr-core 的机器管理、exec、文件、模板、keep 全部没有替代。
- 只接 CAO。弃用：herdr-core 的独有能力做不了。

## Consequences

- 需要维护 CAO terminal 标识与 herdr-core 地址的映射。
- CAO 的状态本身来自 herdr-core 的 **原生状态**，两边不会打架。
