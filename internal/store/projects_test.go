package store

import (
	"context"
	"errors"
	"path/filepath"
	"testing"

	"github.com/musey168/museloop/internal/model"
)

func newProjectStore(t *testing.T) *Store {
	t.Helper()
	return openMigrated(t, filepath.Join(t.TempDir(), "musey.db"))
}

func mustCreateProject(t *testing.T, st *Store, id, name string, budget ProjectBudget) {
	t.Helper()
	if err := st.CreateProject(context.Background(), Project{ID: id, Name: name, Budget: budget}); err != nil {
		t.Fatalf("建项目 %s 失败：%v", id, err)
	}
}

func seedProjectIssue(t *testing.T, st *Store, id, projectID, status, repoURL string) {
	t.Helper()
	_, err := st.SyncIssue(context.Background(), IssueInput{
		Ticket:    model.Ticket{ID: id, Title: "票 " + id, State: "open", RepoURL: repoURL},
		Source:    "file",
		Status:    status,
		ProjectID: projectID,
	})
	if err != nil {
		t.Fatalf("落库工单 %s 失败：%v", id, err)
	}
}

func findSummary(t *testing.T, sums []ProjectSummary, id string) ProjectSummary {
	t.Helper()
	for _, s := range sums {
		if s.ID == id {
			return s
		}
	}
	t.Fatalf("列表里找不到项目 %s：%+v", id, sums)
	return ProjectSummary{}
}

func TestCreateProjectImmutableIdentity(t *testing.T) {
	st := newProjectStore(t)
	ctx := context.Background()
	mustCreateProject(t, st, "museloop", "主项目", ProjectBudget{})

	// 标识创建后不可复用：重复创建同一 id（哪怕改名）一律拒绝。
	err := st.CreateProject(ctx, Project{ID: "museloop", Name: "换个显示名"})
	if !errors.Is(err, ErrProjectExists) {
		t.Fatalf("重复创建同名标识应得 ErrProjectExists，得到 %v", err)
	}
}

func TestBindRepoAndResolveByRepoURL(t *testing.T) {
	st := newProjectStore(t)
	ctx := context.Background()
	mustCreateProject(t, st, "museloop", "主项目", ProjectBudget{})
	mustCreateProject(t, st, "musey-work", "工作项目", ProjectBudget{})

	if err := st.BindRepo(ctx, "museloop", "https://github.com/musey168/museloop.git", "/work/museloop", "default"); err != nil {
		t.Fatalf("绑定 museloop 仓库失败：%v", err)
	}
	if err := st.BindRepo(ctx, "musey-work", "https://github.com/musey168/musey-work.git", "/work/musey-work", "default"); err != nil {
		t.Fatalf("绑定 musey-work 仓库失败：%v", err)
	}

	// https / scp / .git 三种写法都应归一化后命中同一项目。
	cases := map[string]string{
		"https://github.com/musey168/museloop.git": "museloop",
		"git@github.com:musey168/museloop.git":     "museloop",
		"github.com/musey168/museloop":             "museloop",
		"https://github.com/musey168/musey-work":   "musey-work",
	}
	for url, want := range cases {
		got, ok, err := st.ProjectByRepo(ctx, url)
		if err != nil {
			t.Fatalf("按仓库 %s 归项目出错：%v", url, err)
		}
		if !ok || got != want {
			t.Errorf("仓库 %s 应归 %s，得到 %q ok=%v", url, want, got, ok)
		}
	}

	// 未绑定仓库归不上，进待分配。
	if _, ok, err := st.ProjectByRepo(ctx, "https://github.com/other/unknown"); err != nil || ok {
		t.Errorf("未知仓库应归不上，得到 ok=%v err=%v", ok, err)
	}
}

