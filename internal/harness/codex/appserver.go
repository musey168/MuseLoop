package codex

// 本文件是 AppServerClient 的真实实现：常驻一个 codex app-server 子进程，
// 用换行分隔的 JSON-RPC over stdio 驱动（initialize → thread/start → turn/start）。
// 子进程异常退出由 watch 发现并自动重启，重启期间映射等状态留在 store，不丢。
// 参考 Sortie internal/agent/codex/（只读形状，Apache-2.0 §4）。

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/musey168/museloop/internal/harness"
)

const (
	handshakeTimeout      = 60 * time.Second
	restartInitialBackoff = 200 * time.Millisecond
	restartMaxBackoff     = 5 * time.Second
	killGrace             = 3 * time.Second
)

var (
	errAppServerClosed     = errors.New("codex app-server 已关闭")
	errAppServerNotRunning = errors.New("codex app-server 未启动")
)

// AppServer 实现 [AppServerClient]：进程常驻、按线程隔离、异常退出自愈重启。
type AppServer struct {
	opts Options

	startMu sync.Mutex
	mu      sync.Mutex
	proc    *subprocess
	closed  bool
	closedC chan struct{}
	wg      sync.WaitGroup
}

// subprocess 是一次拉起的子进程及其连接。
type subprocess struct {
	cmd     *exec.Cmd
	conn    *jsonrpcConn
	done    chan struct{} // cmd.Wait 返回后关闭
	waitErr error
	stderr  *tailBuffer
}

// NewAppServer 构造真实客户端；不在此拉起进程，Start 时才起。
func NewAppServer(opts Options) *AppServer {
	return &AppServer{opts: opts, closedC: make(chan struct{})}
}

var _ AppServerClient = (*AppServer)(nil)

// Start 拉起常驻子进程并完成 initialize 握手；已起则无操作（幂等）。
func (a *AppServer) Start(ctx context.Context) error {
	a.startMu.Lock()
	defer a.startMu.Unlock()

	a.mu.Lock()
	if a.closed {
		a.mu.Unlock()
		return errAppServerClosed
	}
	if a.proc != nil {
		a.mu.Unlock()
		return nil
	}
	a.mu.Unlock()

	p, err := a.spawn(ctx)
	if err != nil {
		return err
	}
	a.mu.Lock()
	if a.closed {
		a.mu.Unlock()
		p.stop()
		return errAppServerClosed
	}
	a.proc = p
	a.wg.Add(1)
	a.mu.Unlock()
	go a.watch(p)
	return nil
}

// spawn 拉一个子进程、建连接、完成握手。失败时清理已起的一半。
func (a *AppServer) spawn(ctx context.Context) (*subprocess, error) {
	path := strings.TrimSpace(a.opts.Path)
	if path == "" {
		path = "codex"
	}
	args := append([]string{"app-server"}, a.opts.Args...)
	cmd := exec.Command(path, args...)

	env := os.Environ()
	if a.opts.CodexHome != "" {
		env = append(env, "CODEX_HOME="+a.opts.CodexHome)
	}
	env = append(env, a.opts.Env...)
	cmd.Env = env

	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, fmt.Errorf("取 codex app-server 输出管道失败：%w", err)
	}
	stdin, err := cmd.StdinPipe()
	if err != nil {
		return nil, fmt.Errorf("取 codex app-server 输入管道失败：%w", err)
	}
	stderr := &tailBuffer{max: 8 << 10}
	cmd.Stderr = stderr

	if err := cmd.Start(); err != nil {
		return nil, fmt.Errorf("拉起 codex app-server 失败（%s）：%w", path, err)
	}
	conn := newJSONRPCConn(stdin, stdout)
	p := &subprocess{cmd: cmd, conn: conn, done: make(chan struct{}), stderr: stderr}

	hctx, cancel := context.WithTimeout(ctx, handshakeTimeout)
	defer cancel()
	if err := a.handshake(hctx, conn); err != nil {
		p.stop()
		return nil, err
	}
	return p, nil
}

