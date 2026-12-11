// Package github 把 GitHub issue 拉成统一工单（model.Ticket），供编排器同步。
//
// 只读：不对 GitHub 做任何写操作。归一规则见 normalize.go；网络与限流处理见 client.go。
// 归一思路参考 Sortie internal/scm/github（Apache-2.0 §4），按 museloop 最小字段集裁剪。
package github

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"

	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/tracker"
)

// Config 是创建一个 GitHub 适配器的配置。Token 为空时自动从环境/gh 取。
type Config struct {
	Owner      string          // 仓库属主，如 musey168
	Repo       string          // 仓库名，如 museloop
	Token      string          // 可选；空则从 CODEX_GITHUB_PERSONAL_ACCESS_TOKEN / GITHUB_TOKEN / gh auth token 取
	BaseURL    string          // 可选；默认 https://api.github.com（测试可指向 httptest）
	UserAgent  string          // 可选
	HTTP       *http.Client    // 可选
	MaxPages   int             // 可选；分页上限
	MaxRetries int             // 可选；重试上限
	Backoff    []time.Duration // 可选；重试退避
}

// Adapter 是一个 GitHub 任务源适配器。
type Adapter struct {
	owner, repo string
	client      *Client
}

var _ tracker.Source = (*Adapter)(nil)

// NewAdapter 创建一个 GitHub 适配器。owner/repo 必填。
func NewAdapter(cfg Config) (*Adapter, error) {
	owner := strings.TrimSpace(cfg.Owner)
	repo := strings.TrimSpace(cfg.Repo)
	if owner == "" || repo == "" {
		return nil, fmt.Errorf("GitHub 适配器缺少仓库：owner=%q repo=%q", owner, repo)
	}
	return &Adapter{
		owner: owner,
		repo:  repo,
		client: &Client{
			BaseURL:    cfg.BaseURL,
			Token:      resolveToken(cfg.Token),
			UserAgent:  userAgent(cfg.UserAgent),
			HTTP:       cfg.HTTP,
			MaxPages:   cfg.MaxPages,
			MaxRetries: cfg.MaxRetries,
			Backoff:    cfg.Backoff,
		},
	}, nil
}

// Name 返回来源标识。
func (a *Adapter) Name() string { return "github" }

// Fetch 拉取仓库里的 issue（含已关闭，PR 除外）成统一工单。
// 只对有评论的 issue 才额外拉评论，避免无谓请求。
func (a *Adapter) Fetch(ctx context.Context) ([]model.Ticket, error) {
	raws, err := a.client.listIssues(ctx, a.owner, a.repo, "all")
	if err != nil {
		return nil, err
	}
	tickets := make([]model.Ticket, 0, len(raws))
	for _, raw := range raws {
		issueMap, issue, err := decodeIssue(raw)
		if err != nil {
			return nil, err
		}
		if issue.PullRequest != nil {
			continue // 列表接口把 PR 混进来了，跳过
		}
		var comments []rawComment
		if issue.Comments > 0 {
			comments, err = a.fetchComments(ctx, strconv.Itoa(issue.Number))
			if err != nil {
				return nil, err
			}
		}
		tickets = append(tickets, Normalize(a.owner, a.repo, issueMap, issue, comments))
	}
	return tickets, nil
}

// FetchOne 拉取单张 issue（带齐评论）成统一工单。id 可传 "80" 或 "owner/repo#80"。
func (a *Adapter) FetchOne(ctx context.Context, id string) (model.Ticket, error) {
	number := id
	if i := strings.LastIndex(number, "#"); i >= 0 {
		number = number[i+1:]
	}
	raw, err := a.client.getIssue(ctx, a.owner, a.repo, number)
	if err != nil {
		return model.Ticket{}, err
	}
	issueMap, issue, err := decodeIssue(raw)
	if err != nil {
		return model.Ticket{}, err
	}
	if issue.PullRequest != nil {
		return model.Ticket{}, &APIError{Kind: "not_found", Message: "编号 " + number + " 是 PR，不是 issue"}
	}
	comments, err := a.fetchComments(ctx, number)
	if err != nil {
		return model.Ticket{}, err
	}
	return Normalize(a.owner, a.repo, issueMap, issue, comments), nil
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
	ids := make([]string, 0, len(tickets))
	for _, tk := range tickets {
		id, err := sink.SyncIssue(ctx, store.IssueInput{
			Ticket:    tk,
			Source:    a.Name(),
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

func (a *Adapter) fetchComments(ctx context.Context, number string) ([]rawComment, error) {
	raws, err := a.client.listComments(ctx, a.owner, a.repo, number)
	if err != nil {
		return nil, err
	}
	comments := make([]rawComment, 0, len(raws))
	for _, raw := range raws {
		var c rawComment
		if err := json.Unmarshal(raw, &c); err != nil {
			return nil, &APIError{Kind: "payload", Message: "解析评论失败：" + err.Error()}
		}
		comments = append(comments, c)
	}
	return comments, nil
}

// decodeIssue 把原始 JSON 同时解成原始对象（进 extra）与结构化字段（进最小集）。
func decodeIssue(raw json.RawMessage) (map[string]any, rawIssue, error) {
	var issueMap map[string]any
	if err := json.Unmarshal(raw, &issueMap); err != nil {
		return nil, rawIssue{}, &APIError{Kind: "payload", Message: "解析 issue 原始 JSON 失败：" + err.Error()}
	}
	var issue rawIssue
	if err := json.Unmarshal(raw, &issue); err != nil {
		return nil, rawIssue{}, &APIError{Kind: "payload", Message: "解析 issue 字段失败：" + err.Error()}
	}
	return issueMap, issue, nil
}

// resolveToken 按「显式 → 环境变量 → gh auth token」取凭据。token 绝不写日志。
func resolveToken(explicit string) string {
	if s := strings.TrimSpace(explicit); s != "" {
		return s
	}
	for _, key := range []string{"CODEX_GITHUB_PERSONAL_ACCESS_TOKEN", "GITHUB_TOKEN", "GH_TOKEN"} {
		if v := strings.TrimSpace(os.Getenv(key)); v != "" {
			return v
		}
	}
	if out, err := exec.Command("gh", "auth", "token").Output(); err == nil {
		return strings.TrimSpace(string(out))
	}
	return ""
}

func userAgent(explicit string) string {
	if s := strings.TrimSpace(explicit); s != "" {
		return s
	}
	return "museloop-github-adapter"
}
