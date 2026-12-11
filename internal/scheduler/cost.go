package scheduler

import (
	"context"
	"fmt"

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/pricing"
	"github.com/musey168/museloop/internal/store"
)

// RecordTurnCost 是「回合结束落账」的接缝：把一回合的 token 用量按价格表算成美元/人民币，
// 写进成本账本（project_id 由账本在写入时从工单固化）。调度回合结束时按其实际用量调用即可。
// 缺价或工单不存在返回错误，绝不算成 0；调用方负责把错误记日志/上报，不要静默丢弃。
func RecordTurnCost(ctx context.Context, st *store.Store, table *pricing.Table, issueID, runID, model string, usage harness.Usage) (store.CostSum, error) {
	usd, cny, err := table.Price(model, usage.InputTokens, usage.OutputTokens)
	if err != nil {
		return store.CostSum{}, fmt.Errorf("工单 %s 回合成本计算失败：%w", issueID, err)
	}
	if _, err := st.RecordCost(ctx, store.CostEntry{
		IssueID: issueID, RunID: runID, Model: model,
		TokensIn: usage.InputTokens, TokensOut: usage.OutputTokens,
		CostUSD: usd, CostCNY: cny, PricingVersion: table.Version(),
	}); err != nil {
		return store.CostSum{}, err
	}
	return store.CostSum{USD: usd, CNY: cny}, nil
}
