package runtime

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"syscall"
	"testing"

	"agentflow/internal/domain"
)

func TestHandleDevServerHTTPThroughEndpoint(t *testing.T) {
	dev := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/plain")
		w.Header().Set("Connection", "keep-alive")
		_, _ = io.WriteString(w, r.Method+" "+r.URL.RequestURI()+" "+r.Host)
	}))
	defer dev.Close()
	_, rawPort, _ := net.SplitHostPort(strings.TrimPrefix(dev.URL, "http://"))
	port, _ := strconv.Atoi(rawPort)
	lookup := devServerLookup
	devServerLookup = func(context.Context, string) (browserEndpoint, bool) { return browserEndpoint{Kind: "local"}, true }
	t.Cleanup(func() { devServerLookup = lookup })

	state, err := HandleBrowser(context.Background(), "dev-run", domain.BrowserRequest{Operation: "http", HTTP: &domain.BrowserHTTPRequest{Port: port, Method: "POST", Path: "/a?b=1"}})
	if err != nil || state.HTTP == nil {
		t.Fatalf("state=%+v err=%v", state, err)
	}
	if got := string(state.HTTP.Body); got != "POST /a?b=1 localhost:"+rawPort {
		t.Fatalf("body %q", got)
	}
	if _, hop := state.HTTP.Header["Connection"]; hop {
		t.Fatal("hop-by-hop header leaked")
	}
	if _, err := HandleBrowser(context.Background(), "dev-run", domain.BrowserRequest{Operation: "http", HTTP: &domain.BrowserHTTPRequest{Port: port, Path: "no-slash"}}); err == nil {
		t.Fatal("invalid path accepted")
	}
	if _, err := HandleBrowser(context.Background(), "dev-run", domain.BrowserRequest{Operation: "http", HTTP: &domain.BrowserHTTPRequest{Port: port, Path: "/a\r\nb: c"}}); err == nil {
		t.Fatal("CRLF path accepted")
	}
	if _, err := HandleBrowser(context.Background(), "dev-run", domain.BrowserRequest{Operation: "http", HTTP: &domain.BrowserHTTPRequest{Port: port, Method: "INVALID", Path: "/"}}); err == nil {
		t.Fatal("invalid method accepted")
	}
	if _, err := HandleBrowser(context.Background(), "dev-run", domain.BrowserRequest{Operation: "http", HTTP: &domain.BrowserHTTPRequest{Port: port, Method: "TRACE", Path: "/"}}); err == nil {
		t.Fatal("TRACE method accepted")
	}
	devServerLookup = func(context.Context, string) (browserEndpoint, bool) { return browserEndpoint{}, false }
	devServerClients.Lock()
	delete(devServerClients.items, "other-run")
	devServerClients.Unlock()
	if state, _ := HandleBrowser(context.Background(), "other-run", domain.BrowserRequest{Operation: "http", HTTP: &domain.BrowserHTTPRequest{Port: port, Path: "/"}}); state.Available || state.HTTP != nil {
		t.Fatalf("missing browser: %+v", state)
	}
}

func TestDevServerDialFailuresAreNotReportedAsIdlePorts(t *testing.T) {
	for raw, want := range map[string]bool{
		"ECONNREFUSED,ECONNREFUSED":  true,
		"ECONNREFUSED,EADDRNOTAVAIL": true,
		"EADDRNOTAVAIL,ENETUNREACH":  false,
		"ETIMEDOUT,ECONNREFUSED":     false,
		"exit status 126":            false,
		"连接开发服务器超时":                  false,
	} {
		if got := devServerRefused(errors.New(raw)); got != want {
			t.Fatalf("%q: %v", raw, got)
		}
	}
	if !devServerRefused(fmt.Errorf("dial: %w", syscall.ECONNREFUSED)) {
		t.Fatal("host refusal")
	}

	lookup, dial := devServerLookup, devServerDial
	t.Cleanup(func() { devServerLookup, devServerDial = lookup, dial })
	devServerLookup = func(context.Context, string) (browserEndpoint, bool) {
		return browserEndpoint{Kind: "local"}, true
	}
	devServerDial = func(context.Context, browserEndpoint, int) (net.Conn, error) {
		return nil, errors.New(`OCI runtime exec failed: exec: "node": executable file not found`)
	}
	state, err := HandleBrowser(context.Background(), "dial-run", domain.BrowserRequest{Operation: "http", HTTP: &domain.BrowserHTTPRequest{Port: 8000, Path: "/"}})
	if err != nil || state.HTTP != nil || !strings.Contains(state.Reason, "连接端口 8000 失败") || !strings.Contains(state.Reason, "executable file not found") {
		t.Fatalf("state=%+v err=%v", state, err)
	}
}
