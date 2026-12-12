// Package filetask 把仓库里的文件型任务（tasks/<工单号>.yaml）解析成统一工单。
//
// 规则（ADR 0013、ADR 0008）：
//   - 文件名即工单号，解析时不读文件里的 id；
//   - 已知字段归一进 [model.Ticket]，其余平台特有字段原样进 Ticket.Extra；
//   - 缺字段补默认值、不报错；
//   - 坏文件报错精确到「哪个文件、哪个字段」。
//
// 归一思路参考 Sortie docs/file-based-tasks-spec.md 与 internal/tracker/file/
// （Apache-2.0 §4）；本项目把单文件 JSON 改成一任务一 YAML（ADR 0013）。
package filetask

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"gopkg.in/yaml.v3"

	"github.com/musey168/museloop/internal/model"
)

// defaultState 是缺省状态，让没写状态的票也能被当作待办捡起。
const defaultState = "todo"

// knownKeys 是归一进核心字段的键，其余键一律进 Ticket.Extra。
var knownKeys = map[string]bool{
	"title":      true,
	"body":       true,
	"state":      true,
	"work_type":  true,
	"labels":     true,
	"priority":   true,
	"assignee":   true,
	"repo":       true,
	"url":        true,
	"created_at": true,
	"updated_at": true,
	"comments":   true,
}

// ParseFile 解析单个任务文件，工单号取自文件名（去掉扩展名）。
func ParseFile(path string) (model.Ticket, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return model.Ticket{}, fmt.Errorf("读取任务文件失败：%s：%w", path, err)
	}

	var doc any
	if err := yaml.Unmarshal(data, &doc); err != nil {
		return model.Ticket{}, fmt.Errorf("任务文件 %s 解析失败：%w", path, err)
	}

	fields, err := asMapping(doc, path)
	if err != nil {
		return model.Ticket{}, err
	}

	tk := model.Ticket{
		ID:       strings.TrimSuffix(filepath.Base(path), filepath.Ext(path)),
		State:    defaultState,
		Labels:   []string{},
		Comments: []model.Comment{},
		Extra:    map[string]any{},
	}

	if v, _, err := optString(fields, "title", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.Title = v
	}
	if v, _, err := optString(fields, "body", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.Body = v
	}
	if v, present, err := optString(fields, "state", path); err != nil {
		return model.Ticket{}, err
	} else if present && v != "" {
		tk.State = v
	}
	if v, _, err := optString(fields, "work_type", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.WorkType = v
	}
	if v, present, err := optStringSlice(fields, "labels", path); err != nil {
		return model.Ticket{}, err
	} else if present {
		tk.Labels = v
	}
	if v, err := optIntPtr(fields, "priority", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.Priority = v
	}
	if v, _, err := optString(fields, "assignee", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.Assignee = v
	}
	if v, _, err := optString(fields, "repo", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.RepoURL = v
	}
	if v, _, err := optString(fields, "url", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.URL = v
	}
	if v, _, err := optString(fields, "created_at", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.CreatedAt = v
	}
	if v, _, err := optString(fields, "updated_at", path); err != nil {
		return model.Ticket{}, err
	} else {
		tk.UpdatedAt = v
	}
	if v, present, err := optComments(fields, "comments", path); err != nil {
		return model.Ticket{}, err
	} else if present {
		tk.Comments = v
	}

	for k, v := range fields {
		if !knownKeys[k] {
			tk.Extra[k] = v
		}
	}
	return tk, nil
}

// LoadDir 扫描目录下所有 *.yaml / *.yml 任务文件，按工单号返回；非 yaml 文件忽略。
// 任一文件坏掉即返回带文件名的错误，不静默跳过。
func LoadDir(dir string) ([]model.Ticket, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, fmt.Errorf("读取任务目录失败：%s：%w", dir, err)
	}

	tickets := make([]model.Ticket, 0, len(entries))
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		switch strings.ToLower(filepath.Ext(entry.Name())) {
		case ".yaml", ".yml":
		default:
			continue
		}
		tk, err := ParseFile(filepath.Join(dir, entry.Name()))
		if err != nil {
			return nil, err
		}
		tickets = append(tickets, tk)
	}

	sort.Slice(tickets, func(i, j int) bool { return tickets[i].ID < tickets[j].ID })
	return tickets, nil
}

