package scheduler

import (
	"context"
	"fmt"
	"log"
	"time"

	"github.com/musey168/museloop/internal/repo"
	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/tracker"
)

// 写回 outbox 的退避与上限（#81 P2）：失败按 2 倍指数退避、封顶 30 分钟，达到上限即停止重试。
const (
	defaultWritebackMaxAttempts = 5
	defaultWritebackBaseBackoff = time.Minute
	maxWritebackBackoff         = 30 * time.Minute
)

// outboxConfig 是写回重试策略；零值走默认，测试可注入短退避与低上限来快速验证退避与停止。
type outboxConfig struct {
	MaxAttempts int
	BaseBackoff time.Duration
	MaxBackoff  time.Duration
}

func defaultOutboxConfig() outboxConfig {
	return outboxConfig{
		MaxAttempts: defaultWritebackMaxAttempts,
		BaseBackoff: defaultWritebackBaseBackoff,
		MaxBackoff:  maxWritebackBackoff,
	}
}

// normalized 用默认值补齐零值，保证调用方只关心要覆盖的字段。
func (c outboxConfig) normalized() outboxConfig {
	if c.MaxAttempts <= 0 {
		c.MaxAttempts = defaultWritebackMaxAttempts
	}
	if c.BaseBackoff <= 0 {
		c.BaseBackoff = defaultWritebackBaseBackoff
	}
	if c.MaxBackoff <= 0 {
		c.MaxBackoff = maxWritebackBackoff
	}
	return c
}

// writebackBackoff 计算第 attempt 次失败后的退避：首次取 base，之后 2 倍增长并封顶 max。
func writebackBackoff(attempt int, base, max time.Duration) time.Duration {
	if attempt < 1 {
		attempt = 1
	}
	shift := attempt - 1
	if shift > 6 {
		shift = 6
	}
	d := base * time.Duration(1<<shift)
	if d > max {
		return max
	}
	return d
}

// resolveWriter 选写回器：GitHub / GitLab 来源先按仓库地址命中 RepoWriters，未命中再按来源退回 Writers。
// 文件型等来源即便仓库地址碰巧命中，也绝不写回远端平台（否则会拿本地票号误改远端 issue）。
func resolveWriter(source, repoURL string, writers, repoWriters map[string]tracker.Writer) (tracker.Writer, string, bool) {
	if source == githubSource || source == gitlabSource {
		key := repo.NormalizeRemote(repoURL)
		if source == gitlabSource {
			// GitLab 源键保留 host:port，与 buildGitLabWritebackTargets 的注册口径一致，
			// 避免同 host 不同端口的自建实例撞键、写回到错实例。
			key = repo.NormalizeRemoteKeepPort(repoURL)
		}
		if key != "" {
			if w, ok := repoWriters[key]; ok {
				return w, "仓库 " + key, true
			}
		}
	}
	if w, ok := writers[source]; ok {
		return w, source, true
	}
	return nil, "", false
}

// attemptWritebackNow 对一张票的 pending 写回条目立即尝试一次（状态推进后的同步尝试，保留原有即时写回语义）。
func attemptWritebackNow(ctx context.Context, st *store.Store, writers, repoWriters map[string]tracker.Writer, issueID string, now time.Time, cfg outboxConfig) {
	item, ok, err := st.GetWriteback(ctx, issueID)
	if err != nil || !ok || item.Status != store.WritebackPending {
		return
	}
	_ = performWriteback(ctx, st, writers, repoWriters, item, now, cfg)
}

// processDueWritebacks 处理到期的写回条目（主循环每跳调用）：逐条调用写回器，成功标 done、
// 失败按退避重试或达上限停止。返回本跳成功/失败计数。
func processDueWritebacks(ctx context.Context, st *store.Store, writers, repoWriters map[string]tracker.Writer, now time.Time, cfg outboxConfig) (done, failed int, err error) {
	if len(writers) == 0 && len(repoWriters) == 0 {
		return 0, 0, nil
	}
	items, err := st.ListDueWritebacks(ctx, now, 100)
	if err != nil {
		return 0, 0, err
	}
	for _, item := range items {
		if err := performWriteback(ctx, st, writers, repoWriters, item, now, cfg); err != nil {
			failed++
		} else {
			done++
		}
	}
	return done, failed, nil
}

// reconcileWritebackOutbox 是补偿扫描（启动与每跳）：对「状态已推进到 waiting_human/failed
// 但没有写回记录」的 GitHub / GitLab 票补入队，覆盖「改状态」与「入队」之间崩溃的窗口。
// 只对有可用写回器的票入队；已有任意 outbox 行（pending/done/dead）的票跳过，避免重复与死循环。
func reconcileWritebackOutbox(ctx context.Context, st *store.Store, writers, repoWriters map[string]tracker.Writer, now time.Time) (int, error) {
	if len(writers) == 0 && len(repoWriters) == 0 {
		return 0, nil
	}
	n := 0
	for _, source := range []string{githubSource, gitlabSource} {
		for _, status := range []string{"waiting_human", "failed"} {
			issues, err := st.ListIssues(ctx, store.IssueFilter{Status: status, Source: source})
			if err != nil {
				return n, err
			}
			for _, iss := range issues {
				if _, _, ok := resolveWriter(iss.Source, iss.RepoURL, writers, repoWriters); !ok {
					continue
				}
				detail := ""
				if status == "failed" {
					detail = lastFailedReason(ctx, st, iss.ID)
				}
				inserted, err := st.EnsureWriteback(ctx, store.WritebackOutbox{
					IssueID:         iss.ID,
					Source:          iss.Source,
					Repo:            iss.RepoURL,
					IssueIdentifier: iss.Identifier,
					State:           status,
					Detail:          detail,
					NextAttemptAt:   now,
				})
				if err != nil {
					log.Printf("写回补偿入队失败（工单 %s）：%v", iss.ID, err)
					continue
				}
				if inserted {
					n++
				}
			}
		}
	}
	return n, nil
}

