package store

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"strings"
	"time"

	"github.com/musey168/museloop/internal/model"
)

// syncBaseline 记录上次同步时「远端给的」字段值，用作三向合并的基线。
// 重复同步时，库里当前值若不等于基线，说明本地改过，保留本地值、不被远端覆盖。
type syncBaseline struct {
	Title     string         `json:"title"`
	Body      string         `json:"body"`
	Labels    []string       `json:"labels"`
	Priority  *int           `json:"priority"`
	Assignee  string         `json:"assignee"`
	URL       string         `json:"url"`
	CreatedAt string         `json:"created_at"`
	UpdatedAt string         `json:"updated_at"`
	Extra     map[string]any `json:"extra"`
}

func snapshotOf(tk model.Ticket) syncBaseline {
	labels := tk.Labels
	if labels == nil {
		labels = []string{}
	}
	extra := tk.Extra
	if extra == nil {
		extra = map[string]any{}
	}
	return syncBaseline{
		Title: tk.Title, Body: tk.Body, Labels: labels, Priority: tk.Priority,
		Assignee: tk.Assignee, URL: tk.URL, CreatedAt: tk.CreatedAt,
		UpdatedAt: tk.UpdatedAt, Extra: extra,
	}
}

// SyncIssue 把任务源拉到的工单落库，并保护「本地已经改过的字段」。
//
// 与 UpsertIssue 的区别在合并策略：对每个远端字段做三向合并——
//
//	库里当前值 == 上次同步基线（本地没动）时，取远端新值；
//	库里当前值 != 基线（本地改过）时，保留本地值，远端改动不覆盖。
//
// 状态（status）由本地状态机拥有，重复同步不覆盖；只有远端 open/closed 的
// 首末状态能让「待办→关闭」「已关闭→重开」跟着走，跑起来的票不会被远端重置。
// 项目/交付类型沿用 UpsertIssue 的「不丢已归项目、不回退类型」规则。
func (s *Store) SyncIssue(ctx context.Context, in IssueInput) (string, error) {
	source := strings.TrimSpace(in.Source)
	if source == "" {
		return "", fmt.Errorf("工单缺少来源（source）")
	}
	identifier := strings.TrimSpace(in.Ticket.ID)
	if identifier == "" {
		return "", fmt.Errorf("工单缺少编号（Ticket.ID）")
	}
	id := source + ":" + identifier
	remote := in.Ticket

	baselineJSON, err := json.Marshal(snapshotOf(remote))
	if err != nil {
		return "", fmt.Errorf("编码同步基线失败：%w", err)
	}
	now := time.Now().UTC().Format(time.RFC3339Nano)

	err = s.Write(ctx, func(tx *sql.Tx) error {
		projectID, err := resolveIncomingProject(ctx, tx, in.ProjectID, remote.RepoURL)
		if err != nil {
			return err
		}
		row := tx.QueryRowContext(ctx, "SELECT "+issueColumns+" FROM issues WHERE id = ?", id)
		cur, scanErr := scanIssue(row)
		if errors.Is(scanErr, sql.ErrNoRows) {
			return insertSynced(ctx, tx, id, source, in, remote, projectID, string(baselineJSON), now)
		}
		if scanErr != nil {
			return scanErr
		}

		var oldBaseline string
		if err := tx.QueryRowContext(ctx, "SELECT sync_baseline FROM issues WHERE id = ?", id).Scan(&oldBaseline); err != nil {
			return fmt.Errorf("读取同步基线失败：%w", err)
		}
		merged := mergeTicket(cur, oldBaseline, remote)

		if projectID == "" && cur.ProjectID != nil {
			projectID = *cur.ProjectID
		}
		status := mergeStatus(cur.Status, remote.State)
		// 交付类型：空传保留原值；已派工（状态离开 todo 或已有运行记录）锁定原类型不可改（ADR 0020）。
		hasRun, err := issueHasRun(ctx, tx, id)
		if err != nil {
			return err
		}
		workType, err := settleWorkType(in.WorkType, cur.WorkType, cur.Status, true, hasRun)
		if err != nil {
			return err
		}

		labels, err := json.Marshal(nonNilStrings(merged.Labels))
		if err != nil {
			return fmt.Errorf("编码标签失败：%w", err)
		}
		extraJSON, err := json.Marshal(merged.Extra)
		if err != nil {
			return fmt.Errorf("编码 extra 失败：%w", err)
		}
		if _, err := tx.ExecContext(ctx, `UPDATE issues SET
			project_id=?, work_type=?, repo_url=?, title=?, body=?, status=?,
			labels=?, priority=?, assignee=?, url=?, extra=?, created_at=?, updated_at=?,
			sync_baseline=?, last_seen_at=?
			WHERE id=?`,
			nullableString(projectID), workType, merged.RepoURL, merged.Title, merged.Body, status,
			string(labels), nullableInt(merged.Priority), merged.Assignee, merged.URL, string(extraJSON),
			merged.CreatedAt, merged.UpdatedAt, string(baselineJSON), now, id,
		); err != nil {
			return fmt.Errorf("更新工单失败：%w", err)
		}
		return refreshIssueFTS(ctx, tx, id, merged.Title, merged.Body)
	})
	if err != nil {
		return "", err
	}
	return id, nil
}

