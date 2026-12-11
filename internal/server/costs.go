package server

import "net/http"

// handleCostBrake 处理 GET /api/v1/costs/brake：返回全局与各 active 项目的成本刹车状态与三窗口用量。
// 这是「已刹车」状态与原因对外的可查接口，dashboard / CLI 据此展示刹车原因。
func (e *Engine) handleCostBrake(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		WriteJSON(w, http.StatusMethodNotAllowed, errorResponse{errorDetail{
			Code:    "method_not_allowed",
			Message: "成本刹车状态只支持 GET，收到 " + r.Method,
			Next:    "改用 GET /api/v1/costs/brake",
		}})
		return
	}
	if e.st == nil || e.brake == nil {
		WriteError(w, NewAPIError(CatUnavailable, "engine_unavailable",
			"状态库或成本刹车尚未就绪，暂时查不到刹车状态", "先运行 musey serve 启动引擎"))
		return
	}
	rep, err := e.brake.Status(r.Context())
	if err != nil {
		WriteError(w, NewAPIError(CatInternal, "brake_status_failed",
			"读取成本刹车状态失败："+err.Error(), "查看引擎日志；确认成本账本可读"))
		return
	}
	WriteJSON(w, http.StatusOK, rep)
}
