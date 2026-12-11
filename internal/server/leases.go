package server

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"github.com/musey168/museloop/internal/store"
)

// claimRequest 是认领请求体：holder 可选，缺省由 store 落成 manual。
type claimRequest struct {
	Holder string `json:"holder"`
}

// handleIssueClaim 处理 POST /api/v1/issues/{id}/claim。
func (e *Engine) handleIssueClaim(w http.ResponseWriter, r *http.Request, id string) {
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", http.MethodPost)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "认领只支持 POST，收到 " + r.Method,
			Next:    "改用 POST /api/v1/issues/{工单号}/claim",
		}})
		return
	}
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时无法认领", "先运行 musey serve 启动引擎"))
		return
	}

	var req claimRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil && !errors.Is(err, io.EOF) {
		WriteError(w, NewAPIError(CatBadRequest, "bad_request",
			"认领请求体不是合法 JSON："+err.Error(),
			`请求体可留空，或传 {"holder":"..."}`))
		return
	}

	d, err := e.st.ClaimIssue(r.Context(), id, req.Holder, store.DefaultLeaseTTL)
	var conflict *store.ClaimConflict
	if errors.As(err, &conflict) {
		holder := conflict.Holder
		if holder == "" {
			holder = "他人"
		}
		WriteError(w, NewAPIError(CatConflict, "issue_already_claimed",
			"工单 "+id+" 已被 "+holder+" 认领，无法重复认领",
			"等租约到期，或让持有人先执行 musey issue release "+id))
		return
	}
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

// handleIssueRelease 处理 POST /api/v1/issues/{id}/release。
func (e *Engine) handleIssueRelease(w http.ResponseWriter, r *http.Request, id string) {
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", http.MethodPost)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "释放只支持 POST，收到 " + r.Method,
			Next:    "改用 POST /api/v1/issues/{工单号}/release",
		}})
		return
	}
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时无法释放", "先运行 musey serve 启动引擎"))
		return
	}

	d, err := e.st.ReleaseIssue(r.Context(), id)
	if errors.Is(err, store.ErrIssueNotFound) {
		WriteError(w, NewAPIError(CatNotFound, "issue_not_found",
			"工单不存在："+id, "先运行 musey issue list 查看现有工单号"))
		return
	}
	if errors.Is(err, store.ErrNotClaimed) {
		WriteError(w, NewAPIError(CatConflict, "issue_not_claimed",
			"工单 "+id+" 当前未被认领，无需释放",
			"先执行 musey issue claim "+id+" 认领"))
		return
	}
	if err != nil {
		WriteError(w, err)
		return
	}
	WriteJSON(w, http.StatusOK, d)
}
