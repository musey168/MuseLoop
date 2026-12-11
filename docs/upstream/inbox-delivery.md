# 收件箱投递

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概览

当智能体用 `receiver_id` 和一条 `message` 调用 `send_message` 工具时，消息会被排入
数据库，并以带括号粘贴的形式投递到目标终端的输入区。在 tmux 后端上，括号如何施加
取决于宿主机的 tmux 版本（issue #413）：

- **tmux < 3.7**：museloop 用手工构造的 `ESC [200~` / `ESC [201~` 标记把缓冲区包起来，
  再用 `paste-buffer -r` 粘贴。这保证了即使对那些自己从不启用 bracketed paste 模式
  （DECSET 2004）的 TUI——例如 kiro-cli——也仍有带括号的分帧，于是多行消息会作为
  一次输入到达。
- **tmux >= 3.7**：粘贴的缓冲内容会经过 `vis(3)` 净化（防止括号结束注入的加固措施），
  所以手工构造的标记会渲染成字面的 `^[[200~` 垃圾。museloop 只加载原始消息字节并用
  `paste-buffer -p` 粘贴；tmux 会根据窗格的 DECSET 2004 状态有条件地发出真正的标记。
  从不启用 2004 的 TUI 会收到原始文本，多行内容按行提交——这是 tmux 认可语义，没有
  绕过办法，除了 `paste-buffer -S`，而 museloop 拒绝使用它，因为它会绕过净化。

投递有四条主要路径：

1. **立即**：API 端点（`POST /terminals/{id}/inbox/messages`）在持久化消息后立刻尝试
   投递
2. **状态事件**：在 tmux 后端上，`InboxService.run()` 消费 StatusMonitor 从终端输出
   发布的 `terminal.*.status` 事件，每次终端报告 IDLE 或 COMPLETED 时都尝试投递。
   两个 herdr 后端（herdr TUI 后端 `terminal.backend: "herdr"`，以及 Herdr app 后端
   `herdr-app`）不接入这条流水线；它们的收件箱服务改为在 herdr 自己的 `idle` 与
   `done` 智能体状态事件上尝试投递
3. **OpenCode 轮询器**：每个 `INBOX_POLLING_INTERVAL`（5s）为有待投递消息的 OpenCode
   终端尝试投递
