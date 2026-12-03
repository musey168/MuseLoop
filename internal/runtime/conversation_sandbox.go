package runtime

import (
	"context"
	"fmt"
	"museloop/internal/managedcli"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
)

// ConfigureConversationSandbox adds the durable native HOME/cwd mounts to the
// run's existing sandbox. The owner holds its execution fence while doing
// this, and reruns preparation afterwards. Browser and delivery operations
// subsequently use this same sandbox.
func ConfigureConversationSandbox(ctx context.Context, sandbox Sandbox, root string) error {
	root, err := filepath.Abs(root)
	if err != nil {
		return err
	}
	if err = os.MkdirAll(filepath.Join(root, "ws"), 0700); err != nil {
		return err
	}
	switch sb := unwrapSandbox(sandbox).(type) {
	case *processSandbox:
		return configureProcessConversationSandbox(sb, root)
	case *localSandbox:
		// Nothing to mount: the CLI keeps HOME under root and cwd in root/ws.
		return os.MkdirAll(filepath.Join(root, "home"), 0700)
	default:
		return fmt.Errorf("对话工作区只支持本机无隔离与 native 沙箱")
	}
}

// configureProcessConversationSandbox enables a native process workspace
// (Linux bwrap or macOS seatbelt). On bwrap it binds <root>/home and maps
// <root>/ws onto the run workspace with host paths read-only and the host
// network reachable. On seatbelt macOS lacks mount namespaces, so
// the CLI keeps cwd on the run workspace while seatbelt grants writes only to
// the run workspace, temps, and <root>/home with approval hooks write-protected.
func configureProcessConversationSandbox(s *processSandbox, root string) error {
	if s.driver != "bwrap" && s.driver != "seatbelt" {
		return fmt.Errorf("对话工作区只支持 native 沙箱")
	}
	if err := os.MkdirAll(filepath.Join(root, "home"), 0700); err != nil {
		return err
	}
	s.requirements.ConversationRoot = root
	return nil
}

// Keep security configuration mounted at fixed paths. Anchoring every parent
// directory prevents a native rename of its parent from replacing an ro file.
var conversationGuardFiles = []string{
	"home/.cursor/hooks.json", "home/.gemini/config/hooks.json",
	"home/.kimi-code/config.toml", "home/.config/opencode/opencode.json",
	"home/.config/opencode/plugins/loopforge-approval.js",
	"home/.pi/agent/extensions/loopforge-approval.ts",
	"home/.zcode/cli/config.json",
}

// conversationGuardPaths creates the guarded files under root and returns the
// parent directories to anchor and the files to mount read-only.
func conversationGuardPaths(root string) (parents, files []string, err error) {
	anchors := map[string]bool{}
	for _, rel := range conversationGuardFiles {
		file := filepath.Join(root, filepath.FromSlash(rel))
		for parent := filepath.Dir(file); parent != filepath.Join(root, "home"); parent = filepath.Dir(parent) {
			anchors[parent] = true
		}
		if err := os.MkdirAll(filepath.Dir(file), 0700); err != nil {
			return nil, nil, err
		}
		if _, err := os.Stat(file); os.IsNotExist(err) {
			if err = os.WriteFile(file, []byte("{}"), 0600); err != nil {
				return nil, nil, err
			}
		} else if err != nil {
			return nil, nil, err
		}
		files = append(files, file)
	}
	for parent := range anchors {
		parents = append(parents, parent)
	}
	sort.Strings(parents)
	return parents, files, nil
}

// Reuse an image's CLI when available. Generic workspace images predate native
// conversations, so provision the selected official CLI into this container on
// first use. The native HOME remains separate from installer state.
func resolveNativeConversationBinary(provider string) (string, error) {
	binary := conversationBinary(provider)
	if path := explicitNativeCLIPath(provider); path != "" {
		return path, nil
	}
	if root := strings.TrimSpace(os.Getenv("MUSELOOP_MANAGED_CLI_ROOT")); root != "" {
		if inventory, err := managedcli.ReadInventory(root); err == nil {
			if path, ok := inventory.BinaryFor(provider); ok {
				return path, nil
			}
		}
	}
	path, err := exec.LookPath(binary)
	if err == nil {
		return path, nil
	}
	home, _ := os.UserHomeDir()
	if strings.TrimSpace(home) != "" {
		if candidate := filepath.Join(home, ".local", "bin", binary); fileIsExecutable(candidate) {
			return candidate, nil
		}
	}
	for _, candidate := range []string{"/usr/local/bin/" + binary, "/usr/bin/" + binary} {
		if fileIsExecutable(candidate) {
			return candidate, nil
		}
	}
	if onDemand, ok := OnDemandCLIPath(provider); ok {
		return onDemand, nil
	}
	return "", fmt.Errorf("执行机器未安装 CLI %s：%w", provider, err)
}

func ensureConversationCLI(ctx context.Context, sandbox Sandbox, provider, home string) (string, error) {
	switch unwrapSandbox(sandbox).(type) {
	case *processSandbox, *localSandbox:
	default:
		return "", fmt.Errorf("对话工作区只支持本机无隔离与 native 沙箱")
	}
	// A native workspace runs the execution machine's own CLI, matching
	// how the platform mode resolves host binaries.
	return resolveNativeConversationBinary(provider)
}
