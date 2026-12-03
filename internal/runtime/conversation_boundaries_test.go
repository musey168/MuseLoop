package runtime

import (
	"strings"
	"testing"
)

func TestConversationAssetDirectoryOnlyWalksAssetAncestors(t *testing.T) {
	for _, rel := range []string{
		".", "home", "home/.claude", "home/.claude/skills", "home/.claude/skills/review",
		"home/.claude/skills/review/projects", "home/.agents/skills/sessions/tmp",
		"attachments", "attachments/a",
		// Ancestors of generated config files are walked so the file is reached.
		"home/.cursor", "home/.zcode/cli", "home/.gemini/config",
	} {
		if !ConversationAssetDirectory(rel) {
			t.Errorf("asset directory %q skipped", rel)
		}
	}
	for _, rel := range []string{
		"home/.claude/projects", "home/.codex/sessions", "home/.cache", "tmp",
		"home/.claude/skillset", "attachmentsx", "home/.zcode/cli/logs", "home/.cursor/chats",
		// A name prefix of a generated file is not its ancestor.
		"current", "home/.cursor/mc",
	} {
		if ConversationAssetDirectory(rel) {
			t.Errorf("native directory %q walked", rel)
		}
	}
}

func TestConversationAssetFilesAndRewrites(t *testing.T) {
	for _, c := range []struct {
		rel              string
		allowed, rewrite bool
	}{
		{"home/.claude/skills/review/SKILL.md", true, false},
		{"attachments/a/source.pdf", true, false},
		{"current-mcp.json", true, true},
		{"home/.zcode/cli/config.json", true, true},
		{"codebuddy-system.md", true, true},
		{"nested/codebuddy-system.md", false, false},
		{"home/.claude/skills", false, false},
		{"home/.claude/projects/journal.jsonl", false, false},
		{"home/.zcode/cli/credentials.json", false, false},
		{"attachments", false, false},
	} {
		allowed, rewrite := ConversationAsset(c.rel)
		if allowed != c.allowed || rewrite != c.rewrite {
			t.Errorf("ConversationAsset(%q) = %v/%v, want %v/%v", c.rel, allowed, rewrite, c.allowed, c.rewrite)
		}
	}
}

func TestConversationCommandForCarriesCommandSpec(t *testing.T) {
	command := CommandSpec{Argv: []string{"cli", "--model", "m"}, Provider: "codebuddy", AgentCLI: AgentCLIOptions{Model: "m"}}
	credentials := RunCredentials{}
	wire := ConversationCommandFor(command, credentials)
	if strings.Join(wire.Argv, " ") != "cli --model m" || wire.Provider != "codebuddy" || wire.AgentCLI.Model != "m" || wire.Interactive {
		t.Fatalf("wire command = %+v", wire)
	}
	command.Stdin = strings.NewReader("prompt")
	if !ConversationCommandFor(command, credentials).Interactive {
		t.Fatal("stdin command not marked interactive")
	}
}
