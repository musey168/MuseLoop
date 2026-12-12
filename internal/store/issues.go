package store

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/musey168/museloop/internal/model"
)

// ErrIssueNotFound 表示按主键查不到工单。
var ErrIssueNotFound = errors.New("工单不存在")

// BoardSource 是内建需求板的来源标识；board 票与平台票同表存放，仅来源字段区分（ADR 0013）。
const BoardSource = "board"

// issueStatuses 是内部状态白名单（docs/规格-数据表.md · issues.status）。
var issueStatuses = map[string]bool{
	"todo": true, "claimed": true, "running": true, "waiting_human": true,
	"done": true, "failed": true, "closed": true,
}

// workTypes 是合法交付类型（ADR 0020）。
var workTypes = map[string]bool{"code": true, "research": true, "ops": true}

// workTypeFrozen 判定交付类型是否已锁定：状态离开 todo 即视为派工已开始，不可再改（ADR 0020）。
func workTypeFrozen(status string) bool {
	switch status {
	case "todo", "":
		return false
	default:
		return true
	}
}

// issueHasRun 判定工单是否已被派工：runs 表有记录即派工已开始（比单项状态更可靠，租约回收后仍为真）。
func issueHasRun(ctx context.Context, tx *sql.Tx, id string) (bool, error) {
	var n int
	if err := tx.QueryRowContext(ctx, "SELECT COUNT(*) FROM runs WHERE issue_id = ?", id).Scan(&n); err != nil {
		return false, err
	}
	return n > 0, nil
}

// settleWorkType 算出一次落库后的交付类型：空传保留原值、新建落 code、未知拒绝；
// 已派工（库里状态离开 todo 或已有运行记录）的票锁定库里原类型，保证「派工后不可改」（ADR 0020）。
func settleWorkType(incoming, current, status string, existing, dispatched bool) (string, error) {
	cur := strings.TrimSpace(current)
	if existing && (dispatched || workTypeFrozen(status)) {
		if cur == "" {
			cur = "code"
		}
		return cur, nil
	}
	wt := strings.TrimSpace(incoming)
	if wt == "" {
		wt = cur
	}
	if wt == "" {
		wt = "code"
	}
	if !workTypes[wt] {
		return "", fmt.Errorf("未知交付类型 %q（可选 code / research / ops）", wt)
	}
	return wt, nil
}

// Issue 是 issues 表的一行（不含认领/运行/成本聚合，详情见 IssueDetail）。
type Issue struct {
	ID          string         `json:"id"`
	Source      string         `json:"source"`
	ProjectID   *string        `json:"project_id"` // 待分配时为 null
	WorkType    string         `json:"work_type"`
	RepoURL     string         `json:"repo_url"`
	Identifier  string         `json:"identifier"`
	Title       string         `json:"title"`
	Body        string         `json:"body"`
	Status      string         `json:"status"`
	Labels      []string       `json:"labels"`
	Priority    *int           `json:"priority"`
	Assignee    string         `json:"assignee"`
	URL         string         `json:"url"`
	Extra       map[string]any `json:"extra"`
	CreatedAt   string         `json:"created_at"`
	UpdatedAt   string         `json:"updated_at"`
	FirstSeenAt string         `json:"first_seen_at"`
	LastSeenAt  string         `json:"last_seen_at"`
}

// IssueDetail 是工单详情：工单本身 + 认领人 / 尝试次数 / 运行次数 / 成本聚合。
type IssueDetail struct {
	Issue
	ClaimedBy       string  `json:"claimed_by"`
	Attempt         int     `json:"attempt"`
	LeaseAcquiredAt string  `json:"lease_acquired_at"`
	LeaseExpiresAt  string  `json:"lease_expires_at"`
	Runs            int     `json:"runs"`
	CostUSD         float64 `json:"cost_usd"`
	CostCNY         float64 `json:"cost_cny"`
}

// IssueInput 是落库一张工单的输入：统一模型 + 同步元数据。
type IssueInput struct {
	Ticket    model.Ticket // 统一工单模型（#65）
	Source    string       // github / gitlab / gitea / linear / jira / file / board
	Status    string       // 内部状态；空则取 Ticket.State（合法时）或 todo
	ProjectID string       // 空=待分配
	WorkType  string       // 空=新建时落 code，重复同步保留原类型
}

