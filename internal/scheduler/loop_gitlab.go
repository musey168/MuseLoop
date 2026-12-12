// 本文件把 GitLab 接进 #84「主循环同步所有任务源」：与 GitHub 对称，
// 每跳按仓库来源同步 GitLab issue，读适配器见 tracker/gitlab。
package scheduler

import (
	"context"
	"log"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/tracker/gitlab"
)

// gitlabSource 是 GitLab 票在 issues 表里的来源标识（gitlab.Adapter.Name()）。
const gitlabSource = "gitlab"

// gitlabIncrementalSyncer 是 GitLab 适配器的可选增量能力。
// 与 GitHub 的同名接口分开定义：SyncSince 的 sink 参数类型不同，不能共用同一个接口。
type gitlabIncrementalSyncer interface {
	SyncSince(ctx context.Context, sink gitlab.Sink, projectID, workType string, since time.Time) ([]string, error)
}

// GitLabRepo 是主循环要同步的一个 GitLab 项目来源。
// Project 是完整项目路径（可含子组），BaseURL 是站点根地址（默认 https://gitlab.com）。
// ProjectID 用于把同步进来的票归到项目；HTTP 与 Token 仅供测试或自定义凭据来源。
type GitLabRepo struct {
	Project   string
	ProjectID string
	WorkType  string
	BaseURL   string
	HTTP      *http.Client
	Token     string
}

// syncGitLab 逐个同步 GitLab 项目 issue（三向合并不覆盖本地改动，见 store.SyncIssue）。
// 单个项目出错只记日志、继续同步其它项目；不让一个项目抖动挡住全量同步。
func syncGitLab(ctx context.Context, st *store.Store, repos []GitLabRepo) error {
	var firstErr error
	for _, r := range repos {
		a, err := gitlab.NewAdapter(gitlab.Config{
			Project: r.Project, BaseURL: r.BaseURL, HTTP: r.HTTP, Token: r.Token,
		})
		if err != nil {
			log.Printf("主循环建 GitLab 适配器失败（%s）：%v", gitlabRepoLabel(r), err)
			if firstErr == nil {
				firstErr = err
			}
			continue
		}

		since, incremental, cerr := gitlabCursor(ctx, st, r)
		if cerr != nil {
			log.Printf("主循环读取 GitLab %s 同步游标失败，本次按全量同步：%v", gitlabRepoLabel(r), cerr)
			incremental = false
		}

		var ids []string
		if incremental {
			if inc, ok := any(a).(gitlabIncrementalSyncer); ok {
				ids, err = inc.SyncSince(ctx, st, r.ProjectID, r.WorkType, since)
			} else {
				ids, err = a.Sync(ctx, st, r.ProjectID, r.WorkType)
			}
		} else {
			ids, err = a.Sync(ctx, st, r.ProjectID, r.WorkType)
		}
		if err != nil {
			log.Printf("主循环同步 GitLab %s 失败：%v", gitlabRepoLabel(r), err)
			if firstErr == nil {
				firstErr = err
			}
			continue
		}
		mode := "全量"
		if incremental {
			mode = "增量 since=" + since.Format(time.RFC3339)
		}
		log.Printf("主循环同步 GitLab %s（%s）：%d 张工单", gitlabRepoLabel(r), mode, len(ids))
	}
	return firstErr
}

// gitlabCursor 从库里该项目已同步工单的远端 updated_at 算出增量起点。
// 返回 (since, true, nil) 走增量；(_, false, nil) 表示空、应全量；err 非空则调用方退回全量。
func gitlabCursor(ctx context.Context, st *store.Store, r GitLabRepo) (time.Time, bool, error) {
	raw, err := st.MaxIssueUpdatedAt(ctx, gitlabSource, GitLabRepoURL(r))
	if err != nil {
		return time.Time{}, false, err
	}
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return time.Time{}, false, nil
	}
	t, err := time.Parse(time.RFC3339, raw)
	if err != nil {
		return time.Time{}, false, nil
	}
	return t.Add(-sinceOverlap), true, nil
}

// GitLabRepoURL 与 gitlab.Normalize 生成的工单仓库地址保持一致（https://<host>/<project>），
// 用来按 repo 查增量游标与建写回器的仓库键。
func GitLabRepoURL(r GitLabRepo) string {
	base := strings.TrimSpace(r.BaseURL)
	if base == "" {
		base = "https://gitlab.com"
	}
	if !strings.Contains(base, "://") {
		base = "https://" + base
	}
	u, err := url.Parse(base)
	host := "gitlab.com"
	if err == nil && u.Host != "" {
		host = u.Host
	}
	return "https://" + host + "/" + strings.Trim(strings.TrimSpace(r.Project), "/")
}

// gitlabRepoLabel 返回日志用的 host/project，自建多实例时也能区分。
func gitlabRepoLabel(r GitLabRepo) string {
	return strings.TrimPrefix(GitLabRepoURL(r), "https://")
}
