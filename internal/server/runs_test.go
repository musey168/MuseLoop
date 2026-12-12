package server

import (
	"context"
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/store"
)

// 真 HTTP + 真 SQLite 验证运行列表/详情/事件/日志，不 mock。
func TestRunListDetailOverHTTP(t *testing.T) {
	ts, st := newIssueServer(t)
	ctx := context.Background()
	runID, err := st.StartRun(ctx, store.Run{IssueID: "file:91", ProjectID: "museloop", Attempt: 1, Model: "MiniMax-M2.7-highspeed"})
	if err != nil {
		t.Fatal(err)
	}
	if err := st.SetRunThread(ctx, runID, "thread-1", "MiniMax-M2.7-highspeed"); err != nil {
		t.Fatal(err)
	}
	_ = st.AppendRunEventForRun(ctx, runID, "file:91", store.RunEventText, "第一段输出", nil)
	_ = st.AppendRunEventForRun(ctx, runID, "file:91", store.RunEventTool, "fileChange", nil)
	_ = st.AppendRunEventForRun(ctx, runID, "file:91", store.RunEventText, "第二段输出", nil)
	if err := st.FinishRun(ctx, runID, store.RunFinish{Status: store.RunOK, Workspace: "/w/91"}); err != nil {
		t.Fatal(err)
	}

	// 列表
	status, body := getJSON(t, ts.URL+"/api/v1/runs")
	if status != http.StatusOK {
		t.Fatalf("运行列表状态码 = %d", status)
	}
	runs := body["runs"].([]any)
	if len(runs) != 1 {
		t.Fatalf("应有 1 条运行，得到 %d", len(runs))
	}

	// 按 issue_id 过滤
	_, body = getJSON(t, ts.URL+"/api/v1/runs?issue_id=file:91")
	if len(body["runs"].([]any)) != 1 {
		t.Fatalf("按工单过滤应命中 1 条")
	}
	_, body = getJSON(t, ts.URL+"/api/v1/runs?status=running")
	if len(body["runs"].([]any)) != 0 {
		t.Fatalf("按 status=running 应命中 0 条")
	}

	// 详情：回合 + 事件 + 日志（日志只含 text）
	status, detail := getJSON(t, ts.URL+"/api/v1/runs/"+runID)
	if status != http.StatusOK {
		t.Fatalf("运行详情状态码 = %d", status)
	}
	if detail["status"] != "ok" || detail["thread_id"] != "thread-1" {
		t.Fatalf("详情字段不对：%#v", detail)
	}
	if events, _ := detail["events"].([]any); len(events) != 3 {
		t.Fatalf("详情应有 3 条事件，得到 %d", len(events))
	}
	logs, _ := detail["logs"].([]any)
	if len(logs) != 2 || logs[0] != "第一段输出" || logs[1] != "第二段输出" {
		t.Fatalf("日志应只含两段文本输出，得到 %#v", logs)
	}

	// 事件端点
	_, evBody := getJSON(t, ts.URL+"/api/v1/runs/"+runID+"/events")
	if len(evBody["events"].([]any)) != 3 {
		t.Fatalf("事件端点应有 3 条")
	}
	// 日志端点
	_, logBody := getJSON(t, ts.URL+"/api/v1/runs/"+runID+"/logs")
	if l, _ := logBody["logs"].([]any); len(l) != 2 {
		t.Fatalf("日志端点应有 2 行，得到 %#v", l)
	}
}

// 运行不存在返回 404 统一错误体。
func TestRunNotFoundOverHTTP(t *testing.T) {
	ts, _ := newIssueServer(t)
	status, body := getJSON(t, ts.URL+"/api/v1/runs/run-nope")
	if status != http.StatusNotFound {
		t.Fatalf("不存在运行应 404，得到 %d", status)
	}
	if errorField(t, body)["code"] != "run_not_found" {
		t.Fatalf("错误码应为 run_not_found：%#v", body)
	}
}

// watch 跟随实时输出：运行仍在跑时，新事件就能经 GET 逐个看到（轮询增量），结束后收敛。
func TestRunWatchStreamingOverHTTP(t *testing.T) {
	ts, st := newIssueServer(t)
	ctx := context.Background()
	runID, err := st.StartRun(ctx, store.Run{IssueID: "file:watch", Status: store.RunRunning})
	if err != nil {
		t.Fatal(err)
	}

	// 模拟回合进行中逐段落事件，最后收敛。
	go func() {
		time.Sleep(60 * time.Millisecond)
		_ = st.AppendRunEventForRun(context.Background(), runID, "file:watch", store.RunEventText, "步骤一", nil)
		time.Sleep(150 * time.Millisecond)
		_ = st.AppendRunEventForRun(context.Background(), runID, "file:watch", store.RunEventTool, "commandExecution", nil)
		time.Sleep(60 * time.Millisecond)
		_ = st.FinishRun(context.Background(), runID, store.RunFinish{Status: store.RunOK})
	}()

	type detail struct {
		Status string `json:"status"`
		Events []struct {
			ID   int64  `json:"id"`
			Kind string `json:"kind"`
		} `json:"events"`
	}
	seen := 0
	sawWhileRunning := false
	finalStatus := ""
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		resp, err := http.Get(ts.URL + "/api/v1/runs/" + runID)
		if err != nil {
			t.Fatalf("轮询失败：%v", err)
		}
		var d detail
		_ = json.NewDecoder(resp.Body).Decode(&d)
		_ = resp.Body.Close()
		if len(d.Events) > seen {
			seen = len(d.Events)
			if d.Status == store.RunRunning {
				sawWhileRunning = true
			}
		}
		if d.Status != store.RunRunning {
			finalStatus = d.Status
			break
		}
		time.Sleep(40 * time.Millisecond)
	}
	if !sawWhileRunning {
		t.Fatalf("应能在运行尚未结束时看到新事件（实时跟随）")
	}
	if finalStatus != store.RunOK {
		t.Fatalf("运行应收敛为 ok，得到 %q", finalStatus)
	}
}
