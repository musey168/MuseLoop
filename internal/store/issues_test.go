package store

import (
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/model"
)

func newIssueStore(t *testing.T) *Store {
	t.Helper()
	return openMigrated(t, filepath.Join(t.TempDir(), "musey.db"))
}

func ticket(id, title, body string) model.Ticket {
	return model.Ticket{
		ID: id, Title: title, Body: body,
		State: "todo", Labels: []string{}, Comments: []model.Comment{}, Extra: map[string]any{},
	}
}

// 重复同步同一来源+编号只更新不新增。
func TestUpsertIssueIdempotent(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	tk := ticket("102", "调度层同步工单", "正文")
	tk.RepoURL = "github.com/musey168/museloop"

	id1, err := st.UpsertIssue(ctx, IssueInput{Ticket: tk, Source: "file"})
	if err != nil {
		t.Fatalf("首次落库失败：%v", err)
	}
	if id1 != "file:102" {
		t.Fatalf("主键应为 file:102，得到 %q", id1)
	}
	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: tk, Source: "file"}); err != nil {
		t.Fatalf("重复落库失败：%v", err)
	}

	var n int
	if err := st.db.QueryRowContext(ctx, "SELECT COUNT(*) FROM issues").Scan(&n); err != nil {
		t.Fatalf("统计失败：%v", err)
	}
	if n != 1 {
		t.Fatalf("重复同步应只有 1 行，得到 %d", n)
	}
}

// 主键含来源：同一编号不同来源是两张票。
func TestIssuePrimaryKeyIncludesSource(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("7", "文件票", ""), Source: "file"}); err != nil {
		t.Fatal(err)
	}
	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("7", "内建票", ""), Source: "board"}); err != nil {
		t.Fatal(err)
	}
	var n int
	st.db.QueryRowContext(ctx, "SELECT COUNT(*) FROM issues").Scan(&n)
	if n != 2 {
		t.Fatalf("不同来源同编号应是 2 行，得到 %d", n)
	}
}

// work_type 缺省 code；未知类型报错；重复同步不把非 code 打回 code。
func TestWorkTypeDefaultsAndPreserved(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	id, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("1", "t", ""), Source: "file"})
	if err != nil {
		t.Fatal(err)
	}
	d, _ := st.GetIssue(ctx, id)
	if d.WorkType != "code" {
		t.Fatalf("缺省 work_type 应为 code，得到 %q", d.WorkType)
	}

	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("1", "t", ""), Source: "file", WorkType: "research"}); err != nil {
		t.Fatal(err)
	}
	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("1", "t2", ""), Source: "file"}); err != nil {
		t.Fatal(err)
	}
	d, _ = st.GetIssue(ctx, id)
	if d.WorkType != "research" {
		t.Fatalf("重复同步不应把 research 打回 code，得到 %q", d.WorkType)
	}

	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("2", "t", ""), Source: "file", WorkType: "bogus"}); err == nil {
		t.Fatalf("未知交付类型应报错")
	}
}

// 派工后 work_type 不可改：待办可改；认领（派工开始）后 upsert/sync 都锁定原类型。
func TestWorkTypeLockedAfterDispatch(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("1", "t", ""), Source: "file", WorkType: "research"})
	if err != nil {
		t.Fatal(err)
	}

	// 派工前可改。
	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("1", "t", ""), Source: "file", WorkType: "ops"}); err != nil {
		t.Fatal(err)
	}
	if d, _ := st.GetIssue(ctx, id); d.WorkType != "ops" {
		t.Fatalf("派工前应可改为 ops，得到 %q", d.WorkType)
	}

	// 认领即派工开始，之后类型锁定。
	if _, err := st.ClaimIssue(ctx, id, "agent:A", time.Minute); err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	// 派工后文件重同步（真实改类型路径）尝试改回 research，应被锁死为 ops。
	if _, err := st.SyncIssue(ctx, IssueInput{Ticket: ticket("1", "t3", ""), Source: "file", WorkType: "research"}); err != nil {
		t.Fatal(err)
	}
	if d, _ := st.GetIssue(ctx, id); d.WorkType != "ops" {
		t.Fatalf("派工后 sync 不应改写 work_type，得到 %q", d.WorkType)
	}
	// 已派工且已有运行记录后，即便状态被重置为 todo 也不得再改类型。
	if _, err := st.StartRun(ctx, Run{IssueID: id}); err != nil {
		t.Fatalf("建运行记录失败：%v", err)
	}
	if err := st.MarkWaitingHuman(ctx, id); err != nil {
		t.Fatalf("推进待确认失败：%v", err)
	}
	if _, err := st.SyncIssue(ctx, IssueInput{Ticket: ticket("1", "t4", ""), Source: "file", WorkType: "research"}); err != nil {
		t.Fatal(err)
	}
	if d, _ := st.GetIssue(ctx, id); d.WorkType != "ops" {
		t.Fatalf("有运行记录的票 sync 不应改写 work_type，得到 %q", d.WorkType)
	}
}

