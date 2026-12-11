package scheduler

import (
	"context"
	"errors"
	"log"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/workspace"
)

// DefaultTickInterval 是主循环默认每跳间隔（docs/规格-架构.md 三、主循环）。
const DefaultTickInterval = 30 * time.Second

// LoopConfig 是自动派工主循环的输入。
type LoopConfig struct {
	// RunOne 是跑通一张票所需的输入，主循环按阶段复用它。
	RunOne RunOneConfig
	// Interval 是每跳间隔；<=0 用 DefaultTickInterval（默认 30 秒）。
	Interval time.Duration
	// MaxConcurrent 是同时在跑的派工上限；<=0 用 1（单线程串行派工）。
	// 并发桶（全局/项目/主机/资源四层）归 #10，这里只做最基础的上限。
	MaxConcurrent int
	// OnTick 在每跳结束时回调（用于刷新健康探针心跳），可空。
	OnTick func()
}

// Loop 是自动派工主循环：默认每 30 秒一跳，每跳串行做
// 同步任务源 → 认领 → 派工（跑 run-one）→ 回收（过期租约 + 读交接推进）。
//
// 并发约束（docs/规格-架构.md 四）：主循环只跑在一条 goroutine 上，所有工单状态写入
// （认领、回收、推进待确认）都在这条 goroutine 上发生；派工任务各自是 goroutine、受
// MaxConcurrent 限制，只跑 agent 回合与工作区写入，不改工单状态，写入统一经 store 单写入口。
type Loop struct {
	cfg           RunOneConfig
	interval      time.Duration
	maxConcurrent int
	onTick        func()
	metrics       *Metrics

	mu      sync.Mutex
	running map[string]struct{} // 正在派工的工单主键，避免同一票重复派工、限制并发
	wg      sync.WaitGroup
}

// NewLoop 构造一个主循环；RunOne 配置不全时直接报错（启动即暴露，不带着坏配置跑）。
func NewLoop(c LoopConfig) (*Loop, error) {
	if err := validateRunOne(c.RunOne); err != nil {
		return nil, err
	}
	interval := c.Interval
	if interval <= 0 {
		interval = DefaultTickInterval
	}
	maxConcurrent := c.MaxConcurrent
	if maxConcurrent <= 0 {
		maxConcurrent = 1
	}
	cfg := c.RunOne
	if strings.TrimSpace(cfg.Holder) == "" {
		cfg.Holder = "loop"
	}
	return &Loop{
		cfg:           cfg,
		interval:      interval,
		maxConcurrent: maxConcurrent,
		onTick:        c.OnTick,
		metrics:       newMetrics(200),
		running:       map[string]struct{}{},
	}, nil
}

// Metrics 返回主循环的进程内指标，供查询/导出（#59 Prometheus 从这里取值）。
func (l *Loop) Metrics() *Metrics { return l.metrics }

// Run 起主循环：先立即跳一次，再按间隔持续跳，直到 ctx 取消；取消后等待在跑的派工收尾再返回。
func (l *Loop) Run(ctx context.Context) {
	l.Tick(ctx)
	t := time.NewTicker(l.interval)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			l.wg.Wait()
			return
		case <-t.C:
			l.Tick(ctx)
		}
	}
}

