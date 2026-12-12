package server

import (
	"errors"
	"net/http"
	"strconv"
	"strings"

	"github.com/musey168/museloop/internal/store"
)

// runListResponse 是运行列表响应体：始终给数组，空列表为 []。
type runListResponse struct {
	Runs []store.Run `json:"runs"`
}

// runDetailResponse 是一次运行的详情：运行本身 + 事件轨迹 + worker 日志（由 text 事件汇成）。
type runDetailResponse struct {
	store.Run
	Events []store.RunEvent `json:"events"`
	Logs   []string         `json:"logs"`
}

// runEventsResponse 是运行事件（工具轨迹）响应体。
type runEventsResponse struct {
	Events []store.RunEvent `json:"events"`
}

// runLogsResponse 是运行日志响应体。
type runLogsResponse struct {
	Logs []string `json:"logs"`
}

// handleRunList 处理 GET /api/v1/runs，支持 ?issue_id=&project=&status=&limit=。
func (e *Engine) handleRunList(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "运行列表只支持 GET，收到 " + r.Method,
			Next:    "改用 GET /api/v1/runs",
		}})
		return
	}
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时查不到运行记录", "先运行 musey serve 启动引擎"))
		return
	}
	q := r.URL.Query()
	limit := 0
	if v := strings.TrimSpace(q.Get("limit")); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n < 0 {
			WriteError(w, NewAPIError(CatBadRequest, "bad_request",
				"limit 必须是正整数："+v, "去掉 limit 或改成正整数，如 ?limit=50"))
			return
		}
		limit = n
	}
	runs, err := e.st.ListRuns(r.Context(), store.RunFilter{
		IssueID:   q.Get("issue_id"),
		ProjectID: q.Get("project"),
		Status:    q.Get("status"),
		Limit:     limit,
	})
	if err != nil {
		WriteError(w, err)
		return
	}
	WriteJSON(w, http.StatusOK, runListResponse{Runs: runs})
}

// handleRunRoute 分发 /api/v1/runs/{id}[/events|/logs]。
func (e *Engine) handleRunRoute(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "运行详情只支持 GET，收到 " + r.Method,
			Next:    "改用 GET /api/v1/runs/{运行ID}",
		}})
		return
	}
	rest := strings.TrimPrefix(r.URL.Path, "/api/v1/runs/")
	id, action, _ := strings.Cut(rest, "/")
	if id == "" {
		WriteError(w, NewAPIError(CatNotFound, "not_found",
			"缺少运行 ID", "请求 GET /api/v1/runs/{运行ID}"))
		return
	}
	switch action {
	case "":
		e.handleRunDetail(w, r, id)
	case "events":
		e.handleRunEvents(w, r, id)
	case "logs":
		e.handleRunLogs(w, r, id)
	default:
		WriteError(w, NewAPIError(CatNotFound, "not_found",
			"接口不存在："+r.URL.Path, "运行接口只有 详情 / events / logs"))
	}
}

// handleRunDetail 处理 GET /api/v1/runs/{id}：运行本身 + 事件 + 日志。
func (e *Engine) handleRunDetail(w http.ResponseWriter, r *http.Request, id string) {
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时查不到运行记录", "先运行 musey serve 启动引擎"))
		return
	}
	run, events, logs, err := e.loadRun(r, id)
	if err != nil {
		WriteError(w, err)
		return
	}
	WriteJSON(w, http.StatusOK, runDetailResponse{Run: run, Events: events, Logs: logs})
}

// handleRunEvents 处理 GET /api/v1/runs/{id}/events，支持 ?since=<事件ID> 增量拉取。
func (e *Engine) handleRunEvents(w http.ResponseWriter, r *http.Request, id string) {
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时查不到运行事件", "先运行 musey serve 启动引擎"))
		return
	}
	since := int64(0)
	if v := strings.TrimSpace(r.URL.Query().Get("since")); v != "" {
		n, err := strconv.ParseInt(v, 10, 64)
		if err != nil || n < 0 {
			WriteError(w, NewAPIError(CatBadRequest, "bad_request",
				"since 必须是非负整数事件 ID："+v, "去掉 since 或改成事件 ID，如 ?since=12"))
			return
		}
		since = n
	}
	if _, err := e.st.GetRun(r.Context(), id); err != nil {
		WriteError(w, runNotFound(err, id))
		return
	}
	events, err := e.st.ListRunEventsByRun(r.Context(), id, since)
	if err != nil {
		WriteError(w, err)
		return
	}
	WriteJSON(w, http.StatusOK, runEventsResponse{Events: events})
}

// handleRunLogs 处理 GET /api/v1/runs/{id}/logs：把 text 事件汇成 worker 日志行。
func (e *Engine) handleRunLogs(w http.ResponseWriter, r *http.Request, id string) {
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时查不到运行日志", "先运行 musey serve 启动引擎"))
		return
	}
	_, _, logs, err := e.loadRun(r, id)
	if err != nil {
		WriteError(w, err)
		return
	}
	WriteJSON(w, http.StatusOK, runLogsResponse{Logs: logs})
}

// loadRun 读一次运行及其事件与日志；运行不存在时返回带下一步的 404 错误。
func (e *Engine) loadRun(r *http.Request, id string) (store.Run, []store.RunEvent, []string, error) {
	run, err := e.st.GetRun(r.Context(), id)
	if err != nil {
		return store.Run{}, nil, nil, runNotFound(err, id)
	}
	events, err := e.st.ListRunEventsByRun(r.Context(), id, 0)
	if err != nil {
		return store.Run{}, nil, nil, err
	}
	return run, events, runLogLines(events), nil
}

// runNotFound 把 ErrRunNotFound 转成 404 错误体；其它错误原样返回交给 WriteError。
func runNotFound(err error, id string) error {
	if errors.Is(err, store.ErrRunNotFound) {
		return NewAPIError(CatNotFound, "run_not_found",
			"运行不存在："+id, "先运行 musey run list 查看现有运行 ID")
	}
	return err
}

// runLogLines 把 text 事件按发生顺序汇成日志行（tool 与门禁事件不进日志）。
func runLogLines(events []store.RunEvent) []string {
	lines := []string{}
	for _, e := range events {
		if e.Kind == store.RunEventText {
			lines = append(lines, e.Message)
		}
	}
	return lines
}
