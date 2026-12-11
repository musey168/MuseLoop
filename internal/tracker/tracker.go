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
