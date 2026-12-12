package scheduler

import (
	"sync"
	"time"
)

// Metrics 是主循环的最小进程内指标：记录每跳耗时、跳数、派工数与回收数，供日志与查询。
//
// 阶段一不做 Prometheus（#59 归阶段三）。将来导出时只需在 #59 里读 Snapshot()，
// 映射成 museloop_tick_duration_seconds 直方图与计数即可，不改主循环代码。
type Metrics struct {
	mu            sync.Mutex
	ticks         int64
	dispatches    int64
	reclaimed     int64
	totalDuration time.Duration
	lastDuration  time.Duration
	samples       []TickSample
	maxSamples    int
}

// TickSample 是单跳的一条采样：时间、耗时、本跳派工与回收数。
type TickSample struct {
	At         time.Time     `json:"at"`
	Duration   time.Duration `json:"duration_ns"`
	Dispatched int           `json:"dispatched"`
	Reclaimed  int           `json:"reclaimed"`
}

// MetricsSnapshot 是指标的一份只读快照，供查询与将来的 /metrics 导出。
type MetricsSnapshot struct {
	Ticks          int64        `json:"ticks"`
	Dispatches     int64        `json:"dispatches"`
	Reclaimed      int64        `json:"reclaimed"`
	LastDurationMs float64      `json:"last_duration_ms"`
	AvgDurationMs  float64      `json:"avg_duration_ms"`
	Samples        []TickSample `json:"samples"`
}

func newMetrics(maxSamples int) *Metrics {
	if maxSamples <= 0 {
		maxSamples = 200
	}
	return &Metrics{maxSamples: maxSamples}
}

// record 记一跳：跳数 +1、累计派工/回收、追加一条耗时采样（环形保留最近 maxSamples 条）。
func (m *Metrics) record(at time.Time, dur time.Duration, dispatched, reclaimed int) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.ticks++
	m.dispatches += int64(dispatched)
	m.reclaimed += int64(reclaimed)
	m.totalDuration += dur
	m.lastDuration = dur
	m.samples = append(m.samples, TickSample{At: at, Duration: dur, Dispatched: dispatched, Reclaimed: reclaimed})
	if len(m.samples) > m.maxSamples {
		m.samples = m.samples[len(m.samples)-m.maxSamples:]
	}
}

// Snapshot 返回当前指标快照（采样切片是副本，调用方可安全读取）。
func (m *Metrics) Snapshot() MetricsSnapshot {
	m.mu.Lock()
	defer m.mu.Unlock()
	snap := MetricsSnapshot{
		Ticks:          m.ticks,
		Dispatches:     m.dispatches,
		Reclaimed:      m.reclaimed,
		LastDurationMs: durationMs(m.lastDuration),
		Samples:        append([]TickSample(nil), m.samples...),
	}
	if m.ticks > 0 {
		snap.AvgDurationMs = durationMs(m.totalDuration / time.Duration(m.ticks))
	}
	return snap
}

func durationMs(d time.Duration) float64 {
	return float64(d) / float64(time.Millisecond)
}
