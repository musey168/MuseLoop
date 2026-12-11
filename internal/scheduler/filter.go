package scheduler

import (
	"context"
	"fmt"
	"strings"

	"github.com/musey168/museloop/internal/config"
	"github.com/musey168/museloop/internal/store"
)

// FilterConfig 是调度筛选规则（docs/功能规格.md F07）：生效状态 / 终态状态 / 查询表达式。
// 生效状态与终态状态的差集即可派工的状态；query_filter 在此之上继续收窄候选。
// Rules 是更细的派工规则集（#86 dispatch.rules），在候选上再做一次规则判定。
// 「命中 active 且非 terminal」的筛选形状参考 Sortie internal/orchestrator/dispatch.go
// passesEligibilityGates（Apache-2.0 §4，只读参考，逻辑自行实现）。
type FilterConfig struct {
	ActiveStates   []string
	TerminalStates []string
	QueryFilter    string
	Rules          []config.DispatchRule
}

// 默认生效状态与终态状态：生效只有 todo（唯一可派工的初始状态），
// 终态是 done/failed/closed，一律不派。均为可判断的默认值，按铁律 G4 自定。
var (
	defaultActiveStates   = []string{"todo"}
	defaultTerminalStates = []string{"done", "failed", "closed"}
)

// normalized 补默认值：nil 表示「未配置」取默认；显式空切片 [] 表示「明确为空」原样保留。
func (f FilterConfig) normalized() FilterConfig {
	if f.ActiveStates == nil {
		f.ActiveStates = defaultActiveStates
	}
	if f.TerminalStates == nil {
		f.TerminalStates = defaultTerminalStates
	}
	return f
}

// Candidates 按筛选规则从库里圈出候选工单（按工单号稳定排序）。
// 条件：status ∈ active_states 且 status ∉ terminal_states（大小写不敏感），再叠加 query_filter。
func Candidates(ctx context.Context, st *store.Store, f FilterConfig, base store.IssueFilter) ([]store.Issue, error) {
	f = f.normalized()
	terminal := lowerSet(f.TerminalStates)
	effective := make([]string, 0, len(f.ActiveStates))
	for _, s := range f.ActiveStates {
		s = strings.ToLower(strings.TrimSpace(s))
		if s == "" || terminal[s] {
			continue
		}
		effective = append(effective, s)
	}
	if len(effective) == 0 {
		return nil, nil
	}
	filter := base
	filter.Statuses = effective
	if err := applyQueryFilter(&filter, f.QueryFilter); err != nil {
		return nil, err
	}
	issues, err := st.ListIssues(ctx, filter)
	if err != nil {
		return nil, err
	}
	return FilterByRules(issues, f.Rules)
}

// applyQueryFilter 把 query_filter 解析进 IssueFilter。
// 语法（空白分隔）：key:value 支持 label / repo / source / project；其余裸词作为全文关键词。
// status 由 active_states / terminal_states 控制，故不支持 status:；未知键直接报错（B7）。
// shortcut: 取值不支持引号内空格，含空格的值会被拆成多个 token；等真需要匹配带空格的值时再加引号解析。
func applyQueryFilter(f *store.IssueFilter, q string) error {
	q = strings.TrimSpace(q)
	if q == "" {
		return nil
	}
	var keywords []string
	for _, tok := range strings.Fields(q) {
		key, val, isKV := strings.Cut(tok, ":")
		if !isKV {
			keywords = append(keywords, tok)
			continue
		}
		key = strings.ToLower(strings.TrimSpace(key))
		val = strings.TrimSpace(val)
		if val == "" {
			return fmt.Errorf("查询表达式 %q 有误：%s: 后缺少取值", q, key)
		}
		switch key {
		case "label":
			f.Labels = append(f.Labels, val)
		case "repo":
			if err := setScalar(&f.Repo, val, "repo"); err != nil {
				return err
			}
		case "source":
			if err := setScalar(&f.Source, val, "source"); err != nil {
				return err
			}
		case "project":
			if err := setScalar(&f.Project, val, "project"); err != nil {
				return err
			}
		case "status":
			return fmt.Errorf("查询表达式不支持 status:，请用 active_states / terminal_states 控制状态")
		default:
			return fmt.Errorf("查询表达式 %q 有误：不支持的键 %q（可用 label / repo / source / project）", q, key)
		}
	}
	if len(keywords) > 0 {
		kw := strings.Join(keywords, " ")
		if f.Query != "" && f.Query != kw {
			return fmt.Errorf("查询表达式的关键词 %q 与已设定的关键词 %q 冲突", kw, f.Query)
		}
		f.Query = kw
	}
	return nil
}

// setScalar 设置单值过滤字段；与已有值不同则报冲突，不静默覆盖。
func setScalar(dst *string, val, field string) error {
	if *dst != "" && *dst != val {
		return fmt.Errorf("查询表达式的 %s:%s 与已设定的 %s=%s 冲突", field, val, field, *dst)
	}
	*dst = val
	return nil
}

// lowerSet 把一组字符串归一小写后放进集合，用于状态判定。
func lowerSet(vals []string) map[string]bool {
	m := make(map[string]bool, len(vals))
	for _, v := range vals {
		m[strings.ToLower(strings.TrimSpace(v))] = true
	}
	return m
}
