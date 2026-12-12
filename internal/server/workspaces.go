package server

import (
	"context"
	"net/http"

	"github.com/musey168/museloop/internal/workspace"
)

// WorkspaceCleaner 是引擎清理工作区目录的能力，由组合根注入（携带工作区根与钩子配置）。
type WorkspaceCleaner func(ctx context.Context) (workspace.CleanReport, error)

// SetWorkspaceCleaner 注入工作区清理能力；未注入时清理接口返回 503。
func (e *Engine) SetWorkspaceCleaner(c WorkspaceCleaner) { e.cleaner = c }

// workspaceListResponse 是工作区列表响应体：始终给数组，空列表为 []。
type workspaceListResponse struct {
	Workspaces []workspace.View `json:"workspaces"`
}

// handleWorkspaceList 处理 GET /api/v1/workspaces：列出工作区及其对应工单与状态。
func (e *Engine) handleWorkspaceList(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "工作区列表只支持 GET，收到 " + r.Method,
			Next:    "改用 GET /api/v1/workspaces",
		}})
		return
	}
	if e.st == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库尚未就绪，暂时查不到工作区", "先运行 musey serve 启动引擎"))
		return
	}
	views, err := workspace.List(r.Context(), e.st)
	if err != nil {
		WriteError(w, NewAPIError(CatInternal, "workspace_list_failed",
			"读取工作区列表失败："+err.Error(), "查看引擎日志；确认状态库可读"))
		return
	}
	WriteJSON(w, http.StatusOK, workspaceListResponse{Workspaces: views})
}

// handleWorkspaceClean 处理 POST /api/v1/workspaces/clean：清理终态工单的工作区（先跑 before_remove）。
func (e *Engine) handleWorkspaceClean(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", http.MethodPost)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "工作区清理只支持 POST，收到 " + r.Method,
			Next:    "改用 POST /api/v1/workspaces/clean",
		}})
		return
	}
	if e.cleaner == nil {
		WriteError(w, NewAPIError(CatUnavailable, "clean_unavailable",
			"引擎未接入工作区清理能力，暂时无法清理",
			"用 musey serve 启动引擎（已配置 workspace.root 与钩子）后再清理"))
		return
	}
	rep, err := e.cleaner(r.Context())
	if err != nil {
		WriteError(w, NewAPIError(CatInternal, "workspace_clean_failed",
			"清理工作区失败："+err.Error(), "查看引擎日志；确认工作区根目录可读可写"))
		return
	}
	WriteJSON(w, http.StatusOK, rep)
}
