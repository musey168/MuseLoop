// 工作区清理与「两道防误删闸」照抄 Sortie 的清理思路
// （internal/workspace/workspace.go 的 ListWorkspaceKeys + 终态查询，
// internal/orchestrator/reconcile.go 的年龄/锚点兜底；Apache-2.0 §4），
// 并落实 ADR 0004 缺点 3「无锚点一律不删、before_remove 必须照走」。
package workspace

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/musey168/museloop/internal/store"
)

// terminalStatuses 是可以清理其工作区的终态工单状态（docs/规格-数据表.md · issues.status）。
var terminalStatuses = map[string]bool{"done": true, "failed": true, "closed": true}

// View 是「工作区 + 对应工单」的展示视图，供 musey workspace list 用。
type View struct {
	IssueID     string `json:"issue_id"`     // 工作区键（目录名），登记表主键
	Identifier  string `json:"identifier"`   // 平台工单号，如 #92 / 76
	Title       string `json:"title"`        // 工单标题
	Path        string `json:"path"`         // 工作区目录
	Branch      string `json:"branch"`       // 分支名
	State       string `json:"state"`        // 工作区登记状态 active/terminal/orphaned
	IssueStatus string `json:"issue_status"` // 工单状态 done/failed/closed/...
	Exists      bool   `json:"exists"`       // 目录当前是否还在
}

// CleanItem 是一条清理动作（已删或跳过）。
type CleanItem struct {
	IssueID string `json:"issue_id,omitempty"`
	Path    string `json:"path"`
	Reason  string `json:"reason,omitempty"` // 仅跳过项有值
}

// CleanReport 是一次清理的结果：删了哪些、跳过哪些及原因、哪些目录无锚点只提示。
type CleanReport struct {
	Root       string      `json:"root"`
	Removed    []CleanItem `json:"removed"`
	Skipped    []CleanItem `json:"skipped"`
	Unanchored []string    `json:"unanchored"`
}

// issuesByKey 把全部工单按工作区键归组：键 = WorkspaceKey(identifier 或 id)。
// 同一键命中多张工单时保留全部，供清理阶段判为「锚点歧义」而跳过。
func issuesByKey(ctx context.Context, st *store.Store) (map[string][]store.Issue, error) {
	issues, err := st.ListIssues(ctx, store.IssueFilter{})
	if err != nil {
		return nil, err
	}
	m := make(map[string][]store.Issue, len(issues))
	for _, iss := range issues {
		key := iss.Identifier
		if strings.TrimSpace(key) == "" {
			key = iss.ID
		}
		k := WorkspaceKey(key)
		m[k] = append(m[k], iss)
	}
	return m, nil
}

// List 列出全部工作区及其状态，并把工作区键映射回工单（标识、标题、状态）。
func List(ctx context.Context, st *store.Store) ([]View, error) {
	rows, err := st.ListWorkspaces(ctx)
	if err != nil {
		return nil, err
	}
	byKey, err := issuesByKey(ctx, st)
	if err != nil {
		return nil, err
	}
	views := make([]View, 0, len(rows))
	for _, ws := range rows {
		v := View{
			IssueID: ws.IssueID,
			Path:    ws.Path,
			Branch:  ws.Branch,
			State:   ws.State,
		}
		if _, statErr := os.Stat(ws.Path); statErr == nil {
			v.Exists = true
		}
		if list := byKey[ws.IssueID]; len(list) == 1 {
			v.Identifier = list[0].Identifier
			v.Title = list[0].Title
			v.IssueStatus = list[0].Status
		}
		views = append(views, v)
	}
	return views, nil
}

