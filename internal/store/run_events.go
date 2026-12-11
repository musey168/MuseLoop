package store

import (
	"context"
	"fmt"
)

// RunEventFailed 是「运行失败」事件类型：交接校验不过等失败态写入 run_events 供运行历史回查。
const RunEventFailed = "failed"

// RunEvent 是一条运行事件。#91（运行历史）会把这里扩展成完整的工具轨迹与日志关联，
// 本票只写"租约回收"一种，字段保持最小、只增不改。
type RunEvent struct {
	ID        int64  `json:"id"`
	IssueID   string `json:"issue_id"`
	Kind      string `json:"kind"`
	Message   string `json:"message"`
	Data      string `json:"data"` // 原始 JSON 文本
	CreatedAt string `json:"created_at"`
}

// ListRunEvents 按工单列出运行事件，按写入顺序稳定排序。
func (s *Store) ListRunEvents(ctx context.Context, issueID string) ([]RunEvent, error) {
	rows, err := s.db.QueryContext(ctx,
		"SELECT id, issue_id, kind, message, data, created_at FROM run_events WHERE issue_id = ? ORDER BY id",
		issueID,
	)
	if err != nil {
		return nil, fmt.Errorf("查询运行事件失败：%w", err)
	}
	defer rows.Close() //nolint:errcheck // 只读查询，关闭错误无关紧要

	events := []RunEvent{}
	for rows.Next() {
		var e RunEvent
		if err := rows.Scan(&e.ID, &e.IssueID, &e.Kind, &e.Message, &e.Data, &e.CreatedAt); err != nil {
			return nil, fmt.Errorf("读取运行事件失败：%w", err)
		}
		events = append(events, e)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("遍历运行事件失败：%w", err)
	}
	return events, nil
}
