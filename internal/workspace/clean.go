// 工作区清理与「两道防误删闸」照抄 Sortie 的清理思路
// （internal/workspace/workspace.go 的 ListWorkspaceKeys + 终态查询，
// internal/orchestrator/reconcile.go 的年龄/锚点兜底；Apache-2.0 §4），
// 并落实 ADR 0004 缺点 3「无锚点一律不删、before_remove 必须照走」。
package workspace

import (
	"context"
	"encoding/json"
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
	Roots      []string    `json:"roots,omitempty"` // 本次实际扫描的工作区根（当前 + 项目级 + 历史）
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
// #92 扩展到「当前 root + 项目级 root + 历史 root（settings.workspace_roots）」逐个跑同一套 sweep，
// 覆盖改过 workspace.root 后留下的旧目录（ADR 0004 缺点 3）；worktree 删成功后再安全清掉对应的
// 本地 feat-<工单号> 分支（只删本工具创建的这类分支，绝不碰用户分支）。
func Clean(ctx context.Context, st *store.Store, root string, hooks Hooks) (CleanReport, error) {
	if strings.TrimSpace(root) == "" {
		return CleanReport{}, fmt.Errorf("工作区根目录为空，无法清理；请先在配置里设好 workspace.root")
	}
	roots, err := knownWorkspaceRoots(ctx, st, root)
	if err != nil {
		return CleanReport{}, err
	}
	rep := CleanReport{Root: filepath.Clean(root), Roots: roots, Removed: []CleanItem{}, Skipped: []CleanItem{}, Unanchored: []string{}}

	// 只保留当前存在的根目录：某个历史 root 已被整目录删掉时跳过它，不影响其它根。
	var existRoots []string
	for _, r := range roots {
		if fi, statErr := os.Stat(r); statErr == nil && fi.IsDir() {
			existRoots = append(existRoots, r)
		}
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

		// 闸 2：登记路径必须是某个已知工作区根的直接子目录（字面），再按真实路径复核。
		rootMatch := findContainingRoot(existRoots, p)
		if rootMatch == "" {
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
			// 目录已不在：顺手清掉可能残留的本地分支，再跳过。
			cleanupLocalBranch(ctx, ws)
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
		if !withinRootReal(rootMatch, p) {
			rep.Skipped = append(rep.Skipped, CleanItem{IssueID: ws.IssueID, Path: p, Reason: "路径解析后不在工作区根内，防误删跳过"})
			continue
		}

		// Remove 内部会先跑 before_remove 钩子，钩子失败则不删并返回错误。
		rmErr := Remove(ctx, Params{
			Root:       rootMatch,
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
		cleanupLocalBranch(ctx, ws)
		rep.Removed = append(rep.Removed, CleanItem{IssueID: ws.IssueID, Path: p})
	}

	// 无锚点目录：每个已知工作区根下有、但没有任何 workspaces 登记行的子目录，只提示不动。
	for _, r := range existRoots {
		entries, readErr := os.ReadDir(r)
		if readErr != nil {
			continue
		}
		for _, e := range entries {
			if !e.IsDir() {
				continue
			}
			p := filepath.Join(r, e.Name())
			if anchored[filepath.Clean(p)] {
				continue
			}
			rep.Unanchored = append(rep.Unanchored, p)
		}
	}
	sort.Strings(rep.Unanchored)
	return rep, nil
}

// workspaceRootsSetting 是 settings 里保存历史工作区根的键（JSON 字符串数组，见 docs/规格-数据表.md）。
const workspaceRootsSetting = "workspace_roots"

// knownWorkspaceRoots 汇总本次要扫描的工作区根：当前配置根 + 项目级覆盖根 + 历史根，去重保序。
func knownWorkspaceRoots(ctx context.Context, st *store.Store, currentRoot string) ([]string, error) {
	seen := make(map[string]bool)
	var roots []string
	add := func(r string) {
		r = strings.TrimSpace(r)
		if r == "" {
			return
		}
		c := filepath.Clean(r)
		if seen[c] {
			return
		}
		seen[c] = true
		roots = append(roots, c)
	}
	add(currentRoot)

	projects, err := st.ListProjects(ctx, true) // 含归档项目：历史目录也要能清
	if err != nil {
		return nil, fmt.Errorf("读取项目列表失败：%w", err)
	}
	for _, p := range projects {
		add(p.WorkspaceRoot)
	}

	raw, ok, err := st.GetSetting(ctx, workspaceRootsSetting)
	if err != nil {
		return nil, fmt.Errorf("读取历史工作区根失败：%w", err)
	}
	if ok {
		var hist []string
		if json.Unmarshal([]byte(raw), &hist) == nil {
			for _, r := range hist {
				add(r)
			}
		}
	}
	return roots, nil
}

// rememberWorkspaceRoot 把一个用过的 root 记进 settings 历史（去重），供将来跨 root 清理。
// 最佳努力：读写失败不阻断建工作区；单写入口下多次同 root 不会产生重复条目。
func rememberWorkspaceRoot(ctx context.Context, st *store.Store, root string) {
	root = strings.TrimSpace(root)
	if root == "" {
		return
	}
	c := filepath.Clean(root)
	var hist []string
	if raw, ok, err := st.GetSetting(ctx, workspaceRootsSetting); err == nil && ok {
		_ = json.Unmarshal([]byte(raw), &hist)
	}
	for _, r := range hist {
		if filepath.Clean(r) == c {
			return
		}
	}
	hist = append(hist, c)
	if b, err := json.Marshal(hist); err == nil {
		_ = st.SetSetting(ctx, workspaceRootsSetting, string(b))
	}
}

// findContainingRoot 返回第一个（按 roots 顺序）以 p 为直接子目录的根，找不到返回空串。
func findContainingRoot(roots []string, p string) string {
	for _, r := range roots {
		if withinRoot(r, p) {
			return r
		}
	}
	return ""
}

// cleanupLocalBranch 在 worktree 删除后安全清理对应的本地分支：只删本工具创建的
// feat-<工单号>[-slug] 分支，绝不碰用户分支；仓库不在或分支不存在时静默跳过。
func cleanupLocalBranch(ctx context.Context, ws store.Workspace) {
	if strings.TrimSpace(ws.RepoPath) == "" || strings.TrimSpace(ws.Branch) == "" {
		return
	}
	if !isToolBranch(ws.Branch, ws.IssueID) {
		return
	}
	if _, err := os.Stat(ws.RepoPath); err != nil {
		return
	}
	_ = deleteBranch(ctx, ws.RepoPath, ws.Branch)
}

// isToolBranch 判定分支是否本工具为某张票建的：feat-<工单号> 或以 feat-<工单号>- 开头。
func isToolBranch(branch, issueKey string) bool {
	if issueKey == "" || !strings.HasPrefix(branch, "feat-") {
		return false
	}
	prefix := "feat-" + issueKey
	return branch == prefix || strings.HasPrefix(branch, prefix+"-")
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
