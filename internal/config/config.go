// Package config 负责读取 museloop 的两层配置（用户层 + 仓库层）、按同名键覆盖合并并校验。
// 校验失败时返回 *ConfigError，指明是哪个键、期望什么，不做静默降级（ADR 0007）。
package config

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"

	"gopkg.in/yaml.v3"

	"github.com/musey168/museloop/internal/repo"
)

// 默认值。端口与监听地址不在这里：服务固定只绑 127.0.0.1:7878，配置文件改不动对外暴露。
const (
	DefaultMaxConcurrentAgents = 10
	DefaultHarness             = "codex"
	defaultWorkspaceRoot       = "~/Desktop/mwt"
	defaultCodexPath           = "codex"
	DefaultHookTimeoutMS       = 60000
)

// 支持的用户层/仓库层顶层键，用于报错时列出期望值。
var topLevelKeys = []string{"workspace", "max_concurrent_agents", "harness", "codex", "repos", "projects", "hooks"}

// WorkspaceConfig 是工作区相关设置。
type WorkspaceConfig struct {
	Root string
}

// CodexConfig 是 codex 相关设置。
type CodexConfig struct {
	Path string
}

// HooksConfig 是四个工作区生命周期钩子的脚本；空串表示该钩子不跑。
type HooksConfig struct {
	AfterCreate  string // 建目录后，仅在目录首次新建时跑
	BeforeRun    string // 运行前，每次尝试都跑
	AfterRun     string // 运行后，每次尝试都跑
	BeforeRemove string // 删目录前，必须先跑，失败则不删
	TimeoutMS    int    // 单个钩子超时（毫秒）
}

// Config 是两层配置合并后的结果。
type Config struct {
	Workspace           WorkspaceConfig
	MaxConcurrentAgents int
	Harness             string
	Codex               CodexConfig
	Hooks               HooksConfig
	Repos               []repo.Spec
	Projects            map[string]string
}

// ConfigError 描述单个配置键的错误：哪一层的哪个键、期望什么。
type ConfigError struct {
	Key    string // 出错键的完整路径，如 harness 或 workspace.root
	Expect string // 期望什么
}

func (e *ConfigError) Error() string {
	return fmt.Sprintf("配置键 %q 有误：%s", e.Key, e.Expect)
}

// UserConfigPath 返回用户层配置路径 ~/.museloop/config.yaml。
func UserConfigPath() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return filepath.Join(".museloop", "config.yaml")
	}
	return filepath.Join(home, ".museloop", "config.yaml")
}

// RepoConfigPath 返回仓库根目录下的 museloop.yaml 路径。
func RepoConfigPath(dir string) string {
	return filepath.Join(dir, "museloop.yaml")
}

// Load 先读用户层、再读仓库层，同名键仓库层覆盖用户层，最后返回合并校验后的配置。
// 文件不存在视为使用默认值。
func Load(userPath, repoPath string) (*Config, error) {
	cfg := &Config{
		Workspace:           WorkspaceConfig{Root: expandHome(defaultWorkspaceRoot)},
		MaxConcurrentAgents: DefaultMaxConcurrentAgents,
		Harness:             DefaultHarness,
		Codex:               CodexConfig{Path: defaultCodexPath},
		Hooks:               HooksConfig{TimeoutMS: DefaultHookTimeoutMS},
		Projects:            map[string]string{},
	}
	if err := applyFile(cfg, userPath); err != nil {
		return nil, err
	}
	if err := applyFile(cfg, repoPath); err != nil {
		return nil, err
	}
	return cfg, nil
}

func applyFile(cfg *Config, path string) error {
	body, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("读取配置文件 %s 失败：%w", path, err)
	}
	if len(strings.TrimSpace(string(body))) == 0 {
		return nil
	}
	var raw map[string]any
	if err := yaml.Unmarshal(body, &raw); err != nil {
		return fmt.Errorf("配置文件 %s 不是合法的 YAML：%w", path, err)
	}
	if err := applyMap(cfg, raw); err != nil {
		return fmt.Errorf("配置文件 %s：%w", path, err)
	}
	return nil
}

