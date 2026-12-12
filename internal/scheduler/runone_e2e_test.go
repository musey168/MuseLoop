//go:build e2e

// 真实端到端（#76 + 沙箱外 git 提交回归）：拉起真 codex app-server + 真 MiniMax（模型是真的），
// 把一张带正文的文件型代码票从认领跑到待确认。票面正文是一个可判定的小任务（新建 docs/answer.md），
// 断言 agent 真按票面产出内容、真提交、真 push，并用 PATH 里的假 gh（只伪造 GitHub 平台，不伪造模型）
// 返回固定 PR 号，断言 handoff.pr_number 等于该号。
//
// 工作区与 checkout 都放在 $TMPDIR 之外：workspace-write 默认把 TMPDIR 当可写，放里面测不出
// 「链接 worktree 的 git 目录落在沙箱外、需 writable_roots 才能提交」这个 bug。裸远端放 $TMPDIR
// （沙箱默认可写）以便 agent 的 git push 能落地。
//
// 运行：go test -tags e2e ./internal/scheduler/ -run TestSandboxGitCommitOutsideTmpdir -v -timeout 20m
package scheduler

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/repo"
	"github.com/musey168/museloop/internal/workspace"
)

const e2ePRNumber = 4321
const e2eAnswerMarker = "museloop-e2e-ok"

func TestSandboxGitCommitOutsideTmpdir(t *testing.T) {
	secrets := loadMinimaxEnv(t)
	baseURL, model, wireAPI := secrets["MINIMAX_BASE_URL"], secrets["MINIMAX_MODEL"], secrets["MINIMAX_WIRE_API"]
	if baseURL == "" || model == "" || wireAPI == "" {
		t.Fatalf("凭据文件缺 base_url/model/wire_api")
	}
	codexPath := os.Getenv("MUSELOOP_CODEX")
	if codexPath == "" {
		p, err := exec.LookPath("codex")
		if err != nil {
			t.Skip("PATH 里没有 codex，跳过")
		}
		codexPath = p
	}

	repoDir, remote := setupOffTmpRepo(t)
	base := filepath.Dir(repoDir)
	tasksDir := filepath.Join(base, "tasks")
	if err := os.MkdirAll(tasksDir, 0o755); err != nil {
		t.Fatal(err)
	}
	writeE2ETask(t, tasksDir, "76", "写一个答案文件",
		"新建 docs/answer.md，文件内容只有一行："+e2eAnswerMarker+"（一字不差，不要多余字符）。", remote)
	wsRoot := filepath.Join(base, "ws")
	t.Logf("实验根目录（$TMPDIR 之外）：%s；裸远端（TMPDIR 内）：%s", base, remote)

	// 假 gh：只伪造 GitHub 平台返回固定 PR 号，模型与 codex 都是真的。
	ghDir := writeFakeGh(t, e2ePRNumber)
	t.Setenv("PATH", ghDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	ctx := context.Background()
	st := openStore(t)
	loc, err := repo.Load(ctx, []repo.Spec{{Path: repoDir}}, nil)
	if err != nil {
		t.Fatalf("加载仓库定位失败：%v", err)
	}

	providerCfg := fmt.Sprintf(`model_providers.minimax={name="minimax",base_url="%s",wire_api="%s",env_key="MINIMAX_API_KEY"}`, baseURL, wireAPI)
	args := []string{
		"-c", `model_provider="minimax"`,
		"-c", `model="` + model + `"`,
		"-c", providerCfg,
	}
	env := []string{"MINIMAX_API_KEY=" + secrets["MINIMAX_API_KEY"]}

	cfg := RunOneConfig{
		Store:         st,
		Locator:       loc,
		TasksDir:      tasksDir,
		WorkspaceRoot: wsRoot,
		Provider: workspace.CodexProvider{
			Name: "minimax", BaseURL: baseURL, Model: model, WireAPI: wireAPI, EnvKey: "MINIMAX_API_KEY",
		},
		Holder:    "e2e",
		LeaseTTL:  time.Minute,
		NewDriver: CodexFactory(codexPath, env, args, st),
	}

	runCtx, cancel := context.WithTimeout(ctx, 12*time.Minute)
	defer cancel()
	res, err := RunOne(runCtx, cfg)
	if err != nil {
		t.Fatalf("RunOne 失败：%v", err)
	}
	t.Logf("工单=%s 线程=%s 工作区=%s 分支=%s 交接=%+v",
		res.IssueID, res.ThreadID, res.Workspace.Path, res.Workspace.Branch, res.Handoff)

	// ① agent 按票面产出内容（工作区里能看到）。
	answer, err := os.ReadFile(filepath.Join(res.Workspace.Path, "docs", "answer.md"))
	if err != nil {
		t.Fatalf("agent 未按票面在 docs/answer.md 产出内容：%v", err)
	}
	if !strings.Contains(string(answer), e2eAnswerMarker) {
		t.Errorf("docs/answer.md 内容应含 %q，实际：%q", e2eAnswerMarker, string(answer))
	}

	// ② 真实提交落在该票自己的分支上（沙箱外 worktree 的 git 提交未被拒）。
	branchContent := runGit(t, repoDir, "show", res.Workspace.Branch+":docs/answer.md")
	if !strings.Contains(branchContent, e2eAnswerMarker) {
		t.Errorf("分支 %s 上未见 answer.md 内容，git 提交可能被沙箱拒绝", res.Workspace.Branch)
	}

	// ③ 分支被 push 到远端（裸仓库里能查到该分支）。
	if branchList := runGit(t, remote, "branch", "--list", res.Workspace.Branch); !strings.Contains(branchList, res.Workspace.Branch) {
		t.Errorf("远端未见分支 %s，push 未落地：%q", res.Workspace.Branch, branchList)
	}

	// ④ 交接读到假 gh 返回的真实 PR 号（不是票号 76）。
	if got := fmt.Sprint(res.Handoff.PRNumber); got != fmt.Sprint(e2ePRNumber) {
		t.Errorf("handoff.pr_number = %v，应等于假 gh 返回的 %d", res.Handoff.PRNumber, e2ePRNumber)
	}
	if fmt.Sprint(res.Handoff.PRNumber) == "76" {
		t.Error("不许再拿票号冒充 PR 号")
	}

	// ⑤ 票进入待确认状态。
	gi, err := st.GetIssue(ctx, "file:76")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	t.Logf("工单 file:76 状态=%s", gi.Status)
	if gi.Status != "waiting_human" {
		t.Fatalf("票状态应为 waiting_human，得到 %q", gi.Status)
	}
}
