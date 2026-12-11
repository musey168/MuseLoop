package pricing

import (
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// writeTable 把价格表 JSON 写进临时文件，返回路径（真实磁盘文件，非内存桩）。
func writeTable(t *testing.T, body string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "models.json")
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		t.Fatalf("写价格表失败：%v", err)
	}
	return path
}

func approx(a, b float64) bool { return math.Abs(a-b) < 1e-9 }

// 按价格表算美元与人民币：USD = (in*input + out*output)/1e6，CNY = USD*汇率；版本随结果带出。
func TestPriceComputesUSDAndCNY(t *testing.T) {
	path := writeTable(t, `{
  "version": "2026-12-12",
  "updated_at": "2026-12-12T00:00:00Z",
  "usd_cny_rate": 7.2,
  "usd_cny_rate_source": "测试用",
  "models": { "test-model": { "input_usd_per_mtok": 3, "output_usd_per_mtok": 12 } }
}`)
	tbl, err := Load(path)
	if err != nil {
		t.Fatalf("加载价格表失败：%v", err)
	}
	if tbl.Version() != "2026-12-12" {
		t.Fatalf("版本应为 2026-12-12，得到 %q", tbl.Version())
	}

	// 1,000,000 输入 token = 3 美元；500,000 输出 token = 6 美元；合计 9 美元 = 64.8 人民币。
	usd, cny, err := tbl.Price("test-model", 1_000_000, 500_000)
	if err != nil {
		t.Fatalf("计价失败：%v", err)
	}
	if !approx(usd, 9.0) || !approx(cny, 64.8) {
		t.Fatalf("成本应为 9 USD / 64.8 CNY，得到 %v / %v", usd, cny)
	}
	t.Logf("test-model 1e6 in / 5e5 out => %.4f USD / %.4f CNY（版本 %s）", usd, cny, tbl.Version())
}

// 缺价必须报错，绝不返回 (0,nil) 把成本吞成 0。
func TestPriceMissingModelErrorsNotZero(t *testing.T) {
	path := writeTable(t, `{
  "version": "2026-12-12", "updated_at": "2026-12-12T00:00:00Z",
  "usd_cny_rate": 7.2,
  "models": { "known": { "input_usd_per_mtok": 1, "output_usd_per_mtok": 2 } }
}`)
	tbl, err := Load(path)
	if err != nil {
		t.Fatalf("加载价格表失败：%v", err)
	}
	usd, cny, err := tbl.Price("missing-model", 1000, 1000)
	if err == nil {
		t.Fatalf("缺价应报错，却得到 usd=%v cny=%v", usd, cny)
	}
	if !strings.Contains(err.Error(), "缺少模型") {
		t.Fatalf("缺价错误应点明「缺少模型」，得到 %v", err)
	}
	if usd != 0 || cny != 0 {
		t.Fatalf("缺价时不应返回非零成本，得到 %v / %v", usd, cny)
	}
	t.Logf("缺价错误（非 0 计）：%v", err)
}

// 填了模型却没版本 / 没汇率，必须拒绝加载：否则历史无法复算、人民币口径无依据。
func TestParseRejectsIncompleteTable(t *testing.T) {
	cases := map[string]string{
		"版本未设置": `{"version":"unset","updated_at":"2026-12-12T00:00:00Z","usd_cny_rate":7.2,"models":{"m":{"input_usd_per_mtok":1,"output_usd_per_mtok":2}}}`,
		"缺更新时间": `{"version":"v1","usd_cny_rate":7.2,"models":{"m":{"input_usd_per_mtok":1,"output_usd_per_mtok":2}}}`,
		"缺汇率":   `{"version":"v1","updated_at":"2026-12-12T00:00:00Z","usd_cny_rate":0,"models":{"m":{"input_usd_per_mtok":1,"output_usd_per_mtok":2}}}`,
		"负价":    `{"version":"v1","updated_at":"2026-12-12T00:00:00Z","usd_cny_rate":7.2,"models":{"m":{"input_usd_per_mtok":-1,"output_usd_per_mtok":2}}}`,
	}
	for name, body := range cases {
		if _, err := Parse([]byte(body)); err == nil {
			t.Errorf("%s：应拒绝加载，却通过了", name)
		}
	}
}

// 仓库随带的真实价格表（初始为空）必须能加载，且对任何模型计价都报缺价而非 0。
func TestLoadShippedTableEmpty(t *testing.T) {
	tbl, err := Load(filepath.Join("..", "..", "pricing", "models.json"))
	if err != nil {
		t.Fatalf("加载仓库价格表失败：%v", err)
	}
	if tbl.ModelCount() != 0 {
		t.Fatalf("初始价格表应为空，得到 %d 个模型", tbl.ModelCount())
	}
	if _, _, err := tbl.Price("MiniMax-M2.7-highspeed", 1, 1); err == nil {
		t.Fatalf("空价格表对任何模型都应报缺价，却成功计价")
	} else {
		t.Logf("空价格表缺价报错：%v", err)
	}
}
