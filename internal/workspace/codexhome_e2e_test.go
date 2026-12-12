//go:build e2e

// 真实端到端：#74 私有 CODEX_HOME 全链路——真建 git worktree、真建私有 home、
// 真 codex app-server + 真 MiniMax 跑一回合，验证用户级 ~/.codex 不新增项目条目，
// 且删工作区后私有 home 一起消失。
// 运行：go test -tags e2e ./internal/workspace/ -run TestCodexHomeE2E -v -timeout 10m
package workspace

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/harness/codex"
	"github.com/musey168/museloop/internal/store"
)

func loadMinimaxEnv(t *testing.T) map[string]string {
	t.Helper()
	path := os.Getenv("MUSELOOP_MINIMAX_ENV")
	if path == "" {
		path = "/Users/csb/code.noindex/museloop/.secrets/minimax.env"
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Skipf("缺少 MiniMax 凭据文件 %s（真实 e2e 需要真模型）：%v", path, err)
	}
	env := map[string]string{}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") || !strings.Contains(line, "=") {
			continue
		}
		k, v, _ := strings.Cut(line, "=")
		env[strings.TrimSpace(k)] = strings.TrimSpace(v)
	}
	if env["MINIMAX_API_KEY"] == "" {
		t.Skip("凭据文件里没有 MINIMAX_API_KEY，跳过真实 e2e")
	}
	return env
}

// initGitRepo 在 dir 里建一个带初始提交的临时 git 仓库，供 workspace.Create 建 worktree。
func initGitRepo(t *testing.T, dir string) {
	t.Helper()
	runGit := func(args ...string) {
		cmd := exec.Command("git", append([]string{"-C", dir}, args...)...)
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v 失败：%v（%s）", args, err, out)
		}
	}
	runGit("init", "-q")
	runGit("config", "user.email", "e2e@museloop.local")
	runGit("config", "user.name", "museloop e2e")
	if err := os.WriteFile(filepath.Join(dir, "README.md"), []byte("museloop e2e\n"), 0o644); err != nil {
		t.Fatalf("写 README 失败：%v", err)
	}
	runGit("add", "-A")
	runGit("commit", "-qm", "init")
}

// projectKeys 返回 ~/.codex/config.toml 里所有 [projects.*] 表头行，用于前后比对。
func projectKeys(t *testing.T, path string) []string {
	t.Helper()
	data, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		t.Fatalf("读 %s 失败：%v", path, err)
	}
	var keys []string
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[projects.") {
			keys = append(keys, line)
		}
	}
	return keys
}

