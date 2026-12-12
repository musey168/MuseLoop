// 本文件落地 #84「主循环同步所有任务源」里的 GitHub 读源接线：主循环每跳除了同步文件型票，
// 还按配置同步已注册仓库的 GitHub issue，让看板上的新票不用人碰就进库并进入派工候选。
// 读适配器见 tracker/github（#80），这里只做编排侧的装配与错误隔离。
package scheduler

import (
	"context"
	"log"
	"net/http"

	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/tracker/github"
)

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
		ids, err := a.Sync(ctx, st, r.ProjectID, r.WorkType)
		if err != nil {
			log.Printf("主循环同步 GitHub %s/%s 失败：%v", r.Owner, r.Repo, err)
			if firstErr == nil {
				firstErr = err
			}
			continue
		}
		log.Printf("主循环同步 GitHub %s/%s：%d 张工单", r.Owner, r.Repo, len(ids))
	}
	return firstErr
}
