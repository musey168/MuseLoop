package runtime

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"agentflow/internal/managedcli"
)

const CLIVersionEvent = "cli.version"

const (
	cliVersionOutputLimit = 8 << 10
	cliVersionTimeout     = 5 * time.Second
	cliVersionNumber      = `[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?(?:\+[A-Za-z0-9.-]+)?`
)

var (
	cliVersionValue = regexp.MustCompile("^" + cliVersionNumber + "$")
	cliVersionLine  = regexp.MustCompile(`(?i)^(?:([a-z][a-z0-9 -]*?)[ /:]+)?(v?` + cliVersionNumber + `)(?:\s+\([^()]+\))?$`)
)

// NormalizeCLIVersion accepts only a version number, without its display prefix.
func NormalizeCLIVersion(value string) string {
	value = strings.TrimPrefix(strings.TrimSpace(value), "v")
	if len(value) <= 80 && cliVersionValue.MatchString(value) {
		return value
	}
	return ""
}

// ObserveCLIVersion reports installation metadata immediately when available,
// then falls back to an isolated probe while the actual invocation is active.
// Invoke the returned cancellation function when the invocation exits.
func ObserveCLIVersion(ctx context.Context, sandbox Sandbox, provider, binary string, report func(version, source string)) context.CancelFunc {
	if !filepath.IsAbs(binary) || ctx.Err() != nil {
		return func() {}
	}
	if _, known := onDemandCLICatalog()[provider]; !known && !IsAgentCLI(provider) {
		return func() {}
	}
	sandbox = unwrapSandbox(sandbox)
	if version, source := cliInstallationVersion(provider, binary); version != "" {
		report(version, source)
		return func() {}
	}
	// Native workspace requirements can be reassigned after its lease ends.
	if native, ok := sandbox.(*processSandbox); ok {
		snapshot := *native
		sandbox = &snapshot
	}
	ctx, cancel := context.WithCancel(ctx)
	go func() {
		native, _ := sandbox.(*processSandbox)
		if version := probeHostCLIVersion(ctx, native, provider, binary); version != "" && ctx.Err() == nil {
			report(version, "version_probe")
		}
	}()
	return cancel
}

func cliInstallationVersion(provider, binary string) (version, source string) {
	if root := strings.TrimSpace(os.Getenv("AGENTFLOW_MANAGED_CLI_ROOT")); root != "" {
		if inventory, err := managedcli.ReadInventory(root); err == nil {
			if install, ok := inventory[provider]; ok && install.Binary == binary {
				if version := NormalizeCLIVersion(install.Version); version != "" {
					return version, "managed_inventory"
				}
			}
		}
	}
	pkgName := onDemandCLICatalog()[provider].Package
	if pkgName == "" {
		return "", ""
	}
	if pin := strings.LastIndex(pkgName, "@"); pin > 0 {
		pkgName = pkgName[:pin]
	}
	resolved, err := filepath.EvalSymlinks(binary)
	if err != nil {
		return "", ""
	}
	for dir, depth := filepath.Dir(resolved), 0; depth < 5; dir, depth = filepath.Dir(dir), depth+1 {
		path := filepath.Join(dir, "package.json")
		info, err := os.Stat(path)
		if err != nil || !info.Mode().IsRegular() || info.Size() > 64<<10 {
			continue
		}
		raw, err := os.ReadFile(path)
		var pkg struct{ Name, Version string }
		if err == nil && json.Unmarshal(raw, &pkg) == nil && pkg.Name == pkgName {
			if version := NormalizeCLIVersion(pkg.Version); version != "" {
				return version, "package_metadata"
			}
		}
	}
	return "", ""
}

func cliVersionFromOutput(provider, output string) string {
	binary := conversationBinary(provider)
	label := strings.ToLower(onDemandCLILabel(provider))
	for line := range strings.SplitSeq(output, "\n") {
		match := cliVersionLine.FindStringSubmatch(strings.TrimSpace(line))
		if len(match) != 3 {
			continue
		}
		prefix := strings.TrimSuffix(strings.ToLower(match[1]), " version")
		switch prefix {
		case "", "version", provider, binary, binary + "-cli", label, label + " cli":
			return NormalizeCLIVersion(match[2])
		}
	}
	return ""
}

func probeHostCLIVersion(ctx context.Context, sandbox *processSandbox, provider, binary string) string {
	ctx, cancel := context.WithTimeout(ctx, cliVersionTimeout)
	defer cancel()
	home, err := os.MkdirTemp("", "loopforge-cli-version-")
	if err != nil {
		return ""
	}
	defer os.RemoveAll(home)
	command := CommandSpec{Argv: []string{binary, "--version"}, WorkingDir: home, OwnProcessGroup: true}
	env := []string{"PATH=" + os.Getenv("PATH"), "HOME=" + home, "TMPDIR=" + home}
	var cmd *exec.Cmd
	if sandbox == nil {
		cmd, err = (&localSandbox{workspace: home}).command(ctx, command, env)
	} else {
		// bwrap mounts its own /tmp. Bind only the disposable probe directory.
		command.privateBinds = []string{home}
		cmd, err = sandbox.command(ctx, command, env)
	}
	if err != nil {
		return ""
	}
	// The sandbox profile and normal command can supply credentials and
	// config paths. The version process only needs PATH and its scratch HOME.
	cmd.Env = upsertEnv(env, "PATH", lookupEnvSlice(cmd.Env, "PATH"))
	return cliVersionFromOutput(provider, runCLIVersionProbe(cmd))
}

type cliVersionOutput struct{ buffer bytes.Buffer }

func (b *cliVersionOutput) Write(p []byte) (int, error) {
	if b.buffer.Len()+len(p) > cliVersionOutputLimit {
		return 0, errors.New("CLI version output too large")
	}
	return b.buffer.Write(p)
}

func runCLIVersionProbe(cmd *exec.Cmd) string {
	var output cliVersionOutput
	cmd.Stdout, cmd.Stderr = &output, &output
	cmd.WaitDelay = 200 * time.Millisecond
	err := cmd.Run()
	if cmd.Process != nil && cmd.Cancel != nil {
		_ = cmd.Cancel()
	}
	if err != nil {
		return ""
	}
	return output.buffer.String()
}
