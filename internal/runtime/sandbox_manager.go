package runtime

import (
	"agentflow/internal/domain"
	"context"
	"fmt"
	"os"
	"path/filepath"
	goruntime "runtime"
	"strings"
	"sync"
)

type Manager struct {
	root  string
	slots chan struct{}
}

func NewManager(root string) *Manager { return NewManagerWithLimit(root, 8) }

func NewManagerWithLimit(root string, concurrency int) *Manager {
	if concurrency < 1 {
		concurrency = 1
	}
	return &Manager{root: root, slots: make(chan struct{}, concurrency)}
}

func (m *Manager) Root() string {
	if m == nil {
		return ""
	}
	return m.root
}

// RunWorkspace returns the host path reserved for a run. It does not create
// the directory; callers must still check whether the run has materialized it.
func (m *Manager) RunWorkspace(runID string) string {
	if m == nil || strings.TrimSpace(m.root) == "" {
		return ""
	}
	return filepath.Join(m.root, safeID(runID))
}

func (m *Manager) Create(ctx context.Context, runID, nodeID string, profile domain.SandboxProfile) (Sandbox, error) {
	id := safeID(runID + "-" + nodeID)
	return m.open(ctx, id, id, profile, true, true, SandboxRequirements{}, RunCredentials{})
}

// AcquirePersistent reuses a run/issue workspace across LOOP nodes. An existing
// git checkout is kept so later nodes continue the same branch.
func (m *Manager) AcquirePersistent(ctx context.Context, persistID string, profile domain.SandboxProfile) (Sandbox, error) {
	id := "persist-" + safeID(persistID)
	return m.open(ctx, id, id, profile, false, false, SandboxRequirements{}, RunCredentials{})
}

// AcquireRun opens or reconstructs the one sandbox/workspace owned by a
// workflow run. Requirements must be aggregated across all workflow providers
// before this call so the sandbox does not depend on whichever node runs first.
func (m *Manager) AcquireRun(ctx context.Context, runID string, profile domain.SandboxProfile, requirements SandboxRequirements, credentials RunCredentials) (Sandbox, error) {
	return m.AcquireRunIn(ctx, runID, runID, profile, requirements, credentials)
}

// AcquireRunIn opens the sandbox of runID on the workspace of workspaceRunID.
// A child LOOP keeps its own sandbox (lock, environment install) but works in
// the checkout of the run that owns the workspace.
func (m *Manager) AcquireRunIn(ctx context.Context, runID, workspaceRunID string, profile domain.SandboxProfile, requirements SandboxRequirements, credentials RunCredentials) (Sandbox, error) {
	if strings.TrimSpace(workspaceRunID) == "" {
		workspaceRunID = runID
	}
	return m.open(ctx, safeID(runID), safeID(workspaceRunID), profile, false, false, requirements, credentials)
}

func (m *Manager) open(ctx context.Context, id, dir string, profile domain.SandboxProfile, wipe, ephemeral bool, requirements SandboxRequirements, credentials RunCredentials) (Sandbox, error) {
	lock, err := m.acquireLock(ctx, id)
	if err != nil {
		return nil, fmt.Errorf("sandbox lock: %w", err)
	}
	fail := func(err error) (Sandbox, error) {
		_ = unlockFile(lock)
		return nil, err
	}
	if profile.Driver, err = domain.ResolveSandboxDriver(profile.Driver, goruntime.GOOS); err != nil {
		return fail(err)
	}
	workspace := filepath.Join(m.root, dir)
	if wipe {
		if err := RemoveWorkspaceTree(workspace); err != nil {
			return fail(fmt.Errorf("clean sandbox workspace: %w", err))
		}
	}
	if err := os.MkdirAll(workspace, 0o700); err != nil {
		return fail(err)
	}
	sandbox, err := createDriverSandbox(ctx, "sandbox", id, workspace, profile, requirements)
	if err != nil {
		return fail(err)
	}
	return &managedSandbox{Sandbox: sandbox, slots: m.slots, lock: lock, ephemeral: ephemeral, workspace: workspace, credentials: credentials}, nil
}

// DestroyRun deletes the host workspace for a finished LOOP run: the persistent
// git checkout and any per-node directories. Artifacts must already be in the
// store before calling this.
func (m *Manager) DestroyRun(runID string) error {
	return m.removeRunWorkspace(runID)
}

func (m *Manager) removeRunWorkspace(runID string) error {
	if m == nil || strings.TrimSpace(m.root) == "" {
		return nil
	}
	id := safeID(runID)
	if id == "" {
		return nil
	}
	_, err := m.removeMatching(func(name string) bool {
		return name == id || strings.HasPrefix(name, id+"-") || name == "persist-"+id || strings.HasPrefix(name, "persist-"+id+"-")
	})
	return err
}

// ReclaimExcept deletes workspaces that do not belong to the given live run IDs.
// Waiting/running checkouts are kept so an approval or resume can continue.
func (m *Manager) ReclaimExcept(liveRunIDs []string) (int, error) {
	if m == nil || strings.TrimSpace(m.root) == "" {
		return 0, nil
	}
	keep := make(map[string]struct{}, len(liveRunIDs)*2)
	for _, runID := range liveRunIDs {
		id := safeID(runID)
		if id == "" {
			continue
		}
		keep[id] = struct{}{}
		keep["persist-"+id] = struct{}{}
	}
	return m.removeMatching(func(name string) bool {
		for prefix := range keep {
			if name == prefix || strings.HasPrefix(name, prefix+"-") {
				return false
			}
		}
		return true
	})
}

