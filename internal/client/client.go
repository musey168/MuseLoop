// Package client 是命令行侧的 HTTP 客户端：命令行不做业务逻辑，只经 HTTP 调用引擎接口。
// 错误统一解析为 *APIError，带错误码、中文说明与下一步动作（规格-接口 · 错误约定）。
package client

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"time"
)

// Client 指向本机引擎。
type Client struct {
	base string
	hc   *http.Client
}

// New 用 host:port 构造客户端（内部补 http:// 前缀）。
func New(addr string) *Client {
	return &Client{
		base: "http://" + addr,
		hc:   &http.Client{Timeout: 10 * time.Second},
	}
}

// Health 是健康探针返回。
type Health struct {
	Status   string    `json:"status"`
	Version  string    `json:"version"`
	LastTick time.Time `json:"last_tick"`
}

// APIError 是接口返回的统一错误体。
type APIError struct {
	Status  int
	Code    string
	Message string
	Next    string
}

func (e *APIError) Error() string {
	if e.Next != "" {
		return e.Message + "（下一步：" + e.Next + "）"
	}
	return e.Message
}

// Health 调用 GET /api/v1/health。
func (c *Client) Health(ctx context.Context) (Health, error) {
	var h Health
	err := c.get(ctx, "/api/v1/health", &h)
	return h, err
}

func (c *Client) get(ctx context.Context, path string, out any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.base+path, nil)
	if err != nil {
		return err
	}
	resp, err := c.hc.Do(req)
	if err != nil {
		return fmt.Errorf("引擎不可用：连不上 %s（%v）", c.base, err)
	}
	defer func() { _ = resp.Body.Close() }()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return fmt.Errorf("读取响应失败：%w", err)
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return decodeError(resp.StatusCode, body)
	}
	if out != nil {
		if err := json.Unmarshal(bytes.TrimSpace(body), out); err != nil {
			return fmt.Errorf("解析响应失败：%w", err)
		}
	}
	return nil
}

func decodeError(status int, body []byte) error {
	var er struct {
		Error struct {
			Code    string `json:"code"`
			Message string `json:"message"`
			Next    string `json:"next"`
		} `json:"error"`
	}
	if err := json.Unmarshal(bytes.TrimSpace(body), &er); err == nil && er.Error.Code != "" {
		return &APIError{Status: status, Code: er.Error.Code, Message: er.Error.Message, Next: er.Error.Next}
	}
	return &APIError{Status: status, Code: "unknown", Message: "引擎返回了无法解析的错误", Next: "查看引擎日志"}
}
