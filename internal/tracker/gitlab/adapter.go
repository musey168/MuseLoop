// Package gitlab 把 GitLab issue 拉成统一工单（model.Ticket），供编排器同步，
// 并负责把引擎的工单状态与评论写回 GitLab。
//
// 读的归一规则见 normalize.go，写回见 write.go，网络与限流处理见 client.go。
// 归一与状态映射口径与 GitHub 适配器保持一致，避免同一张票在两个平台字段分叉。
// 归一思路参考 Sortie internal/scm/gitlab（Apache-2.0 §4），按 museloop 最小字段集裁剪。
package gitlab

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/tracker"
)

// Config 是创建一个 GitLab 适配器的配置。Token 为空时自动从环境/glab 取；读公开项目可匿名。
type Config struct {
	Project    string          // 项目路径（如 group/sub/project）或数字 ID，必填
	Token      string          // 可选；显式令牌，优先使用
	TokenHost  string          // 可选；隐式令牌（环境/glab）只允许发给该 host（含端口）。空表示不限制
	BaseURL    string          // 可选；默认 https://gitlab.com（测试可指向 httptest）
	UserAgent  string          // 可选
	HTTP       *http.Client    // 可选
	MaxPages   int             // 可选；分页上限
	MaxRetries *int            // 可选；nil 用默认 3 次，指向 0 表示不重试，n 表示重试 n 次
	Backoff    []time.Duration // 可选；重试退避

	// DisableImplicitToken 为 true 时绝不回退到环境变量/glab，只认显式 Token（测试匿名读用）。
	DisableImplicitToken bool
}

// Adapter 是一个 GitLab 任务源适配器。
type Adapter struct {
	project string
	client  *Client

	// issueListTruncated 记录最近一次 fetch 的 issue 列表是否因达 MaxPages 被截断，
	// 供调度层判断是否需要下一跳强制全量补齐（#82 分页截断不漏尾部票）。
	issueListTruncated atomic.Bool
}

var _ tracker.Source = (*Adapter)(nil)

// NewAdapter 创建一个 GitLab 适配器。project 必填。
func NewAdapter(cfg Config) (*Adapter, error) {
	project := strings.TrimSpace(cfg.Project)
	if project == "" {
		return nil, fmt.Errorf("GitLab 适配器缺少项目：project=%q", project)
	}
	token := strings.TrimSpace(cfg.Token)
	if token == "" && !cfg.DisableImplicitToken && implicitTokenAllowed(cfg.BaseURL, cfg.TokenHost) {
		token = resolveImplicitToken()
	}
	return &Adapter{
		project: project,
		client: &Client{
			BaseURL:    cfg.BaseURL,
			Token:      token,
			UserAgent:  userAgent(cfg.UserAgent),
			HTTP:       cfg.HTTP,
			MaxPages:   cfg.MaxPages,
			MaxRetries: cfg.MaxRetries,
			Backoff:    cfg.Backoff,
		},
	}, nil
}

// Name 返回来源标识。
func (a *Adapter) Name() string { return "gitlab" }

// projectPath 返回 URL 编码后的项目路径（整段编码一次，子组斜杠不被拆开）。
func (a *Adapter) projectPath() string { return url.PathEscape(a.project) }

// Fetch 拉取项目里的 issue（含已关闭，task/incident 除外）成统一工单。
// 只对有评论的 issue 才额外拉 notes，避免无谓请求。
func (a *Adapter) Fetch(ctx context.Context) ([]model.Ticket, error) {
	return a.fetch(ctx, time.Time{})
}

// FetchSince 是 Fetch 的增量版本：只拉 since 之后有更新的 issue（GitLab 按 updated_after 过滤），
// 未变更的 issue 不再返回，也就不会重复拉它的 notes。since 为零值时等同全量 Fetch。
func (a *Adapter) FetchSince(ctx context.Context, since time.Time) ([]model.Ticket, error) {
	return a.fetch(ctx, since)
}

