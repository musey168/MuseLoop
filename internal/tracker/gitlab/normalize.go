package gitlab

import (
	"strconv"
	"strings"

	"github.com/musey168/museloop/internal/model"
)

// rawIssue 是 GitLab REST v4 单张 issue 里我们用到的字段（其余键原样进 extra）。
// 对应 GET /projects/{id}/issues 与 /issues/{iid}。
type rawIssue struct {
	IID            int           `json:"iid"`
	Title          string        `json:"title"`
	Description    string        `json:"description"`
	State          string        `json:"state"`      // opened / closed
	IssueType      string        `json:"issue_type"` // issue / incident / task / test_case
	WebURL         string        `json:"web_url"`
	Labels         []string      `json:"labels"`
	Assignees      []rawUser     `json:"assignees"`
	References     rawReferences `json:"references"`
	CreatedAt      string        `json:"created_at"`
	UpdatedAt      string        `json:"updated_at"`
	UserNotesCount int           `json:"user_notes_count"` // 用户评论数（列表接口只给计数）
	Confidential   bool          `json:"confidential"`
}

type rawUser struct {
	ID       int64  `json:"id"`
	Username string `json:"username"`
}

type rawReferences struct {
	Full string `json:"full"`
}

// rawNote 是 GitLab issue note（评论）里我们用到的字段。
// System 是区分「系统记录」与「人写的评论」的权威标记。
type rawNote struct {
	ID        int64   `json:"id"`
	Body      string  `json:"body"`
	Author    rawUser `json:"author"`
	CreatedAt string  `json:"created_at"`
	UpdatedAt string  `json:"updated_at"`
	System    bool    `json:"system"`
}

// Normalize 把一张 GitLab issue（原始 JSON 对象）归一成统一工单。
//
// baseURL 是配置的站点根地址（含 scheme/host[:port]/子路径，如 https://gitlab.com、
// http://gitlab.example.com:8080/gitlab）。project 是完整项目路径（可含子组斜杠）。
// 二者一起生成工单号与仓库地址：
//   - ID = <host[:port]>[<子路径>]/<project>#<iid>，对应 issues.id 形如 gitlab:<同上>；
//     自建带子路径时把子路径也纳入，避免同主机多实例重号。
//   - RepoURL = <scheme>://<host[:port]>[<子路径>]/<project>，保留自建的协议/端口/子路径。
//
// rawJSON 是同一 issue 的原始解码对象，notes 是原始评论对象，两者都原样放进 Ticket.Extra（ADR 0008）。
//
// 归一规则与 GitHub 一致：标题/正文（description）/状态（opened→open）/标签/负责人/
// 优先级（从标签解析）/链接/时间进最小字段集；里程碑等平台字段全在 extra。
func Normalize(baseURL, project string, rawJSON map[string]any, issue rawIssue, notes []rawNote) model.Ticket {
	s := parseSite(baseURL)
	proj := strings.Trim(project, "/")

	labels := make([]string, 0, len(issue.Labels))
	labels = append(labels, issue.Labels...)

	assignee := ""
	if len(issue.Assignees) > 0 {
		assignee = issue.Assignees[0].Username
	}

	extra := map[string]any{}
	for k, v := range rawJSON {
		extra[k] = v
	}
	rawNotes := make([]any, 0, len(notes))
	normComments := make([]model.Comment, 0, len(notes))
	for _, n := range notes {
		if n.System {
			continue // 系统记录不是人写的评论，不进评论列表
		}
		rawNotes = append(rawNotes, map[string]any{
			"id":         n.ID,
			"body":       n.Body,
			"created_at": n.CreatedAt,
			"system":     n.System,
			"author":     map[string]any{"id": n.Author.ID, "username": n.Author.Username},
		})
		normComments = append(normComments, model.Comment{
			ID:        strconv.FormatInt(n.ID, 10),
			Author:    n.Author.Username,
			Body:      n.Body,
			CreatedAt: n.CreatedAt,
		})
	}
	extra["_comments"] = rawNotes

	return model.Ticket{
		ID:        s.authority() + "/" + proj + "#" + strconv.Itoa(issue.IID),
		Title:     issue.Title,
		Body:      issue.Description,
		State:     normalizeState(issue.State),
		Labels:    labels,
		Priority:  parsePriority(labels),
		Assignee:  assignee,
		RepoURL:   RepoURL(baseURL, project),
		URL:       issue.WebURL,
		CreatedAt: issue.CreatedAt,
		UpdatedAt: issue.UpdatedAt,
		Comments:  normComments,
		Extra:     extra,
	}
}

// RepoURL 返回工单的仓库地址（scheme://host[:port][/子路径]/<project>），
// 从配置的站点根地址推导，保留自建的协议/端口/子路径。写回与增量游标按它对齐，保持单一来源。
func RepoURL(baseURL, project string) string {
	s := parseSite(baseURL)
	return s.repoBase() + "/" + strings.Trim(project, "/")
}

// ProjectFromRemotePath 从远端仓库路径里剥掉配置站点的子路径，得到真正的项目路径。
// 例如 base=https://h/gitlab、remotePath=/gitlab/group/proj → group/proj；子路径部署时
// 避免把 /gitlab 重复并入 project（否则请求会变成 /gitlab/api/v4/projects/gitlab%2F...，读错项目）。
// 远端路径不以该子路径打头时原样返回，SSH 远端（不带站点子路径）不受影响。
func ProjectFromRemotePath(baseURL, remotePath string) string {
	s := parseSite(baseURL)
	p := strings.Trim(remotePath, "/")
	if s.subpath != "" {
		sub := strings.TrimPrefix(s.subpath, "/")
		switch {
		case p == sub:
			return ""
		case strings.HasPrefix(p, sub+"/"):
			p = strings.TrimPrefix(p, sub+"/")
		}
	}
	return p
}

// normalizeState 把 GitLab 的原生状态映射成与 GitHub 同口径的状态（open / closed）。
func normalizeState(state string) string {
	switch strings.ToLower(strings.TrimSpace(state)) {
	case "opened", "open":
		return "open"
	case "closed":
		return "closed"
	default:
		return state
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