func TestListProjectsAggregates(t *testing.T) {
	st := newProjectStore(t)
	ctx := context.Background()
	mustCreateProject(t, st, "museloop", "主项目", ProjectBudget{DailyUSD: 10})
	mustCreateProject(t, st, "musey-work", "工作项目", ProjectBudget{DailyUSD: 5})

	if err := st.BindRepo(ctx, "museloop", "https://github.com/musey168/museloop", "/w/museloop", "default"); err != nil {
		t.Fatal(err)
	}
	seedProjectIssue(t, st, "1", "museloop", "running", "")
	seedProjectIssue(t, st, "2", "musey-work", "todo", "")
	// 在跑数在 runs 表存在后按运行统计（#91 预留接缝）：造一条在跑运行对应 running 票。
	if _, err := st.StartRun(ctx, Run{IssueID: "file:1", ProjectID: "museloop", Status: RunRunning}); err != nil {
		t.Fatalf("造在跑运行失败：%v", err)
	}

	sums, err := st.ListProjects(ctx, false)
	if err != nil {
		t.Fatalf("列项目失败：%v", err)
	}
	if len(sums) != 2 {
		t.Fatalf("应有 2 个项目，得到 %d", len(sums))
	}
	p1 := findSummary(t, sums, "museloop")
	if p1.RunningCount != 1 || p1.IssueCount != 1 {
		t.Errorf("museloop 在跑/工单数应为 1/1，得到 %d/%d", p1.RunningCount, p1.IssueCount)
	}
	// costs 表已建但为空，今日成本为 0，日预算余量 = 10。
	if p1.CostTodayUSD != 0 || p1.BudgetRemainingUSD != 10 {
		t.Errorf("museloop 今日成本/预算余量应为 0/10，得到 %v/%v", p1.CostTodayUSD, p1.BudgetRemainingUSD)
	}
	if len(p1.Repos) != 1 {
		t.Errorf("museloop 应绑定 1 个仓库，得到 %d", len(p1.Repos))
	}
	p2 := findSummary(t, sums, "musey-work")
	if p2.RunningCount != 0 || p2.IssueCount != 1 || p2.BudgetRemainingUSD != 5 {
		t.Errorf("musey-work 聚合不对：%+v", p2)
	}
}

func TestArchiveProjectKeepsHistoryStopsSync(t *testing.T) {
	st := newProjectStore(t)
	ctx := context.Background()
	mustCreateProject(t, st, "museloop", "主项目", ProjectBudget{})
	if err := st.BindRepo(ctx, "museloop", "https://github.com/musey168/museloop", "/w/museloop", "default"); err != nil {
		t.Fatal(err)
	}
	seedProjectIssue(t, st, "100", "museloop", "done", "")

	if err := st.ArchiveProject(ctx, "museloop"); err != nil {
		t.Fatalf("归档失败：%v", err)
	}

	// 默认列表看不到；带归档能看到且状态/时间为 archived。
	if sums, _ := st.ListProjects(ctx, false); len(sums) != 0 {
		t.Errorf("默认列表不应含归档项目，得到 %d 个", len(sums))
	}
	all, _ := st.ListProjects(ctx, true)
	if len(all) != 1 || all[0].State != ProjectArchived || all[0].ArchivedAt == "" {
		t.Fatalf("归档项目应在全量列表可见且带归档时间：%+v", all)
	}

	// 归档后不再同步（按仓库归不上）、不再派工（不在 active 列表）。
	if _, ok, _ := st.ProjectByRepo(ctx, "https://github.com/musey168/museloop"); ok {
		t.Error("归档项目的仓库不应再归到项目")
	}
	if act, _ := st.ListActiveProjects(ctx); len(act) != 0 {
		t.Errorf("归档项目不应在 active 列表，得到 %d 个", len(act))
	}
	if err := st.BindRepo(ctx, "museloop", "https://github.com/musey168/museloop2", "/w/other", "default"); err == nil {
		t.Error("归档项目不应再允许绑定新仓库")
	}

	// 历史工单仍可查。
	if issues, _ := st.ListIssues(ctx, IssueFilter{Project: "museloop"}); len(issues) != 1 {
		t.Errorf("归档后历史工单仍应可查，得到 %d 张", len(issues))
	}

	// 标识不可复用：归档不释放 id。
	if err := st.CreateProject(ctx, Project{ID: "museloop", Name: "重建"}); !errors.Is(err, ErrProjectExists) {
		t.Errorf("归档后同标识仍不可复用，得到 %v", err)
	}
}