func (a *Adapter) fetch(ctx context.Context, since time.Time) ([]model.Ticket, error) {
	a.issueListTruncated.Store(false)
	raws, err := a.client.listIssues(ctx, a.projectPath(), "all", since)
	if err != nil {
		if _, ok := asPaginationWarning(err); !ok {
			return nil, err
		}
		a.warnPagination(err) // 分页达上限：告警可见，按已拉到的部分继续
		// issue 列表被截断：尾部 issue 可能没拉到，标记出来供调度层下一跳强制全量补齐。
		a.issueListTruncated.Store(true)
	}
	tickets := make([]model.Ticket, 0, len(raws))
	for _, raw := range raws {
		issueMap, issue, err := decodeIssue(raw)
		if err != nil {
			return nil, err
		}
		if issue.IssueType != "" && issue.IssueType != "issue" {
			continue // 列表接口偶尔混入非 issue 工单，跳过
		}
		var notes []rawNote
		notesUnavailable := false
		if issue.UserNotesCount > 0 {
			notes, err = a.fetchNotes(ctx, strconv.Itoa(issue.IID))
			if err != nil {
				// 匿名读公开项目时 notes 接口要求登录（401）。此时保留 issue 本体，
				// 把评论标为不可得并记可见告警，不拖垮整批；有 token 时走正常路径。
				if isAuthError(err) {
					a.warnNotesUnavailable(strconv.Itoa(issue.IID), err)
					notes = nil
					notesUnavailable = true
				} else {
					return nil, err
				}
			}
		}
		tk := Normalize(a.client.rawBase(), a.project, issueMap, issue, notes)
		if notesUnavailable {
			markCommentsUnavailable(&tk)
		}
		tickets = append(tickets, tk)
	}
	return tickets, nil
}

// IssueListTruncated 报告最近一次 fetch 的 issue 列表是否因达分页上限被截断。
// 截断时尾部 issue 可能缺失，调用方应避免据此切增量游标（否则会永久漏票）。
func (a *Adapter) IssueListTruncated() bool { return a.issueListTruncated.Load() }

// FetchOne 拉取单张 issue（带齐评论）成统一工单。id 可传 "123" 或 "group/proj#123"。
func (a *Adapter) FetchOne(ctx context.Context, id string) (model.Ticket, error) {
	iid, err := parseIID(issueIID(id))
	if err != nil {
		return model.Ticket{}, err
	}
	raw, err := a.client.getIssue(ctx, a.projectPath(), iid)
	if err != nil {
		return model.Ticket{}, err
	}
	issueMap, issue, err := decodeIssue(raw)
	if err != nil {
		return model.Ticket{}, err
	}
	if issue.IssueType != "" && issue.IssueType != "issue" {
		return model.Ticket{}, &APIError{Kind: KindNotFound, Message: "编号 " + iid + " 是 " + issue.IssueType + "，不是 issue"}
	}
	notes, err := a.fetchNotes(ctx, iid)
	if err != nil {
		if isAuthError(err) {
			a.warnNotesUnavailable(iid, err)
			tk := Normalize(a.client.rawBase(), a.project, issueMap, issue, nil)
			markCommentsUnavailable(&tk)
			return tk, nil
		}
		return model.Ticket{}, err
	}
	return Normalize(a.client.rawBase(), a.project, issueMap, issue, notes), nil
}

// Sink 接收归一后的工单落库。*store.Store 的 SyncIssue 方法满足它。
type Sink interface {
	SyncIssue(ctx context.Context, in store.IssueInput) (string, error)
}

// Sync 拉取全部 issue 并逐张落库，落库时保护本地已改字段（见 store.SyncIssue）。
// 返回落库后的主键列表。projectID/workType 可空。
func (a *Adapter) Sync(ctx context.Context, sink Sink, projectID, workType string) ([]string, error) {
	tickets, err := a.Fetch(ctx)
	if err != nil {
		return nil, err
	}
	return syncTickets(ctx, sink, a.Name(), tickets, projectID, workType)
}

// SyncSince 是 Sync 的增量版本：只拉 since 之后有更新的 issue 并逐张落库。
// 增量下的重复 issue 由 store.SyncIssue 幂等去重。
func (a *Adapter) SyncSince(ctx context.Context, sink Sink, projectID, workType string, since time.Time) ([]string, error) {
	tickets, err := a.FetchSince(ctx, since)
	if err != nil {
		return nil, err
	}
	return syncTickets(ctx, sink, a.Name(), tickets, projectID, workType)
}

func syncTickets(ctx context.Context, sink Sink, source string, tickets []model.Ticket, projectID, workType string) ([]string, error) {
	ids := make([]string, 0, len(tickets))
	for _, tk := range tickets {
		id, err := sink.SyncIssue(ctx, store.IssueInput{
			Ticket:    tk,
			Source:    source,
			ProjectID: projectID,
			WorkType:  workType,
		})
		if err != nil {
			return ids, err
		}
		ids = append(ids, id)
	}
	return ids, nil
}

func (a *Adapter) fetchNotes(ctx context.Context, iid string) ([]rawNote, error) {
	raws, err := a.client.listNotes(ctx, a.projectPath(), iid)
	if err != nil {
		if _, ok := asPaginationWarning(err); !ok {
			return nil, err
		}
		a.warnPagination(err) // 评论分页达上限：告警可见，按已拉到的部分继续
	}
	notes := make([]rawNote, 0, len(raws))
	for _, raw := range raws {
		var n rawNote
		if err := json.Unmarshal(raw, &n); err != nil {
			return nil, &APIError{Kind: KindPayload, Message: "解析评论失败：" + err.Error()}
		}
		if n.System {
			continue // GitLab 的 notes 列表混入系统记录，客户端剔除，只留人写的评论
		}
		notes = append(notes, n)
	}
	return notes, nil
}