// handshake 发 initialize 请求（含 clientInfo 与 experimentalApi 能力），再发 initialized 通知。
func (a *AppServer) handshake(ctx context.Context, conn *jsonrpcConn) error {
	params := map[string]any{
		"clientInfo":   map[string]any{"name": "museloop", "title": "museloop", "version": "0.1.0"},
		"capabilities": map[string]any{"experimentalApi": true},
	}
	if _, err := conn.Call(ctx, "initialize", params); err != nil {
		return fmt.Errorf("initialize 握手失败：%w", err)
	}
	if err := conn.Notify("initialized", map[string]any{}); err != nil {
		return fmt.Errorf("发送 initialized 通知失败：%w", err)
	}
	return nil
}

// watch 等子进程退出；非主动关闭时按退避自动重启，保证进程数恒为 1。
func (a *AppServer) watch(p *subprocess) {
	defer a.wg.Done()
	p.waitErr = p.cmd.Wait()
	close(p.done)

	a.mu.Lock()
	if a.closed || a.proc != p {
		a.mu.Unlock()
		return
	}
	a.proc = nil
	a.mu.Unlock()

	fmt.Fprintf(os.Stderr, "museloop: codex app-server 意外退出（%v），开始自动重启；stderr 尾部：%s\n",
		p.waitErr, p.stderr.String())

	backoff := restartInitialBackoff
	for {
		select {
		case <-a.closedC:
			return
		case <-time.After(backoff):
		}
		np, err := a.spawn(context.Background())
		if err != nil {
			fmt.Fprintf(os.Stderr, "museloop: 重启 codex app-server 失败：%v；%s 后重试\n", err, backoff)
			backoff *= 2
			if backoff > restartMaxBackoff {
				backoff = restartMaxBackoff
			}
			continue
		}
		a.mu.Lock()
		if a.closed {
			a.mu.Unlock()
			np.stop()
			return
		}
		a.proc = np
		a.wg.Add(1)
		a.mu.Unlock()
		fmt.Fprintf(os.Stderr, "museloop: codex app-server 已重启（新 pid %d）\n", np.cmd.Process.Pid)
		go a.watch(np)
		return
	}
}

func (a *AppServer) current() (*subprocess, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.closed {
		return nil, errAppServerClosed
	}
	if a.proc == nil {
		return nil, errAppServerNotRunning
	}
	return a.proc, nil
}

// ThreadStart 新开线程（会话），返回线程 ID。
func (a *AppServer) ThreadStart(ctx context.Context, workspacePath string) (string, error) {
	p, err := a.current()
	if err != nil {
		return "", err
	}
	params := map[string]any{
		"cwd":            workspacePath,
		"approvalPolicy": "never",
	}
	res, err := p.conn.Call(ctx, "thread/start", params)
	if err != nil {
		return "", fmt.Errorf("thread/start 失败：%w", err)
	}
	var out struct {
		Thread struct {
			ID string `json:"id"`
		} `json:"thread"`
	}
	if err := json.Unmarshal(res, &out); err != nil {
		return "", fmt.Errorf("解析 thread/start 响应失败：%w", err)
	}
	if out.Thread.ID == "" {
		return "", fmt.Errorf("thread/start 未返回线程 ID")
	}
	return out.Thread.ID, nil
}

// TurnStart 在线程上跑一回合，边跑边回事件，直到 turn/completed。
func (a *AppServer) TurnStart(ctx context.Context, threadID, prompt string, onEvent func(harness.Event)) (harness.TurnResult, error) {
	p, err := a.current()
	if err != nil {
		return harness.TurnResult{}, err
	}
	col := newEventCollector()
	cancel := p.conn.Subscribe(col.push)
	defer cancel()

	params := map[string]any{
		"threadId": threadID,
		"input":    []map[string]any{{"type": "text", "text": prompt}},
	}
	res, err := p.conn.Call(ctx, "turn/start", params)
	if err != nil {
		return harness.TurnResult{}, fmt.Errorf("turn/start 失败：%w", err)
	}
	var started struct {
		Turn struct {
			ID string `json:"id"`
		} `json:"turn"`
	}
	if err := json.Unmarshal(res, &started); err != nil {
		return harness.TurnResult{}, fmt.Errorf("解析 turn/start 响应失败：%w", err)
	}
	turnID := started.Turn.ID

	result := harness.TurnResult{ThreadID: threadID, ExitReason: harness.ExitFailed}
	for {
		for _, m := range col.drain() {
			if done, out := handleTurnEvent(m, threadID, turnID, onEvent, &result); done {
				return out, nil
			}
		}
		select {
		case <-ctx.Done():
			return result, ctx.Err()
		case <-p.done:
			return result, fmt.Errorf("codex app-server 进程在回合中退出（线程 %s）", threadID)
		case <-col.wake:
		}
	}
}

