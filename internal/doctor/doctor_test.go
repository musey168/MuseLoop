package doctor

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeFile(t *testing.T, path, body string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func findCheck(checks []Check, name string) (Check, bool) {
	for _, c := range checks {
		if c.Name == name {
			return c, true
		}
	}
	return Check{}, false
}

func TestRunCoversAllRequiredChecks(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, ".museloop", "config.yaml")
	repo := filepath.Join(dir, "museloop.yaml")
	writeFile(t, user, "max_concurrent_agents: 4\n")

	checks := Run(user, repo)
	for _, name := range []string{"codex 版本", "codex 登录态", "git", "配置合法性", "磁盘余量", "内存余量"} {
		if _, ok := findCheck(checks, name); !ok {
			t.Errorf("缺少体检项：%s（实际：%v）", name, names(checks))
		}
	}
}

func TestRunFlagsBadConfigKey(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, ".museloop", "config.yaml")
	repo := filepath.Join(dir, "museloop.yaml")
	writeFile(t, user, "addr: 0.0.0.0:7878\n")

	checks := Run(user, repo)
	c, ok := findCheck(checks, "配置合法性")
	if !ok {
		t.Fatalf("缺少配置合法性检查：%v", names(checks))
	}
	if c.Level != Fail {
		t.Errorf("坏配置应判失败，得到 %s：%s", c.Level, c.Detail)
	}
	if !strings.Contains(c.Detail, "addr") {
		t.Errorf("应指出出错的键 addr，得到：%s", c.Detail)
	}
}

func names(checks []Check) []string {
	out := make([]string, len(checks))
	for i, c := range checks {
		out[i] = c.Name
	}
	return out
}
