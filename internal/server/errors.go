// 统一错误体与状态码分类：所有接口出错都返回同一 JSON 结构（错误码、中文说明、下一步），
// 状态码按类别区分（规格-接口 · 错误约定）。
package server

import (
	"encoding/json"
	"errors"
	"net/http"
)

// Category 是错误类别，决定 HTTP 状态码。
type Category int

const (
	CatBadRequest      Category = iota // 400 参数错
	CatNotFound                        // 404 不存在
	CatConflict                        // 409 状态冲突
	CatUnprocessable                   // 422 校验错
	CatTooManyRequests                 // 429 触发刹车（超并发/超成本）
	CatUnavailable                     // 503 引擎不可用
	CatInternal                        // 500 服务器内部错
)

// status 把错误类别映射为 HTTP 状态码。
func (c Category) status() int {
	switch c {
	case CatBadRequest:
		return http.StatusBadRequest
	case CatNotFound:
		return http.StatusNotFound
	case CatConflict:
		return http.StatusConflict
	case CatUnprocessable:
		return http.StatusUnprocessableEntity
	case CatTooManyRequests:
		return http.StatusTooManyRequests
	case CatUnavailable:
		return http.StatusServiceUnavailable
	default:
		return http.StatusInternalServerError
	}
}

// APIError 是接口层统一错误：Code 供程序判断，Message 中文说明错在哪，Next 中文下一步动作。
type APIError struct {
	Category Category
	Code     string
	Message  string
	Next     string
}

func (e *APIError) Error() string { return e.Message }

// NewAPIError 构造一个带类别与处置指引的接口错误。
func NewAPIError(cat Category, code, message, next string) *APIError {
	return &APIError{Category: cat, Code: code, Message: message, Next: next}
}

type errorDetail struct {
	Code    string `json:"code"`
	Message string `json:"message"`
	Next    string `json:"next"`
}

type errorResponse struct {
	Error errorDetail `json:"error"`
}

// WriteJSON 按给定状态码写出 JSON（统一 Content-Type 与换行）。
func WriteJSON(w http.ResponseWriter, status int, v any) {
	body, err := json.Marshal(v)
	if err != nil {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.WriteHeader(http.StatusInternalServerError)
		_, _ = w.Write([]byte(`{"error":{"code":"internal_error","message":"响应编码失败","next":"请查看引擎日志并把此现象报告给开发者"}}` + "\n"))
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_, _ = w.Write(append(body, '\n'))
}

// WriteError 把任意 error 写为统一错误体；非 *APIError 一律按内部错处理，避免泄露内部细节。
func WriteError(w http.ResponseWriter, err error) {
	var ae *APIError
	if errors.As(err, &ae) {
		WriteJSON(w, ae.Category.status(), errorResponse{errorDetail{ae.Code, ae.Message, ae.Next}})
		return
	}
	WriteJSON(w, http.StatusInternalServerError, errorResponse{errorDetail{
		Code:    "internal_error",
		Message: "服务器内部错误",
		Next:    "请查看引擎日志定位问题；若持续出现，请把日志和请求路径一并反馈",
	}})
}