// Tick 是单跳：① 同步任务源 → ② 认领并派工 → ③ 回收（过期租约 + 读交接推进）。
// 三段都在调用者 goroutine 上串行执行；派工回合在受限的 goroutine 里跑。
func (l *Loop) Tick(ctx context.Context) {
	start := time.Now()
	var dispatched, reclaimed, advanced int
	defer func() {
		dur := time.Since(start)
		l.metrics.record(start, dur, dispatched, reclaimed)
		log.Printf("主循环单跳完成：用时 %s，派工 %d 张，回收 %d 张，读交接推进 %d 张",
			dur.Round(time.Millisecond), dispatched, reclaimed, advanced)
		if l.onTick != nil {
			l.onTick()
		}
	}()

	// ① 同步任务源（文件型）。
	if err := syncFileTasks(ctx, l.cfg.Store, l.cfg.TasksDir); err != nil {
		log.Printf("主循环同步任务源失败：%v", err)
	}

	// ② 认领 + 派工：有空槽才认领一张，交给受限 goroutine 跑回合。
	if l.freeSlots() > 0 {
		id, err := claimNextCandidate(ctx, l.cfg.Store, l.cfg.Holder, l.cfg.LeaseTTL, l.cfg.Filter)
		switch {
		case err == nil:
			l.launch(ctx, id)
			dispatched++
		case errors.Is(err, ErrNoTodoIssue):
			// 没有可做的票，正常，下一跳再看。
		default:
			log.Printf("主循环认领失败：%v", err)
		}
	}

	// ③ 回收：先回收过期租约（崩溃/卡死的票回 todo），再读交接把跑完的票推进到待确认。
	if ids, err := l.cfg.Store.ReclaimExpired(ctx, time.Now()); err != nil {
		log.Printf("主循环回收过期租约失败：%v", err)
	} else {
		reclaimed = len(ids)
	}
	if n, err := l.advanceHandoffs(ctx); err != nil {
		log.Printf("主循环读交接推进失败：%v", err)
	} else {
		advanced = n
	}
}

// freeSlots 返回还能再派几张（供并发上限判断）。
func (l *Loop) freeSlots() int {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.maxConcurrent - len(l.running)
}

// isRunning 报告某张票是否正在派工 goroutine 里跑。
func (l *Loop) isRunning(issueID string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	_, ok := l.running[issueID]
	return ok
}

// launch 在受限 goroutine 里派一张已认领的票。回合失败只记日志：票保持占用，
// 租约到期后由回收阶段自动回 todo（失败退避策略归后续票）。
func (l *Loop) launch(ctx context.Context, issueID string) {
	l.mu.Lock()
	l.running[issueID] = struct{}{}
	l.mu.Unlock()

	l.wg.Add(1)
	go func() {
		defer l.wg.Done()
		defer func() {
			l.mu.Lock()
			delete(l.running, issueID)
			l.mu.Unlock()
		}()
		if _, err := dispatchClaimed(ctx, l.cfg, issueID); err != nil {
			log.Printf("主循环派工 %s 失败（租约到期后回收重试）：%v", issueID, err)
		}
	}()
}

// advanceHandoffs 读交接把跑完的票推进到待确认（回收阶段的「读交接推进」）。
//
// 只处理 claimed/running 且派工 goroutine 已结束的票：仍在跑的票跳过（回合可能还没写完交接）；
// 工作区路径按「Root/<清洗后的工单号>」确定性推得，与 workspace.Create 建目录的规则一致，
// 因此重启后也能对遗留的 claimed 票补做交接读取。
func (l *Loop) advanceHandoffs(ctx context.Context) (int, error) {
	count := 0
	for _, status := range []string{"claimed", "running"} {
		issues, err := l.cfg.Store.ListIssues(ctx, store.IssueFilter{Source: fileSource, Status: status})
		if err != nil {
			return count, err
		}
		for _, iss := range issues {
			if l.isRunning(iss.ID) {
				continue
			}
			wsPath := filepath.Join(l.cfg.WorkspaceRoot, workspace.WorkspaceKey(firstNonEmpty(iss.Identifier, iss.ID)))
			if _, err := os.Stat(filepath.Join(wsPath, ".museloop", "handoff.json")); err != nil {
				continue // 还没产出交接，下一跳再看
			}
			h, err := advanceHandoff(ctx, l.cfg.Store, iss.ID, wsPath)
			if err != nil {
				log.Printf("读交接推进 %s 失败：%v", iss.ID, err)
				continue
			}
			count++
			log.Printf("工单 %s 读到交接并推进到待确认（分支 %s）", iss.ID, h.Branch)
		}
	}
	return count, nil
}
