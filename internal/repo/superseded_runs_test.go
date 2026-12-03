package repo

import (
	"testing"
	"time"

	"agentflow/internal/domain"
)

func issueRun(t *testing.T, s *Store, id, issueID, status string) {
	t.Helper()
	run := domain.Run{
		ID: id, Status: status,
		ExecutionContext: domain.TelemetryContext{IssueID: issueID},
		Nodes:            map[string]*domain.NodeRun{},
	}
	if err := s.PutRun(run); err != nil {
		t.Fatal(err)
	}
}

// 需求被重新触发时会新建一个 run，旧 run 停在 failed。失败的 run 为了重试保留
// 工作区，连带把容器也一直留着；重新从头跑之后已经没人会去重试它了。
func TestSupersededIssueRunIDsFindsReplacedRuns(t *testing.T) {
	s, err := OpenTest()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })

	issueRun(t, s, "run-old-failed", "issue-1", "failed")
	issueRun(t, s, "run-old-cancelled", "issue-1", "cancelled")
	issueRun(t, s, "run-old-succeeded", "issue-1", "succeeded")
	issueRun(t, s, "run-new", "issue-1", "running")
	issueRun(t, s, "run-other-issue", "issue-2", "failed")

	got := map[string]bool{}
	for _, id := range s.SupersededIssueRunIDs("issue-1", "run-new") {
		got[id] = true
	}

	if !got["run-old-failed"] || !got["run-old-cancelled"] {
		t.Fatalf("settled runs of the same issue must be superseded: %v", got)
	}
	if got["run-new"] {
		t.Fatal("the run that just started must never be superseded")
	}
	if got["run-other-issue"] {
		t.Fatal("another issue's run must not be touched")
	}
	// 成功的 run 由终态清理流程负责，不走这条路径。
	if got["run-old-succeeded"] {
		t.Fatal("succeeded runs are handled by terminal cleanup")
	}
}

// 工作区已经清理过的 run 不需要再回收一次。
func TestSupersededIssueRunIDsSkipsAlreadyCleaned(t *testing.T) {
	s, err := OpenTest()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })

	issueRun(t, s, "run-cleaned", "issue-1", "cancelled")
	claimed, err := s.ClaimRunWorkspaceCleanup("run-cleaned", time.Now().UTC())
	if err != nil || !claimed {
		t.Fatalf("cleanup claim failed: claimed=%v err=%v", claimed, err)
	}

	if ids := s.SupersededIssueRunIDs("issue-1", ""); len(ids) != 0 {
		t.Fatalf("already cleaned run must not be reclaimed again: %v", ids)
	}
}

func TestSupersededIssueRunIDsIgnoresEmptyIssue(t *testing.T) {
	s, err := OpenTest()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })

	issueRun(t, s, "run-no-issue", "", "failed")

	if ids := s.SupersededIssueRunIDs("", ""); len(ids) != 0 {
		t.Fatalf("an empty issue must not match every run: %v", ids)
	}
}
