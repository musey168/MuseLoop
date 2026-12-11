package github

import (
	"strconv"
	"strings"

	"github.com/musey168/museloop/internal/model"
)

// rawIssue 是 GitHub REST API 单张 issue 里我们用到的字段（其余键原样进 extra）。
// 对应 GET /repos/{owner}/{repo}/issues 与 /issues/{number}。
type rawIssue struct {
	Number      int        `json:"number"`
	Title       string     `json:"title"`
	Body        *string    `json:"body"`
	State       string     `json:"state"`
	HTMLURL     string     `json:"html_url"`
	Labels      []rawLabel `json:"labels"`
	Assignees   []rawUser  `json:"assignees"`
	CreatedAt   string     `json:"created_at"`
	UpdatedAt   string     `json:"updated_at"`
	Comments    int        `json:"comments"`     // 评论条数（列表接口只给计数）
	PullRequest *struct{}  `json:"pull_request"` // 非空表示这是 PR，不是 issue
}

type rawLabel struct {
	Name string `json:"name"`
}

type rawUser struct {
	Login string `json:"login"`
}

type rawComment struct {
	ID        int64   `json:"id"`
	Body      string  `json:"body"`
	CreatedAt string  `json:"created_at"`
	User      rawUser `json:"user"`
}

// Normalize 把一张 GitHub issue（原始 JSON 对象）归一成统一工单。
//
// owner/repo 用来生成跨仓库唯一的工单号（owner/repo#N，对应 issues.id 形如
// github:owner/repo#N）与仓库地址。rawJSON 是同一 issue 的原始解码对象，
// comments 是原始评论对象，两者都原样放进 Ticket.Extra（ADR 0008）。
//
// 归一规则：标题/正文/状态/标签/负责人/链接/时间进最小字段集；优先级从标签
// 约定解析（GitHub 无原生优先级）；里程碑、标签原始对象、依赖等平台字段全在 extra。
func Normalize(owner, repo string, rawJSON map[string]any, issue rawIssue, comments []rawComment) model.Ticket {
	labels := make([]string, 0, len(issue.Labels))
	for _, l := range issue.Labels {
		labels = append(labels, l.Name)
	}

	assignee := ""
	if len(issue.Assignees) > 0 {
		assignee = issue.Assignees[0].Login
	}

	body := ""
	if issue.Body != nil {
		body = *issue.Body
	}

	extra := map[string]any{}
	for k, v := range rawJSON {
		extra[k] = v
	}
	// issue 对象本身不含评论正文，评论另起接口读；原始评论也原样留档。
	rawComments := make([]any, len(comments))
	for i, c := range comments {
		rawComments[i] = map[string]any{
			"id":         c.ID,
			"body":       c.Body,
			"created_at": c.CreatedAt,
			"user":       map[string]any{"login": c.User.Login},
		}
	}
	extra["_comments"] = rawComments

	normComments := make([]model.Comment, 0, len(comments))
	for _, c := range comments {
		normComments = append(normComments, model.Comment{
			ID:        strconv.FormatInt(c.ID, 10),
			Author:    c.User.Login,
			Body:      c.Body,
			CreatedAt: c.CreatedAt,
		})
	}

	return model.Ticket{
		ID:        owner + "/" + repo + "#" + strconv.Itoa(issue.Number),
		Title:     issue.Title,
		Body:      body,
		State:     issue.State,
		Labels:    labels,
		Priority:  parsePriority(labels),
		Assignee:  assignee,
		RepoURL:   "https://github.com/" + owner + "/" + repo,
		URL:       issue.HTMLURL,
		CreatedAt: issue.CreatedAt,
		UpdatedAt: issue.UpdatedAt,
		Comments:  normComments,
		Extra:     extra,
	}
}

// priorityNames 把常见优先级名映射成数字（越小越优先，与 model.Ticket 一致）。
var priorityNames = map[string]int{
	"urgent": 0, "critical": 0, "blocker": 0,
	"high":   1,
	"medium": 2, "normal": 2,
	"low": 3,
}

// parsePriority 从标签里解析数字优先级，命中多个取最小（最高优先级），无则 nil。
// 支持 priority:2 / priority/2 / priority 2 / p2 / P0 以及 high/medium/low 等名字。
func parsePriority(labels []string) *int {
	var best *int
	set := func(n int) {
		if best == nil || n < *best {
			v := n
			best = &v
		}
	}
	for _, raw := range labels {
		name := strings.ToLower(strings.TrimSpace(raw))
		if v, ok := priorityNames[name]; ok {
			set(v)
			continue
		}
		if n, ok := numericPriority(name); ok {
			set(n)
		}
	}
	return best
}

// numericPriority 从形如 priority:2 / priority/2 / priority 2 / p2 的标签取数字。
func numericPriority(name string) (int, bool) {
	var rest string
	switch {
	case strings.HasPrefix(name, "priority:"):
		rest = strings.TrimPrefix(name, "priority:")
	case strings.HasPrefix(name, "priority/"):
		rest = strings.TrimPrefix(name, "priority/")
	case strings.HasPrefix(name, "priority "):
		rest = strings.TrimPrefix(name, "priority ")
	case len(name) > 1 && name[0] == 'p':
		rest = name[1:]
	default:
		return 0, false
	}
	n, err := strconv.Atoi(strings.TrimSpace(rest))
	if err != nil || n < 0 {
		return 0, false
	}
	return n, true
}
