package scheduler

import (
	"context"
	"errors"
	"fmt"
	"strings"

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/pricing"
	"github.com/musey168/museloop/internal/store"
)

// ErrPriceMissing 表示价格表缺价、无法核算成本。此时 token 用量仍会落账，但成本口径不可用。
// 上层据此决定：受 USD 预算约束时显式失败/阻断；无 USD 预算时记 price_missing 事件后继续。
var ErrPriceMissing = errors.New("价格表缺价，无法核算成本")

// PriceMissingError 是可读的缺价错误，携带缺失的模型与当时价格表版本，供日志/事件展示可见原因。
type PriceMissingError struct {
	Model   string
	Version string
	Cause   error
}

func (e *PriceMissingError) Error() string {
	return fmt.Sprintf("价格表缺 %s，无法核算成本（价格表版本 %s）", e.Model, e.costVersion())
}

// Unwrap 让 errors.Is(err, ErrPriceMissing) 成立，同时保留底层原因。
func (e *PriceMissingError) Unwrap() error { return ErrPriceMissing }

func (e *PriceMissingError) costVersion() string {
	if v := strings.TrimSpace(e.Version); v != "" {
		return v
	}
	return "unset"
}

// priceMissingVersion 给「缺价但仍落 token」的记录打上可辨识的定价版本标记，便于事后核对与复算。
func priceMissingVersion(version string) string {
	if v := strings.TrimSpace(version); v != "" {
		return "price_missing:" + v
	}
	return "price_missing:unset"
}

// RecordTurnCost 是「回合结束落账」的唯一接缝：把一回合的 token 用量按价格表算成美元/人民币，
// 写进成本账本（project_id 由账本在写入时从工单固化）。调度回合结束时按其实际用量调用即可。
//
// 安全策略（生产审计 P1）：无论价格是否可算，都先把本回合 token 用量落账，绝不因缺价丢账：
//   - 价格可算：写真实成本与价格表版本，返回成本合计；
//   - 缺价（含价格表未加载）：token 用量照记，成本记 0、版本标 price_missing，返回 *PriceMissingError；
//   - 入参非法（模型为空、token 为负等）：返回错误且不落账（这不是缺价，是数据问题）。
func RecordTurnCost(ctx context.Context, st *store.Store, table *pricing.Table, issueID, runID, model string, usage harness.Usage) (store.CostSum, error) {
	var (
		usd, cny float64
		version  string
		perr     error
	)
	if table == nil {
		version = "unset"
		perr = fmt.Errorf("%w：未加载价格表", ErrPriceMissing)
	} else {
		usd, cny, perr = table.Price(model, usage.InputTokens, usage.OutputTokens)
		version = table.Version()
	}

	if perr != nil && !errors.Is(perr, pricing.ErrModelNotPriced) && !errors.Is(perr, ErrPriceMissing) {
		// 入参非法等非缺价错误：不落账，直接把原因上抛。
		return store.CostSum{}, fmt.Errorf("工单 %s 回合成本计算失败：%w", issueID, perr)
	}

	if perr != nil {
		// 缺价：token 仍落账（成本 0、版本标 price_missing），并返回可读的缺价错误。
		missingModel := strings.TrimSpace(model)
		if _, err := st.RecordCost(ctx, store.CostEntry{
			IssueID: issueID, RunID: runID, Model: missingModel,
			TokensIn: usage.InputTokens, TokensOut: usage.OutputTokens,
			CostUSD: 0, CostCNY: 0, PricingVersion: priceMissingVersion(version),
		}); err != nil {
			return store.CostSum{}, err
		}
		return store.CostSum{}, &PriceMissingError{Model: missingModel, Version: version, Cause: perr}
	}

	if _, err := st.RecordCost(ctx, store.CostEntry{
		IssueID: issueID, RunID: runID, Model: model,
		TokensIn: usage.InputTokens, TokensOut: usage.OutputTokens,
		CostUSD: usd, CostCNY: cny, PricingVersion: version,
	}); err != nil {
		return store.CostSum{}, err
	}
	return store.CostSum{USD: usd, CNY: cny}, nil
}
