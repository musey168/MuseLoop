package codex

// 本文件是 codex app-server 的 JSON-RPC 传输：换行分隔的 JSON-RPC 2.0 over stdio，
// 按 id 把响应回给对应调用，把通知分发给订阅者，把服务端请求回成错误。
// 参考 Sortie internal/agent/jsonrpc/（只读形状，Apache-2.0 §4）。

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"sync"
)

// maxLineBytes 是单行消息上限，须容纳 turn/completed 这类携带完整条目的载荷。
const maxLineBytes = 32 << 20

var errConnClosed = errors.New("JSON-RPC 连接已关闭")

// rpcError 是 JSON-RPC 错误对象。
type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

func (e *rpcError) Error() string {
	return fmt.Sprintf("JSON-RPC 错误 %d：%s", e.Code, e.Message)
}

// notifyHandler 接收一条服务端通知。
type notifyHandler func(method string, params json.RawMessage)

// rpcResponse 是一次调用的结果，要么有 result，要么有 err。
type rpcResponse struct {
	result json.RawMessage
	err    *rpcError
}

// incoming 是服务端发来的一条 JSON-RPC 消息（响应 / 通知 / 请求通用）。
type incoming struct {
	ID     *json.RawMessage `json:"id,omitempty"`
	Method string           `json:"method,omitempty"`
	Params json.RawMessage  `json:"params,omitempty"`
	Result json.RawMessage  `json:"result,omitempty"`
	Error  *rpcError        `json:"error,omitempty"`
}

// wireRequest 是客户端发出的请求或通知；通知时 ID 为 nil 被省略。
type wireRequest struct {
	JSONRPC string `json:"jsonrpc"`
	ID      *int64 `json:"id,omitempty"`
	Method  string `json:"method"`
	Params  any    `json:"params,omitempty"`
}

// jsonrpcConn 是一条 JSON-RPC 连接，可并发调用。
type jsonrpcConn struct {
	w       io.Writer
	writeMu sync.Mutex

	mu       sync.Mutex
	nextID   int64
	nextSub  int64
	pending  map[int64]chan rpcResponse
	subs     map[int64]notifyHandler
	methods  []string // 已发出的方法名，按顺序，供诊断与验收握手顺序
	readErr  error
	closed   chan struct{}
	closedDo sync.Once
}

func newJSONRPCConn(w io.Writer, r io.Reader) *jsonrpcConn {
	c := &jsonrpcConn{
		w:       w,
		pending: make(map[int64]chan rpcResponse),
		subs:    make(map[int64]notifyHandler),
		closed:  make(chan struct{}),
	}
	go c.readLoop(r)
	return c
}

func (c *jsonrpcConn) readLoop(r io.Reader) {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 64*1024), maxLineBytes)
	for sc.Scan() {
		line := bytes.TrimSpace(sc.Bytes())
		if len(line) == 0 {
			continue
		}
		var m incoming
		if err := json.Unmarshal(line, &m); err != nil {
			// 非 JSON 行（如极少数调试输出）跳过，不致命。
			continue
		}
		switch {
		case m.Method == "":
			c.routeResponse(m)
		case m.ID != nil:
			// 服务端发来的请求（如审批）：P0 never-ask 下不应出现，回错误避免卡住。
			c.replyError(*m.ID, -32601, "codex 客户端未处理该请求")
		default:
			c.dispatch(m.Method, m.Params)
		}
	}
	c.fail(sc.Err())
}

func (c *jsonrpcConn) routeResponse(m incoming) {
	var id int64
	if m.ID != nil {
		_ = json.Unmarshal(*m.ID, &id)
	}
	c.mu.Lock()
	ch := c.pending[id]
	delete(c.pending, id)
	c.mu.Unlock()
	if ch != nil {
		ch <- rpcResponse{result: m.Result, err: m.Error}
	}
}

func (c *jsonrpcConn) dispatch(method string, params json.RawMessage) {
	c.mu.Lock()
	handlers := make([]notifyHandler, 0, len(c.subs))
	for _, h := range c.subs {
		handlers = append(handlers, h)
	}
	c.mu.Unlock()
	for _, h := range handlers {
		h(method, params)
	}
}

