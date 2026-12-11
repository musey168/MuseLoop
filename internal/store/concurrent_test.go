package store

import (
	"context"
	"fmt"
	"sync"
	"testing"
)

const (
	concurrentWriters = 6
	writesPerWriter   = 200
)

// TestSingleEntrySixGoroutines 六路 goroutine 经唯一写入口并发写同一批数据，
// 断言零错误（无 BUSY）、零丢记录（行数分毫不差）。
func TestSingleEntrySixGoroutines(t *testing.T) {
	st := openMigrated(t, t.TempDir()+"/musey.db")
	ctx := context.Background()

	var wg sync.WaitGroup
	errCh := make(chan error, concurrentWriters)
	for g := 0; g < concurrentWriters; g++ {
		wg.Add(1)
		go func(g int) {
			defer wg.Done()
			for j := 0; j < writesPerWriter; j++ {
				key := fmt.Sprintf("probe/%d/%d", g, j)
				if err := st.SetSetting(ctx, key, "x"); err != nil {
					errCh <- fmt.Errorf("写者 %d 第 %d 条失败：%w", g, j, err)
					return
				}
			}
		}(g)
	}
	wg.Wait()
	close(errCh)
	for err := range errCh {
		t.Fatalf("并发写出现错误（疑似 BUSY/丢数据）：%v", err)
	}

	var n int
	if err := st.db.QueryRowContext(ctx,
		"SELECT COUNT(*) FROM settings WHERE key LIKE 'probe/%'").Scan(&n); err != nil {
		t.Fatalf("统计行数失败：%v", err)
	}
	if want := concurrentWriters * writesPerWriter; n != want {
		t.Fatalf("零丢记录要求 %d 行，实际 %d 行", want, n)
	}
}

// TestSixWritersBusyTimeout 打开 6 个独立 Store（6 条独立写连接，模拟 6 进程）
// 同时写同一文件——这正是 busy_timeout 要兜住的场景：零 BUSY、零丢记录。
func TestSixWritersBusyTimeout(t *testing.T) {
	dbPath := t.TempDir() + "/musey.db"
	primary := openMigrated(t, dbPath)

	// 另外 5 个独立连接；表已由 primary 迁移好。
	stores := []*Store{primary}
	for i := 1; i < concurrentWriters; i++ {
		st, err := Open(context.Background(), dbPath)
		if err != nil {
			t.Fatalf("打开第 %d 个连接失败：%v", i, err)
		}
		t.Cleanup(func() { st.Close() })
		stores = append(stores, st)
	}

	ctx := context.Background()
	var wg sync.WaitGroup
	errCh := make(chan error, len(stores))
	for i, st := range stores {
		wg.Add(1)
		go func(i int, st *Store) {
			defer wg.Done()
			for j := 0; j < writesPerWriter; j++ {
				key := fmt.Sprintf("multi/%d/%d", i, j)
				if err := st.SetSetting(ctx, key, "x"); err != nil {
					errCh <- fmt.Errorf("连接 %d 第 %d 条失败：%w", i, j, err)
					return
				}
			}
		}(i, st)
	}
	wg.Wait()
	close(errCh)
	for err := range errCh {
		t.Fatalf("多连接并发写出现错误（busy_timeout 未生效？）：%v", err)
	}

	var n int
	if err := primary.db.QueryRowContext(ctx,
		"SELECT COUNT(*) FROM settings WHERE key LIKE 'multi/%'").Scan(&n); err != nil {
		t.Fatalf("统计行数失败：%v", err)
	}
	if want := len(stores) * writesPerWriter; n != want {
		t.Fatalf("零丢记录要求 %d 行，实际 %d 行", want, n)
	}
}
