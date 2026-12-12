package store

import (
	"context"
	"database/sql"
	"fmt"
	"slices"
	"strings"
	"time"
)

// Migrate 应用所有未执行的迁移，全程走唯一写入口，因此在与其它写入并发时也安全。
// 已应用的迁移跳过，可每次启动重复调用（幂等）。返回后 CurrentVersion 可查到最新版本。
func (s *Store) Migrate(ctx context.Context) error {
	versions := make([]int, len(migrations))
	for i, m := range migrations {
		versions[i] = m.version
	}
	if !slices.IsSorted(versions) {
		return fmt.Errorf("迁移版本未按升序排列：%v", versions)
	}

	if err := s.Write(ctx, func(tx *sql.Tx) error {
		if _, err := tx.ExecContext(ctx, `CREATE TABLE IF NOT EXISTS migrations (
			version    INTEGER PRIMARY KEY,
			applied_at TEXT NOT NULL
		)`); err != nil {
			return fmt.Errorf("创建 migrations 表失败：%w", err)
		}

		applied, err := appliedVersions(ctx, tx)
		if err != nil {
			return err
		}

		maxRegistered := 0
		for _, m := range migrations {
			if m.version > maxRegistered {
				maxRegistered = m.version
			}
		}
		for v := range applied {
			if v > maxRegistered {
				return fmt.Errorf("数据库已有迁移版本 %d，超过本程序认识的 %d，拒绝在更新的 schema 上运行", v, maxRegistered)
			}
		}

		for _, m := range migrations {
			if _, ok := applied[m.version]; ok {
				continue
			}
			if err := execStatements(ctx, tx, m.sql); err != nil {
				return fmt.Errorf("执行迁移 %d（%s）失败：%w", m.version, m.description, err)
			}
			if _, err := tx.ExecContext(ctx,
				"INSERT INTO migrations (version, applied_at) VALUES (?, ?)",
				m.version, time.Now().UTC().Format(time.RFC3339),
			); err != nil {
				return fmt.Errorf("记录迁移 %d（%s）失败：%w", m.version, m.description, err)
			}
		}
		return nil
	}); err != nil {
		return err
	}

	v, err := s.CurrentVersion(ctx)
	if err != nil {
		return err
	}
	s.version = v
	return nil
}

// CurrentVersion 返回数据库当前已应用的迁移版本；无迁移时为 0。
func (s *Store) CurrentVersion(ctx context.Context) (int, error) {
	var v sql.NullInt64
	err := s.db.QueryRowContext(ctx, "SELECT MAX(version) FROM migrations").Scan(&v)
	if err != nil {
		return 0, fmt.Errorf("查询迁移版本失败：%w", err)
	}
	if !v.Valid {
		return 0, nil
	}
	return int(v.Int64), nil
}

func appliedVersions(ctx context.Context, tx *sql.Tx) (map[int]struct{}, error) {
	rows, err := tx.QueryContext(ctx, "SELECT version FROM migrations ORDER BY version")
	if err != nil {
		return nil, fmt.Errorf("查询已应用迁移失败：%w", err)
	}
	defer rows.Close() //nolint:errcheck // 只读查询，关闭错误无关紧要

	applied := make(map[int]struct{})
	for rows.Next() {
		var v int
		if err := rows.Scan(&v); err != nil {
			return nil, fmt.Errorf("读取迁移版本失败：%w", err)
		}
		applied[v] = struct{}{}
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("遍历迁移版本失败：%w", err)
	}
	return applied, nil
}

// execStatements 按分号拆分多语句（DDL 足够；DML 含字面分号会误拆，见 shortcut）。
// shortcut: 只对 DDL 安全，迁移里出现含分号的 DML 字面量时改用逐条 SQL 文件。
func execStatements(ctx context.Context, tx *sql.Tx, rawSQL string) error {
	for stmt := range strings.SplitSeq(rawSQL, ";") {
		stmt = strings.TrimSpace(stmt)
		if stmt == "" {
			continue
		}
		if _, err := tx.ExecContext(ctx, stmt); err != nil {
			return err
		}
	}
	return nil
}
