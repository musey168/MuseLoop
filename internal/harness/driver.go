// Package harness 定义引擎驱动一个编码 agent 的最小接口。
//
// 调度器、工作区、验证链只依赖本包的 [Driver] 接口，不依赖任何具体实现；
// Codex 是 P0 唯一实现（internal/harness/codex），假 driver 供测试跑完整闭环。
// 接口只暴露引擎真正需要的能力：起进程、关进程、开线程、跑回合、续跑、健康检查。
// Codex 的 JSON-RPC 方法名与事件形状不外泄（ADR 0021 / docs/规格-架构.md 五）。
package harness

import "context"

// Driver 是引擎依赖的最小 harness 接口。一个 Driver 对应一个常驻的 harness 进程。
type Driver interface {
	// Start 起常驻的 harness 子进程；可重复调用，已起则无操作。
	Start(ctx context.Context) error
	// OpenThread 为一张工单开一个独立会话（线程），返回线程句柄。
	OpenThread(ctx context.Context, p OpenThreadParams) (Thread, error)
	// RunTurn 在一个线程上跑一回合，边跑边经 p.OnEvent 回事件，返回结果与用量。
	RunTurn(ctx context.Context, t Thread, p RunTurnParams) (TurnResult, error)
	// Resume 按线程 ID 接回上下文，校验上下文确实还在；丢失则返回错误，绝不静默开新线程。
	Resume(ctx context.Context, threadID string) (Thread, error)
	// Close 关掉常驻子进程；可重复调用。
	Close(ctx context.Context) error
	// Health 健康检查；进程不可用或握手失败时返回错误。
	Health(ctx context.Context) error
}

// Thread 是一个会话句柄。引擎只认它的 ID，并把它与工单建立映射后落库（会话身份 = 线程 ID）。
type Thread struct {
	ID string
}

// OpenThreadParams 是开线程的输入。
type OpenThreadParams struct {
	// IssueID 是工单号，用于日志与映射。
	IssueID string
	// WorkspacePath 是这张票的工作区目录，作为 agent 的 cwd。
	WorkspacePath string
}

// RunTurnParams 是一回合的输入。
type RunTurnParams struct {
	// Prompt 是本回合完整渲染后的提示词。
	Prompt string
	// OnEvent 在回合进行中回事件；须非 nil，实现不得在其返回后再调用。
	OnEvent func(Event)
}

// ExitReason 是一回合结束的原因。
type ExitReason string

const (
	ExitCompleted ExitReason = "completed" // 正常完成
	ExitFailed    ExitReason = "failed"    // 失败结束
)

// TurnResult 是一回合的结果。
type TurnResult struct {
	// ThreadID 是本回合所在线程（会话身份）。
	ThreadID string
	// ExitReason 是结束原因。
	ExitReason ExitReason
	// Usage 是本回合消耗的 token。
	Usage Usage
}

// EventType 是回合中事件的类别。只区分引擎要用的最小种类，Codex 的原始事件名不外泄。
type EventType string

const (
	EventText EventType = "text" // agent 的文本输出
	EventTool EventType = "tool" // 工具调用
)

// Event 是回合进行中的一条事件。
type Event struct {
	Type EventType
	Text string
}

// Usage 是一回合的 token 用量。
type Usage struct {
	InputTokens  int
	OutputTokens int
}
