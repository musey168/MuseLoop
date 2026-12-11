package workspace

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func testProvider() CodexProvider {
	return CodexProvider{
		Name:    "minimax",
		BaseURL: "https://api.minimaxi.com/v1",
		Model:   "MiniMax-M2.7-highspeed",
		WireAPI: "responses",
		EnvKey:  "MINIMAX_API_KEY",
	}
}

// 私有 home 落在工作区内部，config.toml 预置 provider 与 trust_level=untrusted，且不写密钥真值。
func TestCreateCodexHomeWritesUntrustedPreset(t *testing.T) {
	t.Setenv("HOME", t.TempDir()) // 用户目录没有 auth.json，走 env 方案
	ws := t.TempDir()

	home, err := CreateCodexHome(ws, testProvider())
	if err != nil {
		t.Fatalf("CreateCodexHome 失败：%v", err)
	}
	if want := CodexHomePath(ws); home != want {
		t.Fatalf("私有 home 路径应为 %q，得到 %q", want, home)
	}
	if !strings.HasPrefix(home, ws+string(os.PathSeparator)) {
		t.Fatalf("私有 home 必须在工作区内部：ws=%q home=%q", ws, home)
	}

	cfg, err := os.ReadFile(filepath.Join(home, "config.toml"))
	if err != nil {
		t.Fatalf("读私有 config.toml 失败：%v", err)
	}
	real, err := filepath.EvalSymlinks(ws)
	if err != nil {
		t.Fatalf("解析工作区真实路径失败：%v", err)
	}
	for _, want := range []string{
		`model_provider = "minimax"`,
		`model = "MiniMax-M2.7-highspeed"`,
		"[model_providers.minimax]",
		`base_url = "https://api.minimaxi.com/v1"`,
		`wire_api = "responses"`,
		`env_key = "MINIMAX_API_KEY"`,
		`[projects."` + real + `"]`,
		`trust_level = "untrusted"`,
	} {
		if !strings.Contains(string(cfg), want) {
			t.Fatalf("config.toml 缺 %q\n实际内容：\n%s", want, cfg)
		}
	}
	// 密钥真值不允许出现（这里只写 env_key 名）。
	if strings.Contains(string(cfg), "MINIMAX_API_KEY=") {
		t.Fatalf("config.toml 不应出现密钥真值：\n%s", cfg)
	}
	// 没有 auth.json 来源时不拷入。
	if _, err := os.Stat(filepath.Join(home, "auth.json")); !os.IsNotExist(err) {
		t.Fatalf("用户目录没有 auth.json，私有 home 不应有 auth.json（err=%v）", err)
	}
}

// 用户存在 ~/.codex/auth.json 时，拷一份进私有 home，权限 0600。
func TestCreateCodexHomeCopiesAuthWhenPresent(t *testing.T) {
	userHome := t.TempDir()
	t.Setenv("HOME", userHome)
	if err := os.MkdirAll(filepath.Join(userHome, ".codex"), 0o700); err != nil {
		t.Fatalf("建用户 .codex 失败：%v", err)
	}
	want := []byte(`{"token":"copied"}`)
	if err := os.WriteFile(filepath.Join(userHome, ".codex", "auth.json"), want, 0o600); err != nil {
		t.Fatalf("写用户 auth.json 失败：%v", err)
	}

	home, err := CreateCodexHome(t.TempDir(), testProvider())
	if err != nil {
		t.Fatalf("CreateCodexHome 失败：%v", err)
	}
	got, err := os.ReadFile(filepath.Join(home, "auth.json"))
	if err != nil {
		t.Fatalf("私有 home 未拷到 auth.json：%v", err)
	}
	if !bytes.Equal(got, want) {
		t.Fatalf("auth.json 内容不符：%q", got)
	}
	fi, err := os.Stat(filepath.Join(home, "auth.json"))
	if err != nil {
		t.Fatalf("stat auth.json 失败：%v", err)
	}
	if perm := fi.Mode().Perm(); perm != 0o600 {
		t.Fatalf("auth.json 权限应为 0600，得到 %o", perm)
	}
}

// 复用一个已存在的私有 home 时，不要覆盖 codex 已写过的 config.toml。
func TestCreateCodexHomeKeepsExistingConfig(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	ws := t.TempDir()
	home := CodexHomePath(ws)
	if err := os.MkdirAll(home, 0o700); err != nil {
		t.Fatalf("建私有 home 失败：%v", err)
	}
	sentinel := []byte("# codex 已写过的内容\n")
	if err := os.WriteFile(filepath.Join(home, "config.toml"), sentinel, 0o600); err != nil {
		t.Fatalf("写占位 config.toml 失败：%v", err)
	}

	if _, err := CreateCodexHome(ws, testProvider()); err != nil {
		t.Fatalf("CreateCodexHome 失败：%v", err)
	}
	got, err := os.ReadFile(filepath.Join(home, "config.toml"))
	if err != nil {
		t.Fatalf("读 config.toml 失败：%v", err)
	}
	if !bytes.Equal(got, sentinel) {
		t.Fatalf("复用时应保留原 config.toml，实际被覆盖为：\n%s", got)
	}
}

// 工作区路径为空要尽早报错（私有 home 必须落在工作区内）。
func TestCreateCodexHomeRejectsEmptyWorkspace(t *testing.T) {
	if _, err := CreateCodexHome("", testProvider()); err == nil {
		t.Fatal("空工作区路径应报错")
	}
}

// provider 字段不全要尽早报错，避免写出残缺 config.toml。
func TestCreateCodexHomeRejectsIncompleteProvider(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	if _, err := CreateCodexHome(t.TempDir(), CodexProvider{Name: "minimax"}); err == nil {
		t.Fatal("provider 字段不全应报错")
	}
}
