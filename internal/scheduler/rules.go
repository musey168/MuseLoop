package scheduler

import (
	"fmt"
	"path"
	"strings"
	"unicode"

	"github.com/musey168/museloop/internal/config"
	"github.com/musey168/museloop/internal/store"
)

// 派工规则评估（#86）：纯函数、无 IO。语义见 docs/派工规则.md：
//   - 规则之间按声明顺序评估，第一条命中的规则胜出（first-match-wins）；
//   - 一条规则内，match 里出现的每个键都要满足（AND）；
//   - 同一个键的多个值任一满足即可（OR/ANY-of）；
//   - 没有 match 条件的规则匹配所有工单（兜底）。
// 引擎只提供六种通用匹配原语，规则内容全在 YAML 里，不为任何具体规则写分支。

// IssueMatchesRule 判断一张工单是否命中一条规则：出现的匹配键全部满足才命中。
func IssueMatchesRule(r config.DispatchRule, iss store.Issue) (bool, error) {
	m := r.Match
	if len(m.Labels) > 0 {
		ok, err := globAny(m.Labels, iss.Labels, true)
		if err != nil {
			return false, err
		}
		if !ok {
			return false, nil
		}
	}
	if len(m.IssueType) > 0 && !eqAnyFold(m.IssueType, iss.WorkType) {
		return false, nil
	}
	if m.Priority != nil && !priorityMatches(*m.Priority, iss.Priority) {
		return false, nil
	}
	if len(m.Identifier) > 0 {
		ok, err := globAny(m.Identifier, []string{iss.Identifier}, false)
		if err != nil {
			return false, err
		}
		if !ok {
			return false, nil
		}
	}
	if len(m.Assignee) > 0 && !eqAnyFold(m.Assignee, iss.Assignee) {
		return false, nil
	}
	if len(m.Title) > 0 && !wholeWordAnyFold(m.Title, iss.Title) {
		return false, nil
	}
	return true, nil
}

// FilterByRules 在候选集上做规则判定：规则为空表示不过滤（沿用 #85 全部候选）。
// 每张票按顺序找第一条命中的规则，命中即保留；全部不命中则被规则集挡下。
func FilterByRules(issues []store.Issue, rules []config.DispatchRule) ([]store.Issue, error) {
	if len(rules) == 0 {
		return issues, nil
	}
	out := make([]store.Issue, 0, len(issues))
	for _, iss := range issues {
		for _, r := range rules {
			ok, err := IssueMatchesRule(r, iss)
			if err != nil {
				return nil, fmt.Errorf("工单 %s 匹配规则 %q 失败：%w", iss.ID, r.Name, err)
			}
			if ok {
				out = append(out, iss)
				break
			}
		}
	}
	return out, nil
}

// globAny 报告 patterns 里是否有任一全局模式命中 values 里任一项；fold 为真时两边转小写再比。
// 坏模式（path.Match 报错）直接返回错；配置层已校验，这里兜住直接构造的非法输入。
func globAny(patterns, values []string, fold bool) (bool, error) {
	for _, p := range patterns {
		for _, v := range values {
			pp, vv := p, v
			if fold {
				pp, vv = strings.ToLower(p), strings.ToLower(v)
			}
			ok, err := path.Match(pp, vv)
			if err != nil {
				return false, err
			}
			if ok {
				return true, nil
			}
		}
	}
	return false, nil
}

// eqAnyFold 报告 list 里是否有任一项与 v 大小写不敏感相等。
func eqAnyFold(list []string, v string) bool {
	for _, item := range list {
		if strings.EqualFold(strings.TrimSpace(item), strings.TrimSpace(v)) {
			return true
		}
	}
	return false
}

// priorityMatches 在一个数值谓词上判定优先级；工单无优先级（nil）一律不命中数值谓词。
func priorityMatches(p config.PriorityPredicate, prio *int) bool {
	if prio == nil || len(p.Values) == 0 {
		return false
	}
	n := *prio
	switch p.Op {
	case "eq":
		return n == p.Values[0]
	case "lt":
		return n < p.Values[0]
	case "lte":
		return n <= p.Values[0]
	case "gt":
		return n > p.Values[0]
	case "gte":
		return n >= p.Values[0]
	case "in":
		for _, v := range p.Values {
			if n == v {
				return true
			}
		}
	}
	return false
}

// wholeWordAnyFold 报告 terms 里是否有任一项以「整词」出现于 title（大小写不敏感）。
// 整词按 Unicode 字母/数字/下划线连续段切分；中文无空格，连续汉字算一个词，
// shortcut: 中文标题里匹配单个中文词需它与整段相等，需要中文子串匹配时改用 query_filter 关键词。
func wholeWordAnyFold(terms []string, title string) bool {
	words := tokenizeWords(title)
	for _, t := range terms {
		t = strings.TrimSpace(t)
		if t == "" {
			continue
		}
		for _, w := range words {
			if strings.EqualFold(w, t) {
				return true
			}
		}
	}
	return false
}

// tokenizeWords 按「字母/数字/下划线」连续段切词，标点与空白作分隔。
func tokenizeWords(s string) []string {
	var words []string
	var b strings.Builder
	flush := func() {
		if b.Len() > 0 {
			words = append(words, b.String())
			b.Reset()
		}
	}
	for _, r := range s {
		if unicode.IsLetter(r) || unicode.IsDigit(r) || r == '_' {
			b.WriteRune(r)
		} else {
			flush()
		}
	}
	flush()
	return words
}
