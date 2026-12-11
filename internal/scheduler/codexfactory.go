package scheduler

import (
	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/harness/codex"
)

// CodexFactory 造一个按私有 CODEX_HOME 起真 codex app-server 的 driver 工厂。
// sessions 通常传 *store.Store（实现 codex.SessionStore），把线程↔工单映射落库；
// env 放 MINIMAX_API_KEY 等（不写日志、不落库），args 放 provider 的 -c 覆盖。
func CodexFactory(path string, env, args []string, sessions codex.SessionStore) func(codexHome string, attempt int) harness.Driver {
	return func(codexHome string, attempt int) harness.Driver {
		return codex.New(codex.Options{
			Path: path, CodexHome: codexHome, Args: args, Env: env,
			Attempt: attempt, Sessions: sessions,
		})
	}
}