// 旧数据迁移后不得出现空 work_type：靠列默认值兜底。
func TestOldRowsHaveNoEmptyWorkType(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	if _, err := st.db.ExecContext(ctx, `INSERT INTO issues
		(id, source, identifier, first_seen_at, last_seen_at)
		VALUES ('file:legacy','file','legacy','t','t')`); err != nil {
		t.Fatalf("插入旧数据失败：%v", err)
	}
	var wt string
	if err := st.db.QueryRowContext(ctx, "SELECT work_type FROM issues WHERE id='file:legacy'").Scan(&wt); err != nil {
		t.Fatal(err)
	}
	if wt != "code" {
		t.Fatalf("旧数据 work_type 应为 code，得到 %q", wt)
	}
}

// project_id 可空；归上项目后重复同步不带项目不被打回待分配。
func TestProjectIDNullableAndPreserved(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	id, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("9", "待分配票", ""), Source: "file"})
	if err != nil {
		t.Fatal(err)
	}
	d, _ := st.GetIssue(ctx, id)
	if d.ProjectID != nil {
		t.Fatalf("未归项目时 project_id 应为 null，得到 %q", *d.ProjectID)
	}

	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("9", "待分配票", ""), Source: "file", ProjectID: "museloop"}); err != nil {
		t.Fatal(err)
	}
	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("9", "待分配票", ""), Source: "file"}); err != nil {
		t.Fatal(err)
	}
	d, _ = st.GetIssue(ctx, id)
	if d.ProjectID == nil || *d.ProjectID != "museloop" {
		t.Fatalf("已归项目不应被打回待分配，得到 %v", d.ProjectID)
	}
}

// 各维度过滤：状态 / 来源 / 仓库 / 标签。
func TestListIssuesFilters(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	mk := func(id, source, repo, status string, labels []string) {
		tk := ticket(id, "标题-"+id, "")
		tk.RepoURL = repo
		tk.Labels = labels
		if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: tk, Source: source, Status: status}); err != nil {
			t.Fatal(err)
		}
	}
	mk("1", "file", "github.com/a/x", "todo", []string{"bug", "p1"})
	mk("2", "file", "github.com/a/x", "done", []string{"feature"})
	mk("3", "board", "github.com/b/y", "todo", []string{"bug"})

	cases := []struct {
		name string
		f    IssueFilter
		want []string
	}{
		{"按状态", IssueFilter{Status: "todo"}, []string{"board:3", "file:1"}},
		{"按来源", IssueFilter{Source: "file"}, []string{"file:1", "file:2"}},
		{"按仓库", IssueFilter{Repo: "github.com/a/x"}, []string{"file:1", "file:2"}},
		{"按标签", IssueFilter{Label: "bug"}, []string{"board:3", "file:1"}},
		{"组合", IssueFilter{Source: "file", Status: "todo"}, []string{"file:1"}},
		{"多状态", IssueFilter{Statuses: []string{"todo", "done"}}, []string{"board:3", "file:1", "file:2"}},
		{"多标签 AND", IssueFilter{Labels: []string{"bug", "p1"}}, []string{"file:1"}},
		{"多标签单值", IssueFilter{Labels: []string{"bug"}}, []string{"board:3", "file:1"}},
	}
	for _, c := range cases {
		got, err := st.ListIssues(ctx, c.f)
		if err != nil {
			t.Fatalf("%s 查询失败：%v", c.name, err)
		}
		if ids := issueIDs(got); !equalStrings(ids, c.want) {
			t.Errorf("%s：期望 %v，得到 %v", c.name, c.want, ids)
		}
	}
}

// 中文全文检索：2 字（调度）与 3 字（调度层）都要命中。
func TestListIssuesChineseSearch(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	a := ticket("1", "调度层同步工单", "认领与派工的闭环")
	b := ticket("2", "无关的票", "这是英文 hello world")
	for _, tk := range []model.Ticket{a, b} {
		if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: tk, Source: "file"}); err != nil {
			t.Fatal(err)
		}
	}
	for _, q := range []string{"调度", "调度层", "派工", "认领与派工"} {
		got, err := st.ListIssues(ctx, IssueFilter{Query: q})
		if err != nil {
			t.Fatalf("检索 %q 失败：%v", q, err)
		}
		if ids := issueIDs(got); !contains(ids, "file:1") || contains(ids, "file:2") {
			t.Errorf("检索 %q 应只命中 file:1，得到 %v", q, ids)
		}
	}
}

