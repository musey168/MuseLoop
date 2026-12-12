package store

import (
	"context"
	"testing"
)

// 产物快照落库与回查：成功与失败都落，按 issue/run 都能查到，stdout/stderr/退出码分开保留（#77）。
func TestArtifactsRecordAndList(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	okID, err := st.RecordArtifact(ctx, Artifact{
		RunID: "run-1", IssueID: "file:77", Kind: "gate", Command: "go build ./...",
		ExitCode: 0, Stdout: "build ok\n", Stderr: "",
	})
	if err != nil {
		t.Fatalf("落成功快照失败：%v", err)
	}
	failID, err := st.RecordArtifact(ctx, Artifact{
		RunID: "run-1", IssueID: "file:77", Kind: "gate", Command: "go test ./...",
		ExitCode: 1, Stdout: "running...\n", Stderr: "FAIL xxx\n",
	})
	if err != nil {
		t.Fatalf("落失败快照失败：%v", err)
	}
	if okID == 0 || failID == 0 || okID == failID {
		t.Fatalf("自增 ID 应非零且互不相同，得到 ok=%d fail=%d", okID, failID)
	}

	byIssue, err := st.ListArtifacts(ctx, "file:77")
	if err != nil {
		t.Fatalf("按工单列快照失败：%v", err)
	}
	if len(byIssue) != 2 {
		t.Fatalf("应有 2 条快照，得到 %d", len(byIssue))
	}
	if byIssue[0].ExitCode != 0 || byIssue[0].Stdout != "build ok\n" {
		t.Errorf("成功快照不对：%+v", byIssue[0])
	}
	if byIssue[1].ExitCode != 1 || byIssue[1].Stderr != "FAIL xxx\n" || byIssue[1].Stdout != "running...\n" {
		t.Errorf("失败快照 stdout/stderr/退出码应分别保留：%+v", byIssue[1])
	}

	byRun, err := st.ListArtifactsByRun(ctx, "run-1")
	if err != nil {
		t.Fatalf("按运行列快照失败：%v", err)
	}
	if len(byRun) != 2 {
		t.Errorf("按运行应查到 2 条，得到 %d", len(byRun))
	}
	if byRun[0].CreatedAt == "" {
		t.Error("快照应有创建时间")
	}

	if _, err := st.RecordArtifact(ctx, Artifact{IssueID: ""}); err == nil {
		t.Error("缺 issue_id 应报错")
	}
}
