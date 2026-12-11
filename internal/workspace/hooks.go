// 四个工作区生命周期钩子：建目录后、运行前、运行后、删目录前。
// 契约参考 Sortie internal/workspace/hook.go、hook_env_unix.go（Apache-2.0）：
// 钩子用 sh -c 真跑子进程，靠 MUSELOOP_ 前缀的环境变量传参，非零退出即失败。
package workspace

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// defaultHookTimeout 是未配置超时时的单个钩子上限。
const defaultHookTimeout = 60 * time.Second

// Hooks 是四个生命周期钩子脚本；空串表示该钩子不跑。Timeout 为 0 时用默认值。
type Hooks struct {
	AfterCreate  string
	BeforeRun    string
	AfterRun     string
	BeforeRemove string
	Timeout      time.Duration
}

// workspacePath 是某张票的工作区目录：Root/<工单号>。
func workspacePath(p Params) string {
	return filepath.Join(p.Root, p.IssueID)
}

// hookEnv 构造钩子子进程的环境：继承父进程环境，但先剔除同名 MUSELOOP_ 变量再注入本次值，
// 保证钩子拿到的是引擎给的值而不是外层残留。
func hookEnv(p Params, wsPath string) []string {
	attempt := p.Attempt
	if attempt < 0 {
		attempt = 0
	}
	vars := map[string]string{
		"MUSELOOP_ISSUE_ID":         p.IssueID,
		"MUSELOOP_ISSUE_IDENTIFIER": p.Identifier,
		"MUSELOOP_ISSUE_TITLE":      p.Title,
		"MUSELOOP_WORKSPACE":        wsPath,
		"MUSELOOP_ATTEMPT":          strconv.Itoa(attempt),
		"MUSELOOP_REPO_URL":         p.RepoURL,
		"MUSELOOP_REPO_PATH":        p.RepoPath,
	}
	env := make([]string, 0, len(os.Environ())+len(vars))
	for _, kv := range os.Environ() {
		k, _, _ := strings.Cut(kv, "=")
		if strings.HasPrefix(k, "MUSELOOP_") {
			continue
		}
		env = append(env, kv)
	}
	for k, v := range vars {
		env = append(env, k+"="+v)
	}
	return env
}

// runHook 在工作区目录里用 sh -c 执行一个钩子。脚本为空直接跳过。
// 非零退出、启动失败、超时都返回中文错误（标识符 hook 名保留英文）。
func runHook(ctx context.Context, name, script, dir string, env []string, timeout time.Duration) error {
	if strings.TrimSpace(script) == "" {
		return nil
	}
	if timeout <= 0 {
		timeout = defaultHookTimeout
	}
	hookCtx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()

	cmd := exec.CommandContext(hookCtx, "sh", "-c", script)
	cmd.Dir = dir
	cmd.Env = env
	out, err := cmd.CombinedOutput()
	output := strings.TrimSpace(string(out))
	if err != nil {
		if hookCtx.Err() == context.DeadlineExceeded {
			return fmt.Errorf("钩子 %s 超时（%s）已中止本次运行", name, timeout)
		}
		if output != "" {
			return fmt.Errorf("钩子 %s 失败已中止本次运行：%w（输出：%s）", name, err, output)
		}
		return fmt.Errorf("钩子 %s 失败已中止本次运行：%w", name, err)
	}
	return nil
}

// BeforeRun 跑 before_run 钩子；失败即中止本次运行。
func BeforeRun(ctx context.Context, p Params) error {
	if err := validate(p); err != nil {
		return err
	}
	wsPath := workspacePath(p)
	if err := runHook(ctx, "before_run", p.Hooks.BeforeRun, wsPath, hookEnv(p, wsPath), p.Hooks.Timeout); err != nil {
		return fmt.Errorf("工单 %s：%w", p.IssueID, err)
	}
	return nil
}

// AfterRun 跑 after_run 钩子；失败即中止本次运行。
func AfterRun(ctx context.Context, p Params) error {
	if err := validate(p); err != nil {
		return err
	}
	wsPath := workspacePath(p)
	if err := runHook(ctx, "after_run", p.Hooks.AfterRun, wsPath, hookEnv(p, wsPath), p.Hooks.Timeout); err != nil {
		return fmt.Errorf("工单 %s：%w", p.IssueID, err)
	}
	return nil
}

// Remove 先跑 before_remove 钩子，成功后才删除 worktree 与目录；钩子失败则不删。
// 目录不存在时视为已清理，直接返回。
func Remove(ctx context.Context, p Params) error {
	if err := validate(p); err != nil {
		return err
	}
	wsPath := workspacePath(p)
	if _, err := os.Stat(wsPath); os.IsNotExist(err) {
		return nil
	} else if err != nil {
		return fmt.Errorf("检查工作区目录 %q 失败：%w", wsPath, err)
	}
	if err := runHook(ctx, "before_remove", p.Hooks.BeforeRemove, wsPath, hookEnv(p, wsPath), p.Hooks.Timeout); err != nil {
		return fmt.Errorf("工单 %s：%w", p.IssueID, err)
	}
	return removeWorktree(ctx, p.RepoPath, wsPath)
}