func (m *Manager) removeMatching(match func(name string) bool) (int, error) {
	root, err := filepath.Abs(m.root)
	if err != nil {
		return 0, err
	}
	entries, err := os.ReadDir(root)
	if err != nil {
		if os.IsNotExist(err) {
			return 0, nil
		}
		return 0, err
	}
	var first error
	var removed int
	for _, entry := range entries {
		name := entry.Name()
		if name == sandboxLockDir || strings.HasPrefix(name, ".") {
			continue
		}
		if !match(name) {
			continue
		}
		dir := filepath.Join(root, name)
		rel, relErr := filepath.Rel(root, dir)
		if relErr != nil || rel == "." || strings.HasPrefix(rel, "..") {
			continue
		}
		// A live Exec has this directory as cwd. Removing it makes Node throw
		// "ENOENT: no such file or directory, uv_cwd" instead of a Git error.
		if m.workspaceInUse(name) {
			continue
		}
		if err := RemoveWorkspaceTree(dir); err != nil {
			if first == nil {
				first = err
			}
			continue
		}
		removed++
	}
	return removed, first
}

type managedSandbox struct {
	Sandbox
	once          sync.Once
	slots         chan struct{}
	lock          *os.File
	ephemeral     bool
	workspace     string
	credentials   RunCredentials
	execMu        sync.Mutex
	credentialsMu sync.RWMutex
}

// Unwrap returns the underlying driver sandbox so wrappers remain transparent
// to runtime helpers such as browser provisioning and conversation CLI setup.
func (s *managedSandbox) Unwrap() Sandbox {
	if s == nil {
		return nil
	}
	return s.Sandbox
}

func (s *managedSandbox) Driver() string {
	if value, ok := s.Sandbox.(interface{ Driver() string }); ok {
		return value.Driver()
	}
	return ""
}

type isolationEnvSource interface {
	IsolationEnv() map[string]string
}

func sandboxIsolationEnv(sb Sandbox) map[string]string {
	if src, ok := sb.(isolationEnvSource); ok {
		return src.IsolationEnv()
	}
	return nil
}

func (s *managedSandbox) IsolationEnv() map[string]string {
	if src, ok := s.Sandbox.(isolationEnvSource); ok {
		return src.IsolationEnv()
	}
	return nil
}

func (s *processSandbox) IsolationEnv() map[string]string { return s.profile.Environment }

func (s *localSandbox) IsolationEnv() map[string]string { return s.environment }

func (s *managedSandbox) Close(ctx context.Context) error {
	var err error
	s.once.Do(func() {
		err = s.Sandbox.Close(ctx)
		if s.ephemeral && s.workspace != "" {
			_ = RemoveWorkspaceTree(s.workspace)
		}
		_ = unlockFile(s.lock)
	})
	return err
}

// Detach drops the workspace flock without closing the sandbox. Deploy drain
// parks the run so the next worker can reuse the same checkout.
func (s *managedSandbox) Detach() error {
	s.once.Do(func() {
		_ = unlockFile(s.lock)
	})
	return nil
}

// SetCredentials replaces the token snapshot used by later Exec calls.
// The workspace stays as it is.
func (s *managedSandbox) SetCredentials(credentials RunCredentials) {
	s.credentialsMu.Lock()
	defer s.credentialsMu.Unlock()
	s.credentials = credentials
}

// CredentialSnapshot returns the current credential snapshot. Read-only use:
// preparation code validating a node's declared credentials up front.
func (s *managedSandbox) CredentialSnapshot() RunCredentials {
	s.credentialsMu.RLock()
	defer s.credentialsMu.RUnlock()
	return s.credentials
}

// sandboxCredentialSnapshot lets runtime preparation code read a sandbox's
// credentials without widening the public Sandbox interface.
type sandboxCredentialSnapshot interface{ CredentialSnapshot() RunCredentials }

func (s *managedSandbox) Exec(ctx context.Context, command CommandSpec, sink EventSink) (string, error) {
	select {
	case s.slots <- struct{}{}:
	case <-ctx.Done():
		return "", ctx.Err()
	}
	defer func() { <-s.slots }()
	s.credentialsMu.RLock()
	credentials := s.credentials
	s.credentialsMu.RUnlock()
	command, closeGit, err := prepareRunGitBinding(ctx, s.Sandbox, command, credentials)
	if err != nil {
		return "", err
	}
	defer closeGit()
	if credentials.GitHTTPCredentials != nil {
		credentials.GitHTTPHosts = runGitHosts(credentials)
	}
	// Binding refreshes workspace config and prepares Runner helpers before
	// parallel branches execute their commands.
	s.execMu.Lock()
	bound, err := bindCommand(ctx, s.Sandbox, s.workspace, command, credentials)
	s.execMu.Unlock()
	if err != nil {
		return "", err
	}
	cleanup, err := bindCommandGitSSH(ctx, s.Sandbox, s.workspace, &bound, credentials)
	if err != nil {
		return "", err
	}
	defer cleanup()
	defer scrubRunGitCredentials(ctx, s.Sandbox, s.workspace, bound, credentials)
	out, err := s.Sandbox.Exec(ctx, bound, runGitEventSink(sink, credentials))
	return redactRunGitSecrets(out, credentials), err
}

// createDriverSandbox builds the sandbox for profile.Driver. kind only names
// the caller in the unsupported-driver error.
func createDriverSandbox(ctx context.Context, kind, id, workspace string, profile domain.SandboxProfile, requirements SandboxRequirements) (Sandbox, error) {
	switch strings.TrimSpace(profile.Driver) {
	case "", "local":
		return &localSandbox{id: id, workspace: workspace, environment: profile.Environment}, nil
	case "seatbelt":
		return createSeatbelt(id, workspace, profile, requirements)
	case "bwrap":
		return createBwrap(id, workspace, profile, requirements)
	default:
		return nil, fmt.Errorf("unsupported %s driver %q", kind, profile.Driver)
	}
}
