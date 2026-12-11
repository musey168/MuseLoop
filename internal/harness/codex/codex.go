// Package codex 是 harness.Driver 的 P0 唯一实现：用常驻 codex app-server 驱动 Codex。
//
// 本包只把引擎的调用翻译成 app-server 会话动作；真正的 JSON-RPC 子进程传输封在
// [AppServerClient] 这个可注入的接缝后面，由 #73 提供真实实现。本票提供一个
// 「未接线」空客户端，调用即报错（指向 #73），保证接缝清晰、失败不静默。
// 参考 Sortie internal/agent/codex/、internal/agent/jsonrpc/（只读形状，Apache-2.0）。
package codex

import (
	"context"
	"fmt"

	"github.com/musey168/museloop/internal/harness"
)

// AppServerClient 是 codex 与 app-server 子进程之间的接缝（接口）。
// #73 用真实 JSON-RPC 客户端实现它；本包据此把引擎动作翻译成协议调用。
type AppServerClient interface {
	// Start 起常驻 app-server 子进程并完成 initialize 握手。
	Start(ctx context.Context) error
	// ThreadStart 新开一个线程（会话），返回线程 ID（对应 thread/start）。
	ThreadStart(ctx context.Context, workspacePath string) (threadID string, err error)
	// TurnStart 在线程上跑一回合，边跑边回事件，返回结果（对应 turn/start）。
	TurnStart(ctx context.Context, threadID, prompt string, onEvent func(harness.Event)) (harness.TurnResult, error)
	// ThreadResume 按线程 ID 接回上下文，返回该线程历史回合数；0 表示上下文已丢失（thread/resume）。
	ThreadResume(ctx context.Context, threadID string) (turns int, err error)
	// Close 关子进程。
	Close(ctx context.Context) error
	// Health 健康检查（进程存活 + 握手可用）。
	Health(ctx context.Context) error
}

// Options 是构造 codex driver 的配置。P0 只有可执行文件路径；#73 可在此加 CODEX_HOME 等。
type Options struct {
	Path string
}

// Driver 实现 harness.Driver，把调用转给 AppServerClient。
type Driver struct {
	opts   Options
	client AppServerClient
}

var _ harness.Driver = (*Driver)(nil)

// New 用默认（尚未接线的）app-server 客户端构造 driver；真实传输由 #73 填入。
func New(opts Options) *Driver {
	return NewWithClient(opts, nil)
}

// NewWithClient 用指定客户端构造 driver；client 为 nil 时用未接线客户端。
// 测试注入假客户端、#73 注入真实客户端都走这里。
func NewWithClient(opts Options, client AppServerClient) *Driver {
	if client == nil {
		client = notWiredClient{}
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
		return harness.Thread{}, fmt.Errorf("续跑线程 %s 失败：%w", threadID, err)
	}
	if turns == 0 {
		// 续跑拿回的线程没有历史回合 = 上下文已丢失，按失败处理，绝不静默开新线程（ADR 0004）。
		return harness.Thread{}, fmt.Errorf("线程 %s 上下文丢失（历史回合为空），不续跑", threadID)
	}
	return harness.Thread{ID: threadID}, nil
}

func (d *Driver) Close(ctx context.Context) error {
	return d.client.Close(ctx)
}

func (d *Driver) Health(ctx context.Context) error {
	return d.client.Health(ctx)
}

// notWiredClient 是真实传输未接线时的占位客户端：除 Close 外一切调用都报错并指向 #73。
type notWiredClient struct{}

var errNotWired = fmt.Errorf("codex app-server 客户端尚未接线（真实 JSON-RPC 子进程实现见 #73）")

func (notWiredClient) Start(context.Context) error { return errNotWired }

func (notWiredClient) ThreadStart(context.Context, string) (string, error) { return "", errNotWired }

func (notWiredClient) TurnStart(context.Context, string, string, func(harness.Event)) (harness.TurnResult, error) {
	return harness.TurnResult{}, errNotWired
}

func (notWiredClient) ThreadResume(context.Context, string) (int, error) { return 0, errNotWired }

func (notWiredClient) Close(context.Context) error { return nil }

func (notWiredClient) Health(context.Context) error { return errNotWired }
