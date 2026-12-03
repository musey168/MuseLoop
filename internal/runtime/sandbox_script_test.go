package runtime

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestProcessSandboxUsesSamePolicyForScriptsAndAgents(t *testing.T) {
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "CLAUDE.md"), []byte("repo instructions"), 0o600); err != nil {
		t.Fatal(err)
	}
	for _, driver := range []string{"bwrap", "seatbelt"} {
		sb := &processSandbox{workspace: root, driver: driver, binary: "sandbox-tool"}
		for _, provider := range []string{"script", "claude-code", "codex", "verification", ""} {
			cmd, err := sb.command(context.Background(), CommandSpec{Provider: provider, Argv: []string{"sh", "-c", "true"}}, nil)
			if err != nil {
				t.Fatal(err)
			}
			text := strings.Join(cmd.Args, " ")
			if strings.Contains(text, filepath.Join(root, "CLAUDE.md")) {
				t.Fatalf("%s/%s masks repository instructions: %s", driver, provider, text)
			}
			if driver == "bwrap" && !strings.Contains(text, "--ro-bind / /") {
				t.Fatal("command lost host filesystem boundary")
			}
			if driver == "seatbelt" && !strings.Contains(text, "(deny file-write*)") {
				t.Fatal("command lost host write boundary")
			}
		}
	}
}