// asPaginationWarning 识别「分页达上限」这类非致命告警：数据仍可用，调用方据此决定是否继续。
func asPaginationWarning(err error) (*PaginationWarning, bool) {
	var w *PaginationWarning
	if errors.As(err, &w) {
		return w, true
	}
	return nil, false
}

// warnPagination 把分页告警写进日志（主循环同进程可见），避免达到上限时静默丢数据。
func (a *Adapter) warnPagination(err error) {
	if w, ok := asPaginationWarning(err); ok {
		log.Printf("GitLab %s：%v（按已拉到的部分继续同步）", a.project, w)
	}
}

// isAuthError 判断是否是认证类错误（匿名读 notes 的 401 属于这类）。
func isAuthError(err error) bool {
	var apiErr *APIError
	return errors.As(err, &apiErr) && apiErr.Kind == KindAuth
}

// warnNotesUnavailable 记一条可见告警：该工单评论本次不可得，但 issue 本体已保留。
func (a *Adapter) warnNotesUnavailable(iid string, err error) {
	log.Printf("GitLab %s 工单 #%s：评论不可得（保留 issue 本体，评论留空）：%v", a.project, iid, err)
}

// markCommentsUnavailable 把工单标记为「评论未取到」：Comments 保持 nil，并在 extra 留痕。
func markCommentsUnavailable(tk *model.Ticket) {
	tk.Comments = nil
	if tk.Extra == nil {
		tk.Extra = map[string]any{}
	}
	tk.Extra["_comments_unavailable"] = true
}

// decodeIssue 把原始 JSON 同时解成原始对象（进 extra）与结构化字段（进最小集）。
func decodeIssue(raw json.RawMessage) (map[string]any, rawIssue, error) {
	var issueMap map[string]any
	if err := json.Unmarshal(raw, &issueMap); err != nil {
		return nil, rawIssue{}, &APIError{Kind: KindPayload, Message: "解析 issue 原始 JSON 失败：" + err.Error()}
	}
	var issue rawIssue
	if err := json.Unmarshal(raw, &issue); err != nil {
		return nil, rawIssue{}, &APIError{Kind: KindPayload, Message: "解析 issue 字段失败：" + err.Error()}
	}
	return issueMap, issue, nil
}

// implicitTokenAllowed 判断是否允许回退到环境/glab 令牌：仅在目标 host 与可信 host 一致
// （tokenHost 为空表示不作限制）时才允许，避免把一份站点令牌发给另一台 host（跨主机凭据泄漏）。
func implicitTokenAllowed(baseURL, tokenHost string) bool {
	if strings.TrimSpace(tokenHost) == "" {
		return true
	}
	return strings.EqualFold(parseSite(baseURL).host, tokenHost)
}

// resolveImplicitToken 按「环境变量 → glab」取凭据。token 绝不写日志。
// 仅在 implicitTokenAllowed 放行后调用；显式 Token 由 NewAdapter 直接使用，不走这里。
func resolveImplicitToken() string {
	for _, key := range []string{"GITLAB_TOKEN", "GL_TOKEN"} {
		if v := strings.TrimSpace(os.Getenv(key)); v != "" {
			return v
		}
	}
	return glabToken()
}

var (
	glabTokenOnce   sync.Once
	glabTokenCached string
)

// glabToken 尽力从 glab 取 token。glab 没有 gh auth token 那样的一行命令，
// --show-token 会在状态里带出；它可能联网校验而变慢甚至卡住，故加超时并仅试一次。
// 读公开项目可匿名，取不到 token 时返回空串继续。
func glabToken() string {
	glabTokenOnce.Do(func() {
		path, err := exec.LookPath("glab")
		if err != nil {
			return
		}
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		out, err := exec.CommandContext(ctx, path, "auth", "status", "--show-token").Output()
		if err != nil {
			return
		}
		for _, line := range strings.Split(string(out), "\n") {
			if i := strings.Index(line, "Token:"); i >= 0 {
				if tok := strings.TrimSpace(line[i+len("Token:"):]); tok != "" {
					glabTokenCached = tok
					return
				}
			}
		}
	})
	return glabTokenCached
}

func userAgent(explicit string) string {
	if s := strings.TrimSpace(explicit); s != "" {
		return s
	}
	return "museloop-gitlab-adapter"
}
