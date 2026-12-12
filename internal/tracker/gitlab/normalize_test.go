package gitlab

import (
	"context"
	"encoding/json"
	"os"
	"reflect"
	"testing"

	"github.com/musey168/museloop/internal/store"
)

func loadNormalizeFixture(t *testing.T) (map[string]any, rawIssue, []rawNote) {
	t.Helper()
	issueRaw, err := os.ReadFile("testdata/issue_with_fields.json")
	if err != nil {
		t.Fatalf("读 issue 夹具失败：%v", err)
	}
	notesRaw, err := os.ReadFile("testdata/notes.json")
	if err != nil {
		t.Fatalf("读评论夹具失败：%v", err)
	}
	var issueMap map[string]any
	if err := json.Unmarshal(issueRaw, &issueMap); err != nil {
		t.Fatalf("解析 issue 夹具失败：%v", err)
	}
	var issue rawIssue
	if err := json.Unmarshal(issueRaw, &issue); err != nil {
		t.Fatalf("解析 issue 结构失败：%v", err)
	}
	var notes []rawNote
	if err := json.Unmarshal(notesRaw, &notes); err != nil {
		t.Fatalf("解析评论夹具失败：%v", err)
	}
	return issueMap, issue, notes
}

// 标签、负责人、优先级、评论、里程碑都归一，口径与 GitHub 一致。
func TestNormalizeFields(t *testing.T) {
	issueMap, issue, notes := loadNormalizeFixture(t)
	tk := Normalize("https://gitlab.com", "musey168/museloop", issueMap, issue, notes)

	if tk.ID != "gitlab.com/musey168/museloop#123" {
		t.Errorf("工单号 = %q，期望 gitlab.com/musey168/museloop#123", tk.ID)
	}
	if tk.Title != "带里程碑与负责人的票" {
		t.Errorf("标题 = %q", tk.Title)
	}
	if tk.Body != "正文内容：复现步骤见下。" {
		t.Errorf("正文（description）= %q", tk.Body)
	}
	if tk.State != "open" {
		t.Errorf("状态应把 opened 归一成 open，实际 %q", tk.State)
	}
	if !reflect.DeepEqual(tk.Labels, []string{"bug", "priority:1"}) {
		t.Errorf("标签 = %v", tk.Labels)
	}
	if tk.Priority == nil || *tk.Priority != 1 {
		t.Errorf("优先级应从 priority:1 解析为 1，得到 %v", tk.Priority)
	}
	if tk.Assignee != "alice" {
		t.Errorf("负责人 = %q", tk.Assignee)
	}
	if tk.RepoURL != "https://gitlab.com/musey168/museloop" {
		t.Errorf("仓库地址 = %q", tk.RepoURL)
	}
	if tk.URL != "https://gitlab.com/musey168/museloop/-/work_items/123" {
		t.Errorf("链接 = %q", tk.URL)
	}
	if tk.CreatedAt != "2026-03-01T10:00:00.000Z" || tk.UpdatedAt != "2026-03-02T11:30:00.000Z" {
		t.Errorf("时间 = %q / %q", tk.CreatedAt, tk.UpdatedAt)
	}
	// 夹具 3 条 note 里有 1 条 system，应只剩 2 条人写的评论。
	if len(tk.Comments) != 2 {
		t.Fatalf("评论数 = %d，期望 2（system note 要剔除）", len(tk.Comments))
	}
	if tk.Comments[0].Author != "bob" || tk.Comments[0].Body != "我复现了这个问题。" {
		t.Errorf("第一条评论 = %+v", tk.Comments[0])
	}
	if tk.Comments[1].ID != "9002" {
		t.Errorf("第二条评论 ID = %q", tk.Comments[1].ID)
	}
}

// 平台原始 JSON 原样进 extra，里程碑等平台字段不丢。
func TestNormalizeExtraRaw(t *testing.T) {
	issueMap, issue, notes := loadNormalizeFixture(t)
	tk := Normalize("https://gitlab.com", "musey168/museloop", issueMap, issue, notes)

	milestone, ok := tk.Extra["milestone"].(map[string]any)
	if !ok {
		t.Fatalf("extra.milestone 应为原始对象，实际 %T", tk.Extra["milestone"])
	}
	if milestone["title"] != "v1.0" {
		t.Errorf("extra.milestone.title = %v", milestone["title"])
	}
	if num, _ := tk.Extra["iid"].(float64); num != 123 {
		t.Errorf("extra.iid 应原样保留，实际 %v", tk.Extra["iid"])
	}
	rawNotes, ok := tk.Extra["_comments"].([]any)
	if !ok || len(rawNotes) != 2 {
		t.Fatalf("extra._comments 应为 2 条原始评论，实际 %v", tk.Extra["_comments"])
	}
	first, _ := rawNotes[0].(map[string]any)
	if first["body"] != "我复现了这个问题。" {
		t.Errorf("原始评论正文 = %v", first["body"])
	}
}

