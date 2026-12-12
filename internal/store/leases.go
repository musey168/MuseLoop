package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log"
	"strings"
	"time"
)

// DefaultLeaseTTL 是租约默认有效期：认领即写到期时间，回合执行期的续期与过期回收归 #69。
const DefaultLeaseTTL = 30 * time.Minute

// ErrNotClaimed 表示工单当前没有活跃认领，无需释放。
var ErrNotClaimed = errors.New("工单当前未被认领")

// ErrLeaseLost 表示租约已失效（已释放、已过期或已被他人持有），无法续期。
var ErrLeaseLost = errors.New("租约已失效（已释放或已过期）")

// ClaimConflict 表示工单已被他人持有，重复认领被拒。Holder/ExpiresAt 供错误说明用。
type ClaimConflict struct {
	Holder    string
	ExpiresAt string
}

func (e *ClaimConflict) Error() string {
	holder := e.Holder
	if holder == "" {
		holder = "未知持有人"
	}
	return "工单已被 " + holder + " 认领"
}

// ClaimIssue 为一张票写入认领租约（主键工单号）：记下持有人、第几次尝试、起止时间，
// 并把工单状态改成 claimed。整段读写在同一写事务内完成，靠唯一写入口串行化，
// 因此并发认领只会有一个赢家，其余返回 *ClaimConflict。
//
// attempt 在每次成功认领时 +1；释放后保留该计数，供「第几次尝试」跨释放延续。
// 已有租约且持有人非空、未到期时判为冲突；已释放（holder 为空）或已过期则可重新认领。
func (s *Store) ClaimIssue(ctx context.Context, id, holder string, ttl time.Duration) (IssueDetail, error) {
	holder = strings.TrimSpace(holder)
	if holder == "" {
		holder = "manual"
	}
	if ttl <= 0 {
		ttl = DefaultLeaseTTL
	}
	now := time.Now().UTC()
	acquiredAt := now.Format(time.RFC3339Nano)
	expiresAt := now.Add(ttl).Format(time.RFC3339Nano)

	err := s.Write(ctx, func(tx *sql.Tx) error {
		var status string
		if err := tx.QueryRowContext(ctx, "SELECT status FROM issues WHERE id = ?", id).Scan(&status); err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return ErrIssueNotFound
			}
			return fmt.Errorf("查询工单失败：%w", err)
		}

		var curHolder, curExpires string
		var curAttempt int
		lerr := tx.QueryRowContext(ctx,
			"SELECT holder, attempt, expires_at FROM leases WHERE issue_id = ?", id,
		).Scan(&curHolder, &curAttempt, &curExpires)
		hasLease := lerr == nil
		if lerr != nil && !errors.Is(lerr, sql.ErrNoRows) {
			return fmt.Errorf("查询租约失败：%w", lerr)
		}
		if hasLease && curHolder != "" {
			exp, perr := time.Parse(time.RFC3339Nano, curExpires)
			if perr != nil {
				return fmt.Errorf("解析租约到期时间失败：%w", perr)
			}
			if exp.After(now) {
				return &ClaimConflict{Holder: curHolder, ExpiresAt: curExpires}
			}
		}

		attempt := 1
		if hasLease {
			attempt = curAttempt + 1
			if _, err := tx.ExecContext(ctx,
				"UPDATE leases SET holder = ?, attempt = ?, acquired_at = ?, expires_at = ? WHERE issue_id = ?",
				holder, attempt, acquiredAt, expiresAt, id,
			); err != nil {
				return fmt.Errorf("更新租约失败：%w", err)
			}
		} else {
			if _, err := tx.ExecContext(ctx,
				"INSERT INTO leases (issue_id, holder, attempt, acquired_at, expires_at) VALUES (?, ?, ?, ?, ?)",
				id, holder, attempt, acquiredAt, expiresAt,
			); err != nil {
				return fmt.Errorf("写入租约失败：%w", err)
			}
		}
		if _, err := tx.ExecContext(ctx,
			"UPDATE issues SET status = 'claimed', updated_at = ? WHERE id = ?", acquiredAt, id,
		); err != nil {
			return fmt.Errorf("更新工单状态失败：%w", err)
		}
		return nil
	})
	if err != nil {
		return IssueDetail{}, err
	}
	return s.GetIssue(ctx, id)
}