// insertSynced 首次落库：直接取远端全部字段。projectID 已在调用方按仓库地址归好。
func insertSynced(ctx context.Context, tx *sql.Tx, id, source string, in IssueInput, remote model.Ticket, projectID, baseline, now string) error {
	workType := strings.TrimSpace(in.WorkType)
	if workType == "" {
		workType = "code"
	}
	if !workTypes[workType] {
		return fmt.Errorf("未知交付类型 %q（可选 code / research / ops）", workType)
	}
	status := normalizeStatus(in.Status, remote.State)
	labels, err := json.Marshal(nonNilStrings(remote.Labels))
	if err != nil {
		return fmt.Errorf("编码标签失败：%w", err)
	}
	extra := remote.Extra
	if extra == nil {
		extra = map[string]any{}
	}
	extraJSON, err := json.Marshal(extra)
	if err != nil {
		return fmt.Errorf("编码 extra 失败：%w", err)
	}
	if _, err := tx.ExecContext(ctx, `INSERT INTO issues
		(id, source, project_id, work_type, repo_url, identifier, title, body, status,
		 labels, priority, assignee, url, extra, created_at, updated_at, first_seen_at, last_seen_at, sync_baseline)
		VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
		id, source, nullableString(projectID), workType, remote.RepoURL, remote.ID, remote.Title, remote.Body,
		status, string(labels), nullableInt(remote.Priority), remote.Assignee, remote.URL, string(extraJSON),
		remote.CreatedAt, remote.UpdatedAt, now, now, baseline,
	); err != nil {
		return fmt.Errorf("写入工单失败：%w", err)
	}
	return refreshIssueFTS(ctx, tx, id, remote.Title, remote.Body)
}

// mergeTicket 逐字段三向合并：本地值 != 基线即视为本地改过，保留本地。
// 旧行没有基线（"{}"）时按「无基线」处理，全部取远端，避免误判成本地改动。
func mergeTicket(cur Issue, oldBaselineRaw string, remote model.Ticket) model.Ticket {
	hasBase := hasBaseline(oldBaselineRaw)
	var base syncBaseline
	if hasBase {
		_ = json.Unmarshal([]byte(oldBaselineRaw), &base)
	}
	return model.Ticket{
		ID:        remote.ID,
		Title:     pickStr(cur.Title, base.Title, remote.Title, hasBase),
		Body:      pickStr(cur.Body, base.Body, remote.Body, hasBase),
		State:     remote.State,
		Labels:    pickLabels(cur.Labels, base.Labels, remote.Labels, hasBase),
		Priority:  pickInt(cur.Priority, base.Priority, remote.Priority, hasBase),
		Assignee:  pickStr(cur.Assignee, base.Assignee, remote.Assignee, hasBase),
		RepoURL:   remote.RepoURL,
		URL:       pickStr(cur.URL, base.URL, remote.URL, hasBase),
		CreatedAt: pickStr(cur.CreatedAt, base.CreatedAt, remote.CreatedAt, hasBase),
		UpdatedAt: pickStr(cur.UpdatedAt, base.UpdatedAt, remote.UpdatedAt, hasBase),
		Comments:  remote.Comments,
		Extra:     pickExtra(cur.Extra, base.Extra, remote.Extra, hasBase),
	}
}

// mergeStatus 让本地状态机拥有 status：本地跑起来/已完成的票不被远端重置；
// 只有待办遇远端关闭、或已关闭遇远端重开，才跟着远端走。
func mergeStatus(curStatus, remoteState string) string {
	switch {
	case remoteState == "closed" && curStatus == "todo":
		return "closed"
	case remoteState == "open" && curStatus == "closed":
		return "todo"
	default:
		return curStatus
	}
}

func hasBaseline(raw string) bool {
	s := strings.TrimSpace(raw)
	return s != "" && s != "{}"
}

func pickStr(cur, base, remote string, hasBase bool) string {
	if hasBase && cur != base {
		return cur
	}
	return remote
}

func pickInt(cur, base, remote *int, hasBase bool) *int {
	if hasBase && !equalIntPtr(cur, base) {
		return cur
	}
	return remote
}

func pickLabels(cur, base, remote []string, hasBase bool) []string {
	if hasBase && !reflect.DeepEqual(cur, base) {
		return cur
	}
	return remote
}

func pickExtra(cur, base, remote map[string]any, hasBase bool) map[string]any {
	if hasBase && !reflect.DeepEqual(cur, base) {
		return cur
	}
	if remote == nil {
		return map[string]any{}
	}
	return remote
}

func equalIntPtr(a, b *int) bool {
	if a == nil || b == nil {
		return a == nil && b == nil
	}
	return *a == *b
}

// refreshIssueFTS 先删后插，保持全文检索与工单一致。
func refreshIssueFTS(ctx context.Context, tx *sql.Tx, id, title, body string) error {
	if _, err := tx.ExecContext(ctx, "DELETE FROM issues_fts WHERE id = ?", id); err != nil {
		return fmt.Errorf("清理检索索引失败：%w", err)
	}
	if _, err := tx.ExecContext(ctx,
		"INSERT INTO issues_fts (id, title, body) VALUES (?, ?, ?)", id, title, body,
	); err != nil {
		return fmt.Errorf("写入检索索引失败：%w", err)
	}
	return nil
}

// MaxIssueUpdatedAt 返回某来源、某仓库已同步工单里「远端 updated_at」的最大值，供增量同步取游标。
//
// 读的是 sync_baseline 里记下的远端 updated_at，而不是 issues.updated_at：后者在本地状态流转
// （MarkWaitingHuman / MarkFailed 等）时会被改成本地时间，直接拿它当游标会跳到未来、漏掉其间变更。
// 没有记录或都为空时返回 ""，调用方据此退回全量同步。
func (s *Store) MaxIssueUpdatedAt(ctx context.Context, source, repoURL string) (string, error) {
	var max string
	if err := s.db.QueryRowContext(ctx,
		`SELECT COALESCE(MAX(json_extract(sync_baseline, '$.updated_at')), '') FROM issues
		 WHERE source = ? AND repo_url = ?`,
		source, repoURL,
	).Scan(&max); err != nil {
		return "", fmt.Errorf("查询同步游标失败：%w", err)
	}
	return max, nil
}