// IssueFilter 是列表过滤条件，空字段表示不过滤。
type IssueFilter struct {
	Status   string
	Statuses []string // 多状态（IN）；与 Status 同时给出时为 AND 收窄
	Source   string
	Repo     string
	Label    string
	Labels   []string // 多标签（全部命中，AND）
	Query    string   // 关键词，走 trigram 全文检索
	Project  string
}

// UpsertIssue 按「来源+编号」生成主键并落库，重复同步只更新不新增。返回主键 id。
//
// 重复同步的合并规则（backfill:project-entity 的干净接缝）：
//   - 传入 project_id 为空时保留库里已有的非空值，不把已归项目的工单打回待分配；
//   - 传入 work_type 为空时保留库里已有的非空值，新建时落 code，绝不出现空类型。
func (s *Store) UpsertIssue(ctx context.Context, in IssueInput) (string, error) {
	source := strings.TrimSpace(in.Source)
	if source == "" {
		return "", fmt.Errorf("工单缺少来源（source）")
	}
	identifier := strings.TrimSpace(in.Ticket.ID)
	if identifier == "" {
		return "", fmt.Errorf("工单缺少编号（Ticket.ID）")
	}
	id := source + ":" + identifier

	labels, err := json.Marshal(nonNilStrings(in.Ticket.Labels))
	if err != nil {
		return "", fmt.Errorf("编码标签失败：%w", err)
	}
	extra := in.Ticket.Extra
	if extra == nil {
		extra = map[string]any{}
	}
	extraJSON, err := json.Marshal(extra)
	if err != nil {
		return "", fmt.Errorf("编码 extra 失败：%w", err)
	}
	status := normalizeStatus(in.Status, in.Ticket.State)
	now := time.Now().UTC().Format(time.RFC3339Nano)

	err = s.Write(ctx, func(tx *sql.Tx) error {
		var curProject sql.NullString
		var curWorkType, curStatus string
		row := tx.QueryRowContext(ctx, "SELECT project_id, work_type, status FROM issues WHERE id = ?", id)
		scanErr := row.Scan(&curProject, &curWorkType, &curStatus)

		projectID := strings.TrimSpace(in.ProjectID)
		if projectID == "" {
			resolved, err := projectByRepoQuery(ctx, tx, in.Ticket.RepoURL)
			if err != nil {
				return err
			}
			projectID = resolved
		}
		existing := !errors.Is(scanErr, sql.ErrNoRows)
		if scanErr != nil && existing {
			return scanErr
		}
		// 已存在：缺失的项目不覆盖库里的值（不回退待分配）。
		if existing && projectID == "" {
			projectID = curProject.String
		}
		// 交付类型：空传保留原值、新建落 code；已派工的票锁定原类型不可改。
		dispatched := false
		if existing {
			hasRun, err := issueHasRun(ctx, tx, id)
			if err != nil {
				return err
			}
			dispatched = hasRun
		}
		workType, err := settleWorkType(in.WorkType, curWorkType, curStatus, existing, dispatched)
		if err != nil {
			return err
		}

		project := nullableString(projectID)
		priority := nullableInt(in.Ticket.Priority)
		if errors.Is(scanErr, sql.ErrNoRows) {
			if _, err := tx.ExecContext(ctx, `INSERT INTO issues
				(id, source, project_id, work_type, repo_url, identifier, title, body, status,
				 labels, priority, assignee, url, extra, created_at, updated_at, first_seen_at, last_seen_at)
				VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
				id, source, project, workType, in.Ticket.RepoURL, identifier, in.Ticket.Title, in.Ticket.Body,
				status, string(labels), priority, in.Ticket.Assignee, in.Ticket.URL, string(extraJSON),
				in.Ticket.CreatedAt, in.Ticket.UpdatedAt, now, now,
			); err != nil {
				return fmt.Errorf("写入工单失败：%w", err)
			}
		} else {
			if _, err := tx.ExecContext(ctx, `UPDATE issues SET
				source=?, project_id=?, work_type=?, repo_url=?, identifier=?, title=?, body=?, status=?,
				labels=?, priority=?, assignee=?, url=?, extra=?, created_at=?, updated_at=?, last_seen_at=?
				WHERE id=?`,
				source, project, workType, in.Ticket.RepoURL, identifier, in.Ticket.Title, in.Ticket.Body,
				status, string(labels), priority, in.Ticket.Assignee, in.Ticket.URL, string(extraJSON),
				in.Ticket.CreatedAt, in.Ticket.UpdatedAt, now, id,
			); err != nil {
				return fmt.Errorf("更新工单失败：%w", err)
			}
		}

		// 同一事务内同步全文检索：先删后插，只经唯一写入口。
		if _, err := tx.ExecContext(ctx, "DELETE FROM issues_fts WHERE id = ?", id); err != nil {
			return fmt.Errorf("清理检索索引失败：%w", err)
		}
		if _, err := tx.ExecContext(ctx,
			"INSERT INTO issues_fts (id, title, body) VALUES (?, ?, ?)",
			id, in.Ticket.Title, in.Ticket.Body,
		); err != nil {
			return fmt.Errorf("写入检索索引失败：%w", err)
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	return id, nil
}

// ListIssues 按过滤条件列出工单，按 id 稳定排序。
func (s *Store) ListIssues(ctx context.Context, f IssueFilter) ([]Issue, error) {
	var where []string
	var args []any
	if f.Status != "" {
		where = append(where, "status = ?")
		args = append(args, f.Status)
	}
	if len(f.Statuses) > 0 {
		placeholders := make([]string, len(f.Statuses))
		for i, s := range f.Statuses {
			placeholders[i] = "?"
			args = append(args, s)
		}
		where = append(where, "status IN ("+strings.Join(placeholders, ",")+")")
	}
	if f.Source != "" {
		where = append(where, "source = ?")
		args = append(args, f.Source)
	}
	if f.Project != "" {
		where = append(where, "project_id = ?")
		args = append(args, f.Project)
	}
	if f.Repo != "" {
		where = append(where, "repo_url = ?")
		args = append(args, f.Repo)
	}
	if f.Label != "" {
		where = append(where, "EXISTS (SELECT 1 FROM json_each(issues.labels) j WHERE j.value = ?)")
		args = append(args, f.Label)
	}
	for _, lb := range f.Labels {
		where = append(where, "EXISTS (SELECT 1 FROM json_each(issues.labels) j WHERE j.value = ?)")
		args = append(args, lb)
	}
	if q := strings.TrimSpace(f.Query); q != "" {
		frag, qargs := ftsCondition(q)
		where = append(where, "id IN (SELECT id FROM issues_fts WHERE "+frag+")")
		args = append(args, qargs...)
	}

	query := "SELECT " + issueColumns + " FROM issues"
	if len(where) > 0 {
		query += " WHERE " + strings.Join(where, " AND ")
	}
	query += " ORDER BY id"

	rows, err := s.db.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, fmt.Errorf("查询工单列表失败：%w", err)
	}
	defer rows.Close() //nolint:errcheck // 只读查询，关闭错误无关紧要

	issues := []Issue{}
	for rows.Next() {
		iss, err := scanIssue(rows)
		if err != nil {
			return nil, fmt.Errorf("读取工单失败：%w", err)
		}
		issues = append(issues, iss)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("遍历工单失败：%w", err)
	}
	return issues, nil
}

// GetIssue 取工单详情；认领人 / 尝试次数 / 运行次数 / 成本从 leases / runs / costs 聚合。
// leases 由 #68 建；runs / costs 由后续票 #91 / #89 建。缺失则相应字段留空/计 0，建表后自动生效。
func (s *Store) GetIssue(ctx context.Context, id string) (IssueDetail, error) {
	row := s.db.QueryRowContext(ctx, "SELECT "+issueColumns+" FROM issues WHERE id = ?", id)
	iss, err := scanIssue(row)
	if errors.Is(err, sql.ErrNoRows) {
		return IssueDetail{}, ErrIssueNotFound
	}
	if err != nil {
		return IssueDetail{}, fmt.Errorf("查询工单失败：%w", err)
	}
	d := IssueDetail{Issue: iss}

	if s.tableExists(ctx, "leases") {
		var holder, acquiredAt, expiresAt string
		var attempt int
		switch err := s.db.QueryRowContext(ctx,
			"SELECT holder, attempt, acquired_at, expires_at FROM leases WHERE issue_id = ?", id,
		).Scan(&holder, &attempt, &acquiredAt, &expiresAt); {
		case errors.Is(err, sql.ErrNoRows):
		case err != nil:
			return IssueDetail{}, fmt.Errorf("查询租约失败：%w", err)
		default:
			d.Attempt = attempt
			if holder != "" {
				d.ClaimedBy = holder
				d.LeaseAcquiredAt = acquiredAt
				d.LeaseExpiresAt = expiresAt
			}
		}
	}
	if s.tableExists(ctx, "runs") {
		if err := s.db.QueryRowContext(ctx,
			"SELECT COUNT(*) FROM runs WHERE issue_id = ?", id,
		).Scan(&d.Runs); err != nil {
			return IssueDetail{}, fmt.Errorf("统计运行次数失败：%w", err)
		}
	}
	if s.tableExists(ctx, "costs") {
		if err := s.db.QueryRowContext(ctx,
			"SELECT COALESCE(SUM(cost_usd), 0), COALESCE(SUM(cost_cny), 0) FROM costs WHERE issue_id = ?", id,
		).Scan(&d.CostUSD, &d.CostCNY); err != nil {
			return IssueDetail{}, fmt.Errorf("汇总成本失败：%w", err)
		}
	}
	return d, nil
}

// CreateBoardIssue 在内建需求板新建一张票，返回工单主键 id（形如 board:1）。
//
// 工单号取内建板自己的递增序号，与 file / github 等来源的编号互不干扰；
// 取号与插入在同一写事务内完成，并发建票不会撞号或互相覆盖（A6 静默失败）。
func (s *Store) CreateBoardIssue(ctx context.Context, title, body string) (string, error) {
	title = strings.TrimSpace(title)
	if title == "" {
		return "", fmt.Errorf("工单标题不能为空")
	}
	now := time.Now().UTC().Format(time.RFC3339Nano)
	var id string
	err := s.Write(ctx, func(tx *sql.Tx) error {
		var next int
		if err := tx.QueryRowContext(ctx,
			"SELECT COALESCE(MAX(CAST(identifier AS INTEGER)), 0) + 1 FROM issues WHERE source = ?",
			BoardSource,
		).Scan(&next); err != nil {
			return fmt.Errorf("分配内建板工单号失败：%w", err)
		}
		identifier := strconv.Itoa(next)
		id = BoardSource + ":" + identifier
		if _, err := tx.ExecContext(ctx, `INSERT INTO issues
			(id, source, project_id, work_type, repo_url, identifier, title, body, status,
			 labels, priority, assignee, url, extra, created_at, updated_at, first_seen_at, last_seen_at)
			VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
			id, BoardSource, nil, "code", "", identifier, title, body, "todo",
			"[]", nil, "", "", "{}", now, now, now, now,
		); err != nil {
			return fmt.Errorf("写入内建板工单失败：%w", err)
		}
		return refreshIssueFTS(ctx, tx, id, title, body)
	})
	if err != nil {
		return "", err
	}
	return id, nil
}

// issueColumns 是 Issue 结构对应的列顺序，供列表与详情共用。
const issueColumns = "id, source, project_id, work_type, repo_url, identifier, title, body, status, " +
	"labels, priority, assignee, url, extra, created_at, updated_at, first_seen_at, last_seen_at"

// scanIssue 把一行扫描成 Issue；*sql.Row 与 *sql.Rows 都满足 Scan。
func scanIssue(sc interface{ Scan(dest ...any) error }) (Issue, error) {
	var (
		iss      Issue
		project  sql.NullString
		priority sql.NullInt64
		labels   string
		extra    string
	)
	if err := sc.Scan(
		&iss.ID, &iss.Source, &project, &iss.WorkType, &iss.RepoURL, &iss.Identifier,
		&iss.Title, &iss.Body, &iss.Status, &labels, &priority, &iss.Assignee, &iss.URL,
		&extra, &iss.CreatedAt, &iss.UpdatedAt, &iss.FirstSeenAt, &iss.LastSeenAt,
	); err != nil {
		return Issue{}, err
	}
	if project.Valid {
		v := project.String
		iss.ProjectID = &v
	}
	if priority.Valid {
		v := int(priority.Int64)
		iss.Priority = &v
	}
	if err := json.Unmarshal([]byte(labels), &iss.Labels); err != nil {
		return Issue{}, fmt.Errorf("解析标签失败：%w", err)
	}
	if iss.Labels == nil {
		iss.Labels = []string{}
	}
	if err := json.Unmarshal([]byte(extra), &iss.Extra); err != nil {
		return Issue{}, fmt.Errorf("解析 extra 失败：%w", err)
	}
	if iss.Extra == nil {
		iss.Extra = map[string]any{}
	}
	return iss, nil
}

// ftsCondition 生成全文检索子句：≥3 字符走 trigram MATCH，短查询（如 2 字中文）走 LIKE 兜底。
func ftsCondition(q string) (string, []any) {
	if utf8.RuneCountInString(q) >= 3 {
		phrase := `"` + strings.ReplaceAll(q, `"`, `""`) + `"`
		return "issues_fts MATCH ?", []any{phrase}
	}
	like := "%" + escapeLike(q) + "%"
	return "(title LIKE ? ESCAPE '\\' OR body LIKE ? ESCAPE '\\')", []any{like, like}
}

// escapeLike 转义 LIKE 通配符，避免用户输入的 % _ 变成通配。
func escapeLike(s string) string {
	s = strings.ReplaceAll(s, `\`, `\\`)
	s = strings.ReplaceAll(s, `%`, `\%`)
	s = strings.ReplaceAll(s, `_`, `\_`)
	return s
}

func (s *Store) tableExists(ctx context.Context, name string) bool {
	var n int
	if err := s.db.QueryRowContext(ctx,
		"SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?", name,
	).Scan(&n); err != nil {
		return false
	}
	return n > 0
}

// normalizeStatus 把外部状态落到内部状态；非法或缺失一律 todo。
func normalizeStatus(status, state string) string {
	if issueStatuses[status] {
		return status
	}
	if s := strings.ToLower(strings.TrimSpace(state)); issueStatuses[s] {
		return s
	}
	return "todo"
}

func nonNilStrings(v []string) []string {
	if v == nil {
		return []string{}
	}
	return v
}

func nullableString(s string) any {
	if strings.TrimSpace(s) == "" {
		return nil
	}
	return s
}

func nullableInt(p *int) any {
	if p == nil {
		return nil
	}
	return *p
}

// MarkWaitingHuman 把工单推进到待确认（waiting_human），并清空认领租约的持有人。
// 回合跑完、交接已读到但还需人验收时用：票不再显示为被占用，但保留 attempt 历史计数。
// 工单不存在返回 ErrIssueNotFound。
func (s *Store) MarkWaitingHuman(ctx context.Context, id string) error {
	now := time.Now().UTC().Format(time.RFC3339Nano)
	return s.Write(ctx, func(tx *sql.Tx) error {
		res, err := tx.ExecContext(ctx,
			"UPDATE issues SET status = 'waiting_human', updated_at = ? WHERE id = ?", now, id)
		if err != nil {
			return fmt.Errorf("更新工单状态失败：%w", err)
		}
		if n, _ := res.RowsAffected(); n == 0 {
			return ErrIssueNotFound
		}
		if _, err := tx.ExecContext(ctx,
			"UPDATE leases SET holder = '', expires_at = ? WHERE issue_id = ?", now, id); err != nil {
			return fmt.Errorf("释放租约失败：%w", err)
		}
		return nil
	})
}

// MarkFailed 把工单标记为失败（failed），把失败原因写一条 failed 运行事件供运行历史回查，
// 并清空认领租约持有人。交接校验不过时用：票不再是"在跑"，失败原因可查。
// 工单不存在返回 ErrIssueNotFound。
func (s *Store) MarkFailed(ctx context.Context, id, reason string) error {
	now := time.Now().UTC().Format(time.RFC3339Nano)
	return s.Write(ctx, func(tx *sql.Tx) error {
		res, err := tx.ExecContext(ctx,
			"UPDATE issues SET status = 'failed', updated_at = ? WHERE id = ?", now, id)
		if err != nil {
			return fmt.Errorf("更新工单状态失败：%w", err)
		}
		if n, _ := res.RowsAffected(); n == 0 {
			return ErrIssueNotFound
		}
		if _, err := tx.ExecContext(ctx,
			"UPDATE leases SET holder = '', expires_at = ? WHERE issue_id = ?", now, id); err != nil {
			return fmt.Errorf("释放租约失败：%w", err)
		}
		data, _ := json.Marshal(map[string]string{"reason": reason})
		if _, err := tx.ExecContext(ctx,
			"INSERT INTO run_events (issue_id, kind, message, data, created_at) VALUES (?, ?, ?, ?, ?)",
			id, RunEventFailed, reason, string(data), now,
		); err != nil {
			return fmt.Errorf("写入失败事件失败：%w", err)
		}
		return nil
	})
}