// handleTurnEvent 处理一条通知；回合结束时 done=true 并给出最终结果。
func handleTurnEvent(m incoming, threadID, turnID string, onEvent func(harness.Event), result *harness.TurnResult) (done bool, out harness.TurnResult) {
	switch m.Method {
	case "item/agentMessage/delta":
		var n struct {
			Delta    string `json:"delta"`
			ThreadID string `json:"threadId"`
			TurnID   string `json:"turnId"`
		}
		if json.Unmarshal(m.Params, &n) == nil && n.ThreadID == threadID && n.TurnID == turnID && onEvent != nil {
			onEvent(harness.Event{Type: harness.EventText, Text: n.Delta})
		}
	case "item/started":
		var n struct {
			ThreadID string `json:"threadId"`
			TurnID   string `json:"turnId"`
			Item     struct {
				Type string `json:"type"`
			} `json:"item"`
		}
		if json.Unmarshal(m.Params, &n) == nil && n.ThreadID == threadID && n.TurnID == turnID && isToolItem(n.Item.Type) && onEvent != nil {
			onEvent(harness.Event{Type: harness.EventTool, Text: n.Item.Type})
		}
	case "thread/tokenUsage/updated":
		var n struct {
			ThreadID   string `json:"threadId"`
			TurnID     string `json:"turnId"`
			TokenUsage struct {
				Last struct {
					InputTokens  int `json:"inputTokens"`
					OutputTokens int `json:"outputTokens"`
				} `json:"last"`
			} `json:"tokenUsage"`
		}
		if json.Unmarshal(m.Params, &n) == nil && n.ThreadID == threadID && n.TurnID == turnID {
			result.Usage = harness.Usage{InputTokens: n.TokenUsage.Last.InputTokens, OutputTokens: n.TokenUsage.Last.OutputTokens}
		}
	case "turn/completed":
		var n struct {
			ThreadID string `json:"threadId"`
			Turn     struct {
				ID     string `json:"id"`
				Status string `json:"status"`
			} `json:"turn"`
		}
		if json.Unmarshal(m.Params, &n) == nil && n.ThreadID == threadID && n.Turn.ID == turnID {
			if n.Turn.Status == "completed" {
				result.ExitReason = harness.ExitCompleted
			} else {
				result.ExitReason = harness.ExitFailed
			}
			return true, *result
		}
	}
	return false, *result
}

// isToolItem 判断条目类型是否算一次工具调用（用于回 EventTool）。
func isToolItem(t string) bool {
	switch t {
	case "commandExecution", "fileChange", "mcpToolCall", "dynamicToolCall", "webSearch", "imageView", "imageGeneration":
		return true
	}
	return false
}