4. **对账扫描**：每个 `INBOX_RECONCILE_INTERVAL`（30s）为其他路径漏掉的消息尝试投递
   （见[对账扫描](#对账扫描)）

还有少数其他调用方也会发起投递尝试，例如为转发回复而存在的委派回调服务，以及 herdr TUI
收件箱服务的 settle 重试。它们全都汇入 `InboxService.deliver_pending()`，由它根据终端
状态对投递进行门控。默认情况下，一次调用最多投递一条消息，即最老的那条 PENDING 消息。

### 每个终端同时只投一条

`deliver_pending()` 读取 PENDING 消息、检查终端状态、把消息标为 DELIVERED，然后发送
它。两条路径在同一时刻为同一个终端跑这个序列，可能都读到同一条消息并投递两次
（issue #406）。两把锁防止了这一点：

- **同一台服务器内**：`deliver_pending()` 拿一把按终端的锁，并在它下面跑完整序列
  （`_deliver_pending_locked()`）。发往同一个终端的投递一个接一个进行；发往不同终端的
  投递互不等待。
- **跨服务器**：`museloop-server` 在启动时对 `$MUSELOOP_HOME_DIR/server.lock` 取独占
  `flock`，当另一个服务器持有它时拒绝启动。同一数据目录上的两个服务器会各自扫描同一批
  待投递消息，这是进程内锁看不到的。

## 标准投递

默认情况下，只有当终端状态是 **IDLE** 或 **COMPLETED** 时才投递消息。这确保 provider
的 TUI 已经准备好接受输入，消息不会丢失或破坏终端状态。

发送本身（`dispatch_input`）还有自己的护栏，即 WAITING_USER_ANSWER 护栏。当终端的
智能体为人类打开了一个提问或审批对话框时，终端就处于 WAITING_USER_ANSWER。对于设置了
`blocks_orchestrated_input_while_waiting_user_answer` 的 provider，`dispatch_input` 在
该状态下拒绝一切编排输入（即 museloop 代表智能体发送的输入，包括收件箱消息）
（issue #896）。这覆盖了那种在状态检查与粘贴之间才打开的对话框：发送被拒绝，消息回到
PENDING，等对话框关闭后由后续的状态事件或对账扫描投递。状态为 ERROR 的终端（provider
进程可能已经退出）同样会被拒绝；那条消息会被标为 FAILED。

## 提交确认

一次投递是带括号粘贴、一个按 provider 固定延迟、然后按回车。这个延迟只是在猜 TUI 何时
就绪；猜错时 TUI 会吞掉回车，消息就留在 composer 里没有提交，而终端仍然读作 IDLE
（issue #78）。没有任何东西会抛错，而且消息已经是 DELIVERED 了，所以没有这项检查的话
发送方会永远等待，下一条消息会贴在第一条上面。

因此在每次粘贴之后，收件箱会等待证据表明接收方开始处理了**这次**投递：一个
PROCESSING / COMPLETED / WAITING_USER_ANSWER 状态，且它的输出生成戳比派发边界更新
（上一轮锁存的状态不算数）。输出生成是逐终端的计数器，每有一块终端输出到达就往前推进
一次；派发边界是在 `dispatch_input` 内部、任何按键到达窗格之前取样的它的值。Herdr app
后端没有输出生成，所以在那种后端上，一个 started 状态只要是 PROCESSING、或者与派发前
紧接着读到的状态不同，就算数；herdr-core 在发送之后做出的 `working` 或 `blocked` 报告
同样算数。

等待期间收件箱持有该终端的投递锁，所以同一个终端的下一条消息要等这次等待结束才会发送。

如果 `INBOX_SUBMIT_CONFIRM_TIMEOUT`（8s）内没有证据到达，就启动恢复流程，最多
`INBOX_SUBMIT_MAX_RESUBMITS`（2）次。恢复流程首先读取 provider 的 composer，也就是它
TUI 里那个可编辑的输入框：

| Provider 能…… | 恢复动作 |
|-----------------|----------|
| 读取自己的 composer 且文本还在（`extract_current_composer`：antigravity_cli、codex、claude_code、kiro_cli） | 只按一次回车 |
| 读取自己的 composer、文本没了，并且有直接状态探测（`supports_direct_status_probe`） | 完整重发 |
| 读不了自己的 composer（其余所有 provider） | 什么都不发送；这次丢弃会被记进日志 |

读不了 composer 时绝不会尝试完整重发：那会在第一份之上再贴一份，并把两份都提交。

直接状态探测是对窗格的实时读取，不依赖缓存状态。拥有它的 provider（kimi_cli、
opencode_cli、mcode）会在任何一种恢复动作之前先被探测，发现接收方已经在工作就算
「已确认」且什么都不发送。今天没有任何 provider 同时拥有 composer 读取器和直接状态
探测，所以「完整重发」这一行不会被任何随包发布的 provider 触及。

没有 composer 读取器的 provider 是 copilot_cli、cursor_cli、grok_cli、hermes、
kimi_cli、mcode、mock_cli、omp、opencode_cli 与 qwen_cli。`test/services/test_inbox_service.py`
里的 `TestInboxRecoveryCoverageByProvider` 把这份清单钉住（`NO_RECOVERY`），新增
composer 读取器的进展由 issue #1494 跟踪。

WAITING_USER_ANSWER 护栏保护对话框免受两条恢复路径的影响（issue #896）。完整重发在
`dispatch_input` 里使用这道护栏。只按回车那条路径在发送回车之前检查同一道护栏。当接收方
正等在一个提示上、且 provider 设置了 `blocks_orchestrated_input_while_waiting_user_answer`
时，它会跳过这次按键。为 Antigravity CLI、Claude Code 和 Codex 录制的对话框画面会遮住
composer。这道护栏也覆盖那些让 composer 保持可见的对话框。

代价：一次健康的投递要付一到两次状态读取。一次被丢弃的投递会持有**那个终端的**投递锁，
时间等于第一次等待，加上每次实际发出恢复动作后的又一次等待（用默认值最多 24s）。其他
终端不受影响：每次投递都跑在自己的工作线程上，各次扫描是散开的。
`POST /terminals/{id}/inbox/messages` 在粘贴到达窗格后就作答（受
`INBOX_IMMEDIATE_DELIVERY_WAIT` 约束，5s；或者客户端设置 `wait_for_outcome=true` 时受
`INBOX_DELIVERY_OUTCOME_WAIT` 约束，45s），而不是等确认之后。

有三种情况下不跑这项确认：

- **该设置被关闭。** 在启动 `museloop-server` 之前设置
  `MUSELOOP_INBOX_SUBMIT_CONFIRMATION=false` 可以关掉确认；此后投递的行为与 #78 之前
  一样（粘贴、回车、完事）。
- **急切投递**（见下文）。发送时接收方已经是 PROCESSING，或者处于
  WAITING_USER_ANSWER 且该 provider 没有设置
  `blocks_orchestrated_input_while_waiting_user_answer`（设置了的 provider 会改为把消息
  挂成 PENDING）。一个已经离开就绪状态的状态因此什么都证明不了。
- **herdr TUI 后端。** 它的收件箱服务在它的 asyncio 事件循环里根据 herdr 事件投递，
  而阻塞式等待会拖住整个会话的事件处理。这个跳过是按后端的，所以那里每一次投递都适用，
  包括立即尝试与各次扫描。Herdr app 后端在工作线程上投递，它会跑这项确认。

在这些情况下，被吞掉的回车检测不到，终端的投递锁会在发送返回后立刻释放。

## 急切投递

有些 provider（例如 Claude Code）的 TUI 在处理期间也会缓冲粘贴的输入。对这些 provider，
等 IDLE 会在智能体各轮之间引入不必要的延迟。

急切投递允许在 **PROCESSING** 期间投递消息，消除轮次之间的间隔。它也覆盖
**WAITING_USER_ANSWER**，但仅限那些 `blocks_orchestrated_input_while_waiting_user_answer`
为 False 的 provider。

设置了该属性的 provider（例如 Claude Code、Codex、MiniMax Code）是在声明：它的选择控件
会把粘贴的文本当作对当前打开对话框的回答。在那里投递会丢掉消息——它被标为 DELIVERED
却从未到达智能体——而末尾的回车会提交当前高亮的那个选项，于是收件箱消息就会回答一个
本该留给人类的问题（issue #896）。对这些 provider，消息保持 PENDING，等对话框关闭后由
正常的 IDLE/COMPLETED 消费方或对账扫描投递。

### 启用

在启动 museloop 服务器之前设置环境变量：

```bash
export MUSELOOP_EAGER_INBOX_DELIVERY=true
museloop-server
```

关闭时（默认），投递行为不变——消息等待 IDLE 或 COMPLETED。

### 双标志门控

急切投递要求两个条件同时成立：

1. **环境变量**（`MUSELOOP_EAGER_INBOX_DELIVERY=true`）：给运维方的全局急停开关
2. **Provider 能力**（`accepts_input_while_processing = True`）：按 provider 选择性开启

这避免了向那些 TUI 会在处理期间被不请自来的输入搞坏的 provider 误投消息。

### 哪些路径会急切投递

双标志门控在 `deliver_pending()` 内部检查，所以一条路径只有在终端处于 PROCESSING 时
调用 `deliver_pending()` 才会急切投递。`POST` 上的立即尝试会，以及对账扫描对过了
宽限期消息的尝试也会。状态事件触发只在终端报告 IDLE 或 COMPLETED（herdr 上是 `idle`
或 `done`）时才会，因此它们不会在一轮中途启动投递。

### Provider 能力：`accepts_input_while_processing`

`BaseProvider` 上的一个属性（默认 `False`），用来表明某 provider 的 TUI 在处理期间是否
能安全地缓冲粘贴输入。在支持这件事的 provider 里覆写为 `True`。

目前已开启：
- **Claude Code**（`ClaudeCodeProvider`）：Ink TUI 任何时候都缓冲输入
- **MiniMax Code**（`MiniMaxCodeProvider`）：无条件返回 `True`，没有 `_initialized` 门控

其他可能支持此事的 provider（欢迎贡献）：
- **Codex**：基于 TUI，可能缓冲输入
- **OpenCode**：基于 TUI，可能缓冲输入

为新 provider 启用时，覆写该属性：

```python
@property
def accepts_input_while_processing(self) -> bool:
    """This provider buffers pasted input during processing."""
    return self._initialized
```

`_initialized` 门控很重要——它避免了启动期间投递，那时 `get_status()` 返回 PROCESSING
但 REPL 其实还没就绪。

### 风险

| 风险 | 可能性 | 缓解措施 |
|------|-----------|------------|
| 在 PROCESSING 期间投递的消息丢失（智能体在轮次中途出错） | 低 | 消息状态是 DELIVERED；v1 可接受 |
| 急切投递时回车被吞掉，消息留在 composer 里未提交 | 未测量 | 无：急切投递不跑提交确认 |
| 该特性给非急切的 provider 带来回归 | 无 | provider 标志默认 False；只影响选择开启的 provider |

## 对账扫描

当接收终端在消息入队时*已经空闲*，立即路径与状态事件路径都可能漏掉一条消息：

- 那唯一一次立即尝试可能观察到一个瞬时陈旧的状态而跳过投递；以及
- 状态事件只在终端产生输出时才发布，而一个已经空闲的智能体从不产生输出。

两者都漏掉时，消息否则就会永远停在 `PENDING`（issue #131）。

一个与 provider 无关的后台扫描堵上了这个缺口。每个 `INBOX_RECONCILE_INTERVAL`（默认
30s），它为任何停留在 `PENDING` 超过 `INBOX_RECONCILE_GRACE_SECONDS`（默认 30s）的
消息重新尝试投递，并把路由送回与其他路径相同的那个 `deliver_pending()` 门控。工作量
随*积压*的接收方数量伸缩，而不是随智能体总数：没有东西卡住时，扫描只跑两个便宜的
查询就返回。

扫描还会把任何比宽限期更老、且接收终端已不存在的消息标为 FAILED（issue #708）。没有
任何路径能投递这样的消息，所以它被标为失败并记录下来，而不是一直停在 `PENDING`。

### 宽限期

扫描刻意忽略比宽限期更年轻的消息。这个窗口期由立即路径与状态事件路径负责投递；扫描
只接手那些它们明显已经获得过机会却错过的消息。这让扫描不会在刚入队的消息上与快路径
竞争，并把它与快路径的重叠降到最低。

### 与 OpenCode 轮询器的关系

扫描并不取代 OpenCode 轮询器。两者角色不同：OpenCode 轮询器是一个快速（5s）的主动
唤醒手段，针对那种 TUI 稳定下来后终端输出就不再变化的 provider；而扫描是一张慢速、
与 provider 无关的安全网。两者都为每个接收方调用 `deliver_pending()`，跑在最多
`INBOX_SWEEP_FANOUT`（8）个工作线程上。当它们互相重叠，或与快路径重叠时，按终端的锁
会防止一条消息被投递两次（重复唤醒竞态，issue #406，现已关闭）；宽限期则让扫描在实践
中不与快路径重叠。GH #115（事件驱动架构）已关闭。它没有移除 OpenCode 轮询器，后者
仍然是一个独立的、provider 专属的唤醒源。
