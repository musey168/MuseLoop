// 本文件落地 #84「主循环同步所有任务源」里的 GitHub 读源接线：主循环每跳除了同步文件型票，
// 还按配置同步已注册仓库的 GitHub issue，让看板上的新票不用人碰就进库并进入派工候选。
// 读适配器见 tracker/github（#80），这里只做编排侧的装配与错误隔离。
package scheduler

import (
	"context"
	"log"
	"net/http"
	"strings"
	"time"

	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/tracker/github"
)

// sinceOverlap 是增量同步游标的回退量：GitHub 的 since 按秒过滤，可能漏掉同一秒边界的更新，
// 回退 1 分钟把边界附近的 issue 一并拉回；重复 issue 由 store.SyncIssue 幂等去重。
const sinceOverlap = time.Minute

// incrementalSyncer 是任务源的可选增量能力：只拉 since 之后有更新的工单并落库。
// 未实现的适配器退回全量 Sync。
type incrementalSyncer interface {
	SyncSince(ctx context.Context, sink github.Sink, projectID, workType string, since time.Time) ([]string, error)
}

// GitHubRepo 是主循环要同步的一个 GitHub 仓库来源（#84）。
// owner/repo 由仓库远端或项目 default_repo 推导；ProjectID 用于把同步进来的票归到项目。
// BaseURL / HTTP / Token 仅供测试指向 httptest；生产留空即走默认 GitHub API 并从环境/gh 取 token。
type GitHubRepo struct {
	Owner     string
	Repo      string
	ProjectID string
	WorkType  string
	BaseURL   string
	HTTP      *http.Client
	Token     string
}

// syncGitHub 逐个把配置的 GitHub 仓库 issue 同步进 issues 表（三向合并不覆盖本地改动，见 store.SyncIssue）。
// 单个仓库出错只记日志、继续同步其它仓库，返回首个错误供调用方可见；不让一个仓库抖动挡住全量同步。
func syncGitHub(ctx context.Context, st *store.Store, repos []GitHubRepo) error {
	var firstErr error
	for _, r := range repos {
		a, err := github.NewAdapter(github.Config{
			Owner: r.Owner, Repo: r.Repo, BaseURL: r.BaseURL, HTTP: r.HTTP, Token: r.Token,
		})
		if err != nil {
			log.Printf("主循环建 GitHub 适配器失败（%s/%s）：%v", r.Owner, r.Repo, err)
			if firstErr == nil {
				firstErr = err
			}
			continue
		}

		// 游标每个仓库各自从库里算，重启后同样从 DB 重算，不依赖内存。
		since, incremental, cerr := githubCursor(ctx, st, r)
		if cerr != nil {
			log.Printf("主循环读取 GitHub %s/%s 同步游标失败，本次按全量同步：%v", r.Owner, r.Repo, cerr)
			incremental = false
		}

		var ids []string
		if incremental {
			if inc, ok := any(a).(incrementalSyncer); ok {
				ids, err = inc.SyncSince(ctx, st, r.ProjectID, r.WorkType, since)
			} else {
				ids, err = a.Sync(ctx, st, r.ProjectID, r.WorkType) // 未实现增量：退回全量
			}
		} else {
			ids, err = a.Sync(ctx, st, r.ProjectID, r.WorkType)
		}
		if err != nil {
			log.Printf("主循环同步 GitHub %s/%s 失败：%v", r.Owner, r.Repo, err)
			if firstErr == nil {
				firstErr = err
			}
			continue
		}
		mode := "全量"
		if incremental {
			mode = "增量 since=" + since.Format(time.RFC3339)
		}
		log.Printf("主循环同步 GitHub %s/%s（%s）：%d 张工单", r.Owner, r.Repo, mode, len(ids))
	}
	return firstErr
}

// githubCursor 从库里该 repo 已同步工单的远端 updated_at 算出增量起点。
// 返回 (since, true, nil) 走增量；(_, false, nil) 表示空、应全量；err 非空则调用方退回全量。
func githubCursor(ctx context.Context, st *store.Store, r GitHubRepo) (time.Time, bool, error) {
	raw, err := st.MaxIssueUpdatedAt(ctx, "github", githubRepoURL(r.Owner, r.Repo))
	if err != nil {
		return time.Time{}, false, err
	}
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return time.Time{}, false, nil
	}
	t, err := time.Parse(time.RFC3339, raw)
	if err != nil {
		return time.Time{}, false, nil // 游标解析不了就退回全量，别用坏游标漏拉
	}
	return t.Add(-sinceOverlap), true, nil
}

// githubRepoURL 与 github.Normalize 生成的工单仓库地址保持一致，用来按 repo 查游标。
func githubRepoURL(owner, repo string) string {
	return "https://github.com/" + owner + "/" + repo
}