// 详情聚合：认领人/尝试次数/运行次数/成本从 leases/runs/costs 聚合；缺失时留空计 0。
func TestGetIssueDetailAggregates(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("5", "详情票", ""), Source: "file"})
	if err != nil {
		t.Fatal(err)
	}

	d, err := st.GetIssue(ctx, id)
	if err != nil {
		t.Fatalf("缺表时详情不应报错：%v", err)
	}
	if d.ClaimedBy != "" || d.Attempt != 0 || d.Runs != 0 || d.CostUSD != 0 {
		t.Fatalf("缺表时应为空/0，得到 %+v", d)
	}

	// leases/costs/runs 均由迁移建好，无需手建表。
	if _, err := st.db.ExecContext(ctx,
		`INSERT INTO leases (issue_id,holder,attempt,acquired_at,expires_at) VALUES (?,?,?,?,?)`,
		id, "agent:t1", 2, "2026-01-01T00:00:00Z", "2026-01-01T01:00:00Z"); err != nil {
		t.Fatal(err)
	}
	for _, rid := range []string{"r1", "r2"} {
		if _, err := st.db.ExecContext(ctx, `INSERT INTO runs (id,issue_id,status,started_at) VALUES (?,?,?,?)`,
			rid, id, "ok", "2026-01-01T00:00:00Z"); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := st.db.ExecContext(ctx,
		`INSERT INTO costs (id,issue_id,model,cost_usd,cost_cny,pricing_version,created_at)
		 VALUES ('c1',?,'m',0.5,3.6,'v1','2026-01-01T00:00:00.000000000Z'),('c2',?,'m',0.25,1.8,'v1','2026-01-01T00:00:00.000000000Z')`,
		id, id); err != nil {
		t.Fatal(err)
	}

	d, err = st.GetIssue(ctx, id)
	if err != nil {
		t.Fatal(err)
	}
	if d.ClaimedBy != "agent:t1" || d.Attempt != 2 || d.Runs != 2 {
		t.Fatalf("聚合错误：%+v", d)
	}
	if d.CostUSD < 0.749 || d.CostUSD > 0.751 || d.CostCNY < 5.3 || d.CostCNY > 5.5 {
		t.Fatalf("成本聚合错误：usd=%v cny=%v", d.CostUSD, d.CostCNY)
	}
}

func TestGetIssueNotFound(t *testing.T) {
	st := newIssueStore(t)
	if _, err := st.GetIssue(context.Background(), "file:nope"); !errors.Is(err, ErrIssueNotFound) {
		t.Fatalf("应返回 ErrIssueNotFound，得到 %v", err)
	}
}

// 内建板建票：来源固定 board，编号从 1 独立递增、不跟其它来源走，详情可查。
func TestCreateBoardIssue(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	// 先放一张别的来源的高编号票，确认 board 编号不跟着它走（独立前缀/独立序列）。
	if _, err := st.UpsertIssue(ctx, IssueInput{Ticket: ticket("999", "外部票", ""), Source: "file"}); err != nil {
		t.Fatal(err)
	}

	id1, err := st.CreateBoardIssue(ctx, "第一张内建票", "正文一")
	if err != nil {
		t.Fatalf("建票失败：%v", err)
	}
	id2, err := st.CreateBoardIssue(ctx, "  第二张内建票  ", "")
	if err != nil {
		t.Fatalf("建票失败：%v", err)
	}
	if id1 != "board:1" || id2 != "board:2" {
		t.Fatalf("内建板编号应独立从 1 递增，得到 %q / %q", id1, id2)
	}

	d, err := st.GetIssue(ctx, id1)
	if err != nil {
		t.Fatalf("查详情失败：%v", err)
	}
	if d.Source != "board" || d.Title != "第一张内建票" || d.Body != "正文一" || d.Status != "todo" {
		t.Errorf("新建内建票字段不符：%+v", d)
	}
	if d2, _ := st.GetIssue(ctx, id2); d2.Title != "第二张内建票" {
		t.Errorf("标题应去除首尾空白，得到 %q", d2.Title)
	}

	if _, err := st.CreateBoardIssue(ctx, "   ", ""); err == nil {
		t.Error("空标题应报错")
	}
}

// 并发建票不能撞号或互相覆盖（A6 静默失败）。
func TestCreateBoardIssueConcurrentUnique(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	const n = 20

	ids := make(chan string, n)
	errs := make(chan error, n)
	var wg sync.WaitGroup
	for i := 0; i < n; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			id, err := st.CreateBoardIssue(ctx, fmt.Sprintf("并发票-%d", i), "")
			if err != nil {
				errs <- err
				return
			}
			ids <- id
		}(i)
	}
	wg.Wait()
	close(ids)
	close(errs)

	for err := range errs {
		t.Fatalf("并发建票失败：%v", err)
	}
	seen := map[string]bool{}
	for id := range ids {
		if seen[id] {
			t.Fatalf("并发建票撞号：%s", id)
		}
		seen[id] = true
	}
	if len(seen) != n {
		t.Fatalf("应建出 %d 张票，得到 %d", n, len(seen))
	}
	var count int
	if err := st.db.QueryRowContext(ctx, "SELECT COUNT(*) FROM issues WHERE source='board'").Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != n {
		t.Fatalf("库中应有 %d 张 board 票，得到 %d", n, count)
	}
}

func issueIDs(issues []Issue) []string {
	ids := make([]string, len(issues))
	for i, it := range issues {
		ids[i] = it.ID
	}
	return ids
}

func equalStrings(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

func contains(ss []string, want string) bool {
	for _, s := range ss {
		if s == want {
			return true
		}
	}
	return false
}
