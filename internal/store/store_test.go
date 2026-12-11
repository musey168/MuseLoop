package store

import (
	"context"
	"database/sql"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func openMigrated(t *testing.T, path string) *Store {
	t.Helper()
	st, err := Open(context.Background(), path)
	if err != nil {
		t.Fatalf("打开存储失败：%v", err)
	}
	t.Cleanup(func() { st.Close() })
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("迁移失败：%v", err)
	}
	return st
}

func TestDefaultPathInUserConfigDir(t *testing.T) {
	p := DefaultPath()
	if !strings.HasSuffix(p, filepath.Join(".museloop", "musey.db")) {
		t.Fatalf("默认库路径应以 .museloop/musey.db 结尾，得到 %q", p)
	}
}

func TestFirstStartCreatesAndMigratesVersionQueryable(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "musey.db")
	st := openMigrated(t, dbPath)

	if _, err := os.Stat(dbPath); err != nil {
		t.Fatalf("首次启动应生成数据库文件：%v", err)
	}
	v, err := st.CurrentVersion(context.Background())
	if err != nil {
		t.Fatalf("查询迁移版本失败：%v", err)
	}
	if want := migrations[len(migrations)-1].version; v != want {
		t.Fatalf("首次迁移后版本应为 %d，得到 %d", want, v)
	}

	// settings 表应已建好，可正常读写。
	if err := st.SetSetting(context.Background(), "install.id", "abc"); err != nil {
		t.Fatalf("写设置失败：%v", err)
	}
	got, ok, err := st.GetSetting(context.Background(), "install.id")
	if err != nil || !ok || got != "abc" {
		t.Fatalf("读设置应得 abc，得到 %q ok=%v err=%v", got, ok, err)
	}
}

func TestPathConfigurable(t *testing.T) {
	custom := filepath.Join(t.TempDir(), "nested", "custom.db")
	st := openMigrated(t, custom)
	if st.Path() != custom {
		t.Fatalf("Path() 应返回自定义路径 %q，得到 %q", custom, st.Path())
	}
	if _, err := os.Stat(custom); err != nil {
		t.Fatalf("自定义路径处应生成数据库文件：%v", err)
	}
}

func TestWALPersistsInFile(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "musey.db")
	st := openMigrated(t, dbPath)
	if err := st.Close(); err != nil {
		t.Fatalf("关闭失败：%v", err)
	}

	// WAL 是持久化到文件头的；用一条全新连接读 journal_mode 应为 wal。
	raw, err := sql.Open("sqlite", dbPath)
	if err != nil {
		t.Fatalf("重开数据库失败：%v", err)
	}
	defer raw.Close()
	var mode string
	if err := raw.QueryRow("PRAGMA journal_mode").Scan(&mode); err != nil {
		t.Fatalf("读取 journal_mode 失败：%v", err)
	}
	if mode != "wal" {
		t.Fatalf("数据库应为 WAL，得到 %q", mode)
	}
}

func TestConnectionPragmasBusyTimeoutAndSynchronous(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "musey.db")
	st := openMigrated(t, dbPath)

	conn, err := st.wdb.Conn(context.Background())
	if err != nil {
		t.Fatalf("取写连接失败：%v", err)
	}
	defer conn.Close()

	var busy int
	if err := conn.QueryRowContext(context.Background(), "PRAGMA busy_timeout").Scan(&busy); err != nil {
		t.Fatalf("读取 busy_timeout 失败：%v", err)
	}
	if busy < 5000 {
		t.Fatalf("busy_timeout 应 ≥5000ms，得到 %d", busy)
	}

	var sync int // 1 = NORMAL
	if err := conn.QueryRowContext(context.Background(), "PRAGMA synchronous").Scan(&sync); err != nil {
		t.Fatalf("读取 synchronous 失败：%v", err)
	}
	if sync != 1 {
		t.Fatalf("synchronous 应为 NORMAL(1)，得到 %d", sync)
	}
}

func TestMigrateIdempotentAndKeepsData(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "musey.db")
	st := openMigrated(t, dbPath)
	if err := st.SetSetting(context.Background(), "k", "v1"); err != nil {
		t.Fatalf("写设置失败：%v", err)
	}

	// 再次迁移应幂等，不报错、版本不变、数据还在。
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("重复迁移应幂等无错：%v", err)
	}
	v, _ := st.CurrentVersion(context.Background())
	if want := migrations[len(migrations)-1].version; v != want {
		t.Fatalf("重复迁移后版本仍应为 %d，得到 %d", want, v)
	}
	if got, ok, _ := st.GetSetting(context.Background(), "k"); !ok || got != "v1" {
		t.Fatalf("重复迁移不应丢数据，得到 %q ok=%v", got, ok)
	}

	// 关闭后用新 Store 重开（模拟进程重启），版本与数据应保留。
	st.Close()
	st2 := openMigrated(t, dbPath)
	want := migrations[len(migrations)-1].version
	if v2, _ := st2.CurrentVersion(context.Background()); v2 != want {
		t.Fatalf("重启后版本应仍为 %d，得到 %d", want, v2)
	}
	if got, ok, _ := st2.GetSetting(context.Background(), "k"); !ok || got != "v1" {
		t.Fatalf("重启后数据应保留，得到 %q ok=%v", got, ok)
	}
}
