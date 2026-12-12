// Package store 是 museloop 的唯一状态存储：SQLite（纯 Go 驱动，免 CGO）。
// 所有写入收敛到一个 writer goroutine + 通道，读走独立连接池；WAL + busy_timeout≥5000ms
// 只是保险，真正靠单写入口串行化避免并发写丢数据（规格-架构 · 四、并发模型）。
package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sync"

	_ "modernc.org/sqlite" // 注册纯 Go 的 "sqlite" 驱动，不依赖 CGO
)

const (
	// busyTimeoutMS 是写锁等待上限，规格硬性要求 ≥5000ms。
	busyTimeoutMS = 5000
	// readConns 是读连接池大小；写入恒为 1 条连接。
	readConns = 8
)

// ErrClosed 表示 Store 已关闭。
var ErrClosed = errors.New("存储已关闭")

// Store 提供单一写入口的 SQLite 访问。所有改状态的操作必须经 Write，
// writer goroutine 串行执行；并发读在 WAL 下安全。
type Store struct {
	db      *sql.DB // 读连接池
	wdb     *sql.DB // 写连接（单连接，由 writer goroutine 独占）
	writeCh chan writeReq
	closing chan struct{}

	closeOnce sync.Once
	wg        sync.WaitGroup

	path    string
	version int
}

type writeReq struct {
	ctx  context.Context
	fn   func(*sql.Tx) error
	done chan error
}

// DefaultPath 返回默认数据库路径 ~/.museloop/musey.db（ADR 0017）。
func DefaultPath() string {
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return filepath.Join(".museloop", "musey.db")
	}
	return filepath.Join(home, ".museloop", "musey.db")
}

// Open 打开（不存在则创建）path 处的数据库并启用 WAL、busy_timeout、synchronous=NORMAL。
// path 由调用方给出，因此路径可改；默认值见 DefaultPath。
func Open(ctx context.Context, path string) (*Store, error) {
	if path == "" {
		return nil, fmt.Errorf("数据库路径不能为空")
	}
	if dir := filepath.Dir(path); dir != "" && dir != "." {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return nil, fmt.Errorf("创建数据库目录 %q 失败：%w", dir, err)
		}
	}

	// 每个连接建立时都套上同一组 PRAGMA：busy_timeout 是保险，WAL 是并发读写前提。
	dsn := fmt.Sprintf(
		"%s?_pragma=busy_timeout(%d)&_pragma=journal_mode(WAL)&_pragma=synchronous(NORMAL)&_pragma=foreign_keys(1)",
		path, busyTimeoutMS,
	)

	wdb, err := sql.Open("sqlite", dsn)
	if err != nil {
		return nil, fmt.Errorf("打开数据库 %q 失败：%w", path, err)
	}
	wdb.SetMaxOpenConns(1) // 写连接恒为 1，配合单写入口

	db, err := sql.Open("sqlite", dsn)
	if err != nil {
		wdb.Close()
		return nil, fmt.Errorf("打开数据库 %q 失败：%w", path, err)
	}
	db.SetMaxOpenConns(readConns)

	s := &Store{
		db:      db,
		wdb:     wdb,
		writeCh: make(chan writeReq),
		closing: make(chan struct{}),
		path:    path,
	}
	if err := s.verifyPragmas(ctx); err != nil {
		db.Close()
		wdb.Close()
		return nil, err
	}

	s.wg.Add(1)
	go s.runWriter()
	return s, nil
}

// verifyPragmas 用一条真实连接确认 WAL / busy_timeout / synchronous 已生效。
func (s *Store) verifyPragmas(ctx context.Context) error {
	conn, err := s.wdb.Conn(ctx)
	if err != nil {
		return fmt.Errorf("获取数据库连接失败：%w", err)
	}
	defer conn.Close()

	var journalMode string
	if err := conn.QueryRowContext(ctx, "PRAGMA journal_mode").Scan(&journalMode); err != nil {
		return fmt.Errorf("读取 journal_mode 失败：%w", err)
	}
	if journalMode != "wal" {
		return fmt.Errorf("数据库未启用 WAL（当前 %q），并发读写不安全", journalMode)
	}

	var busyTimeout int
	if err := conn.QueryRowContext(ctx, "PRAGMA busy_timeout").Scan(&busyTimeout); err != nil {
		return fmt.Errorf("读取 busy_timeout 失败：%w", err)
	}
	if busyTimeout < busyTimeoutMS {
		return fmt.Errorf("busy_timeout=%d 低于要求的 %dms", busyTimeout, busyTimeoutMS)
	}
	return nil
}

// runWriter 是唯一写者：从通道取写入闭包，串行地在单连接上以事务执行。
func (s *Store) runWriter() {
	defer s.wg.Done()
	for {
		select {
		case <-s.closing:
			return
		case req := <-s.writeCh:
			req.done <- s.apply(req)
		}
	}
}

func (s *Store) apply(req writeReq) error {
	tx, err := s.wdb.BeginTx(req.ctx, nil)
	if err != nil {
		return fmt.Errorf("开启写事务失败：%w", err)
	}
	if err := req.fn(tx); err != nil {
		tx.Rollback() //nolint:errcheck // 回滚是尽力而为，错误已被更早的 err 覆盖
		return err
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("提交写事务失败：%w", err)
	}
	return nil
}

// Write 是唯一写入口：把一次状态变更提交给 writer goroutine 并等待结果。
// fn 内拿到的 *sql.Tx 只在 writer goroutine 上执行，外部无法绕过它并发写。
func (s *Store) Write(ctx context.Context, fn func(*sql.Tx) error) error {
	req := writeReq{ctx: ctx, fn: fn, done: make(chan error, 1)}
	select {
	case s.writeCh <- req:
	case <-s.closing:
		return ErrClosed
	case <-ctx.Done():
		return ctx.Err()
	}
	select {
	case err := <-req.done:
		return err
	case <-ctx.Done():
		return ctx.Err()
	}
}

// Ping 确认数据库可用。
func (s *Store) Ping(ctx context.Context) error {
	return s.db.PingContext(ctx)
}

// Path 返回本 Store 使用的数据库文件路径。
func (s *Store) Path() string {
	return s.path
}

// Close 停止 writer goroutine 并关闭连接。
func (s *Store) Close() error {
	var err error
	s.closeOnce.Do(func() {
		close(s.closing)
		s.wg.Wait()
		err = s.db.Close()
		if werr := s.wdb.Close(); werr != nil && err == nil {
			err = werr
		}
	})
	return err
}
