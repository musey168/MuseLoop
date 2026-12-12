// Package pricing 读取仓库内 pricing/models.json 价格表，按模型与 token 用量算美元与人民币成本。
//
// 价格表随仓库走、人工更新（ADR 0015）：本包不联网、不爬取，只解析本地 JSON。
// 每条成本记录都写下当时的价格表版本（Version），历史成本可据此复算。
// 缺价时明确报错、绝不按 0 计——价格缺失必须让人知道，不能静默算成免费。
package pricing

import (
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os"
	"strings"
)

const tokensPerMillion = 1_000_000.0

// ErrModelNotPriced 表示价格表里没有该模型的价格（缺价）。
// 上层据 errors.Is 区分「缺价、仍应记 token」与「入参非法、不应落账」两种失败。
var ErrModelNotPriced = errors.New("价格表缺价")

// modelPrice 是单个模型的美元单价，单位为「美元/百万 token」。
type modelPrice struct {
	InputPerMtok  float64 `json:"input_usd_per_mtok"`
	OutputPerMtok float64 `json:"output_usd_per_mtok"`
}

// rawTable 是 models.json 的磁盘形状（未校验）。
type rawTable struct {
	Version          string                `json:"version"`
	UpdatedAt        string                `json:"updated_at"`
	USDCNYRate       float64               `json:"usd_cny_rate"`
	USDCNYRateSource string                `json:"usd_cny_rate_source"`
	Models           map[string]modelPrice `json:"models"`
}

// Table 是一份已校验的价格表，创建后不再变化，可安全并发读。
type Table struct {
	version    string
	updatedAt  string
	usdCNYRate float64
	rateSource string
	models     map[string]modelPrice
}

// Parse 解析并校验价格表字节。
func Parse(data []byte) (*Table, error) {
	var raw rawTable
	if err := json.Unmarshal(data, &raw); err != nil {
		return nil, fmt.Errorf("解析价格表失败：%w", err)
	}
	t := &Table{
		version:    strings.TrimSpace(raw.Version),
		updatedAt:  strings.TrimSpace(raw.UpdatedAt),
		usdCNYRate: raw.USDCNYRate,
		rateSource: strings.TrimSpace(raw.USDCNYRateSource),
		models:     raw.Models,
	}
	if t.models == nil {
		t.models = map[string]modelPrice{}
	}
	if err := t.validate(); err != nil {
		return nil, err
	}
	return t, nil
}

// Load 从磁盘路径读并解析价格表。
func Load(path string) (*Table, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("读价格表 %q 失败：%w", path, err)
	}
	t, err := Parse(data)
	if err != nil {
		return nil, fmt.Errorf("价格表 %q 有误：%w", path, err)
	}
	return t, nil
}

// validate 强制信任边界：一旦填了模型，就必须同时给出可复算的版本、更新时间与人民币汇率。
// 空表（models 为空）是合法初始状态——此时任何计价都会因缺模型而报错，不会算成 0。
func (t *Table) validate() error {
	if len(t.models) == 0 {
		return nil
	}
	if t.version == "" || t.version == "unset" {
		return fmt.Errorf("价格表填了模型但 version 为空或 unset，无法记录历史版本")
	}
	if t.updatedAt == "" {
		return fmt.Errorf("价格表填了模型但 updated_at 为空")
	}
	if t.usdCNYRate <= 0 {
		return fmt.Errorf("价格表填了模型但 usd_cny_rate 未设置（当前 %v）", t.usdCNYRate)
	}
	for name, p := range t.models {
		if strings.TrimSpace(name) == "" {
			return fmt.Errorf("价格表含空模型名")
		}
		if p.InputPerMtok < 0 || p.OutputPerMtok < 0 {
			return fmt.Errorf("模型 %q 的价格不能为负", name)
		}
	}
	return nil
}

// Version 返回价格表版本，写入每条成本记录供历史复算。
func (t *Table) Version() string { return t.version }

// UpdatedAt 返回价格表更新时间。
func (t *Table) UpdatedAt() string { return t.updatedAt }

// USDCNYRate 返回美元兑人民币汇率。
func (t *Table) USDCNYRate() float64 { return t.usdCNYRate }

// RateSource 返回汇率来源。
func (t *Table) RateSource() string { return t.rateSource }

// ModelCount 返回价格表收录的模型数（空表为 0）。
func (t *Table) ModelCount() int { return len(t.models) }

// Price 按模型与输入/输出 token 数算美元与人民币成本。
// 模型在价格表中找不到时明确报错，绝不返回 (0, nil) 把成本吞成 0。
func (t *Table) Price(model string, tokensIn, tokensOut int) (usd, cny float64, err error) {
	name := strings.TrimSpace(model)
	if name == "" {
		return 0, 0, fmt.Errorf("模型名为空，无法计价")
	}
	if tokensIn < 0 || tokensOut < 0 {
		return 0, 0, fmt.Errorf("token 数不能为负（in=%d out=%d）", tokensIn, tokensOut)
	}
	p, ok := t.models[name]
	if !ok {
		return 0, 0, fmt.Errorf("价格表缺少模型 %q 的价格（version=%s），拒绝按 0 计；请按官方定价页在 pricing/models.json 补齐：%w", name, t.versionOrUnset(), ErrModelNotPriced)
	}
	usd = (float64(tokensIn)*p.InputPerMtok + float64(tokensOut)*p.OutputPerMtok) / tokensPerMillion
	cny = usd * t.usdCNYRate
	if math.IsNaN(usd) || math.IsInf(usd, 0) || math.IsNaN(cny) || math.IsInf(cny, 0) {
		return 0, 0, fmt.Errorf("模型 %q 计价结果不是有限数", name)
	}
	return usd, cny, nil
}

func (t *Table) versionOrUnset() string {
	if t.version == "" {
		return "unset"
	}
	return t.version
}
