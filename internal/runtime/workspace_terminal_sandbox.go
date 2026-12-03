package runtime

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"

	"agentflow/internal/domain"
)

var terminalGitRelays sync.Map

func terminalBaseEnvironment(home string) []string {
	return []string{"PATH=" + os.Getenv("PATH"), "HOME=" + home, "TERM=xterm-256color", "LANG=C.UTF-8"}
}

// Select the interactive shell inside the sandbox, where installed shells may
// differ from the host. Set the prompt and skip Bash startup files that would
// overwrite it. Bash's Readline provides command/path completion and editable
// history; hosts without Bash retain their own /bin/sh.
const terminalShellLaunch = `if command -v bash >/dev/null 2>&1; then
  SHELL=$(command -v bash)
  PS1='\u@${AGENTFLOW_TERMINAL_HOST:-\h} \w \$ '
  export SHELL PS1
  exec "$SHELL" --noprofile --norc -i
fi
terminal_user=$(id -un 2>/dev/null || printf user)
terminal_host=${AGENTFLOW_TERMINAL_HOST:-$(hostname 2>/dev/null || printf workspace)}
terminal_symbol='$'
[ "$(id -u)" = 0 ] && terminal_symbol='#'
SHELL=/bin/sh
PS1="$terminal_user@$terminal_host "'$PWD'" $terminal_symbol "
export SHELL PS1
exec "$SHELL" -i
`

// sandboxTerminalCommand deliberately supports only concrete platform drivers.
// An unknown Sandbox must fail closed instead of silently opening a host shell.
func sandboxTerminalCommand(ctx context.Context, sandbox Sandbox) (*exec.Cmd, string, error) {
	return sandboxTerminalCommandWithBinding(ctx, sandbox, nil, nil)
}

func sandboxTerminalCommandWithBinding(ctx context.Context, sandbox Sandbox, https map[string]domain.GitHTTPExecutionCredential, bind func(*CommandSpec) error) (*exec.Cmd, string, error) {
	if sandbox == nil {
		return nil, "", fmt.Errorf("工作区执行环境不可用")
	}
	if err := ctx.Err(); err != nil {
		return nil, "", err
	}
	workspace := sandbox.Workspace()
	if info, err := os.Stat(workspace); err != nil || !info.IsDir() {
		return nil, "", fmt.Errorf("工作区不可用")
	}
	random := make([]byte, 16)
	if _, err := rand.Read(random); err != nil {
		return nil, "", err
	}
	home, err := EnsureControlDirectory(workspace, "private-home", "terminal-"+hex.EncodeToString(random))
	if err != nil {
		return nil, "", err
	}
	command := CommandSpec{Argv: []string{"/bin/sh", "-c", terminalShellLaunch}, environment: map[string]string{
		"HOME": home, "TERM": "xterm-256color", "LANG": "C.UTF-8",
		"AGENTFLOW_TERMINAL_ID":   filepath.Base(home),
		"AGENTFLOW_TERMINAL_HOST": sandbox.ID(),
	}}
	cmd, err := sandboxTerminalCommandBound(ctx, sandbox, command, terminalBaseEnvironment(home), https, bind)
	if err != nil {
		_ = removeTerminalHome(home)
		return nil, "", err
	}
	if err := ctx.Err(); err != nil {
		_ = removeTerminalHome(home)
		return nil, "", err
	}
	return cmd, home, nil
}

func sandboxTerminalCommandBound(ctx context.Context, sandbox Sandbox, command CommandSpec, base []string, https map[string]domain.GitHTTPExecutionCredential, bind func(*CommandSpec) error) (*exec.Cmd, error) {
	// Share the run's environment and Git author defaults. Authentication comes
	// from the terminal caller, independently of the shared sandbox credentials.
	credentials := RunCredentials{GitHTTPCredentials: https}
	managed, isManaged := sandbox.(*managedSandbox)
	if isManaged {
		managed.credentialsMu.RLock()
		credentials.GitUserName = managed.credentials.GitUserName
		credentials.GitUserEmail = managed.credentials.GitUserEmail
		managed.credentialsMu.RUnlock()
		sandbox = managed.Sandbox
	}
	if isManaged || len(https) > 0 {
		command.CredentialBindings = []CredentialBinding{BindGit}
		prepared, closeGit, err := prepareRunGitBinding(context.Background(), sandbox, command, credentials)
		if err != nil {
			return nil, err
		}
		credentials.GitHTTPHosts = runGitHosts(credentials)
		command, err = bindCommand(ctx, sandbox, sandbox.Workspace(), prepared, credentials)
		if err != nil {
			closeGit()
			return nil, err
		}
		terminalGitRelays.Store(command.environment["AGENTFLOW_TERMINAL_ID"], closeGit)
	}
	if bind != nil {
		if err := bind(&command); err != nil {
			return nil, err
		}
	}
	switch s := sandbox.(type) {
	case *localSandbox:
		return s.command(context.Background(), command, base)
	case *processSandbox:
		return s.command(context.Background(), command, base)
	default:
		return nil, fmt.Errorf("工作区沙箱不支持交互终端；不能降级为宿主机终端")
	}
}