// performWriteback 对一条 pending 写回条目做一次真实写回：先状态、后评论；二者都成功才标 done。
// 任一步失败都按退避重试或达上限停止，且绝不改动本地工单状态。
func performWriteback(ctx context.Context, st *store.Store, writers, repoWriters map[string]tracker.Writer, item store.WritebackOutbox, now time.Time, cfg outboxConfig) error {
	cfg = cfg.normalized()
	d, err := st.GetIssue(ctx, item.IssueID)
	if err != nil {
		// 本地工单都不见了，重试没有意义：停止并留可见事件。
		if uerr := st.UpdateWritebackRetry(ctx, item.IssueID, item.Attempts, now, store.WritebackDead, item.Detail); uerr != nil {
			log.Printf("标记写回 dead 失败（工单 %s）：%v", item.IssueID, uerr)
		}
		recordWritebackEvent(ctx, st, item.IssueID, "写回补偿：读不到本地工单（"+err.Error()+"），停止重试")
		return err
	}
	w, target, ok := resolveWriter(item.Source, item.Repo, writers, repoWriters)
	if !ok {
		if uerr := st.UpdateWritebackRetry(ctx, item.IssueID, item.Attempts, now, store.WritebackDead, item.Detail); uerr != nil {
			log.Printf("标记写回 dead 失败（工单 %s）：%v", item.IssueID, uerr)
		}
		recordWritebackEvent(ctx, st, item.IssueID, fmt.Sprintf(
			"写回补偿：当前无可用写回器（来源 %q、仓库 %q），停止重试", item.Source, item.Repo))
		return fmt.Errorf("工单 %s：无匹配写回器", item.IssueID)
	}
	if err := w.WriteState(ctx, item.IssueIdentifier, item.State); err != nil {
		return failWriteback(ctx, st, item, target, "写回状态", err, now, cfg)
	}
	if _, err := w.WriteComment(ctx, item.IssueIdentifier, writebackComment(d, item.State, item.Detail)); err != nil {
		return failWriteback(ctx, st, item, target, "写回评论", err, now, cfg)
	}
	if err := st.MarkWritebackDone(ctx, item.IssueID); err != nil {
		log.Printf("写回成功但标记 done 失败（工单 %s）：%v", item.IssueID, err)
	}
	recordWritebackEvent(ctx, st, item.IssueID, "已把状态 "+item.State+" 写回 "+target)
	return nil
}

// failWriteback 记录一次写回失败：attempts++ 并按退避安排下次；达上限则标 dead 并留「停止重试」事件。
func failWriteback(ctx context.Context, st *store.Store, item store.WritebackOutbox, target, action string, cause error, now time.Time, cfg outboxConfig) error {
	cfg = cfg.normalized()
	attempts := item.Attempts + 1
	msg := action + "到 " + target + " 失败（本地状态不变）：" + cause.Error()
	if attempts >= cfg.MaxAttempts {
		if err := st.UpdateWritebackRetry(ctx, item.IssueID, attempts, now, store.WritebackDead, item.Detail); err != nil {
			log.Printf("标记写回 dead 失败（工单 %s）：%v", item.IssueID, err)
		}
		recordWritebackEvent(ctx, st, item.IssueID, fmt.Sprintf("%s；写回重试已达上限 %d 次，停止重试", msg, cfg.MaxAttempts))
		return fmt.Errorf("%s", msg)
	}
	delay := writebackBackoff(attempts, cfg.BaseBackoff, cfg.MaxBackoff)
	if err := st.UpdateWritebackRetry(ctx, item.IssueID, attempts, now.Add(delay), store.WritebackPending, item.Detail); err != nil {
		log.Printf("记录写回重试失败（工单 %s）：%v", item.IssueID, err)
	}
	recordWritebackEvent(ctx, st, item.IssueID, fmt.Sprintf("%s（第 %d/%d 次，%s 后重试）", msg, attempts, cfg.MaxAttempts, delay))
	return fmt.Errorf("%s", msg)
}

// lastFailedReason 取一张票最后一条失败事件的原因文本（补偿入队时带进写回评论）。
func lastFailedReason(ctx context.Context, st *store.Store, issueID string) string {
	events, err := st.ListRunEvents(ctx, issueID)
	if err != nil {
		return ""
	}
	reason := ""
	for _, e := range events {
		if e.Kind == store.RunEventFailed {
			reason = e.Message
		}
	}
	return reason
}