// Clean 清理「终态工单」的工作区，删前先跑 before_remove 钩子（钩子失败则不删）。
//
// 两道防误删闸，缺一不删：
//  1. 终态闸：对应工单状态必须是 done / failed / closed；查不到工单或非终态一律跳过。
//  2. 锚点+路径闸：必须有 workspaces 登记行（锚点），且登记路径解析后必须是工作区根的
//     直接子目录（不跳出根、不经符号链接逃逸）；否则跳过。
//
// 另：工作区根下没有 workspaces 登记行的目录（无锚点）一律只在 Unanchored 里提示，不删。
//
// shortcut: 本票只扫当前 workspace.root 的直接子目录；历史 root 的清理属崩溃恢复（ADR 0004 启动 sweep），
// 需要时再扩展为遍历 settings.workspace_roots 逐个跑同一套 sweep。
func Clean(ctx context.Context, st *store.Store, root string, hooks Hooks) (CleanReport, error) {
	rep := CleanReport{Root: root, Removed: []CleanItem{}, Skipped: []CleanItem{}, Unanchored: []string{}}
	if strings.TrimSpace(root) == "" {
		return rep, fmt.Errorf("工作区根目录为空，无法清理；请先在配置里设好 workspace.root")
	}
	rootClean := filepath.Clean(root)
	if _, err := os.Stat(rootClean); os.IsNotExist(err) {
		return rep, nil // 根目录不存在，没有可清理的工作区
	} else if err != nil {
		return rep, fmt.Errorf("检查工作区根目录 %q 失败：%w", rootClean, err)
	}

	rows, err := st.ListWorkspaces(ctx)
	if err != nil {
		return rep, fmt.Errorf("读取工作区登记失败：%w", err)
	}
	byKey, err := issuesByKey(ctx, st)
	if err != nil {
		return rep, fmt.Errorf("读取工单失败：%w", err)
	}

	anchored := make(map[string]bool, len(rows))
	for _, ws := range rows {
		p := filepath.Clean(ws.Path)
		anchored[p] = true

		// 闸 2：登记路径必须是工作区根的直接子目录（先按字面，再按解析符号链接后的真实路径）。
		if !withinRoot(rootClean, p) {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "路径不在工作区根内，防误删跳过"})
			continue
		}
		list := byKey[ws.IssueID]
		if len(list) == 0 {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "无对应工单，缺锚点跳过"})
			continue
		}
		if len(list) > 1 {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "工作区键对应多张工单，锚点歧义跳过"})
			continue
		}
		iss := list[0]

		// 闸 1：只清终态工单。
		if !terminalStatuses[iss.Status] {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "工单未终态（" + iss.Status + "），跳过"})
			continue
		}
		fi, statErr := os.Stat(p)
		if os.IsNotExist(statErr) {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "目录已不存在，跳过"})
			continue
		}
		if statErr != nil {
			return rep, fmt.Errorf("检查工作区目录 %q 失败：%w", p, statErr)
		}
		if !fi.IsDir() {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "路径不是目录，跳过"})
			continue
		}
		if !withinRootReal(rootClean, p) {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "路径解析后不在工作区根内，防误删跳过"})
			continue
		}

		// Remove 内部会先跑 before_remove 钩子，钩子失败则不删并返回错误。
		rmErr := Remove(ctx, Params{
			Root:       filepath.Dir(p),
			IssueID:    filepath.Base(p),
			Identifier: iss.Identifier,
			Title:      iss.Title,
			RepoPath:   ws.RepoPath,
			RepoURL:    iss.RepoURL,
			Hooks:      hooks,
		})
		if rmErr != nil {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "未删除：" + rmErr.Error()})
			continue
		}
		if err := st.SetWorkspaceState(ctx, ws.IssueID, "terminal"); err != nil {
			return rep, fmt.Errorf("删除后更新工作区状态失败（工单 %s）：%w", ws.IssueID, err)
		}
		rep.Removed = append(rep.Removed, CleanItem{IssueID: ws.IssueID, Path: p})
	}

	// 无锚点目录：工作区根下有、但没有任何 workspaces 登记行的子目录，只提示不动。
	entries, err := os.ReadDir(rootClean)
	if err != nil {
		return rep, fmt.Errorf("读取工作区根目录 %q 失败：%w", rootClean, err)
	}
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		p := filepath.Join(rootClean, e.Name())
		if anchored[filepath.Clean(p)] {
			continue
		}
		rep.Unanchored = append(rep.Unanchored, p)
	}
	sort.Strings(rep.Unanchored)
	return rep, nil
}

// withinRoot 判定 p 是否是 root 的直接子目录（字面路径，不解析符号链接）。
func withinRoot(root, p string) bool {
	rel, err := filepath.Rel(root, p)
	if err != nil {
		return false
	}
	if rel == "." || rel == ".." || strings.HasPrefix(rel, ".."+string(os.PathSeparator)) {
		return false
	}
	// 必须是直接子目录：rel 里不能再有分隔符（防 root/a/b 这种更深的路径被当成子目录删除）。
	return !strings.ContainsRune(rel, os.PathSeparator)
}

// withinRootReal 在 withinRoot 基础上解析符号链接，挡住「登记路径是根内软链、却指向根外」的逃逸。
func withinRootReal(root, p string) bool {
	realRoot, err := filepath.EvalSymlinks(root)
	if err != nil {
		realRoot = root
	}
	realPath, err := filepath.EvalSymlinks(p)
	if err != nil {
		return false
	}
	return withinRoot(filepath.Clean(realRoot), filepath.Clean(realPath))
}
