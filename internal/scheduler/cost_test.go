package scheduler

import (
	"context"
	"database/sql"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/pricing"
	"github.com/musey168/museloop/internal/store"
)

// readRaw 打开同一个真实库文件的只读连接，用于核对账本原始行（不新增 store 读 API）。
func readRaw(t *testing.T, st *store.Store) *sql.DB {
	t.Helper()
	raw, err := sql.Open("sqlite", st.Path())
	if err != nil {
		t.Fatalf("打开只读连接失败：%v", err)
	}
	t.Cleanup(func() { _ = raw.Close() })
	return raw
}

// writeCostTable 写一份真实磁盘价格表文件（非 mock）。
func writeCostTable(t *testing.T) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "models.json")
	body := `{
  "version": "test-2026-12-12",
  "updated_at": "2026-12-12T00:00:00Z",
  "usd_cny_rate": 7.2,
  "usd_cny_rate_source": "测试用",
  "models": { "MiniMax-M2.7-highspeed": { "input_usd_per_mtok": 3, "output_usd_per_mtok": 12 } }
}`
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		t.Fatalf("写价格表失败：%v", err)
	}
	return path
}

// 真链路：回合用量 → RecordTurnCost（真价格表算钱）→ 真 SQLite 账本 → 项目日/月聚合。
func TestRecordTurnCostUsageToLedgerToAggregate(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	if _, err := st.UpsertIssue(ctx, store.IssueInput{
		Ticket: model.Ticket{ID: "1", Title: "成本票", State: "todo", Labels: []string{}, Extra: map[string]any{}},
		Source: "file", ProjectID: "p1",
	}); err != nil {
		t.Fatalf("造工单失败：%v", err)
	}
	tbl, err := pricing.Load(writeCostTable(t))
	if err != nil {
		t.Fatalf("加载价格表失败：%v", err)
	}

	usage := harness.Usage{InputTokens: 1_000_000, OutputTokens: 500_000}
	sum, err := RecordTurnCost(ctx, st, tbl, "file:1", "", "MiniMax-M2.7-highspeed", usage)
	if err != nil {
		t.Fatalf("回合落账失败：%v", err)
	}
	if !approxCost(sum.USD, 9) || !approxCost(sum.CNY, 64.8) {
		t.Fatalf("本回合成本应为 9 USD / 64.8 CNY，得到 %v / %v", sum.USD, sum.CNY)
	}

	// 账本里要留下价格表版本与 token 明细。
	var ver string
	var tin, tout int
	if err := readRaw(t, st).QueryRowContext(ctx,
		"SELECT pricing_version, tokens_in, tokens_out FROM costs WHERE issue_id = ?", "file:1").
		Scan(&ver, &tin, &tout); err != nil {
		t.Fatalf("读回账本失败：%v", err)
	}
	if ver != "test-2026-12-12" || tin != 1_000_000 || tout != 500_000 {
		t.Fatalf("账本明细不对：ver=%q in=%d out=%d", ver, tin, tout)
	}

	now := time.Now().UTC()
	daily, err := st.ProjectDailyCost(ctx, "p1", now)
	if err != nil {
		t.Fatalf("日聚合失败：%v", err)
	}
	monthly, err := st.ProjectMonthlyCost(ctx, "p1", now)
	if err != nil {
		t.Fatalf("月聚合失败：%v", err)
	}
	if !approxCost(daily.USD, 9) || !approxCost(daily.CNY, 64.8) || !approxCost(monthly.USD, 9) {
		t.Fatalf("项目日/月聚合应为 9 USD，得到 日 %v/%v 月 %v", daily.USD, daily.CNY, monthly.USD)
	}
	t.Logf("从用量到账本到聚合：本回合 %v USD/%v CNY；p1 日 %v USD，月 %v USD；版本 %s",
		sum.USD, sum.CNY, daily.USD, monthly.USD, ver)
}

// 缺价时接缝报错且不写 0 元账：账本条数不变。
func TestRecordTurnCostMissingPriceWritesNothing(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	if _, err := st.UpsertIssue(ctx, store.IssueInput{
		Ticket: model.Ticket{ID: "1", Title: "成本票", State: "todo", Labels: []string{}, Extra: map[string]any{}},
		Source: "file", ProjectID: "p1",
	}); err != nil {
		t.Fatalf("造工单失败：%v", err)
	}
	tbl, err := pricing.Load(writeCostTable(t))
	if err != nil {
		t.Fatalf("加载价格表失败：%v", err)
	}
	if _, err := RecordTurnCost(ctx, st, tbl, "file:1", "", "不存在的模型", harness.Usage{InputTokens: 10}); err == nil {
		t.Fatalf("缺价应报错")
	}
	var n int
	if err := readRaw(t, st).QueryRowContext(ctx, "SELECT COUNT(*) FROM costs").Scan(&n); err != nil {
		t.Fatalf("统计账本失败：%v", err)
	}
	if n != 0 {
		t.Fatalf("缺价不应写账，得到 %d 条", n)
	}
}

func approxCost(a, b float64) bool {
	d := a - b
	return d < 1e-9 && d > -1e-9
}