// Subscribe 注册通知处理器，返回取消函数。
func (c *jsonrpcConn) Subscribe(h notifyHandler) func() {
	c.mu.Lock()
	id := c.nextSub
	c.nextSub++
	c.subs[id] = h
	c.mu.Unlock()
	return func() {
		c.mu.Lock()
		delete(c.subs, id)
		c.mu.Unlock()
	}
}

// Call 发一次请求并等对应响应；ctx 结束、连接关闭或拿到响应都会返回。
func (c *jsonrpcConn) Call(ctx context.Context, method string, params any) (json.RawMessage, error) {
	ch, id, err := c.register()
	if err != nil {
		return nil, err
	}
	if err := c.write(wireRequest{JSONRPC: "2.0", ID: &id, Method: method, Params: params}); err != nil {
		c.unregister(id)
		return nil, err
	}
	select {
	case <-ctx.Done():
		c.unregister(id)
		return nil, ctx.Err()
	case <-c.closed:
		c.unregister(id)
		return nil, c.err()
	case resp := <-ch:
		if resp.err != nil {
			return nil, resp.err
		}
		return resp.result, nil
	}
}

func (c *jsonrpcConn) register() (chan rpcResponse, int64, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	select {
	case <-c.closed:
		return nil, 0, c.errLocked()
	default:
	}
	id := c.nextID
	c.nextID++
	ch := make(chan rpcResponse, 1)
	c.pending[id] = ch
	return ch, id, nil
}

func (c *jsonrpcConn) unregister(id int64) {
	c.mu.Lock()
	delete(c.pending, id)
	c.mu.Unlock()
}

// Notify 发一条通知（无 id，无响应）。
func (c *jsonrpcConn) Notify(method string, params any) error {
	return c.write(wireRequest{JSONRPC: "2.0", Method: method, Params: params})
}

func (c *jsonrpcConn) write(v any) error {
	if wr, ok := v.(wireRequest); ok {
		c.mu.Lock()
		c.methods = append(c.methods, wr.Method)
		c.mu.Unlock()
	}
	b, err := json.Marshal(v)
	if err != nil {
		return fmt.Errorf("编码 JSON-RPC 消息失败：%w", err)
	}
	return c.writeRaw(append(b, '\n'))
}

// Methods 返回已发出的方法名序列（按调用顺序），用于诊断与验收握手顺序。
func (c *jsonrpcConn) Methods() []string {
	c.mu.Lock()
	defer c.mu.Unlock()
	return append([]string(nil), c.methods...)
}

func (c *jsonrpcConn) writeRaw(line []byte) error {
	c.writeMu.Lock()
	defer c.writeMu.Unlock()
	select {
	case <-c.closed:
		return c.err()
	default:
	}
	if _, err := c.w.Write(line); err != nil {
		c.fail(err)
		return fmt.Errorf("写 JSON-RPC 消息失败：%w", err)
	}
	return nil
}

func (c *jsonrpcConn) replyError(id json.RawMessage, code int, message string) {
	msg := map[string]any{
		"jsonrpc": "2.0",
		"id":      id,
		"error":   map[string]any{"code": code, "message": message},
	}
	b, err := json.Marshal(msg)
	if err != nil {
		return
	}
	_ = c.writeRaw(append(b, '\n'))
}

// Close 关闭连接：挂起的 Call 立即失败，后续写入被拒。不关底层管道（归调用方）。
func (c *jsonrpcConn) Close() error {
	c.fail(errConnClosed)
	return nil
}

func (c *jsonrpcConn) fail(err error) {
	c.closedDo.Do(func() {
		c.mu.Lock()
		c.readErr = err
		c.mu.Unlock()
		close(c.closed)
	})
}

func (c *jsonrpcConn) err() error {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.errLocked()
}

func (c *jsonrpcConn) errLocked() error {
	if c.readErr != nil {
		return c.readErr
	}
	return errConnClosed
}
