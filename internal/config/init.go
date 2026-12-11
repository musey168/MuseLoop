package config

import (
	"fmt"
	"os"
	"path/filepath"
)

// FileResult 描述一份骨架文件的生成结果。
type FileResult struct {
	Path    string
	Created bool // true=新建；false=已存在，未覆盖
}

const userSkeleton = `# museloop 用户层配置：这台机器怎么跑
# 这里只放机器相关设置；凭据只写来源（环境变量名），绝不写明文密钥。

workspace:
  # 工作区根目录：每张工单在这里开一个 git worktree
  root: ~/Desktop/mwt

# 全局同时最多跑几个 agent（受本机内存约束，8GB 机器建议不超过 6）
max_concurrent_agents: 10

# harness 实现，当前只支持 codex
harness: codex

codex:
  # codex 可执行文件路径；已加入 PATH 就写 codex
  path: codex

# 项目注册表：项目 id -> 项目配置文件路径（多仓库项目用）
# 单仓库项目默认读仓库根的 museloop.yaml，无需在此登记
projects: {}

# 凭据不写进本文件，只写来源，例如：
#   GITHUB_TOKEN  由同名环境变量提供
#   MINIMAX_API_KEY  由同名环境变量提供
`

const repoSkeleton = `# museloop 仓库层配置：这个项目怎么跑
# 本文件跟着 git 走；凭据只写来源，不写明文。
# 以下各段是待填项，按需取消注释并填写：

# 任务源：绑定 GitHub / GitLab / 文件型 / 内建需求板等
# source:
#   kind: github
#   repo: owner/name

# 仓库定位：声明本机已有的 checkout，引擎按 git remote 匹配票上的仓库地址
# 匹配不上会把票打回并说明缺哪个远端，不猜
# repos:
#   - path: ~/Desktop/museloop
#     name: museloop
#     default_branch: dev

# 派工规则：哪些状态可做、标签过滤等
# dispatch:
#   active_states: [todo, ready]
#   query_filter: "label:agent-ready"

# 角色引用：仓库 roles/ 下的角色
# roles: [developer]

# 反应配置：CI 失败、评审评论回灌等
# reactions: {}

# 人工门：需要人介入的节点
# gates: []
`

// WriteSkeletons 生成用户层与仓库层两份配置骨架。已存在的文件不覆盖。
func WriteSkeletons(userPath, repoPath string) ([]FileResult, error) {
	results := make([]FileResult, 0, 2)
	for _, f := range []struct{ path, body string }{
		{userPath, userSkeleton},
		{repoPath, repoSkeleton},
	} {
		created, err := writeIfAbsent(f.path, f.body)
		if err != nil {
			return nil, err
		}
		results = append(results, FileResult{Path: f.path, Created: created})
	}
	return results, nil
}

func writeIfAbsent(path, body string) (bool, error) {
	if _, err := os.Stat(path); err == nil {
		return false, nil
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return false, fmt.Errorf("创建目录 %s 失败：%w", filepath.Dir(path), err)
	}
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		return false, fmt.Errorf("写入 %s 失败：%w", path, err)
	}
	return true, nil
}