// ReleaseIssue 释放一张票的认领：清空持有人、把状态改回 todo，让票重新可做。
// 保留 attempt 作为第几次尝试的历史计数。当前没有活跃认领时返回 ErrNotClaimed。
func (s *Store) ReleaseIssue(ctx context.Context, id string) (IssueDetail, error) {
	now := time.Now().UTC().Format(time.RFC3339Nano)
	err := s.Write(ctx, func(tx *sql.Tx) error {
		var status string
		if err := tx.QueryRowContext(ctx, "SELECT status FROM issues WHERE id = ?", id).Scan(&status); err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return ErrIssueNotFound
			}
			return fmt.Errorf("查询工单失败：%w", err)
		}
		var holder string
		lerr := tx.QueryRowContext(ctx, "SELECT holder FROM leases WHERE issue_id = ?", id).Scan(&holder)
		hasLease := lerr == nil
		if lerr != nil && !errors.Is(lerr, sql.ErrNoRows) {
			return fmt.Errorf("查询租约失败：%w", lerr)
		}
		if !(hasLease && holder != "") && status != "claimed" {
			return ErrNotClaimed
		}
		if hasLease {
			if _, err := tx.ExecContext(ctx,
				"UPDATE leases SET holder = '', expires_at = ? WHERE issue_id = ?", now, id,
			); err != nil {
				return fmt.Errorf("清空租约持有人失败：%w", err)
			}
		}
		if _, err := tx.ExecContext(ctx,
			"UPDATE issues SET status = 'todo', updated_at = ? WHERE id = ?", now, id,
		); err != nil {
			return fmt.Errorf("更新工单状态失败：%w", err)
		}
		return nil
	})
	if err != nil {
		return IssueDetail{}, err
	}
	return s.GetIssue(ctx, id)
}

// RenewLease 为一张仍在持有的票续期，把到期时间推到 now+ttl。
// 只有当前持有人能续期；已释放、已过期或他人持有的租约一律返回 ErrLeaseLost。
// 过期即视为丢失、不允许原持有人再续命，避免崩溃后被"复活"造成两个主人。
func (s *Store) RenewLease(ctx context.Context, id, holder string, ttl time.Duration) (IssueDetail, error) {
	holder = strings.TrimSpace(holder)
	if holder == "" {
		return IssueDetail{}, fmt.Errorf("续期必须指明持有人")
	}
	if ttl <= 0 {
		ttl = DefaultLeaseTTL
	}
	now := time.Now().UTC()
	expiresAt := now.Add(ttl).Format(time.RFC3339Nano)

	err := s.Write(ctx, func(tx *sql.Tx) error {
		var curHolder, curExpires string
		lerr := tx.QueryRowContext(ctx,
			"SELECT holder, expires_at FROM leases WHERE issue_id = ?", id,
		).Scan(&curHolder, &curExpires)
		if errors.Is(lerr, sql.ErrNoRows) {
			return ErrLeaseLost
		}
		if lerr != nil {
			return fmt.Errorf("查询租约失败：%w", lerr)
		}
		if curHolder == "" || curHolder != holder {
			return ErrLeaseLost
		}
		exp, perr := time.Parse(time.RFC3339Nano, curExpires)
		if perr != nil {
			return fmt.Errorf("解析租约到期时间失败：%w", perr)
		}
		if !exp.After(now) {
			return ErrLeaseLost
		}
		if _, err := tx.ExecContext(ctx,
			"UPDATE leases SET expires_at = ? WHERE issue_id = ?", expiresAt, id,
		); err != nil {
			return fmt.Errorf("续期租约失败：%w", err)
		}
		return nil
	})
	if err != nil {
		return IssueDetail{}, err
	}
	return s.GetIssue(ctx, id)
}

// RunLeaseRenewal 是回合执行期的续期触发点：起一个后台 goroutine，每隔 interval 续期一次，
// 让租约在原 TTL 之后仍有效。返回的 cancel 停止续期并等待 goroutine 退出。
// 回合执行器在开回合时启动、收尾时 cancel；续期失败（租约已丢）即自我停止，由上层按失败处理。
func (s *Store) RunLeaseRenewal(ctx context.Context, id, holder string, interval, ttl time.Duration) (cancel func()) {
	if interval <= 0 {
		interval = ttl / 3
	}
	if interval <= 0 {
		interval = time.Minute
	}
	runCtx, cancelFn := context.WithCancel(ctx)
	done := make(chan struct{})
	go func() {
		defer close(done)
		t := time.NewTicker(interval)
		defer t.Stop()
		for {
			select {
			case <-runCtx.Done():
				return
			case <-t.C:
				if _, err := s.RenewLease(runCtx, id, holder, ttl); err != nil {
					if !errors.Is(err, context.Canceled) {
						log.Printf("租约续期失败（工单 %s，持有人 %s）：%v", id, holder, err)
					}
					return
				}
			}
		}
	}()
	return func() {
		cancelFn()
		<-done
	}
}
