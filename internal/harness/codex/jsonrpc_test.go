package codex

import (
	"bufio"
	"context"
	"encoding/json"
	"io"
	"strings"
	"testing"
	"time"
)

// pipePeer 是测试里手写的对端：从 pr 读客户端发来的行，向 qw 写回执。
type pipePeer struct {
	r *bufio.Scanner
	w io.Writer
}

func newPipeConn() (*jsonrpcConn, *pipePeer) {
	// client 写 -> peer 读（cpr）；peer 写 -> client 读（qpw/qpr）
	cpr, cpw := io.Pipe()
	qpr, qpw := io.Pipe()
	c := newJSONRPCConn(cpw, qpr)
	return c, &pipePeer{r: bufio.NewScanner(cpr), w: qpw}
}

func (p *pipePeer) read(t *testing.T) map[string]any {
	t.Helper()
	if !p.r.Scan() {
		t.Fatalf("对端读不到客户端消息：%v", p.r.Err())
	}
	var m map[string]any
	if err := json.Unmarshal(p.r.Bytes(), &m); err != nil {
		t.Fatalf("对端解析客户端消息失败：%v", err)
	}
	return m
}

func (p *pipePeer) write(t *testing.T, v any) {
	t.Helper()
	b, _ := json.Marshal(v)
	if _, err := p.w.Write(append(b, '\n')); err != nil {
		t.Fatalf("对端写回执失败：%v", err)
	}
}

// Call 按 id 把响应回给对应调用。
func TestJSONRPCCallCorrelatesResponse(t *testing.T) {
	c, peer := newPipeConn()
	defer c.Close()

	go func() {
		req := peer.read(t)
		peer.write(t, map[string]any{"id": req["id"], "result": map[string]any{"ok": true}})
	}()

	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	res, err := c.Call(ctx, "initialize", map[string]any{"a": 1})
	if err != nil {
		t.Fatalf("Call 失败：%v", err)
	}
	if !strings.Contains(string(res), `"ok":true`) {
		t.Fatalf("Call 返回结果不符：%s", res)
	}
}

// 服务端返回 error 时 Call 报错并带 code/message。
func TestJSONRPCCallReturnsServerError(t *testing.T) {
	c, peer := newPipeConn()
	defer c.Close()
	go func() {
		req := peer.read(t)
		peer.write(t, map[string]any{"id": req["id"], "error": map[string]any{"code": -32600, "message": "no rollout found"}})
	}()
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	_, err := c.Call(ctx, "thread/resume", nil)
	if err == nil || !strings.Contains(err.Error(), "no rollout found") {
		t.Fatalf("应返回服务端错误，得到 %v", err)
	}
}

// Notify 不带 id；通知经 Subscribe 分发给订阅者。
func TestJSONRPCNotifyAndSubscription(t *testing.T) {
	c, peer := newPipeConn()
	defer c.Close()

	got := make(chan string, 1)
	cancel := c.Subscribe(func(method string, params json.RawMessage) {
		got <- method + ":" + string(params)
	})
	defer cancel()

	notifyErr := make(chan error, 1)
	go func() { notifyErr <- c.Notify("initialized", map[string]any{}) }()
	req := peer.read(t)
	if err := <-notifyErr; err != nil {
		t.Fatalf("Notify 失败：%v", err)
	}
	if _, ok := req["id"]; ok {
		t.Fatalf("通知不应带 id：%v", req)
	}
	if req["method"] != "initialized" {
		t.Fatalf("通知方法不符：%v", req)
	}

	peer.write(t, map[string]any{"method": "turn/completed", "params": map[string]any{"threadId": "t1"}})
	select {
	case s := <-got:
		if !strings.HasPrefix(s, "turn/completed:") || !strings.Contains(s, "t1") {
			t.Fatalf("订阅收到的通知不符：%s", s)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("订阅者没收到通知")
	}
}

// 服务端发来的请求（带 id）若无人处理，客户端回 method not found，且不打断后续。
func TestJSONRPCRepliesErrorToServerRequest(t *testing.T) {
	c, peer := newPipeConn()
	defer c.Close()
	peer.write(t, map[string]any{"id": 99, "method": "item/commandExecution/requestApproval", "params": map[string]any{}})
	reply := peer.read(t)
	if reply["id"] == nil {
		t.Fatalf("回执应带原请求 id：%v", reply)
	}
	errObj, ok := reply["error"].(map[string]any)
	if !ok || errObj["code"] != float64(-32601) {
		t.Fatalf("回执应为 -32601 错误：%v", reply)
	}
}

// 关闭后挂起的 Call 立刻失败，不永久阻塞。
func TestJSONRPCCloseUnblocksCall(t *testing.T) {
	c, peer := newPipeConn()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	errCh := make(chan error, 1)
	go func() {
		_, err := c.Call(ctx, "thread/start", nil)
		errCh <- err
	}()
	// 先读走请求，让 Call 的写完成、进入等待响应的 select；随后 Close 应立刻解开。
	peer.read(t)
	c.Close()
	select {
	case err := <-errCh:
		if err == nil {
			t.Fatal("关闭后 Call 应报错")
		}
	case <-time.After(2 * time.Second):
		t.Fatal("关闭后 Call 未返回")
	}
}
