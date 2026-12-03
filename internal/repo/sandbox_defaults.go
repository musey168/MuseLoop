package repo

import "agentflow/internal/domain"

// DefaultSandboxProfileID is the sandbox a workflow without an explicit choice
// runs in. The built-in profile is a read-only fallback, not a seed row;
// operator-persisted rows take priority.
const DefaultSandboxProfileID = GenericSandboxID

// GenericSandbox is the shared platform default profile bound by the generic
// LOOP. It runs on the execution machine's own lightweight sandbox.
func GenericSandbox() domain.SandboxProfile {
	return domain.SandboxProfile{
		ID:        GenericSandboxID,
		Name:      "通用沙箱",
		Toolchain: "执行机器本机工具链",
		ProjectID: "platform",
		Shared:    true,
		Driver:    domain.SandboxDriverNative,
	}
}
