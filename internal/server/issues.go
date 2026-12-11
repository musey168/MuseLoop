package server

import (
	"errors"
	"net/http"
	"strings"

	"github.com/musey168/museloop/internal/store"
)

// issueListResponse 是工单列表响应体：始终给数组，空列表为 []。
type issueListResponse struct {
	Issues []store.Issue `json:"issues"`
}

// handleIssueList 处理 GET /api/v1/issues，支持 ?project=&status=&source=&repo=&label=&q= 过滤。
func (e *Engine) handleIssueList(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "工单列表只支持 GET，收到 " + r.Method,
			Next:    "改用 GET /api/v1/issues",
		}})
		return
	}
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时查不到工单", "先运行 musey serve 启动引擎"))
		return
	}
	q := r.URL.Query()
	f := store.IssueFilter{
		Status:  q.Get("status"),
		Source:  q.Get("source"),
		Repo:    q.Get("repo"),
		Label:   q.Get("label"),
		Query:   q.Get("q"),
		Project: q.Get("project"),
	}
	issues, err := e.st.ListIssues(r.Context(), f)
	if err != nil {
		WriteError(w, err)
		return
	}
	WriteJSON(w, http.StatusOK, issueListResponse{Issues: issues})
}

// handleIssueRoute 分发 /api/v1/issues/{id}[/claim|/release]：
// id 为不含 / 的单段（如 file:1），尾段区分详情、认领、释放。
func (e *Engine) handleIssueRoute(w http.ResponseWriter, r *http.Request) {
	rest := strings.TrimPrefix(r.URL.Path, "/api/v1/issues/")
	id, action, _ := strings.Cut(rest, "/")
	if id == "" {
		WriteError(w, NewAPIError(CatNotFound, "not_found",
			"缺少工单号", "请求 GET /api/v1/issues/{工单号}"))
		return
	}
	switch action {
	case "":
		e.handleIssueDetail(w, r, id)
	case "claim":
		e.handleIssueClaim(w, r, id)
	case "release":
		e.handleIssueRelease(w, r, id)
	default:
		WriteError(w, NewAPIError(CatNotFound, "not_found",
			"接口不存在："+r.URL.Path, "工单接口只有 详情 / claim / release"))
	}
}

// handleIssueDetail 处理 GET /api/v1/issues/{id}。
func (e *Engine) handleIssueDetail(w http.ResponseWriter, r *http.Request, id string) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "工单详情只支持 GET，收到 " + r.Method,
			Next:    "改用 GET /api/v1/issues/{工单号}",
		}})
		return
	}
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时查不到工单", "先运行 musey serve 启动引擎"))
		return
	}
	d, err := e.st.GetIssue(r.Context(), id)
	if errors.Is(err, store.ErrIssueNotFound) {
		WriteError(w, NewAPIError(CatNotFound, "issue_not_found",
			"工单不存在："+id, "先运行 musey issue list 查看现有工单号"))
		return
	}
	if err != nil {
		WriteError(w, err)
		return
	}
	WriteJSON(w, http.StatusOK, d)
}