// applyMap 把一份已解析的配置映射合并进 cfg，只处理其中出现的键。
func applyMap(cfg *Config, raw map[string]any) error {
	for key, val := range raw {
		switch key {
		case "workspace":
			m, err := asMap(key, val)
			if err != nil {
				return err
			}
			for k, v := range m {
				switch k {
				case "root":
					s, ok := v.(string)
					if !ok {
						return &ConfigError{Key: "workspace.root", Expect: "字符串形式的目录路径，例如 ~/Desktop/mwt"}
					}
					cfg.Workspace.Root = expandHome(s)
				default:
					return &ConfigError{Key: "workspace." + k, Expect: "无法识别的键；workspace 下支持：root"}
				}
			}
		case "max_concurrent_agents":
			n, ok := val.(int)
			if !ok {
				return &ConfigError{Key: key, Expect: "整数，例如 10"}
			}
			if n < 1 {
				return &ConfigError{Key: key, Expect: "不小于 1 的整数"}
			}
			cfg.MaxConcurrentAgents = n
		case "harness":
			s, ok := val.(string)
			if !ok {
				return &ConfigError{Key: key, Expect: "字符串，当前只支持 codex"}
			}
			if s != "codex" {
				return &ConfigError{Key: key, Expect: fmt.Sprintf("codex（当前只支持 codex），得到 %q", s)}
			}
			cfg.Harness = s
		case "codex":
			m, err := asMap(key, val)
			if err != nil {
				return err
			}
			for k, v := range m {
				switch k {
				case "path":
					s, ok := v.(string)
					if !ok {
						return &ConfigError{Key: "codex.path", Expect: "字符串形式的可执行文件路径，例如 codex"}
					}
					cfg.Codex.Path = s
				default:
					return &ConfigError{Key: "codex." + k, Expect: "无法识别的键；codex 下支持：path"}
				}
			}
		case "hooks":
			m, err := asMap(key, val)
			if err != nil {
				return err
			}
			for k, v := range m {
				switch k {
				case "after_create":
					s, ok := v.(string)
					if !ok {
						return &ConfigError{Key: "hooks.after_create", Expect: "字符串形式的 shell 脚本"}
					}
					cfg.Hooks.AfterCreate = s
				case "before_run":
					s, ok := v.(string)
					if !ok {
						return &ConfigError{Key: "hooks.before_run", Expect: "字符串形式的 shell 脚本"}
					}
					cfg.Hooks.BeforeRun = s
				case "after_run":
					s, ok := v.(string)
					if !ok {
						return &ConfigError{Key: "hooks.after_run", Expect: "字符串形式的 shell 脚本"}
					}
					cfg.Hooks.AfterRun = s
				case "before_remove":
					s, ok := v.(string)
					if !ok {
						return &ConfigError{Key: "hooks.before_remove", Expect: "字符串形式的 shell 脚本"}
					}
					cfg.Hooks.BeforeRemove = s
				case "timeout_ms":
					n, ok := v.(int)
					if !ok {
						return &ConfigError{Key: "hooks.timeout_ms", Expect: "整数毫秒，例如 60000"}
					}
					if n < 1 {
						return &ConfigError{Key: "hooks.timeout_ms", Expect: "不小于 1 的整数毫秒"}
					}
					cfg.Hooks.TimeoutMS = n
				default:
					return &ConfigError{Key: "hooks." + k, Expect: "无法识别的键；hooks 下支持：after_create、before_run、after_run、before_remove、timeout_ms"}
				}
			}
		case "repos":
			repos, err := parseRepos(val)
			if err != nil {
				return err
			}
			cfg.Repos = repos
		case "projects":
			m, err := asMap(key, val)
			if err != nil {
				return err
			}
			for id, v := range m {
				s, ok := v.(string)
				if !ok {
					return &ConfigError{Key: "projects." + id, Expect: "字符串形式的项目配置文件路径"}
				}
				cfg.Projects[id] = s
			}
		default:
			return &ConfigError{Key: key, Expect: "无法识别的键；支持的顶层键：" + strings.Join(topLevelKeys, "、")}
		}
	}
	return nil
}

func asMap(key string, val any) (map[string]any, error) {
	if val == nil {
		return map[string]any{}, nil
	}
	m, ok := val.(map[string]any)
	if !ok {
		return nil, &ConfigError{Key: key, Expect: "一个映射（缩进的键值对）"}
	}
	return m, nil
}

// parseRepos 解析 repos: 列表：每项含必填 path，可选 name、default_branch。
func parseRepos(val any) ([]repo.Spec, error) {
	if val == nil {
		return nil, nil
	}
	list, ok := val.([]any)
	if !ok {
		return nil, &ConfigError{Key: "repos", Expect: "仓库列表，每项含 path（可选 name、default_branch）"}
	}
	out := make([]repo.Spec, 0, len(list))
	for i, item := range list {
		key := fmt.Sprintf("repos[%d]", i)
		m, ok := item.(map[string]any)
		if !ok {
			return nil, &ConfigError{Key: key, Expect: "映射（缩进的键值对）"}
		}
		var spec repo.Spec
		for k, v := range m {
			s, ok := v.(string)
			if !ok {
				return nil, &ConfigError{Key: key + "." + k, Expect: "字符串"}
			}
			switch k {
			case "path":
				spec.Path = expandHome(s)
			case "name":
				spec.Name = s
			case "default_branch":
				spec.DefaultBranch = s
			default:
				return nil, &ConfigError{Key: key + "." + k, Expect: "无法识别的键；repos 每项支持：path、name、default_branch"}
			}
		}
		if strings.TrimSpace(spec.Path) == "" {
			return nil, &ConfigError{Key: key + ".path", Expect: "必填，指向本机已有的 git checkout 目录"}
		}
		out = append(out, spec)
	}
	return out, nil
}

// expandHome 把开头的 ~ 展开为用户主目录。
func expandHome(p string) string {
	if p == "~" || strings.HasPrefix(p, "~/") {
		home, err := os.UserHomeDir()
		if err == nil {
			return filepath.Join(home, strings.TrimPrefix(p, "~"))
		}
	}
	return p
}
