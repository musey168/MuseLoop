package filetask_test

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/musey168/museloop/internal/tracker/filetask"
)

func write(t *testing.T, dir, name, content string) string {
	t.Helper()
	p := filepath.Join(dir, name)
	if err := os.WriteFile(p, []byte(content), 0o644); err != nil {
		t.Fatalf("写测试文件失败：%v", err)
	}
	return p
}

// 验收①：好文件解析后标题、正文、标签、优先级、负责人、仓库地址都在。
func TestParseFileFullFields(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "102.yaml", `
title: 修复登录按钮
body: 用户点登录没反应，需要排查
labels: [bug, frontend]
priority: 1
assignee: alice
repo: git@github.com:acme/web.git
state: todo
url: https://example.com/issues/102
created_at: 2026-03-01T10:00:00Z
updated_at: 2026-03-02T11:00:00Z
comments:
  - author: bob
    body: 复现了
    created_at: 2026-03-02T12:00:00Z
`)

	tk, err := filetask.ParseFile(p)
	if err != nil {
		t.Fatalf("好文件不应报错：%v", err)
	}

	if tk.Title != "修复登录按钮" {
		t.Errorf("标题 = %q", tk.Title)
	}
	if tk.Body != "用户点登录没反应，需要排查" {
		t.Errorf("正文 = %q", tk.Body)
	}
	if !reflect.DeepEqual(tk.Labels, []string{"bug", "frontend"}) {
		t.Errorf("标签 = %v", tk.Labels)
	}
	if tk.Priority == nil || *tk.Priority != 1 {
		t.Errorf("优先级 = %v", tk.Priority)
	}
	if tk.Assignee != "alice" {
		t.Errorf("负责人 = %q", tk.Assignee)
	}
	if tk.RepoURL != "git@github.com:acme/web.git" {
		t.Errorf("仓库地址 = %q", tk.RepoURL)
	}
	if tk.State != "todo" {
		t.Errorf("状态 = %q", tk.State)
	}
	if tk.URL != "https://example.com/issues/102" {
		t.Errorf("链接 = %q", tk.URL)
	}
	if tk.CreatedAt != "2026-03-01T10:00:00Z" || tk.UpdatedAt != "2026-03-02T11:00:00Z" {
		t.Errorf("时间 = %q / %q", tk.CreatedAt, tk.UpdatedAt)
	}
	if len(tk.Comments) != 1 || tk.Comments[0].Author != "bob" || tk.Comments[0].Body != "复现了" {
		t.Errorf("评论 = %+v", tk.Comments)
	}
}

// 验收②：文件名就是工单号，文件里再写 id 也不作数。
func TestParseFileIDFromFilename(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "999.yaml", "id: abc\ntitle: 文件名才是号\n")

	tk, err := filetask.ParseFile(p)
	if err != nil {
		t.Fatalf("不应报错：%v", err)
	}
	if tk.ID != "999" {
		t.Errorf("工单号应取文件名 999，实际 = %q", tk.ID)
	}
}

// 验收③：平台特有字段原样进 Extra，已知字段不进 Extra。
func TestParseFileExtraPreserved(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "1.yaml", `
title: 带平台字段
priority: 2
labels: [infra]
milestone: v1.2
sprint: 42
custom:
  owner: team-a
  flags: [x, y]
`)

	tk, err := filetask.ParseFile(p)
	if err != nil {
		t.Fatalf("不应报错：%v", err)
	}
	if tk.Extra["milestone"] != "v1.2" {
		t.Errorf("milestone = %v", tk.Extra["milestone"])
	}
	if tk.Extra["sprint"] != 42 {
		t.Errorf("sprint = %v", tk.Extra["sprint"])
	}
	custom, ok := tk.Extra["custom"].(map[string]any)
	if !ok || custom["owner"] != "team-a" {
		t.Errorf("custom 嵌套字段应原样保留，实际 = %v", tk.Extra["custom"])
	}
	for _, k := range []string{"title", "priority", "labels"} {
		if _, ok := tk.Extra[k]; ok {
			t.Errorf("已知字段 %q 不应进 Extra", k)
		}
	}
}

// 验收④：缺字段用默认值补齐，不报错。
func TestParseFileDefaults(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "7.yaml", "title: 只有标题\n")

	tk, err := filetask.ParseFile(p)
	if err != nil {
		t.Fatalf("缺字段不应报错：%v", err)
	}
	if tk.Body != "" || tk.Assignee != "" || tk.RepoURL != "" || tk.URL != "" {
		t.Errorf("缺失字符串字段应补空串：%+v", tk)
	}
	if tk.Priority != nil {
		t.Errorf("缺失优先级应为 nil，实际 %v", tk.Priority)
	}
	if tk.Labels == nil || len(tk.Labels) != 0 {
		t.Errorf("缺失标签应为非 nil 空切片，实际 %v", tk.Labels)
	}
	if tk.Comments == nil {
		t.Errorf("缺失评论应为非 nil 空切片")
	}
	if tk.State != "todo" {
		t.Errorf("缺失状态应默认 todo，实际 %q", tk.State)
	}
	if len(tk.Extra) != 0 {
		t.Errorf("无平台字段时 Extra 应为空，实际 %v", tk.Extra)
	}
}

