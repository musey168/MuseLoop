package runtime

import (
	"context"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"github.com/gorilla/websocket"
)

func TestWebSocketCDPTransportAndHostEndpoint(t *testing.T) {
	upgrader := websocket.Upgrader{}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/json/version" {
			w.WriteHeader(http.StatusOK)
			return
		}
		conn, err := upgrader.Upgrade(w, r, nil)
		if err != nil {
			return
		}
		defer conn.Close()
		for {
			kind, body, err := conn.ReadMessage()
			if err != nil {
				return
			}
			_ = conn.WriteMessage(kind, body)
		}
	}))
	defer server.Close()
	wsURL := "ws" + strings.TrimPrefix(server.URL, "http")
	transport, err := dialWebSocketCDP(context.Background(), wsURL)
	if err != nil {
		t.Fatal(err)
	}
	if err := transport.write([]byte(`{"id":1}`)); err != nil {
		t.Fatal(err)
	}
	if body, err := transport.read(); err != nil || string(body) != `{"id":1}` {
		t.Fatalf("body=%q err=%v", body, err)
	}
	if err := transport.close(); err != nil {
		t.Fatal(err)
	}
	_, portText, _ := net.SplitHostPort(strings.TrimPrefix(server.URL, "http://"))
	port, _ := strconv.Atoi(portText)
	runID := "cvR-host-endpoint"
	dir := hostBrowserDir(runID)
	_ = os.RemoveAll(dir)
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	if err := os.MkdirAll(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	record, _ := json.Marshal(hostBrowserRecord{PID: os.Getpid(), Owner: os.Getpid(), WebSocket: wsURL, Port: port, Workspace: t.TempDir()})
	if err := os.WriteFile(filepath.Join(dir, "endpoint.json"), record, 0o600); err != nil {
		t.Fatal(err)
	}
	endpoint, ok := lookupBrowserEndpoint(context.Background(), runID)
	if !ok || endpoint.Kind != "local" || !BrowserRunning(context.Background(), runID) {
		t.Fatalf("endpoint=%+v ok=%v", endpoint, ok)
	}
	if !hostDevToolsAlive(context.Background(), port) || hostDevToolsAlive(context.Background(), 0) {
		t.Fatal("devtools health")
	}
	view, err := openBrowserView(context.Background(), runID)
	if err != nil || view == nil {
		t.Fatalf("open view=%v err=%v", view, err)
	}
	if again, err := openBrowserView(context.Background(), runID); err != nil || again != view {
		t.Fatalf("reopen=%v err=%v", again, err)
	}
	view.client.close()
}

func TestWaitDevToolsActivePortBranches(t *testing.T) {
	profile := t.TempDir()
	exited := make(chan struct{})
	if err := os.WriteFile(filepath.Join(profile, "DevToolsActivePort"), []byte("9222\n/devtools/browser/id\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	port, path, err := waitDevToolsActivePort(context.Background(), profile, exited)
	if err != nil || port != 9222 || path != "/devtools/browser/id" {
		t.Fatalf("port=%d path=%q err=%v", port, path, err)
	}
	_ = os.Remove(filepath.Join(profile, "DevToolsActivePort"))
	close(exited)
	if _, _, err := waitDevToolsActivePort(context.Background(), profile, exited); err == nil {
		t.Fatal("exited browser accepted")
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, _, err := waitDevToolsActivePort(ctx, t.TempDir(), make(chan struct{})); err == nil {
		t.Fatal("canceled wait accepted")
	}
}

func TestEnsureHostBrowserWithFakeChromium(t *testing.T) {
	bin := t.TempDir()
	chromium := filepath.Join(bin, "chromium")
	script := `#!/bin/sh
profile=
for arg in "$@"; do
  case "$arg" in --user-data-dir=*) profile="${arg#*=}";; esac
done
mkdir -p "$profile"
printf '9223\n/devtools/browser/cvr\n' > "$profile/DevToolsActivePort"
exec sleep 30
`
	if err := os.WriteFile(chromium, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(bin, "playwright-mcp"), []byte("#!/bin/sh\nexit 0\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("AGENTFLOW_CHROMIUM", chromium)
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	workspace := t.TempDir()
	runID := "cvR-host-browser"
	server, err := ensureHostBrowser(context.Background(), workspace, runID)
	if err != nil || server.Transport != "stdio" || server.Command == "" {
		t.Fatalf("server=%+v err=%v", server, err)
	}
	again, err := ensureHostBrowser(context.Background(), workspace, runID)
	if err != nil || again.Command != server.Command {
		t.Fatalf("again=%+v err=%v", again, err)
	}
	local := &localSandbox{id: "x", workspace: workspace}
	if got := EnsureSandboxBrowser(context.Background(), local, workspace, runID, nil); got == nil {
		t.Fatal("local sandbox browser unavailable")
	}
	stopHostBrowsers(workspace)
}
