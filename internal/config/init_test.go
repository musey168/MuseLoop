package config

import (
	"os"
	"path/filepath"
	"regexp"
	"testing"
)

func TestWriteSkeletonsCreatesValidFiles(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, ".museloop", "config.yaml")
	repo := filepath.Join(dir, "museloop.yaml")

	res, err := WriteSkeletons(user, repo)
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if len(res) != 2 || !res[0].Created || !res[1].Created {
		t.Fatalf("两份骨架都应新建，得到：%+v", res)
	}

	cfg, err := Load(user, repo)
	if err != nil {
		t.Fatalf("生成的骨架应能通过校验，得到：%v", err)
	}
	if cfg.MaxConcurrentAgents != 10 || cfg.Harness != "codex" {
		t.Errorf("骨架默认值不对：%+v", cfg)
	}

	// 骨架不得预置任何密钥。
	secret := regexp.MustCompile(`sk-[A-Za-z0-9]|ghp_[A-Za-z0-9]|glpat-[A-Za-z0-9]|API_KEY=`)
	for _, p := range []string{user, repo} {
		body, _ := os.ReadFile(p)
		if secret.Match(body) {
			t.Errorf("%s 里出现了疑似密钥：%s", p, body)
		}
	}

	// 仓库骨架应把「要填什么」列出来。
	repoBody, _ := os.ReadFile(repo)
	if !regexp.MustCompile("任务源").Match(repoBody) {
		t.Errorf("仓库骨架应提示要填任务源，得到：%s", repoBody)
	}
}

func TestWriteSkeletonsSkipsExisting(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, ".museloop", "config.yaml")
	repo := filepath.Join(dir, "museloop.yaml")
	if err := os.MkdirAll(filepath.Dir(user), 0o755); err != nil {
		t.Fatal(err)
	}
	const custom = "max_concurrent_agents: 3\n"
	if err := os.WriteFile(user, []byte(custom), 0o644); err != nil {
		t.Fatal(err)
	}

	res, err := WriteSkeletons(user, repo)
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if len(res) != 2 || res[0].Created || !res[1].Created {
		t.Fatalf("已存在的用户层不应覆盖，得到：%+v", res)
	}
	body, _ := os.ReadFile(user)
	if string(body) != custom {
		t.Errorf("已存在文件被改写了：%s", body)
	}
}
