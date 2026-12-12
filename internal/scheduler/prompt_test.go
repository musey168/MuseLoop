// 本文件是 #76 的提示词回归用例：首回合提示词必须把工单正文交给 agent、要求真干活并
// 用 gh 开真 PR，绝不再让 agent 建占位文件、也不许拿票号冒充 PR 号。
package scheduler

import (
	"strings"
	"testing"

	"github.com/musey168/museloop/internal/store"
)

// TestBuildPromptEmbedsTicketAndRequiresRealPR：代码票提示词要包含标题、正文（含可判定的小任务），
// 明确要求提交、push、gh pr create 与写 handoff.json，且不再出现占位文件 MUSELOOP_AGENT.md。
func TestBuildPromptEmbedsTicketAndRequiresRealPR(t *testing.T) {
	d := store.IssueDetail{Issue: store.Issue{
		ID: "github:o/r#42", Identifier: "42", Title: "修好登录页",
		Body:     "请新建 docs/answer.md，内容为：hello-museloop。",
		RepoURL:  "https://github.com/o/r",
		WorkType: "code",
		Extra:    map[string]any{},
	}}
	p := buildPrompt(d, "feat-42-fix")
	for _, want := range []string{
		"修好登录页", "docs/answer.md", "hello-museloop",
		"feat-42-fix", "commit", "push", "gh pr create",
		".museloop/handoff.json", "pr_number", "error",
	} {
		if !strings.Contains(p, want) {
			t.Errorf("提示词应含 %q，实际：\n%s", want, p)
		}
	}
	if strings.Contains(p, "MUSELOOP_AGENT.md") {
		t.Errorf("提示词不应再让 agent 建占位文件，实际：\n%s", p)
	}
}

// TestBuildPromptIncludesComments：票面有评论时一并写进提示词，避免 agent 丢失关键上下文。
func TestBuildPromptIncludesComments(t *testing.T) {
	d := store.IssueDetail{Issue: store.Issue{
		ID: "github:o/r#43", Identifier: "43", Title: "加接口",
		Body:     "按评论里的字段实现。",
		WorkType: "code",
		Extra: map[string]any{
			"_comments": []any{
				map[string]any{"body": "请返回 JSON，键名用 answer", "user": map[string]any{"login": "alice"}},
			},
		},
	}}
	p := buildPrompt(d, "feat-43-x")
	if !strings.Contains(p, "请返回 JSON，键名用 answer") {
		t.Errorf("提示词应含票面评论正文，实际：\n%s", p)
	}
}
