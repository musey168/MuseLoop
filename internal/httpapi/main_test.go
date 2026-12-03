package httpapi

import (
	"os"
	"testing"

	"museloop/internal/repo"
)

// Tests isolate assistant state by pointing MUSELOOP_ASSISTANT_SESSION_DIR at
// a temporary directory. Conversation roots follow it only while
// MUSELOOP_CONVERSATION_DIR is unset, so a value from the shell would send
// them to a real directory shared by every test.
func TestMain(m *testing.M) {
	os.Unsetenv("MUSELOOP_CONVERSATION_DIR")
	cleanup := repo.UseSandboxVisibleTempDir()
	code := m.Run()
	cleanup()
	os.Exit(code)
}
