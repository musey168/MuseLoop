package config

import (
	"path/filepath"
	"strings"
	"testing"
)

// 预算支持日/周/月三档；全局预算走独立的 global_budget 键，项目预算是 budget。
func TestLoadBudgetWeeklyAndGlobal(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, `global_budget:
  daily_usd: 50
  weekly_usd: 200
  monthly_usd: 600
  daily_tokens: 100000
  weekly_tokens: 500000
  monthly_tokens: 2000000
  warn_percent: 80
budget:
  weekly_usd: 30
  weekly_tokens: 300000
`)
	cfg, err := Load(user, "")
	if err != nil {
		t.Fatalf("加载失败：%v", err)
	}
	if cfg.GlobalBudget.WeeklyUSD != 200 || cfg.GlobalBudget.WeeklyTokens != 500000 || cfg.GlobalBudget.WarnPercent != 80 {
		t.Fatalf("全局预算周字段不对：%+v", cfg.GlobalBudget)
	}
	if cfg.Budget.WeeklyUSD != 30 || cfg.Budget.WeeklyTokens != 300000 {
		t.Fatalf("项目预算周字段不对：%+v", cfg.Budget)
	}
}

// 预算里写未知键必须报错并点名，不静默忽略。
func TestLoadBudgetRejectsUnknownKey(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, "global_budget:\n  yearly_usd: 1\n")
	_, err := Load(user, "")
	if err == nil || !strings.Contains(err.Error(), "yearly_usd") {
		t.Fatalf("未知键应报错并点名 yearly_usd，得到 %v", err)
	}
}
