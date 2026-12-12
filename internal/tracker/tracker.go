// Package tracker 定义任务源适配器的统一接口：把各平台上的票拉成统一工单（model.Ticket）。
//
// 编排器只面对 model.Ticket；新增一个平台只需实现本接口，不碰认领与派工（ADR 0008）。
package tracker

import (
	"context"

	"github.com/musey168/museloop/internal/model"
)

// Source 是一个任务源适配器。
//
//   - Fetch 批量拉取当前可同步的工单（评论是否带齐由实现决定）。
//   - FetchOne 拉取单张工单，应带齐评论等详情。
//
// 实现只管「平台接口 → 统一工单」，落库与本地字段保护由 store.SyncIssue 负责。
type Source interface {
	Name() string
	Fetch(ctx context.Context) ([]model.Ticket, error)
	FetchOne(ctx context.Context, id string) (model.Ticket, error)
}

// Writer 是任务源适配器的写回能力：把引擎对工单的状态变更与说明写回平台。
//
// 实现只做平台写操作，绝不改本地存储。写回失败一律返回错误，由编排器记录日志后
// 继续跑本地状态机（远端是镜像，不是真相）；下一次写回可重试。
type Writer interface {
	// WriteState 把工单状态写回平台；state 用内部状态值
	// todo / claimed / running / waiting_human / done / failed / closed，由适配器映射到平台表示。
	WriteState(ctx context.Context, id, state string) error

	// WriteComment 在工单下发一条评论，返回平台评论 ID。
	WriteComment(ctx context.Context, id, body string) (string, error)
}
