import { useState, useEffect } from 'react'
import { getToken, setToken } from '../auth'
import { api, AgentDirsSettings } from '../api'
import { useStore } from '../store'
import { FolderOpen, Plus, X, RefreshCw } from 'lucide-react'

/** A small on/off switch (GH #280). */
function Toggle({ on, onClick, disabled, label }: {
  on: boolean
  onClick: () => void
  disabled?: boolean
  label: string
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={on}
      aria-label={label}
      onClick={onClick}
      disabled={disabled}
      title={on ? '已启用 — 点击可跳过此目录' : '已停用 — 点击可扫描此目录'}
      className={`relative inline-flex h-5 w-9 shrink-0 items-center rounded-full transition-colors disabled:opacity-50 ${
        on ? 'bg-emerald-600' : 'bg-gray-600'
      }`}
    >
      <span
        className={`inline-block h-3.5 w-3.5 transform rounded-full bg-white transition-transform ${
          on ? 'translate-x-[18px]' : 'translate-x-1'
        }`}
      />
    </button>
  )
}

export function SettingsPanel() {
  const [settings, setSettings] = useState<AgentDirsSettings | null>(null)
  const [newDir, setNewDir] = useState('')
  const [busy, setBusy] = useState(false)
  const [profileCount, setProfileCount] = useState<number | null>(null)
  const [dupCount, setDupCount] = useState(0)
  const [tokenInput, setTokenInput] = useState('')
  const [hasToken, setHasToken] = useState(() => getToken() !== null)

  const { showSnackbar } = useStore()

  // The token card is rendered whether or not the protected settings loaded:
  // on an auth-enabled server the very first thing a user needs is a place to
  // enter the token, and that is exactly when `getAgentDirs()` answers 401.
  // After the token changes, the protected loads are retried.
  const saveToken = () => {
    if (!tokenInput.trim()) return
    if (!setToken(tokenInput)) {
      showSnackbar({ type: 'error', message: '无法在本标签页保存访问令牌（存储不可用）' })
      return
    }
    setTokenInput('')
    setHasToken(true)
    showSnackbar({ type: 'success', message: '已为本标签页设置访问令牌' })
    load()
    refreshProfiles()
  }
  const clearToken = () => {
    if (!setToken(null)) {
      showSnackbar({ type: 'error', message: '无法清除访问令牌（存储不可用）' })
      return
    }
    setHasToken(false)
    showSnackbar({ type: 'info', message: '访问令牌已清除' })
    load()
    refreshProfiles()
  }

  const load = async () => {
    try {
      setSettings(await api.getAgentDirs())
    } catch {
      showSnackbar({ type: 'error', message: '加载设置失败' })
    }
  }

  const refreshProfiles = async () => {
    try {
      const profiles = await api.listProfiles()
      setProfileCount(profiles.length)
      setDupCount(profiles.filter(p => (p.duplicated_in?.length ?? 0) > 0).length)
    } catch {}
  }

  useEffect(() => {
    load()
    refreshProfiles()
  }, [])

  // Every mutation persists immediately and re-reads the effective server
  // state, so the UI never claims a save that didn't stick (GH #281).
  const apply = async (
    data: { extra_dirs?: string[]; disabled_dirs?: string[] },
    message: string,
  ) => {
    setBusy(true)
    try {
      const result = await api.setAgentDirs(data)
      setSettings(result)
      showSnackbar({ type: 'success', message })
      refreshProfiles()
    } catch (e: any) {
      showSnackbar({ type: 'error', message: e.message || '更新失败' })
      await load()
    } finally {
      setBusy(false)
    }
  }

  const tokenCard = (
    <div className="bg-gray-800/60 border border-gray-700/50 rounded-xl p-5" data-testid="access-token-card">
      <h3 className="text-sm font-semibold text-gray-300 uppercase tracking-wide mb-4">
        服务端访问令牌
      </h3>
      <p className="text-xs text-gray-500 mb-4">
        仅当 museloop-server 启用鉴权时需要。令牌会以{' '}
        <code className="text-gray-400">Authorization: Bearer</code> 形式随每个请求和终端
        WebSocket 握手发送。它只保存在当前浏览器标签页（sessionStorage），关闭标签页即丢弃。
        也可以用 <code className="text-gray-400">/#token=…</code> 打开界面来设置。
      </p>
      <div className="flex gap-2">
        <input
          type="password"
          value={tokenInput}
          onChange={e => setTokenInput(e.target.value)}
          onKeyDown={e => e.key === 'Enter' && saveToken()}
          placeholder={hasToken ? '本标签页已设置令牌' : '粘贴服务器令牌'}
          autoComplete="off"
          data-testid="access-token-input"
          className="flex-1 bg-gray-900 border border-gray-700 text-gray-200 text-sm rounded-lg px-3 py-2.5 font-mono focus:border-emerald-500 focus:outline-hidden"
        />
        <button
          onClick={saveToken}
          disabled={!tokenInput.trim()}
          data-testid="access-token-save"
          className="flex items-center gap-1.5 bg-gray-700 hover:bg-gray-600 disabled:opacity-40 text-white text-sm px-4 py-2.5 rounded-lg transition-colors"
        >
          保存
        </button>
        <button
          onClick={clearToken}
          disabled={!hasToken}
          data-testid="access-token-clear"
          className="flex items-center gap-1.5 bg-gray-700 hover:bg-gray-600 disabled:opacity-40 text-white text-sm px-4 py-2.5 rounded-lg transition-colors"
        >
          清除
        </button>
      </div>
      <p className="text-xs text-gray-500 mt-3" data-testid="access-token-state">
        {hasToken ? '本标签页已设置令牌。' : '未设置令牌；请求将不带 Bearer 认证。'}
      </p>
    </div>
  )

  if (!settings) {
    return (
      <div className="space-y-6">
        {tokenCard}
        <div className="text-gray-500 text-sm py-8 text-center" data-testid="settings-loading">
          {hasToken
            ? '正在加载设置…'
            : '正在加载设置…如果服务端需要认证，请先在上面填入访问令牌。'}
        </div>
      </div>
    )
  }

  const disabled = new Set(settings.disabled_dirs ?? [])
  // Provider defaults are de-duped by path (claude_code & codex share one).
  const defaultDirs = Array.from(new Set(Object.values(settings.agent_dirs))).filter(Boolean)
  const extraDirs = settings.extra_dirs.filter(d => !defaultDirs.includes(d))

  const toggle = (dir: string) => {
    const next = new Set(disabled)
    if (next.has(dir)) {
      next.delete(dir)
    } else {
      next.add(dir)
    }
    apply(
      { disabled_dirs: Array.from(next) },
      next.has(dir) ? '目录已停用' : '目录已启用',
    )
  }

  const addDir = () => {
    const trimmed = newDir.trim()
    if (!trimmed || extraDirs.includes(trimmed) || defaultDirs.includes(trimmed)) return
    setNewDir('')
    apply({ extra_dirs: [...settings.extra_dirs, trimmed] }, '目录已添加')
  }

  const removeDir = (dir: string) => {
    apply(
      {
        extra_dirs: settings.extra_dirs.filter(d => d !== dir),
        disabled_dirs: (settings.disabled_dirs ?? []).filter(d => d !== dir),
      },
      '目录已移除',
    )
  }

  const row = (dir: string, isDefault: boolean) => {
    const off = disabled.has(dir)
    return (
      <div
        key={dir}
        data-testid={`dir-row-${dir}`}
        className={`flex items-center gap-2.5 bg-gray-900/50 border border-gray-700/30 rounded-lg px-3 py-2.5 ${
          off ? 'opacity-55' : ''
        }`}
      >
        <FolderOpen size={14} className={off ? 'text-gray-500 shrink-0' : 'text-emerald-500 shrink-0'} />
        <span className="text-sm text-gray-300 font-mono flex-1 truncate" title={dir}>{dir}</span>
        {isDefault && (
          <span className="text-[10px] uppercase tracking-wide text-gray-500 shrink-0">默认</span>
        )}
        <Toggle on={!off} onClick={() => toggle(dir)} disabled={busy} label={`启用 ${dir}`} />
        {!isDefault && (
          <button
            onClick={() => removeDir(dir)}
            disabled={busy}
            className="text-gray-500 hover:text-red-400 transition-colors shrink-0 disabled:opacity-40"
            title="移除目录"
            aria-label={`移除 ${dir}`}
          >
            <X size={14} />
          </button>
        )}
      </div>
    )
  }

  return (
    <div className="space-y-6">
      <div className="bg-gray-800/60 border border-gray-700/50 rounded-xl p-5">
        <div className="flex items-center justify-between mb-4">
          <h3 className="text-sm font-semibold text-gray-300 uppercase tracking-wide">
            配置档案目录
          </h3>
          {profileCount !== null && (
            <span className="text-xs text-gray-500" data-testid="profile-count">
              发现 {profileCount} 个档案
            </span>
          )}
        </div>
        <p className="text-xs text-gray-500 mb-4">
          museloop 会扫描这些目录里的智能体档案 <code className="text-gray-400">.md</code> 文件。
          关闭某个目录的开关即可在扫描时跳过它，而不必删除——比如暂存实验副本，
          或在两个同名智能体目录（如接不同提供方）之间切换。内置默认目录可以停用，但不能移除。
        </p>

        {defaultDirs.length > 0 && (
          <>
            <div className="text-[10px] uppercase tracking-wide text-gray-500 mb-2">内置</div>
            <div className="space-y-2 mb-4">{defaultDirs.map(d => row(d, true))}</div>
          </>
        )}

        <div className="text-[10px] uppercase tracking-wide text-gray-500 mb-2">自定义</div>
        {extraDirs.length > 0 ? (
          <div className="space-y-2 mb-4">{extraDirs.map(d => row(d, false))}</div>
        ) : (
          <div className="text-center py-5 mb-4 bg-gray-900/30 border border-dashed border-gray-700 rounded-lg">
            <p className="text-gray-500 text-sm">没有自定义目录。</p>
            <p className="text-gray-600 text-xs mt-1">在下方添加目录可发现更多智能体配置档案。</p>
          </div>
        )}

        <div className="flex gap-2">
          <input
            type="text"
            value={newDir}
            onChange={e => setNewDir(e.target.value)}
            onKeyDown={e => e.key === 'Enter' && addDir()}
            placeholder="/path/to/agent-profiles"
            className="flex-1 bg-gray-900 border border-gray-700 text-gray-200 text-sm rounded-lg px-3 py-2.5 font-mono focus:border-emerald-500 focus:outline-hidden"
          />
          <button
            onClick={addDir}
            disabled={!newDir.trim() || busy}
            className="flex items-center gap-1.5 bg-gray-700 hover:bg-gray-600 disabled:opacity-40 text-white text-sm px-4 py-2.5 rounded-lg transition-colors"
          >
            <Plus size={14} /> 添加
          </button>
        </div>

        {dupCount > 0 && (
          <p className="text-xs text-amber-400/80 mt-4" data-testid="dup-note">
            有 {dupCount} 个档案名在多个启用目录中重复定义——以先扫描到的为准。停用某个目录可改变生效的那份。
          </p>
        )}
      </div>

      {tokenCard}

      <div className="flex items-center gap-3">
        <button
          onClick={() => { refreshProfiles(); showSnackbar({ type: 'info', message: '正在刷新配置档案…' }) }}
          className="flex items-center gap-2 bg-gray-700 hover:bg-gray-600 text-white text-sm px-4 py-2.5 rounded-lg transition-colors"
        >
          <RefreshCw size={14} /> 刷新配置档案
        </button>
      </div>
    </div>
  )
}
