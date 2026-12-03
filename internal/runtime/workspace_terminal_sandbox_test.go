package runtime

import (
	"context"
	"crypto/sha256"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"agentflow/internal/domain"
)

func TestWorkspaceTerminalSandboxUsesOverlayAndPrivateCredentials(t *testing.T) {
	workspace := t.TempDir()
	t.Setenv("AGENTFLOW_DATABASE_URL", "server-secret")
	t.Setenv("AGENTFLOW_TEST_SECRET", "another-secret")
	t.Setenv("OPENAI_API_KEY", "host-model-secret")
	bin := filepath.Join(workspace, "tools")
	if err := os.Mkdir(bin, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(bin, "env-tool"), []byte("#!/bin/sh\nprintf '%s' \"$SOP_ENV_MARKER\"\n"), 0o700); err != nil {
		t.Fatal(err)
	}
	sb := &managedSandbox{Sandbox: &localSandbox{workspace: workspace, environment: map[string]string{"PATH": bin + ":" + os.Getenv("PATH"), "SOP_ENV_MARKER": "same-environment"}}, workspace: workspace, credentials: RunCredentials{GitHTTPCredentials: testHTTPSCredentials("run-owned-token"), CodeBuddy: CodeBuddyCredential{APIKey: "not-for-terminal"}}}
	var released atomic.Int32
	var pool TerminalPool
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	const ownerToken = "terminal-owner-fixture"
	opened, err := pool.HandleSandboxWithGit(ctx, sb, "run:1", domain.WorkspaceTerminalRequest{Operation: "open"}, func() { released.Add(1) }, TerminalGitCredentials{HTTPS: testHTTPSCredentials(ownerToken)})
	if err != nil {
		t.Fatal(err)
	}
	defer pool.CloseScope("run:1")
	cancel() // HTTP lifetime must not kill a terminal returned to the browser.
	input := `env-tool > tool-result; printf '%s|%s|%s|%s' "$AGENTFLOW_DATABASE_URL" "$AGENTFLOW_TEST_SECRET" "$OPENAI_API_KEY" "$CODEBUDDY_API_KEY" > leaked; printf 'protocol=https\nhost=github.com\n\n' | git credential fill | python3 -c 'import sys,hashlib; c=dict(l.strip().split("=",1)for l in sys.stdin if "="in l);print(hashlib.sha256(c["password"].encode()).hexdigest())' > git-token` + "\n"
	if _, err := pool.HandleSandbox(context.Background(), nil, "run:1", domain.WorkspaceTerminalRequest{Operation: "input", ID: opened.ID, Data: input}, nil); err != nil {
		t.Fatal(err)
	}
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		body, _ := os.ReadFile(filepath.Join(workspace, "tool-result"))
		token, _ := os.ReadFile(filepath.Join(workspace, "git-token"))
		if string(body) == "same-environment" && strings.TrimSpace(string(token)) == fmt.Sprintf("%x", sha256.Sum256([]byte(ownerToken))) {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if body, _ := os.ReadFile(filepath.Join(workspace, "tool-result")); string(body) != "same-environment" {
		t.Fatalf("sandbox PATH/overlay not active: %q", body)
	}
	if body, _ := os.ReadFile(filepath.Join(workspace, "leaked")); string(body) != "|||" {
		t.Fatalf("host/model environment leaked: %q", body)
	}
	if body, _ := os.ReadFile(filepath.Join(workspace, "git-token")); strings.TrimSpace(string(body)) != fmt.Sprintf("%x", sha256.Sum256([]byte(ownerToken))) {
		t.Fatal("terminal's explicit Git binding was not used")
	}
	pool.CloseScope("run:1")
	pool.CloseScope("run:1")
	if got := released.Load(); got != 1 {
		t.Fatalf("release called %d times", got)
	}
}

func TestWorkspaceTerminalWithoutCredentialsDoesNotBindSandboxGit(t *testing.T) {
	workspace := t.TempDir()
	sb := &managedSandbox{
		Sandbox:     &localSandbox{workspace: workspace},
		workspace:   workspace,
		credentials: RunCredentials{GitHTTPCredentials: testHTTPSCredentials("run-owner-fixture")},
	}
	cmd, home, err := sandboxTerminalCommand(context.Background(), sb)
	if err != nil {
		t.Fatal(err)
	}
	defer removeTerminalHome(home)
	for _, env := range cmd.Env {
		key, value, _ := strings.Cut(env, "=")
		if (key == SessionGatewayEnv || key == GitHostsEnv) && value != "" {
			t.Fatal("terminal inherited the run's Git binding")
		}
	}
}

type unsupportedTerminalSandbox struct{ workspace string }

func (s unsupportedTerminalSandbox) ID() string        { return "unsupported" }
func (s unsupportedTerminalSandbox) Workspace() string { return s.workspace }
func (s unsupportedTerminalSandbox) Exec(context.Context, CommandSpec, EventSink) (string, error) {
	panic("terminal must not fall back to Exec or host")
}
func (s unsupportedTerminalSandbox) Close(context.Context) error { return nil }

func TestWorkspaceTerminalRejectsUnknownDriverWithoutReleasingCaller(t *testing.T) {
	var pool TerminalPool
	var released atomic.Int32
	_, err := pool.HandleSandbox(context.Background(), unsupportedTerminalSandbox{t.TempDir()}, "run:1", domain.WorkspaceTerminalRequest{Operation: "open"}, func() { released.Add(1) })
	if err == nil || !strings.Contains(err.Error(), "不能降级") {
		t.Fatalf("unexpected error %v", err)
	}
	if released.Load() != 0 || pool.HasScope("run:1") {
		t.Fatal("failed open transferred callback/session ownership")
	}
}

func TestWorkspaceEnvironmentIdentityStableAcrossHandlesAndChangesWithEnvironment(t *testing.T) {
	workspace := t.TempDir()
	a := &localSandbox{workspace: workspace, environment: map[string]string{"FLAG": "one"}}
	first, err := SandboxEnvironmentIdentity(context.Background(), a)
	if err != nil {
		t.Fatal(err)
	}
	second, err := SandboxEnvironmentIdentity(context.Background(), &localSandbox{workspace: workspace, environment: map[string]string{"FLAG": "one"}})
	if err != nil {
		t.Fatal(err)
	}
	if first != second {
		t.Fatal("same environment handle changed epoch")
	}
	third, err := SandboxEnvironmentIdentity(context.Background(), &localSandbox{workspace: workspace, environment: map[string]string{"FLAG": "two"}})
	if err != nil {
		t.Fatal(err)
	}
	if third == first {
		t.Fatal("different environment reused preparation epoch")
	}
	if strings.Contains(third, "two") {
		t.Fatal("raw environment leaked into identity")
	}
}

func TestTerminalHomeCleanupDoesNotFollowWorkspaceSymlink(t *testing.T) {
	workspace, outside := t.TempDir(), t.TempDir()
	home, err := EnsureControlDirectory(workspace, "private-home", "terminal-test")
	if err != nil {
		t.Fatal(err)
	}
	outsideHome := filepath.Join(outside, "terminal-test")
	if err := os.Mkdir(outsideHome, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(outsideHome, "keep"), []byte("keep"), 0o600); err != nil {
		t.Fatal(err)
	}
	parent := filepath.Dir(home)
	if err := os.Rename(parent, parent+"-moved"); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(outside, parent); err != nil {
		t.Fatal(err)
	}
	_ = removeTerminalHome(home)
	if data, err := os.ReadFile(filepath.Join(outsideHome, "keep")); err != nil || string(data) != "keep" {
		t.Fatal("terminal cleanup followed a workspace symlink")
	}
}

func TestWorkspaceTerminalSandboxFailedPTYKeepsCallerRelease(t *testing.T) {
	var pool TerminalPool
	var released atomic.Int32
	sandbox := &processSandbox{workspace: t.TempDir(), driver: "seatbelt", binary: filepath.Join(t.TempDir(), "missing-sandbox-launcher")}
	_, err := pool.HandleSandbox(context.Background(), sandbox, "run:1", domain.WorkspaceTerminalRequest{Operation: "open"}, func() { released.Add(1) })
	if err == nil {
		t.Fatal("missing sandbox launcher unexpectedly opened")
	}
	if released.Load() != 0 || pool.HasScope("run:1") {
		t.Fatal("failed PTY took ownership of caller release")
	}
}

// Opt-in integration uses an already-present image and a disposable container.
// It never pulls an image or reuses a run's container.
