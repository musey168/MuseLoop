// 本文件把 GitLab 接进 #84「主循环同步所有任务源」：与 GitHub 对称，
// 每跳按仓库来源同步 GitLab issue，读适配器见 tracker/gitlab。
package scheduler

import (
	"context"
	"log"
	"net/http"
	"strings"
	"time"

	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/tracker/gitlab"
)

// gitlabSource 是 GitLab 票在 issues 表里的来源标识（gitlab.Adapter.Name()）。
const gitlabSource = "gitlab"

// GitLabRepo 是主循环要同步的一个 GitLab 项目来源。
// Project 是完整项目路径（可含子组），BaseURL 是站点根地址（默认 https://gitlab.com）。
// ProjectID 用于把同步进来的票归到项目；HTTP / Token / TokenHost / MaxPages 供接线与测试透传。
type GitLabRepo struct {
	Project   string
	ProjectID string
	WorkType  string
	BaseURL   string
	HTTP      *http.Client
	Token     string
	TokenHost string // 隐式令牌只允许发给该 host（含端口），空表示不限制
	MaxPages  int    // 分页上限，0 用默认
}

// syncGitLab 逐个同步 GitLab 项目 issue（三向合并不覆盖本地改动，见 store.SyncIssue）。
// 单个项目出错只记日志、继续同步其它项目；不让一个项目抖动挡住全量同步。
func syncGitLab(ctx context.Context, st *store.Store, repos []GitLabRepo) error {
	var firstErr error
	for _, r := range repos {
		a, err := gitlab.NewAdapter(gitlab.Config{
			Project: r.Project, BaseURL: r.BaseURL, HTTP: r.HTTP, Token: r.Token,
			TokenHost: r.TokenHost, MaxPages: r.MaxPages,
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
			ids, err = a.SyncSince(ctx, st, r.ProjectID, r.WorkType, since)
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
		// 分页截断：本轮数据可能不全，登记「未完成」标记，下一跳强制全量补齐，避免切增量后
		// 尾部更旧的 issue 永远无法被 updated_after 命中而长期漏票（#82 分页截断）。
		if a.IssueListTruncated() {
			if serr := st.SetSetting(ctx, gitlabIncompleteKey(r), "1"); serr != nil {
				log.Printf("主循环记录 GitLab %s 分页未完成标记失败：%v", gitlabRepoLabel(r), serr)
			}
			log.Printf("主循环同步 GitLab %s：分页截断、数据可能不全，下次强制全量补齐", gitlabRepoLabel(r))
		} else if serr := st.SetSetting(ctx, gitlabIncompleteKey(r), ""); serr != nil {
			log.Printf("主循环清除 GitLab %s 分页未完成标记失败：%v", gitlabRepoLabel(r), serr)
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
//
// 已知限制（#82，见 Sortie docs/gitlab-adapter-notes.md:129）：GitLab 对「在上次更新一分钟内
// 新增的评论」可能不 bump issue.updated_at，此时该票不会出现在 updated_after 增量列表里，新评论要等到
// 该票因别的原因再更新、或下一轮全量才能拉到。缓解靠上一轮分页截断时登记的「未完成」标记强制全量；
// 更彻底的做法是按 user_notes_count 变化或 Sortie 那样单读 notes 变更，暂未接线。
func gitlabCursor(ctx context.Context, st *store.Store, r GitLabRepo) (time.Time, bool, error) {
	if v, ok, err := st.GetSetting(ctx, gitlabIncompleteKey(r)); err != nil {
		return time.Time{}, false, err
	} else if ok && v == "1" {
		return time.Time{}, false, nil // 上次全量被分页截断，本次强制全量续补
	}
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

// gitlabIncompleteKey 是「该项目上次全量同步因分页截断未完成」的持久化标记键。
func gitlabIncompleteKey(r GitLabRepo) string {
	return "gitlab.sync_incomplete:" + GitLabRepoURL(r)
}

// GitLabRepoURL 直接复用 core 的 RepoURL 口径（scheme + host[:port] + 子路径 + project），
// 用来按 repo 查增量游标与建写回器的仓库键，避免接线层与适配器各拼一套。
func GitLabRepoURL(r GitLabRepo) string {
	return gitlab.RepoURL(r.BaseURL, r.Project)
}

// gitlabRepoLabel 返回日志用的完整仓库地址，自建多实例/子路径时也能区分。
func gitlabRepoLabel(r GitLabRepo) string {
	return GitLabRepoURL(r)
}
