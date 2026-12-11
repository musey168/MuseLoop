package scheduler

import (
	"strconv"
	"testing"
)

// admitN 反复准入同一候选直到被拒，返回成功次数与最后一次拒绝原因；用占位/释放模拟在跑槽位。
func admitN(l *Limiter, cand slot, projectMax, n int) (ok int, reason string) {
	ids := make([]string, 0, n)
	for i := 0; i < n; i++ {
		admitted, why := l.Admit(cand, projectMax)
		if !admitted {
			reason = why
			break
		}
		id := "iss-" + cand.project + "-" + strconv.Itoa(i)
		l.Reserve(id, cand)
		ids = append(ids, id)
		ok++
	}
	for _, id := range ids {
		l.Release(id)
	}
	return ok, reason
}

// 默认全局并发上限是 10。
func TestLimiterDefaultGlobal(t *testing.T) {
	if got := NewLimiter(LimiterConfig{}).GlobalMax(); got != 10 {
		t.Fatalf("默认全局并发上限应为 10，得到 %d", got)
	}
}

// 四层取最小：global / 项目 / 主机 / 状态桶里最紧的那层决定能派几张。
func TestLimiterTakesMinLayer(t *testing.T) {
	cases := []struct {
		name       string
		cfg        LimiterConfig
		projectMax int
		want       int
		wantReason string
	}{
		{"项目最紧", LimiterConfig{GlobalMax: 10, PerHostMax: 5}, 3, 3, "项目槽位已满"},
		{"主机最紧", LimiterConfig{GlobalMax: 10, PerHostMax: 2}, 5, 2, "主机槽位已满"},
		{"全局最紧", LimiterConfig{GlobalMax: 2}, 5, 2, "全局槽位已满"},
		{"状态桶最紧", LimiterConfig{GlobalMax: 10, PerStateMax: map[string]int{"todo": 4}}, 0, 4, "状态桶已满"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			l := NewLimiter(c.cfg)
			got, reason := admitN(l, slot{project: "p", host: localHost, state: "todo"}, c.projectMax, 20)
			if got != c.want || reason != c.wantReason {
				t.Fatalf("期望派 %d 张（原因 %q），得到 %d 张（原因 %q）", c.want, c.wantReason, got, reason)
			}
		})
	}
}

// 项目上限为 0 时不受项目层约束，只受其余三层约束（这里是全局）。
func TestLimiterProjectZeroUnbounded(t *testing.T) {
	l := NewLimiter(LimiterConfig{GlobalMax: 3})
	got, reason := admitN(l, slot{project: "p", host: localHost, state: "todo"}, 0, 10)
	if got != 3 || reason != "全局槽位已满" {
		t.Fatalf("项目上限 0 应只受全局约束派 3 张，得到 %d 张（原因 %q）", got, reason)
	}
}

// 资源层不放行时，即便其余三层都空也不派。
func TestLimiterResourceBlocks(t *testing.T) {
	l := NewLimiter(LimiterConfig{GlobalMax: 10, ResourceOK: func() (bool, string) { return false, "swap 超限" }})
	ok, reason := l.Admit(slot{project: "p", host: localHost, state: "todo"}, 0)
	if ok || reason != "swap 超限" {
		t.Fatalf("资源层不放行时应拒绝并给出原因，得到 ok=%v reason=%q", ok, reason)
	}
}

// 不同项目互不影响：A 项目配额用满不挡 B 项目。
func TestLimiterProjectIsolation(t *testing.T) {
	l := NewLimiter(LimiterConfig{GlobalMax: 10})
	a := slot{project: "a", host: localHost, state: "todo"}
	b := slot{project: "b", host: localHost, state: "todo"}
	if ok, _ := l.Admit(a, 1); !ok {
		t.Fatalf("A 项目第一张应准入")
	}
	l.Reserve("a1", a)
	if ok, reason := l.Admit(a, 1); ok {
		t.Fatalf("A 项目配额 1 已满，第二张应被拒")
	} else if reason != "项目槽位已满" {
		t.Fatalf("A 满时原因应为项目槽位已满，得到 %q", reason)
	}
	if ok, _ := l.Admit(b, 1); !ok {
		t.Fatalf("A 满不应阻塞 B")
	}
}

func TestParseSwapUsedGB(t *testing.T) {
	gb, ok := parseSwapUsedGB("total = 3072.00M  used = 1759.81M  free = 1312.19M  (encrypted)")
	if !ok || gb < 1.7 || gb > 1.73 {
		t.Fatalf("解析 swap used 失败：gb=%v ok=%v", gb, ok)
	}
	if _, ok := parseSwapUsedGB("no data"); ok {
		t.Fatalf("无 used 字段应解析失败")
	}
}

func TestParseMemFreePercent(t *testing.T) {
	pct, ok := parseMemFreePercent("System-wide memory free percentage: 41%\n")
	if !ok || pct != 41 {
		t.Fatalf("解析可用内存百分比失败：pct=%d ok=%v", pct, ok)
	}
}

func TestDecideResources(t *testing.T) {
	cases := []struct {
		name     string
		swapGB   float64
		haveSwap bool
		memPct   int
		haveMem  bool
		wantOK   bool
	}{
		{"swap 超 3.5G", 4.0, true, 80, true, false},
		{"可用内存低于 30%", 1.0, true, 20, true, false},
		{"都健康", 1.0, true, 45, true, true},
		{"探不到就放行", 0, false, 0, false, true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if ok, _ := decideResources(c.swapGB, c.haveSwap, c.memPct, c.haveMem); ok != c.wantOK {
				t.Fatalf("期望 ok=%v，得到 %v", c.wantOK, ok)
			}
		})
	}
}
