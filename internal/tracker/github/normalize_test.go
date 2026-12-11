package github

import (
	"encoding/json"
	"os"
	"reflect"
	"testing"
)

func loadNormalizeFixture(t *testing.T) (map[string]any, rawIssue, []rawComment) {
	t.Helper()
	issueRaw, err := os.ReadFile("testdata/issue_with_fields.json")
	if err != nil {
		t.Fatalf("读 issue 夹具失败：%v", err)
	}
	commentsRaw, err := os.ReadFile("testdata/comments.json")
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
	var comments []rawComment
	if err := json.Unmarshal(commentsRaw, &comments); err != nil {
		t.Fatalf("解析评论夹具失败：%v", err)
	}
	return issueMap, issue, comments
}

// 验收②：标签、负责人、优先级、评论、里程碑都归一。
func TestNormalizeFields(t *testing.T) {
	issueMap, issue, comments := loadNormalizeFixture(t)
	tk := Normalize("musey168", "museloop", issueMap, issue, comments)

	if tk.ID != "musey168/museloop#123" {
		t.Errorf("工单号 = %q，期望 musey168/museloop#123", tk.ID)
	}
	if tk.Title != "带里程碑与负责人的票" {
		t.Errorf("标题 = %q", tk.Title)
	}
	if tk.Body != "正文内容：复现步骤见下。" {
		t.Errorf("正文 = %q", tk.Body)
	}
	if tk.State != "open" {
		t.Errorf("状态 = %q", tk.State)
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
	if tk.RepoURL != "https://github.com/musey168/museloop" {
		t.Errorf("仓库地址 = %q", tk.RepoURL)
	}
	if tk.URL != "https://github.com/musey168/museloop/issues/123" {
		t.Errorf("链接 = %q", tk.URL)
	}
	if tk.CreatedAt != "2026-03-01T10:00:00Z" || tk.UpdatedAt != "2026-03-02T11:30:00Z" {
		t.Errorf("时间 = %q / %q", tk.CreatedAt, tk.UpdatedAt)
	}
	if len(tk.Comments) != 2 {
		t.Fatalf("评论数 = %d，期望 2", len(tk.Comments))
	}
	if tk.Comments[0].Author != "bob" || tk.Comments[0].Body != "我复现了这个问题。" {
		t.Errorf("第一条评论 = %+v", tk.Comments[0])
	}
	if tk.Comments[1].ID != "9002" {
		t.Errorf("第二条评论 ID = %q", tk.Comments[1].ID)
	}
}

// 验收②：平台原始 JSON 原样进 extra，里程碑等平台字段不丢。
func TestNormalizeExtraRaw(t *testing.T) {
	issueMap, issue, comments := loadNormalizeFixture(t)
	tk := Normalize("musey168", "museloop", issueMap, issue, comments)

	milestone, ok := tk.Extra["milestone"].(map[string]any)
	if !ok {
		t.Fatalf("extra.milestone 应为原始对象，实际 %T", tk.Extra["milestone"])
	}
	if milestone["title"] != "v1.0" {
		t.Errorf("extra.milestone.title = %v", milestone["title"])
	}
	if num, _ := tk.Extra["number"].(float64); num != 123 {
		t.Errorf("extra.number 应原样保留，实际 %v", tk.Extra["number"])
	}
	rawComments, ok := tk.Extra["_comments"].([]any)
	if !ok || len(rawComments) != 2 {
		t.Fatalf("extra._comments 应为 2 条原始评论，实际 %v", tk.Extra["_comments"])
	}
	first, _ := rawComments[0].(map[string]any)
	if first["body"] != "我复现了这个问题。" {
		t.Errorf("原始评论正文 = %v", first["body"])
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
		{[]string{"priority:3", "priority:1"}, intp(1)}, // 多个取最高优先级（数字最小）
		{[]string{"priority:x"}, nil},
	}
	for _, c := range cases {
		got := parsePriority(c.labels)
		if !equalIntPtr(got, c.want) {
			t.Errorf("parsePriority(%v) = %v，期望 %v", c.labels, deref(got), deref(c.want))
		}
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