func TestNormalizeStateMapping(t *testing.T) {
	cases := map[string]string{"opened": "open", "closed": "closed", "Open": "open", "weird": "weird"}
	for in, want := range cases {
		if got := normalizeState(in); got != want {
			t.Errorf("normalizeState(%q) = %q，期望 %q", in, got, want)
		}
	}
}

func TestParsePriority(t *testing.T) {
	cases := []struct {
		labels []string
		want   *int
	}{
		{[]string{"bug"}, nil},
		{[]string{"priority:2"}, intp(2)},
		{[]string{"priority/3"}, intp(3)},
		{[]string{"priority 4"}, intp(4)},
		{[]string{"P0"}, intp(0)},
		{[]string{"high"}, intp(1)},
		{[]string{"low"}, intp(3)},
		{[]string{"priority:3", "priority:1"}, intp(1)},
		{[]string{"priority:x"}, nil},
	}
	for _, c := range cases {
		got := parsePriority(c.labels)
		if !equalIntPtr(got, c.want) {
			t.Errorf("parsePriority(%v) = %v，期望 %v", c.labels, deref(got), deref(c.want))
		}
	}
}

// 落库后的主键应是 gitlab:<host>/<project>#<iid>：store 会补上 source 前缀，
// 所以 Ticket.ID 只带 <host>/<project>#<iid>，否则会双前缀。
func TestNormalizedIDPersistsWithSourcePrefix(t *testing.T) {
	issueMap, issue, notes := loadNormalizeFixture(t)
	tk := Normalize("https://gitlab.com", "musey168/museloop", issueMap, issue, notes)

	st, err := store.Open(context.Background(), t.TempDir()+"/musey.db")
	if err != nil {
		t.Fatalf("打开存储失败：%v", err)
	}
	defer st.Close()
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("迁移失败：%v", err)
	}
	id, err := st.SyncIssue(context.Background(), store.IssueInput{Ticket: tk, Source: "gitlab"})
	if err != nil {
		t.Fatalf("落库失败：%v", err)
	}
	if id != "gitlab:gitlab.com/musey168/museloop#123" {
		t.Fatalf("落库主键 = %q，期望 gitlab:gitlab.com/musey168/museloop#123", id)
	}
}

// RepoURL 与 ID 必须从配置的 BaseURL 推导，保留自建的 scheme/端口/子路径。
func TestRepoURLAndIDFromBaseURL(t *testing.T) {
	issueMap, issue, notes := loadNormalizeFixture(t)
	cases := []struct {
		name     string
		baseURL  string
		project  string
		wantRepo string
		wantID   string
	}{
		{
			name:     "https 默认站",
			baseURL:  "https://gitlab.com",
			project:  "group/proj",
			wantRepo: "https://gitlab.com/group/proj",
			wantID:   "gitlab.com/group/proj#123",
		},
		{
			name:     "http 自建带端口",
			baseURL:  "http://gitlab.example.com:8080",
			project:  "group/proj",
			wantRepo: "http://gitlab.example.com:8080/group/proj",
			wantID:   "gitlab.example.com:8080/group/proj#123",
		},
		{
			name:     "http 自建带子路径",
			baseURL:  "http://gitlab.example.com:8080/gitlab",
			project:  "group/sub/proj",
			wantRepo: "http://gitlab.example.com:8080/gitlab/group/sub/proj",
			wantID:   "gitlab.example.com:8080/gitlab/group/sub/proj#123",
		},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			tk := Normalize(c.baseURL, c.project, issueMap, issue, notes)
			if tk.RepoURL != c.wantRepo {
				t.Errorf("RepoURL = %q，期望 %q", tk.RepoURL, c.wantRepo)
			}
			if tk.ID != c.wantID {
				t.Errorf("ID = %q，期望 %q", tk.ID, c.wantID)
			}
		})
	}
}

func intp(v int) *int { return &v }

func deref(p *int) any {
	if p == nil {
		return nil
	}
	return *p
}

func equalIntPtr(a, b *int) bool {
	if a == nil || b == nil {
		return a == nil && b == nil
	}
	return *a == *b
}