func TestCodexHomeE2E(t *testing.T) {
	secrets := loadMinimaxEnv(t)
	codexPath := os.Getenv("MUSELOOP_CODEX")
	if codexPath == "" {
		p, err := exec.LookPath("codex")
		if err != nil {
			t.Skip("PATH 里没有 codex，跳过真实 e2e")
		}
		codexPath = p
	}

	// 真实 git 仓库 + 真实 worktree，让 worktree 的 cwd 落在 git 仓库内（codex 会据此记账项目信任）。
	repo := t.TempDir()
	initGitRepo(t, repo)
	wsRoot := t.TempDir()

	ctx := context.Background()
	st, err := store.Open(ctx, filepath.Join(t.TempDir(), "musey.db"))
	if err != nil {
		t.Fatalf("打开 store 失败：%v", err)
	}
	defer st.Close()
	if err := st.Migrate(ctx); err != nil {
		t.Fatalf("store 迁移失败：%v", err)
	}

	params := Params{Root: wsRoot, IssueID: "74", Title: "private home e2e", RepoPath: repo}
	ws, err := Create(ctx, st, params)
	if err != nil {
		t.Fatalf("建工作区失败：%v", err)
	}
	wsPath := ws.Path
	realWs, err := filepath.EvalSymlinks(wsPath)
	if err != nil {
		t.Fatalf("解析工作区真实路径失败：%v", err)
	}
	t.Logf("工作区：%s（真实路径 %s）", wsPath, realWs)

	// ① 每工作区一份私有配置目录，位于工作区内部。
	provider := CodexProvider{
		Name:    "minimax",
		BaseURL: secrets["MINIMAX_BASE_URL"],
		Model:   secrets["MINIMAX_MODEL"],
		WireAPI: secrets["MINIMAX_WIRE_API"],
		EnvKey:  "MINIMAX_API_KEY",
	}
	home, err := CreateCodexHome(wsPath, provider)
	if err != nil {
		t.Fatalf("建私有 CODEX_HOME 失败：%v", err)
	}
	if !strings.HasPrefix(home, wsPath+string(os.PathSeparator)) {
		t.Fatalf("私有 home 必须在工作区内部：ws=%q home=%q", wsPath, home)
	}
	t.Logf("验收①：私有 CODEX_HOME = %s（在工作区 %s 内部）", home, wsPath)

	// ② 预置项目不受信任。
	cfg, err := os.ReadFile(filepath.Join(home, "config.toml"))
	if err != nil {
		t.Fatalf("读私有 config.toml 失败：%v", err)
	}
	wantTrust := `[projects."` + realWs + `"]` + "\ntrust_level = \"untrusted\""
	if !strings.Contains(string(cfg), wantTrust) {
		t.Fatalf("私有 config.toml 未预置 untrusted：\n%s", cfg)
	}
	t.Logf("验收②：config.toml 已预置 [projects.%q] trust_level=untrusted", realWs)

	// ④ 记录跑之前 ~/.codex/config.toml 的项目条目，跑完比对。
	userCfg := filepath.Join(os.Getenv("HOME"), ".codex", "config.toml")
	before := projectKeys(t, userCfg)
	t.Logf("验收④：跑之前 ~/.codex 项目条目数 = %d", len(before))

	// 真跑一轮 app-server。provider 全在私有 config.toml，不再用 -c 覆盖；密钥走环境变量。
	drv := codex.New(codex.Options{
		Path:      codexPath,
		CodexHome: home,
		Env:       []string{"MINIMAX_API_KEY=" + secrets["MINIMAX_API_KEY"]},
		Attempt:   1,
		Sessions:  st,
	})
	startCtx, cancel := context.WithTimeout(ctx, 90*time.Second)
	if err := drv.Start(startCtx); err != nil {
		cancel()
		t.Fatalf("启动 codex app-server 失败：%v", err)
	}
	cancel()

	thread, err := drv.OpenThread(ctx, harness.OpenThreadParams{IssueID: "github:musey168/museloop#74", WorkspacePath: wsPath})
	if err != nil {
		t.Fatalf("开线程失败：%v", err)
	}
	turnCtx, turnCancel := context.WithTimeout(ctx, 180*time.Second)
	res, err := drv.RunTurn(turnCtx, thread, harness.RunTurnParams{Prompt: "只回答一个词：好。"})
	turnCancel()
	if err != nil {
		t.Fatalf("跑回合失败：%v", err)
	}
	if res.ExitReason != harness.ExitCompleted || res.Usage.InputTokens <= 0 {
		t.Fatalf("回合未正常完成：exit=%q usage=%+v", res.ExitReason, res.Usage)
	}
	t.Logf("真跑一回合完成：exit=%s 用量 in=%d out=%d", res.ExitReason, res.Usage.InputTokens, res.Usage.OutputTokens)

	if err := drv.Close(ctx); err != nil {
		t.Fatalf("关闭 app-server 失败：%v", err)
	}

	// 私有 home 里应有 codex 写下的运行期产物（rollout 等），证明 codex 真把私有 home 当 CODEX_HOME 用。
	var runtimeFiles []string
	_ = filepath.Walk(home, func(path string, info os.FileInfo, err error) error {
		if err == nil && !info.IsDir() && filepath.Base(path) != "config.toml" {
			runtimeFiles = append(runtimeFiles, strings.TrimPrefix(path, home+string(os.PathSeparator)))
		}
		return nil
	})
	if len(runtimeFiles) == 0 {
		t.Fatalf("私有 home 里没有 codex 运行期产物，可能没走私有 CODEX_HOME：%v", runtimeFiles)
	}
	t.Logf("私有 home 运行期产物 %d 个（示例：%s）", len(runtimeFiles), runtimeFiles[0])

	// 跑完一轮后，私有 config.toml 仍应保持 untrusted——证明预置生效、codex 没把它改成 trusted。
	cfgAfter, err := os.ReadFile(filepath.Join(home, "config.toml"))
	if err != nil {
		t.Fatalf("跑完读私有 config.toml 失败：%v", err)
	}
	if !strings.Contains(string(cfgAfter), "trust_level = \"untrusted\"") || strings.Contains(string(cfgAfter), "\"trusted\"") {
		t.Fatalf("跑完后私有 config.toml 的信任级别被改动：\n%s", cfgAfter)
	}
	t.Log("验收②：跑完一轮后私有 config.toml 仍为 trust_level=untrusted（codex 未翻成 trusted）")

	after := projectKeys(t, userCfg)
	if strings.Contains(strings.Join(after, "\n"), realWs) {
		t.Fatalf("用户级 ~/.codex/config.toml 出现工作区项目条目 %q：%v", realWs, after)
	}
	if len(after) != len(before) {
		t.Fatalf("用户级 ~/.codex 项目条目数变化：前 %d 后 %d\n前：%v\n后：%v", len(before), len(after), before, after)
	}
	t.Logf("验收④：跑之后 ~/.codex 项目条目数 = %d（无新增，且不含 %q）", len(after), realWs)

	// ⑤ 删工作区，私有 home 一起消失。
	if err := Remove(ctx, params); err != nil {
		t.Fatalf("删工作区失败：%v", err)
	}
	if _, err := os.Stat(home); !os.IsNotExist(err) {
		t.Fatalf("删工作区后私有 home 仍存在：%s（err=%v）", home, err)
	}
	if _, err := os.Stat(wsPath); !os.IsNotExist(err) {
		t.Fatalf("删工作区后工作区目录仍存在：%s（err=%v）", wsPath, err)
	}
	t.Logf("验收⑤：删工作区后，工作区目录与私有 home 均已消失（home=%s）", home)
}
