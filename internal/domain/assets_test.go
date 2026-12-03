package domain

import (
	"reflect"
	"testing"
)

func TestValidateSandboxAssets(t *testing.T) {
	for _, tc := range []struct {
		name    string
		profile SandboxProfile
		valid   bool
	}{
		{"native", SandboxProfile{Driver: SandboxDriverNative, Environment: map[string]string{"PHP_VERSION": "8.3.0"}}, true},
		{"native bad variable", SandboxProfile{Driver: SandboxDriverNative, Environment: map[string]string{"BAD=NAME": "1"}}, false},
		{"local", SandboxProfile{Driver: SandboxDriverLocal}, true},
		{"unknown driver", SandboxProfile{Driver: "vm"}, false},
	} {
		if err := ValidateSandboxAssets(tc.profile); (err == nil) != tc.valid {
			t.Errorf("%s: err = %v, want valid %v", tc.name, err, tc.valid)
		}
	}
}

func TestConversationSandboxDriver(t *testing.T) {
	for driver, want := range map[string]bool{"local": true, "native": true, "seatbelt": true, "bwrap": true, "docker": false, "": false} {
		if got := ConversationSandboxDriver(driver); got != want {
			t.Errorf("ConversationSandboxDriver(%q) = %v, want %v", driver, got, want)
		}
	}
}

func TestRunnerSandboxLeavesCatalogDescriptionBehind(t *testing.T) {
	profile := SandboxProfile{ID: "go", Name: "Go", Description: "团队 Go 构建环境", Driver: SandboxDriverNative}
	spec := RunnerSandbox(profile)
	if spec.Profile.Description != "" {
		t.Fatalf("the runner spec must not carry catalog copy: %+v", spec.Profile)
	}
	if profile.Description != "团队 Go 构建环境" {
		t.Fatalf("RunnerSandbox must not mutate the stored profile: %+v", profile)
	}
	plain := RunnerSandbox(SandboxProfile{ID: "go", Name: "Go", Driver: SandboxDriverNative})
	if !reflect.DeepEqual(spec, plain) {
		t.Fatalf("editing a description changed the execution spec:\n%+v\n%+v", spec, plain)
	}
}

func TestValidateMCPPathEntries(t *testing.T) {
	valid := MCPServerDefinition{ID: "custom", Name: "Custom", Transport: "stdio", Command: "zg", PathEntries: []string{"tools/bin"}}
	if err := ValidateMCPServer(valid); err != nil {
		t.Fatal(err)
	}
	valid.PathEntries = []string{"../escape"}
	if err := ValidateMCPServer(valid); err == nil {
		t.Fatal("path traversal in MCP pathEntries should be rejected")
	}
	valid.PathEntries = []string{"/usr/local/bin"}
	if err := ValidateMCPServer(valid); err == nil {
		t.Fatal("absolute MCP pathEntries should be rejected")
	}
}