func TestRenameProjectKeepsReferences(t *testing.T) {
	st := newProjectStore(t)
	ctx := context.Background()
	mustCreateProject(t, st, "museloop", "旧名", ProjectBudget{})
	seedProjectIssue(t, st, "7", "museloop", "todo", "")

	if err := st.RenameProject(ctx, "museloop", "新显示名"); err != nil {
		t.Fatalf("改名失败：%v", err)
	}
	p, _, err := st.GetProject(ctx, "museloop")
	if err != nil {
		t.Fatalf("取项目失败：%v", err)
	}
	if p.ID != "museloop" || p.Name != "新显示名" {
		t.Errorf("改名应只改 display name，得到 %+v", p)
	}
	// 工单仍引用原标识。
	if issues, _ := st.ListIssues(ctx, IssueFilter{Project: "museloop"}); len(issues) != 1 {
		t.Errorf("改名不应影响工单引用，得到 %d 张", len(issues))
	}
}

func TestGetProjectNotFound(t *testing.T) {
	st := newProjectStore(t)
	if _, _, err := st.GetProject(context.Background(), "nope"); !errors.Is(err, ErrProjectNotFound) {
		t.Fatalf("应得 ErrProjectNotFound，得到 %v", err)
	}
	if err := st.ArchiveProject(context.Background(), "nope"); !errors.Is(err, ErrProjectNotFound) {
		t.Fatalf("归档不存在项目应得 ErrProjectNotFound，得到 %v", err)
	}
}

func TestSyncAssignsProjectByRepoURL(t *testing.T) {
	st := newProjectStore(t)
	ctx := context.Background()
	mustCreateProject(t, st, "museloop", "主项目", ProjectBudget{})
	if err := st.BindRepo(ctx, "museloop", "https://github.com/musey168/museloop", "/w/museloop", "default"); err != nil {
		t.Fatal(err)
	}

	// 归得上：同步时不传 project_id，按仓库地址（scp 写法）自动归到项目。
	id, err := st.SyncIssue(ctx, IssueInput{
		Ticket: model.Ticket{ID: "5", Title: "归项目", State: "open", RepoURL: "git@github.com:musey168/museloop.git"},
		Source: "github",
	})
	if err != nil {
		t.Fatalf("同步失败：%v", err)
	}
	d, _ := st.GetIssue(ctx, id)
	if d.ProjectID == nil || *d.ProjectID != "museloop" {
		t.Fatalf("工单应按仓库归到 museloop，得到 %+v", d.ProjectID)
	}

	// 归不上：进待分配（project_id 为 NULL）。
	id2, _ := st.SyncIssue(ctx, IssueInput{
		Ticket: model.Ticket{ID: "6", Title: "待分配", State: "open", RepoURL: "https://github.com/other/unknown"},
		Source: "github",
	})
	d2, _ := st.GetIssue(ctx, id2)
	if d2.ProjectID != nil {
		t.Fatalf("未知仓库工单应待分配，得到 %+v", d2.ProjectID)
	}

	// 归档后不再同步到该项目：同一仓库的新工单保持待分配。
	if err := st.ArchiveProject(ctx, "museloop"); err != nil {
		t.Fatal(err)
	}
	id3, _ := st.SyncIssue(ctx, IssueInput{
		Ticket: model.Ticket{ID: "7", Title: "归档后", State: "open", RepoURL: "https://github.com/musey168/museloop"},
		Source: "github",
	})
	d3, _ := st.GetIssue(ctx, id3)
	if d3.ProjectID != nil {
		t.Fatalf("归档项目不应再接收新工单，得到 %+v", d3.ProjectID)
	}
}
