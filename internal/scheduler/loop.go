package scheduler

import (
	"context"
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
	// Concurrency 是四层并发准入配置（全局/项目/主机/资源 + 状态分桶）；零值即默认全局 10。
	Concurrency LimiterConfig
	// OnTick 在每跳结束时回调（用于刷新健康探针心跳），可空。
	OnTick func()
}

// Loop 是自动派工主循环：默认每 30 秒一跳，每跳串行做
// 同步任务源 → 认领 → 派工（跑 run-one）→ 回收（过期租约 + 读交接推进）。
//
// 并发约束（docs/规格-架构.md 四）：主循环只跑在一条 goroutine 上，准入决策与所有工单
// 状态写入（认领、回收、推进待确认）都在这条 goroutine 上发生；派工任务各自是 goroutine、
// 受 Limiter 的四层槽位限制，只跑 agent 回合与工作区写入，不改工单状态，写入统一经 store 单写入口。
type Loop struct {
	cfg      RunOneConfig
	interval time.Duration
	limiter  *Limiter
	onTick   func()
	metrics  *Metrics
	wg       sync.WaitGroup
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
	cfg := c.RunOne
	if strings.TrimSpace(cfg.Holder) == "" {
		cfg.Holder = "loop"
	}
	return &Loop{
		cfg:      cfg,
		interval: interval,
		limiter:  NewLimiter(c.Concurrency),
		onTick:   c.OnTick,
		metrics:  newMetrics(200),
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

	// ② 认领 + 派工：把可用槽位填满，逐张按四层准入；超限的票本跳不派，下一跳再看。
	dispatched = l.dispatch(ctx)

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

// dispatch 是派工阶段：按工单号顺序遍历候选票（#85 筛选），逐张过四层准入，能派就认领并起 goroutine，
// 直到全局空槽用完或没有可派候选。一个项目的槽位用满只跳过该项目自己的票，不挡其他项目（隔离）。
// 超限的票不硬上：本跳跳过，下一跳重新评估。返回本跳派工张数。
func (l *Loop) dispatch(ctx context.Context) int {
	projectMax := l.projectLimits(ctx)
	issues, err := Candidates(ctx, l.cfg.Store, l.cfg.Filter, store.IssueFilter{Source: fileSource})
	if err != nil {
		log.Printf("主循环列出候选票失败：%v", err)
		return 0
	}
	n := 0
	for _, iss := range issues {
		if l.limiter.GlobalFree() <= 0 {
			break
		}
		cand := slotOf(iss)
		if ok, reason := l.limiter.Admit(cand, projectMax[projectKey(iss)]); !ok {
			log.Printf("工单 %s 本跳不派：%s（下一跳再试）", iss.ID, reason)
			continue
		}
		if _, err := l.cfg.Store.ClaimIssue(ctx, iss.ID, l.cfg.Holder, l.cfg.LeaseTTL); err != nil {
			log.Printf("主循环认领工单 %s 失败：%v", iss.ID, err)
			continue
		}
		l.launch(ctx, iss.ID, cand)
		n++
	}
	return n
}

// projectLimits 读取在册项目的并发上限（每跳一次，项目上限变更下一跳生效）；读失败按无项目上限处理。
func (l *Loop) projectLimits(ctx context.Context) map[string]int {
	projects, err := l.cfg.Store.ListActiveProjects(ctx)
	if err != nil {
		log.Printf("主循环读取项目并发上限失败（本跳按无项目上限处理）：%v", err)
		return nil
	}
	limits := make(map[string]int, len(projects))
	for _, p := range projects {
		limits[p.ID] = p.MaxConcurrent
	}
	return limits
}

// slotOf 从工单取出占位元数据：项目（未归项目为空串）、本机主机、准入时状态（分桶键）。
func slotOf(iss store.Issue) slot {
	project := ""
	if iss.ProjectID != nil {
		project = *iss.ProjectID
	}
	return slot{project: project, host: localHost, state: iss.Status}
}

// projectKey 返回工单归属项目标识，未归项目为空串（不受项目层约束）。
func projectKey(iss store.Issue) string {
	if iss.ProjectID != nil {
		return *iss.ProjectID
	}
	return ""
}

// launch 在受限 goroutine 里派一张已认领的票：先占槽位再起回合，结束释放槽位。
// 回合失败只记日志：票保持占用，租约到期后由回收阶段自动回 todo（失败退避策略归后续票）。
func (l *Loop) launch(ctx context.Context, issueID string, cand slot) {
	l.limiter.Reserve(issueID, cand)
	l.wg.Add(1)
	go func() {
		defer l.wg.Done()
		defer l.limiter.Release(issueID)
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
			if l.limiter.IsRunning(iss.ID) {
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
