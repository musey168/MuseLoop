package store

import (
	"context"
	"path/filepath"
	"testing"
)

func TestWorkspaceRegistryRoundTrip(t *testing.T) {
	st := openMigrated(t, filepath.Join(t.TempDir(), "musey.db"))
	ctx := context.Background()

	w := Workspace{
		IssueID:    "71",
		Path:       "/ws/71",
		RepoPath:   "/repo",
		Branch:     "feat-71-work",
		State:      "active",
		CreatedAt:  "2026-12-12T00:00:00Z",
		LastUsedAt: "2026-12-12T00:00:00Z",
	}
	if err := st.SaveWorkspace(ctx, w); err != nil {
		t.Fatalf("登记工作区失败：%v", err)
	}
	got, ok, err := st.GetWorkspace(ctx, "71")
	if err != nil {
		t.Fatalf("读取工作区失败：%v", err)
	}
	if !ok || got != w {
		t.Fatalf("读回应与写入一致，得到 %+v ok=%v", got, ok)
	}

	// 同一工单再次登记：覆盖可变字段，created_at 保持首次值。
	w.Branch = "feat-71-work-v2"
	w.State = "terminal"
	w.LastUsedAt = "2026-12-12T01:00:00Z"
	if err := st.SaveWorkspace(ctx, w); err != nil {
		t.Fatalf("再次登记工作区失败：%v", err)
	}
	got, ok, err = st.GetWorkspace(ctx, "71")
	if err != nil || !ok {
		t.Fatalf("再次读取失败：ok=%v err=%v", ok, err)
	}
	if got.Branch != "feat-71-work-v2" || got.State != "terminal" {
		t.Fatalf("可变字段应被覆盖，得到 %+v", got)
	}
	if got.CreatedAt != "2026-12-12T00:00:00Z" {
		t.Fatalf("created_at 应保持首次值，得到 %q", got.CreatedAt)
	}

	if _, ok, err := st.GetWorkspace(ctx, "404"); err != nil || ok {
		t.Fatalf("不存在的工单应返回 ok=false，得到 ok=%v err=%v", ok, err)
	}
}