func asMapping(doc any, path string) (map[string]any, error) {
	if doc == nil {
		return map[string]any{}, nil
	}
	m, ok := doc.(map[string]any)
	if !ok {
		return nil, fmt.Errorf("任务文件 %s 顶层必须是键值映射，实际是 %s", path, typeName(doc))
	}
	return m, nil
}

// optString 取字符串字段；缺失或 null 时返回空串，present 表示键是否存在。
func optString(m map[string]any, key, path string) (string, bool, error) {
	raw, present := m[key]
	if !present || raw == nil {
		return "", present, nil
	}
	switch v := raw.(type) {
	case string:
		return v, true, nil
	case time.Time:
		return v.Format(time.RFC3339), true, nil
	default:
		return "", true, fieldError(path, key, "字符串", raw)
	}
}

// optStringSlice 取字符串列表字段；缺失或 null 时 present 为 true 但返回 nil。
func optStringSlice(m map[string]any, key, path string) ([]string, bool, error) {
	raw, present := m[key]
	if !present || raw == nil {
		return nil, present, nil
	}
	list, ok := raw.([]any)
	if !ok {
		return nil, true, fieldError(path, key, "字符串列表", raw)
	}
	out := make([]string, len(list))
	for i, item := range list {
		s, ok := item.(string)
		if !ok {
			return nil, true, fmt.Errorf("任务文件 %s 字段 %s 第 %d 项：期望字符串，实际 %s", path, key, i+1, typeName(item))
		}
		out[i] = s
	}
	return out, true, nil
}

// optIntPtr 取整数优先级；缺失或 null 时为 nil。
func optIntPtr(m map[string]any, key, path string) (*int, error) {
	raw, present := m[key]
	if !present || raw == nil {
		return nil, nil
	}
	switch n := raw.(type) {
	case int:
		v := n
		return &v, nil
	case int64:
		v := int(n)
		return &v, nil
	default:
		return nil, fieldError(path, key, "整数", raw)
	}
}

// optComments 取评论列表；缺失或 null 时 present 为 true 但返回 nil。
func optComments(m map[string]any, key, path string) ([]model.Comment, bool, error) {
	raw, present := m[key]
	if !present || raw == nil {
		return nil, present, nil
	}
	list, ok := raw.([]any)
	if !ok {
		return nil, true, fieldError(path, key, "评论列表", raw)
	}
	out := make([]model.Comment, 0, len(list))
	for i, item := range list {
		obj, ok := item.(map[string]any)
		if !ok {
			return nil, true, fmt.Errorf("任务文件 %s 字段 %s 第 %d 条：期望键值映射，实际 %s", path, key, i+1, typeName(item))
		}
		var c model.Comment
		if v, _, err := optString(obj, "id", path); err != nil {
			return nil, true, err
		} else {
			c.ID = v
		}
		if v, _, err := optString(obj, "author", path); err != nil {
			return nil, true, err
		} else {
			c.Author = v
		}
		if v, _, err := optString(obj, "body", path); err != nil {
			return nil, true, err
		} else {
			c.Body = v
		}
		if v, _, err := optString(obj, "created_at", path); err != nil {
			return nil, true, err
		} else {
			c.CreatedAt = v
		}
		out = append(out, c)
	}
	return out, true, nil
}

func fieldError(path, key, want string, got any) error {
	return fmt.Errorf("任务文件 %s 字段 %s：期望%s，实际是 %s", path, key, want, typeName(got))
}

func typeName(v any) string {
	switch v.(type) {
	case string:
		return "字符串"
	case bool:
		return "布尔值"
	case int, int64:
		return "整数"
	case float64:
		return "小数"
	case []any:
		return "列表"
	case map[string]any:
		return "键值映射"
	case time.Time:
		return "时间"
	default:
		return fmt.Sprintf("%T", v)
	}
}