// ThreadResume 按线程 ID 接回上下文，返回历史回合数；0 表示上下文已丢。
func (a *AppServer) ThreadResume(ctx context.Context, threadID string) (int, error) {
	p, err := a.current()
	if err != nil {
		return 0, err
	}
	res, err := p.conn.Call(ctx, "thread/resume", map[string]any{"threadId": threadID})
	if err != nil {
		// 实测 0.177.0：线程无 rollout（不存在 / 空历史）时返回 -32600 "no rollout found"，
		// 语义即上下文已丢。按 ADR 0004 只认这个前缀，其它 -32600 直接失败不降级。
		var rpcErr *rpcError
		if errors.As(err, &rpcErr) && rpcErr.Code == -32600 && strings.HasPrefix(rpcErr.Message, "no rollout found") {
			return 0, fmt.Errorf("%w：%s", ErrContextLost, rpcErr.Message)
		}
		return 0, fmt.Errorf("thread/resume 失败：%w", err)
	}
	var out struct {
		Thread struct {
			Turns []json.RawMessage `json:"turns"`
		} `json:"thread"`
	}
	if err := json.Unmarshal(res, &out); err != nil {
		return 0, fmt.Errorf("解析 thread/resume 响应失败：%w", err)
	}
	return len(out.Thread.Turns), nil
}

// Close 关子进程；可重复调用。先 SIGTERM，超时再 SIGKILL。
func (a *AppServer) Close(ctx context.Context) error {
	a.mu.Lock()
	if a.closed {
		a.mu.Unlock()
		return nil
	}
	a.closed = true
	close(a.closedC)
	p := a.proc
	a.proc = nil
	a.mu.Unlock()
	if p != nil {
		p.kill()
	}
	a.wg.Wait()
	return nil
}

// Health 检查进程存活（进程在、未退出即健康）。
func (a *AppServer) Health(ctx context.Context) error {
	a.mu.Lock()
	if a.closed {
		a.mu.Unlock()
		return errAppServerClosed
	}
	p := a.proc
	a.mu.Unlock()
	if p == nil {
		return errAppServerNotRunning
	}
	select {
	case <-p.done:
		return fmt.Errorf("codex app-server 进程已退出（正在重启）")
	default:
		return nil
	}
}

// SentMethods 返回当前子进程上已发出的 JSON-RPC 方法序列，供诊断与验收握手顺序。
func (a *AppServer) SentMethods() []string {
	a.mu.Lock()
	p := a.proc
	a.mu.Unlock()
	if p == nil {
		return nil
	}
	return p.conn.Methods()
}

// stop 用于「已起进程但尚未交给 watch」时同步清理。
func (p *subprocess) stop() {
	if p.cmd.Process != nil {
		_ = p.cmd.Process.Kill()
	}
	_ = p.cmd.Wait()
	_ = p.conn.Close()
}

// kill 用于「已交给 watch」时优雅退出：SIGTERM，超时 SIGKILL，等 watch 收尾。
func (p *subprocess) kill() {
	if p.cmd.Process != nil {
		_ = p.cmd.Process.Signal(syscall.SIGTERM)
	}
	select {
	case <-p.done:
	case <-time.After(killGrace):
		if p.cmd.Process != nil {
			_ = p.cmd.Process.Kill()
		}
		<-p.done
	}
	_ = p.conn.Close()
}

// tailBuffer 保留 stderr 末尾若干字节，用于异常退出时诊断。
type tailBuffer struct {
	mu  sync.Mutex
	buf []byte
	max int
}

func (t *tailBuffer) Write(p []byte) (int, error) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.buf = append(t.buf, p...)
	if len(t.buf) > t.max {
		t.buf = t.buf[len(t.buf)-t.max:]
	}
	return len(p), nil
}

func (t *tailBuffer) String() string {
	t.mu.Lock()
	defer t.mu.Unlock()
	return string(t.buf)
}

// eventCollector 收集订阅到的通知，供回合循环按批取走；压入不阻塞读循环。
type eventCollector struct {
	mu   sync.Mutex
	msgs []incoming
	wake chan struct{}
}

func newEventCollector() *eventCollector {
	return &eventCollector{wake: make(chan struct{}, 1)}
}

func (c *eventCollector) push(method string, params json.RawMessage) {
	c.mu.Lock()
	c.msgs = append(c.msgs, incoming{Method: method, Params: params})
	c.mu.Unlock()
	select {
	case c.wake <- struct{}{}:
	default:
	}
}

func (c *eventCollector) drain() []incoming {
	c.mu.Lock()
	defer c.mu.Unlock()
	out := c.msgs
	c.msgs = nil
	return out
}