// SandboxEnvironmentIdentity identifies an execution environment generation.
// Workspace preparation stamps must include this value: installed tools and
// processes do not survive a restart. Values are hashed so configured
// environment secrets never enter receipts.
func SandboxEnvironmentIdentity(ctx context.Context, sandbox Sandbox) (string, error) {
	return ReadSandboxEnvironmentIdentity(ctx, sandbox)
}

// ReadSandboxEnvironmentIdentity inspects an existing execution environment.
// Read-only status/peek paths use it to validate a warm preparation receipt
// while another group member is running.
func ReadSandboxEnvironmentIdentity(ctx context.Context, sandbox Sandbox) (string, error) {
	switch s := sandbox.(type) {
	case *managedSandbox:
		return ReadSandboxEnvironmentIdentity(ctx, s.Sandbox)
	case *localSandbox:
		return filesystemEnvironmentIdentity(s.Workspace(), s.Driver(), s.environment)
	case *processSandbox:
		return filesystemEnvironmentIdentity(s.Workspace(), s.Driver(), s.profile.Environment)
	default:
		return "", fmt.Errorf("unsupported workspace environment identity")
	}
}

func filesystemEnvironmentIdentity(workspace, driver string, environment map[string]string) (string, error) {
	info, err := os.Stat(workspace)
	if err != nil {
		return "", err
	}
	stat, ok := info.Sys().(*syscall.Stat_t)
	if !ok {
		return "", fmt.Errorf("workspace filesystem identity unavailable")
	}
	data, err := json.Marshal(struct {
		Driver       string
		Workspace    string
		Device       uint64
		Inode        uint64
		Environment  map[string]string
		ProcessEpoch string
	}{driver, filepath.Clean(workspace), uint64(stat.Dev), stat.Ino, environment, terminalProcessEnvironmentEpoch()})
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(data)
	return driver + ":" + hex.EncodeToString(sum[:]), nil
}

// Root-scoped deletion prevents a workspace shell from replacing .agentflow or
// private-home with a symlink and turning terminal cleanup into a host deletion.
func removeTerminalHome(home string) error {
	if closeGit, ok := terminalGitRelays.LoadAndDelete(filepath.Base(home)); ok {
		closeGit.(func())()
	}
	if home == "" {
		return nil
	}
	parent := filepath.Dir(home)
	if strings.HasPrefix(filepath.Base(home), "terminal-") && filepath.Base(parent) == "private-home" && filepath.Base(filepath.Dir(parent)) == ".agentflow" {
		workspace := filepath.Dir(filepath.Dir(parent))
		root, err := os.OpenRoot(workspace)
		if err != nil {
			return err
		}
		defer root.Close()
		return root.RemoveAll(filepath.Join(".agentflow", "private-home", filepath.Base(home)))
	}
	// The legacy local terminal creates homes only with this prefix in TempDir.
	tempRoot, err := filepath.Abs(os.TempDir())
	if err != nil {
		return err
	}
	absolute, err := filepath.Abs(home)
	if err != nil {
		return err
	}
	if filepath.Dir(absolute) != tempRoot || !strings.HasPrefix(filepath.Base(absolute), "agentflow-terminal-home-") {
		return fmt.Errorf("invalid terminal home %q", home)
	}
	root, err := os.OpenRoot(tempRoot)
	if err != nil {
		return err
	}
	defer root.Close()
	return root.RemoveAll(filepath.Base(absolute))
}

// Local tool installs may persist on disk, but background services die when
// this execution process restarts. Share one epoch across handles in a process,
// and force preparation to recheck after server/runner restart.
var terminalProcessEnvironmentEpoch = sync.OnceValue(func() string {
	random := make([]byte, 16)
	if _, err := rand.Read(random); err == nil {
		return hex.EncodeToString(random)
	}
	return fmt.Sprintf("%d-%d", os.Getpid(), time.Now().UnixNano())
})