// 空文件也应视为全部缺省，不报错。
func TestParseFileEmpty(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "5.yaml", "")

	tk, err := filetask.ParseFile(p)
	if err != nil {
		t.Fatalf("空文件不应报错：%v", err)
	}
	if tk.ID != "5" || tk.State != "todo" {
		t.Errorf("空文件默认值不对：%+v", tk)
	}
}

// 验收⑤：字段类型写错要指出文件和字段，不给一句含糊的「解析失败」。
func TestParseFileBadFieldNamesFileAndField(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "9.yaml", "title: ok\npriority: high\n")

	_, err := filetask.ParseFile(p)
	if err == nil {
		t.Fatal("优先级写成字符串应报错")
	}
	msg := err.Error()
	if !strings.Contains(msg, "9.yaml") {
		t.Errorf("错误应包含文件名，实际：%s", msg)
	}
	if !strings.Contains(msg, "priority") {
		t.Errorf("错误应包含字段名 priority，实际：%s", msg)
	}
}

// 标签写错类型也要指出文件 + 字段。
func TestParseFileBadLabels(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "11.yaml", "title: ok\nlabels: bug\n")

	_, err := filetask.ParseFile(p)
	if err == nil {
		t.Fatal("标签写成字符串应报错")
	}
	msg := err.Error()
	if !strings.Contains(msg, "11.yaml") || !strings.Contains(msg, "labels") {
		t.Errorf("错误应含文件名和 labels 字段，实际：%s", msg)
	}
}

// YAML 语法坏掉要报出文件名（带行号）。
func TestParseFileSyntaxErrorNamesFile(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "bad.yaml", "title: [unclosed\n")

	_, err := filetask.ParseFile(p)
	if err == nil {
		t.Fatal("语法错误应报错")
	}
	if !strings.Contains(err.Error(), "bad.yaml") {
		t.Errorf("错误应包含文件名，实际：%s", err.Error())
	}
}

// 顶层不是键值映射要报清楚。
func TestParseFileNotMapping(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "12.yaml", "- a\n- b\n")

	_, err := filetask.ParseFile(p)
	if err == nil {
		t.Fatal("顶层是列表应报错")
	}
	msg := err.Error()
	if !strings.Contains(msg, "12.yaml") || !strings.Contains(msg, "映射") {
		t.Errorf("错误应说明顶层不是映射并含文件名，实际：%s", msg)
	}
}

// LoadDir：扫描目录、按工单号排序、忽略非 yaml 文件。
func TestLoadDirScansAndSorts(t *testing.T) {
	dir := t.TempDir()
	write(t, dir, "2.yaml", "title: 二\n")
	write(t, dir, "10.yaml", "title: 十\n")
	write(t, dir, "notes.txt", "忽略我\n")

	tickets, err := filetask.LoadDir(dir)
	if err != nil {
		t.Fatalf("不应报错：%v", err)
	}
	ids := make([]string, len(tickets))
	for i, tk := range tickets {
		ids[i] = tk.ID
	}
	if !reflect.DeepEqual(ids, []string{"10", "2"}) {
		t.Errorf("工单号应排序，实际 = %v", ids)
	}
}

// LoadDir：目录里有一个坏文件，报错要指出是哪个文件。
func TestLoadDirReportsBadFile(t *testing.T) {
	dir := t.TempDir()
	write(t, dir, "1.yaml", "title: 好\n")
	write(t, dir, "oops.yaml", "priority: 高\n")

	_, err := filetask.LoadDir(dir)
	if err == nil {
		t.Fatal("目录含坏文件应报错")
	}
	msg := err.Error()
	if !strings.Contains(msg, "oops.yaml") || !strings.Contains(msg, "priority") {
		t.Errorf("错误应指出坏文件和字段，实际：%s", msg)
	}
}

// 验收：work_type 归一进交付类型；缺省为空（落库按 code）。
func TestParseFileWorkType(t *testing.T) {
	dir := t.TempDir()
	p := write(t, dir, "1.yaml", "title: 调研\nwork_type: research\n")
	tk, err := filetask.ParseFile(p)
	if err != nil {
		t.Fatalf("好文件不应报错：%v", err)
	}
	if tk.WorkType != "research" {
		t.Errorf("work_type = %q，期望 research", tk.WorkType)
	}

	p2 := write(t, dir, "2.yaml", "title: 没写类型\n")
	tk2, err := filetask.ParseFile(p2)
	if err != nil {
		t.Fatalf("缺工作类型不应报错：%v", err)
	}
	if tk2.WorkType != "" {
		t.Errorf("缺省 work_type 应为空，得到 %q", tk2.WorkType)
	}
}
