// Package codex 是 harness.Driver 的 P0 唯一实现：用常驻 codex app-server 驱动 Codex。
//
// 本包把引擎的调用翻译成 app-server 会话动作；真正的 JSON-RPC 子进程传输封在
// [AppServerClient] 接缝后面，默认实现是 [AppServer]（真实 codex app-server 子进程 + JSON-RPC over stdio）。
// 线程↔工单映射经 [SessionStore] 落库，线程即会话身份；子进程异常退出由 AppServer 自愈重启。
// 参考 Sortie internal/agent/codex/、internal/agent/jsonrpc/（只读形状，Apache-2.0）。
package codex

import (
	"context"
	"errors"
	"fmt"

	"github.com/musey168/museloop/internal/harness"
)

// ErrContextLost 表示 thread/resume 证明上下文已不存在（无 rollout 或历史回合为空）。
// 续跑这类线程按失败处理，绝不静默开新线程（ADR 0004 缺点 2）。引擎可用 errors.Is
// 识别它并记为失败原因 resume_lost。
var ErrContextLost = errors.New("上下文丢失")

// AppServerClient 是 codex 与 app-server 子进程之间的接缝（接口）。
// #73 用真实 JSON-RPC 客户端实现它；本包据此把引擎动作翻译成协议调用。
type AppServerClient interface {
	// Start 起常驻 app-server 子进程并完成 initialize 握手。
	Start(ctx context.Context) error
	// ThreadStart 新开一个线程（会话），返回线程 ID（对应 thread/start）。
	ThreadStart(ctx context.Context, workspacePath string) (threadID string, err error)
	// TurnStart 在线程上跑一回合，边跑边回事件，返回结果（对应 turn/start）。
	TurnStart(ctx context.Context, threadID, prompt string, onEvent func(harness.Event)) (harness.TurnResult, error)
	// ThreadResume 按线程 ID 接回上下文，返回该线程历史回合数（thread/resume）。
	// 线程无 rollout（不存在 / 空历史）时返回包装 ErrContextLost 的错误；其它错误原样返回。
	ThreadResume(ctx context.Context, threadID string) (turns int, err error)
	// Close 关子进程。
	Close(ctx context.Context) error
	// Health 健康检查（进程存活 + 握手可用）。
	Health(ctx context.Context) error
}

// Options 是构造 codex driver 的配置。
type Options struct {
	// Path 是 codex 可执行文件；空则用 PATH 里的 codex。
	Path string
	// CodexHome 是私有 CODEX_HOME（#74 接缝）；空则用 codex 默认 ~/.codex。
	CodexHome string
	// Args 是追加给 `codex app-server` 的参数（如 provider 的 -c 覆盖）。
	Args []string
	// Env 是追加的进程环境变量（如 MINIMAX_API_KEY=...）；不写日志、不落库。
	Env []string
	// Attempt 是本线程所属的第几次尝试，写入 sessions.attempt。
	Attempt int
	// Sessions 用于把线程↔工单映射落库；nil 则不落库（例如只验证翻译逻辑的测试）。
	Sessions SessionStore
}

// SessionStore 是线程↔工单映射的落库接缝。参数用基本类型，避免 harness 反向依赖 store。
type SessionStore interface {
	// RecordSession 记录新开的线程及其工单；同线程重复记录即更新。
	RecordSession(ctx context.Context, threadID, issueID string, attempt int, codexHome string) error
	// MarkSessionLost 把线程标记为上下文已丢（resume 后 turns 为空）。
	MarkSessionLost(ctx context.Context, threadID string) error
}

// Driver 实现 harness.Driver，把调用转给 AppServerClient。
type Driver struct {
	opts   Options
	client AppServerClient
}

var _ harness.Driver = (*Driver)(nil)

// New 用真实的 app-server 客户端构造 driver（进程在 Start 时才拉起）。
func New(opts Options) *Driver {
	return NewWithClient(opts, nil)
}

// NewWithClient 用指定客户端构造 driver；client 为 nil 时用真实客户端。
// 测试注入假客户端、组合根注入真实客户端都走这里。
func NewWithClient(opts Options, client AppServerClient) *Driver {
	if client == nil {
		client = NewAppServer(opts)
	}
	return &Driver{opts: opts, client: client}
}

func (d *Driver) Start(ctx context.Context) error {
	return d.client.Start(ctx)
}

func (d *Driver) OpenThread(ctx context.Context, p harness.OpenThreadParams) (harness.Thread, error) {
	id, err := d.client.ThreadStart(ctx, p.WorkspacePath)
	if err != nil {
		return harness.Thread{}, fmt.Errorf("为工单 %s 开线程失败：%w", p.IssueID, err)
	}
	if d.opts.Sessions != nil {
		if err := d.opts.Sessions.RecordSession(ctx, id, p.IssueID, d.opts.Attempt, d.opts.CodexHome); err != nil {
			return harness.Thread{}, fmt.Errorf("为工单 %s 记录线程映射失败：%w", p.IssueID, err)
		}
	}
	return harness.Thread{ID: id}, nil
}

func (d *Driver) RunTurn(ctx context.Context, t harness.Thread, p harness.RunTurnParams) (harness.TurnResult, error) {
	res, err := d.client.TurnStart(ctx, t.ID, p.Prompt, p.OnEvent)
	if err != nil {
		return harness.TurnResult{}, fmt.Errorf("线程 %s 跑回合失败：%w", t.ID, err)
	}
	return res, nil
}

func (d *Driver) Resume(ctx context.Context, threadID string) (harness.Thread, error) {
	turns, err := d.client.ThreadResume(ctx, threadID)
	if err != nil {
		if errors.Is(err, ErrContextLost) {
			// app-server 对无 rollout 的线程返回 -32600（"no rollout found"），语义同为上下文丢失。
			return harness.Thread{}, d.markContextLost(ctx, threadID, err)
		}
		return harness.Thread{}, fmt.Errorf("续跑线程 %s 失败：%w", threadID, err)
	}
	if turns == 0 {
		// 续跑拿回的线程没有历史回合 = 上下文已丢失，按失败处理，绝不静默开新线程（ADR 0004）。
		return harness.Thread{}, d.markContextLost(ctx, threadID, nil)
	}
	return harness.Thread{ID: threadID}, nil
}

// markContextLost 把线程标 lost（含写运行历史），并返回可用 errors.Is 识别的丢失错误。
// 标库失败不掩盖主因，但要把失败一并带出来，避免"以为记了其实没记"。
func (d *Driver) markContextLost(ctx context.Context, threadID string, cause error) error {
	var tail string
	if d.opts.Sessions != nil {
		if err := d.opts.Sessions.MarkSessionLost(ctx, threadID); err != nil {
			tail = fmt.Sprintf("；且记录丢失状态失败：%v", err)
		}
	}
	reason := "续跑未接回任何历史回合（回合为空）"
	if cause != nil {
		reason = fmt.Sprintf("续跑失败（%v）", cause)
	}
	return fmt.Errorf("%w：线程 %s %s，按失败处理，不续跑也不新开线程%s", ErrContextLost, threadID, reason, tail)
}

func (d *Driver) Close(ctx context.Context) error {
	return d.client.Close(ctx)
}

func (d *Driver) Health(ctx context.Context) error {
	return d.client.Health(ctx)
}
