package runtime

import (
	"context"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"agentflow/internal/domain"
)

func TestSharedWorkspaceGitHelpersReadOnly(t *testing.T) {
	driver := domain.SandboxDriverNative
	if !NativeSandboxAvailable(driver) {
		t.Skip("native sandbox unavailable")
	}
	root := t.TempDir()
	t.Setenv("HOME", filepath.Join(root, "home"))
	t.Setenv("XDG_CACHE_HOME", "")
	toolsRoot, err := os.UserCacheDir()
	if err != nil {
		t.Fatal(err)
	}
	testSharedWorkspaceGitHelpers(t, driver, root, "127.0.0.1", "127.0.0.1:0", toolsRoot)
}

func testSharedWorkspaceGitHelpers(t *testing.T, driver, root, host, listen, toolsRoot string) {
	t.Helper()
	listener, err := net.Listen("tcp", listen)
	if err != nil {
		t.Fatal(err)
	}
	_, port, err := net.SplitHostPort(listener.Addr().String())
	if err != nil {
		listener.Close()
		t.Fatal(err)
	}
	authority := net.JoinHostPort(host, port)
	origin := "http://" + authority
	tokens := map[string]string{"alice": "alice-fixture-value", "bob": "bob-fixture-value"}
	var mu sync.Mutex
	var seen []string
	server := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if speaker, ok := strings.CutPrefix(r.URL.Path, "/relay/"); ok {
			var call struct {
				Method string            `json:"method"`
				Params map[string]string `json:"params"`
			}
			if err := json.NewDecoder(r.Body).Decode(&call); err != nil || call.Method != gitCredentialMethod {
				http.Error(w, "invalid test request", http.StatusBadRequest)
				return
			}
			reply := gitCredentialReply{}
			if token := tokens[speaker]; token != "" && call.Params["protocol"] == "http" && call.Params["host"] == authority {
				reply = gitCredentialReply{Username: speaker, Password: token}
			}
			_ = json.NewEncoder(w).Encode(map[string]any{"jsonrpc": "2.0", "id": 1, "result": reply})
			return
		}
		if r.URL.Path != "/repo.git/info/refs" {
			http.NotFound(w, r)
			return
		}
		user, token, ok := r.BasicAuth()
		if !ok || tokens[user] == "" || tokens[user] != token {
			w.Header().Set("WWW-Authenticate", `Basic realm="Git fixture"`)
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		mu.Lock()
		seen = append(seen, user)
		mu.Unlock()
		w.Header().Set("Content-Type", "text/plain")
		_, _ = w.Write([]byte("0123456789012345678901234567890123456789\trefs/heads/main\n"))
	}))
	server.Listener.Close()
	server.Listener = listener
	server.Start()
	t.Cleanup(server.Close)

	workspace := filepath.Join(root, "workspace")
	sb, err := OpenRemoteSandbox(t.Context(), "shared-git-"+filepath.Base(root), workspace, domain.SandboxProfile{Driver: driver}, SandboxRequirements{})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		if err := sb.Close(ctx); err != nil {
			t.Errorf("close shared workspace: %v", err)
		}
	})
	if out, err := sb.Exec(t.Context(), CommandSpec{Argv: []string{"sh", "-ec", `git init -q && printf ready > shared-marker && printf live > /tmp/shared-git-state`}}, nil); err != nil {
		t.Fatalf("start shared workspace: %v (%s)", err, out)
	}
	const readOnlyProbe = `test "$(cat shared-marker)" = ready
git_exec=$(git --exec-path)
case "$git_exec" in "$1"/*) ;; *) exit 11 ;; esac
if touch "$git_exec/workspace-write-probe" 2>/dev/null; then exit 12; fi
if touch "${AGENTFLOW_WORKSPACE_GIT_BINS%%:*}/workspace-write-probe" 2>/dev/null; then exit 13; fi
git submodule status
exec git ls-remote -- "$2"`
	for _, speaker := range []string{"alice", "bob", "viewer"} {
		credentials := RunCredentials{}
		argv := []string{"git", "ls-remote", "--", origin + "/repo.git"}
		if speaker != "viewer" {
			credentials.GitHTTPHosts = map[string]string{origin: "other"}
			argv = []string{"sh", "-ec", readOnlyProbe, "git-tools", toolsRoot, origin + "/repo.git", driver}
		}
		command := WithCommandEnvironment(CommandSpec{Argv: argv, CredentialBindings: []CredentialBinding{BindGitWorkspace}}, map[string]string{
			SessionGatewayEnv: origin + "/relay/" + speaker, "GIT_CONFIG_GLOBAL": os.DevNull, "NO_PROXY": "*", "no_proxy": "*",
		})
		out, err := WithSandboxCredentials(sb, credentials).Exec(t.Context(), command, nil)
		if speaker == "viewer" {
			if err == nil {
				t.Fatal("a speaker without a token authenticated to the private repository")
			}
			continue
		}
		if err != nil || !strings.Contains(out, "refs/heads/main") {
			t.Fatalf("%s Git operation with read-only helpers: %v (%s)", speaker, err, out)
		}
	}
	mu.Lock()
	defer mu.Unlock()
	if !slices.Equal(seen, []string{"alice", "bob"}) {
		t.Fatalf("Git used credentials in the wrong turns: %v", seen)
	}
}

func TestNativeScriptWithGitCredentialOnHostWithoutGit(t *testing.T) {
	bin := t.TempDir()
	if err := os.Symlink("/bin/sh", filepath.Join(bin, "sh")); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", bin)
	t.Setenv("HOME", t.TempDir())
	t.Setenv("XDG_CACHE_HOME", "")
	workspace := t.TempDir()
	const host = "http://git.example.invalid:8080"
	credentials := RunCredentials{GitHTTPCredentials: map[string]domain.GitHTTPExecutionCredential{
		host: {GitHTTPCredential: domain.GitHTTPCredential{Host: host, Platform: domain.GitPlatformOther}, Token: "fixture-token"},
	}}
	script := CommandSpec{Argv: []string{"sh", "-ec", "printf 'script ran'"}, CredentialBindings: []CredentialBinding{BindGit}}
	if out, err := ExecuteLocalCommand(t.Context(), workspace, script, credentials, nil); err != nil || strings.TrimSpace(out) != "script ran" {
		t.Fatalf("script with an HTTP Git token on a host without Git: %q, %v", out, err)
	}
	git := CommandSpec{Argv: []string{"git", "--version"}, CredentialBindings: []CredentialBinding{BindGit}}
	if _, err := ExecuteLocalCommand(t.Context(), workspace, git, credentials, nil); !errors.Is(err, exec.ErrNotFound) {
		t.Fatalf("missing Git must fail only when invoked: %v", err)
	}
}
