package server

import (
	"context"
	"errors"
	"testing"

	"github.com/musey168/museloop/internal/client"
	"github.com/musey168/museloop/internal/scheduler"
)

// 派工准入被拒要映射成 429，并保留“并发或资源不足”的可读原因。
func TestDispatchEndpointAdmissionBlocked(t *testing.T) {
	e := NewEngine("test")
	e.SetDispatcher(func(_ context.Context, _ string, _ bool) (scheduler.DispatchReport, error) {
		return scheduler.DispatchReport{}, &scheduler.AdmissionBlockedError{Reason: "全局槽位已满"}
	})
	c, closeFn := newDispatchTestServer(t, e)
	defer closeFn()

	_, err := c.DispatchIssue(context.Background(), "file:76", false)
	var ae *client.APIError
	if !errors.As(err, &ae) {
		t.Fatalf("应返回接口错误，得到 %v", err)
	}
	if ae.Status != 429 || ae.Code != "dispatch_capacity" {
		t.Fatalf("准入被理应映射 429 dispatch_capacity，得到 status=%d code=%q", ae.Status, ae.Code)
	}
	if ae.Message == "" || ae.Next == "" {
		t.Fatalf("错误应带原因与下一步，得到 %+v", ae)
	}
}
