package store

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"time"
)

// ReclaimExpired 扫描过期租约并回收：清空持有人、把票状态改回 todo、写一条
// lease_reclaimed 运行事件。只处理 holder 非空的活跃租约，已释放（holder 为空）的行一律跳过。
// now 由调用方传入（引擎每跳用当前时间），返回本次回收的工单主键，便于日志与指标。
func (s *Store) ReclaimExpired(ctx context.Context, now time.Time) ([]string, error) {
	if now.IsZero() {
		now = time.Now().UTC()
	}
	nowStr := now.UTC().Format(time.RFC3339Nano)

	var reclaimed []string
	err := s.Write(ctx, func(tx *sql.Tx) error {
		type candidate struct {
			issueID string
			holder  string
			attempt int
			expires string
		}
		var candidates []candidate

		rows, err := tx.QueryContext(ctx,
			"SELECT issue_id, holder, attempt, expires_at FROM leases WHERE holder <> ''")
		if err != nil {
			return fmt.Errorf("查询活跃租约失败：%w", err)
		}
		for rows.Next() {
			var c candidate
			if err := rows.Scan(&c.issueID, &c.holder, &c.attempt, &c.expires); err != nil {
				rows.Close() //nolint:errcheck // 扫描出错优先返回该错
				return fmt.Errorf("读取租约失败：%w", err)
			}
			candidates = append(candidates, c)
		}
		if err := rows.Err(); err != nil {
			rows.Close() //nolint:errcheck // 遍历出错优先返回该错
			return fmt.Errorf("遍历租约失败：%w", err)
		}
		rows.Close() //nolint:errcheck // 关闭后再在同一事务上执行更新

		for _, c := range candidates {
			exp, perr := time.Parse(time.RFC3339Nano, c.expires)
			if perr != nil {
				return fmt.Errorf("解析租约到期时间失败（工单 %s）：%w", c.issueID, perr)
			}
			if exp.After(now) {
				continue // 未到期，保留
			}

			if _, err := tx.ExecContext(ctx,
				"UPDATE leases SET holder = '', expires_at = ? WHERE issue_id = ? AND holder = ?",
				nowStr, c.issueID, c.holder,
			); err != nil {
				return fmt.Errorf("回收租约失败（工单 %s）：%w", c.issueID, err)
			}
			if _, err := tx.ExecContext(ctx,
				"UPDATE issues SET status = 'todo', updated_at = ? WHERE id = ? AND status IN ('claimed','running')",
				nowStr, c.issueID,
			); err != nil {
				return fmt.Errorf("更新工单状态失败（工单 %s）：%w", c.issueID, err)
			}

			data, _ := json.Marshal(map[string]any{
				"holder": c.holder, "attempt": c.attempt, "expires_at": c.expires,
			})
			msg := fmt.Sprintf("租约过期自动回收：原持有人 %s 逾约，工单 %s 回到待办", c.holder, c.issueID)
			if _, err := tx.ExecContext(ctx,
				"INSERT INTO run_events (issue_id, kind, message, data, created_at) VALUES (?, ?, ?, ?, ?)",
				c.issueID, "lease_reclaimed", msg, string(data), nowStr,
			); err != nil {
				return fmt.Errorf("写入回收事件失败（工单 %s）：%w", c.issueID, err)
			}
			reclaimed = append(reclaimed, c.issueID)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return reclaimed, nil
}
