import { useState, useEffect, useRef } from 'react'
import { useStore } from '../store'
import { api, AgentProfileInfo, ProviderInfo } from '../api'
import { Bot, Play, Trash2, ChevronRight, Terminal as TermIcon, Monitor, Package, FolderOpen, Tag, Search, Mail, Plus, LogOut, Send, FileText, X } from 'lucide-react'
import { PromptPresets } from './PromptPresets'
import { TerminalView } from './TerminalView'
import { ConfirmModal } from './ConfirmModal'
import { InboxPanel } from './InboxPanel'
import { CustomSelect, SelectOption } from './CustomSelect'
import { TerminalMeta } from '../api'
import { StatusBadge } from './StatusBadge'
import { OutputViewer } from './OutputViewer'
import { AgentDescription } from './AgentDescription'
import { useModalPresence } from './useModalPresence'

export const FALLBACK_PROVIDERS = ['kiro_cli', 'claude_code', 'q_cli', 'codex', 'gemini_cli', 'hermes', 'kimi_cli', 'qwen_cli', 'copilot_cli', 'opencode_cli', 'cursor_cli', 'grok_cli']

const SOURCE_LABELS: Record<string, string> = {
  'built-in': '内置',
  'local': '本地',
  'kiro': 'Kiro',
  'q_cli': 'Q CLI',
  'opencode_cli': 'OpenCode',
}

interface AgentPanelProps {
  /** Open the spawn dialog (the phone shell's "New agent" route). */
  openSpawn?: boolean
  /** Called whenever the spawn dialog closes, by cancel, backdrop, X or a successful spawn. */
  onSpawnClose?: () => void
}

export function AgentPanel({ openSpawn = false, onSpawnClose }: AgentPanelProps = {}) {
  const { sessions, fetchSessions, activeSession, activeSessionDetail, selectSession, createSession, deleteSession, terminalStatuses, setTerminalStatus } = useStore()
  const [provider, setProvider] = useState('kiro_cli')
  const [profile, setProfile] = useState('')
  const [creating, setCreating] = useState(false)
  // Synchronous in-flight lock: prevents a second submit (rapid double-click or
  // Enter in the form inputs, which bypass the button's disabled state) from
  // firing before the `creating` state re-renders and creating a duplicate session.
  const creatingRef = useRef(false)
  const [liveTerminal, setLiveTerminal] = useState<{ id: string; provider?: string; agentProfile?: string | null } | null>(null)
  const [profiles, setProfiles] = useState<AgentProfileInfo[]>([])
  const [loadingProfiles, setLoadingProfiles] = useState(true)
  const [providers, setProviders] = useState<ProviderInfo[]>([])

  useEffect(() => {
    api.listProviders()
      .then(p => {
        setProviders(p)
        // Default to first installed provider
        const firstInstalled = p.find(prov => prov.installed)
        if (firstInstalled) setProvider(firstInstalled.name)
      })
      .catch(() => {})
  }, [])
  const [pendingClose, setPendingClose] = useState<TerminalMeta | null>(null)
  const [closingTerminal, setClosingTerminal] = useState<string | null>(null)
  const [sessionSearch, setSessionSearch] = useState('')
  const [inboxTerminalId, setInboxTerminalId] = useState<string | null>(null)
  const [workingDirectory, setWorkingDirectory] = useState('')
  const [sessionName, setSessionName] = useState('')
  const [terminalWorkDirs, setTerminalWorkDirs] = useState<Record<string, string | null>>({})
  const [showAddAgent, setShowAddAgent] = useState(false)
  const [addProvider, setAddProvider] = useState('kiro_cli')
  const [addProfile, setAddProfile] = useState('')
  const [addWorkDir, setAddWorkDir] = useState('')
  const [addingAgent, setAddingAgent] = useState(false)
  const [pendingExit, setPendingExit] = useState<TerminalMeta | null>(null)
  const [exitingTerminal, setExitingTerminal] = useState<string | null>(null)
  const [sendInputOpen, setSendInputOpen] = useState<Record<string, boolean>>({})
  const [sendInputValues, setSendInputValues] = useState<Record<string, string>>({})
  const [sendingInput, setSendingInput] = useState<string | null>(null)
  const { showSnackbar } = useStore()
  const [outputTerminalId, setOutputTerminalId] = useState<string | null>(null)
  // "关闭全部会话" (the `museloop shutdown --all` equivalent): one confirm,
  // then each session is deleted in turn and a single summary is shown.
  const [confirmShutdownAll, setConfirmShutdownAll] = useState(false)
  const [shuttingDownAll, setShuttingDownAll] = useState(false)
  const handleShutdownAll = async () => {
    setShuttingDownAll(true)
    const failed: string[] = []
    for (const s of sessions) {
      try {
        await api.deleteSession(s.name)
      } catch {
        failed.push(s.name)
      }
    }
    if (activeSession && !failed.includes(activeSession)) selectSession(null)
    await fetchSessions()
    setShuttingDownAll(false)
    setConfirmShutdownAll(false)
    const done = sessions.length - failed.length
    showSnackbar(failed.length
      ? { type: 'error', message: `已关闭 ${done} 个会话，失败：${failed.join('、')}（清理结束后可重试）` }
      : { type: 'success', message: `已关闭 ${done} 个会话` })
  }
  const [showSpawnModal, setShowSpawnModal] = useState(openSpawn)
  useModalPresence(showSpawnModal)
  useEffect(() => { setShowSpawnModal(openSpawn) }, [openSpawn])
  const closeSpawnModal = () => {
    setShowSpawnModal(false)
    onSpawnClose?.()
  }

  const handleDeleteTerminal = async () => {
    if (!pendingClose) return
    const id = pendingClose.id
    setClosingTerminal(id)
    try {
      await api.deleteTerminal(id)
      if (liveTerminal?.id === id) setLiveTerminal(null)
      if (activeSession) await selectSession(activeSession)
      showSnackbar({ type: 'success', message: `终端 ${id} 已关闭，进程已结束` })
    } catch (e: any) {
      showSnackbar({
        type: 'error',
        message: e.detail || e.message || `关闭终端 ${id} 失败`,
      })
    }
    setClosingTerminal(null)
    setPendingClose(null)
  }

  const handleExitTerminal = async () => {
    if (!pendingExit) return
    const id = pendingExit.id
    setExitingTerminal(id)
    try {
      await api.exitTerminal(id)
      if (activeSession) await selectSession(activeSession)
      showSnackbar({ type: 'success', message: `已向终端 ${id} 发送正常退出` })
    } catch {
      showSnackbar({ type: 'error', message: `向终端 ${id} 发送退出失败` })
    }
    setExitingTerminal(null)
    setPendingExit(null)
  }

  const handleSendInput = async (terminalId: string) => {
    const message = (sendInputValues[terminalId] || '').trim()
    if (!message) return
    setSendingInput(terminalId)
    try {
      await api.sendInput(terminalId, message, true)
      setSendInputValues(prev => ({ ...prev, [terminalId]: '' }))
      showSnackbar({ type: 'success', message: `消息已发送到终端 ${terminalId}` })
    } catch (error) {
      const failure = error as { status?: number; kind?: string }
      showSnackbar({ type: 'error', message: failure.status === 409 && failure.kind === 'terminal_waiting_for_answer'
        ? '智能体正在等待回答：请打开后回复。' : `向终端 ${terminalId} 发送消息失败` })
    }
    setSendingInput(null)
  }

  useEffect(() => {
    api.listProfiles()
      .then(p => { setProfiles(p); setLoadingProfiles(false) })
      .catch(() => setLoadingProfiles(false))
  }, [])

  useEffect(() => {
    if (activeSession) {
      selectSession(activeSession)
      const interval = setInterval(() => selectSession(activeSession), 5000)
      return () => clearInterval(interval)
    }
  }, [activeSession])

  // Poll terminal statuses for visible terminals in the session detail
  useEffect(() => {
    if (!activeSessionDetail?.terminals.length) return
    const terminalIds = activeSessionDetail.terminals.map(t => t.id)
    const fetchStatuses = () => {
      terminalIds.forEach(id => {
        api.getTerminalStatus(id)
          .then(status => { if (status) setTerminalStatus(id, status) })
          .catch(() => {})
      })
    }
    fetchStatuses()
    const interval = setInterval(fetchStatuses, 3000)
    return () => clearInterval(interval)
  }, [activeSessionDetail?.terminals.map(t => t.id).join(',')])

  const handleCreate = async () => {
    if (creatingRef.current || !profile.trim()) return
    creatingRef.current = true
    setCreating(true)
    try {
      const created = await createSession(provider, profile.trim(), workingDirectory.trim() || undefined, sessionName.trim() || undefined)
      if (openSpawn && created === false) return
      closeSpawnModal()
      setProfile('')
      setWorkingDirectory('')
      setSessionName('')
    } finally {
      setCreating(false)
      creatingRef.current = false
    }
  }

  const openTerminal = (terminalId: string, provider?: string, agentProfile?: string | null) => {
    setLiveTerminal({ id: terminalId, provider, agentProfile })
  }

  // Fetch working directories for terminals in session detail
  useEffect(() => {
    if (!activeSessionDetail?.terminals.length) return
    activeSessionDetail.terminals.forEach(t => {
      if (terminalWorkDirs[t.id] === undefined) {
        api.getWorkingDirectory(t.id)
          .then(res => setTerminalWorkDirs(prev => ({ ...prev, [t.id]: res.working_directory })))
          .catch(() => setTerminalWorkDirs(prev => ({ ...prev, [t.id]: null })))
      }
    })
  }, [activeSessionDetail?.terminals.map(t => t.id).join(',')])

  const handleAddAgent = async () => {
    if (!addProfile.trim() || !activeSession) return
    setAddingAgent(true)
    try {
      await api.addTerminalToSession(activeSession, addProvider, addProfile.trim(), addWorkDir.trim() || undefined)
      showSnackbar({ type: 'success', message: '智能体已加入会话' })
      setShowAddAgent(false)
      setAddProfile('')
      setAddWorkDir('')
      if (activeSession) await selectSession(activeSession)
    } catch (e: any) {
      showSnackbar({ type: 'error', message: e.message || '添加智能体失败' })
    }
    setAddingAgent(false)
  }

  // Group profiles by source
  const profilesBySource = profiles.reduce<Record<string, AgentProfileInfo[]>>((acc, p) => {
    const key = p.source || 'unknown'
    if (!acc[key]) acc[key] = []
    acc[key].push(p)
    return acc
  }, {})

  return (
    <div className="space-y-6">
      {/* Sessions List */}
      <div className="bg-gray-800/60 border border-gray-700/50 rounded-xl p-5">
        <div className="flex items-center justify-between mb-1">
          <h3 className="text-sm font-semibold text-gray-300 uppercase tracking-wide">
            会话（{sessions.length}）
          </h3>
          <div className="flex items-center gap-2">
            {sessions.length > 3 && (
              <div className="relative">
                <Search size={14} className="absolute left-2.5 top-1/2 -translate-y-1/2 text-gray-500" />
                <input
                  type="text"
                  value={sessionSearch}
                  onChange={e => setSessionSearch(e.target.value)}
                  placeholder="筛选会话..."
                  className="bg-gray-900 border border-gray-700 text-gray-200 text-xs rounded-lg pl-8 pr-3 py-1.5 w-48 focus:border-emerald-500 focus:outline-hidden"
                />
              </div>
            )}
            {sessions.length > 0 && (
              <button
                onClick={() => setConfirmShutdownAll(true)}
                className="flex items-center gap-2 border border-red-800/70 text-red-300 hover:bg-red-900/30 text-sm font-medium px-3 py-2 rounded-lg transition-colors"
              >
                <Trash2 size={14} />
                全部关闭
              </button>
            )}
            <button
              onClick={() => setShowSpawnModal(true)}
              className="flex items-center gap-2 bg-emerald-600 hover:bg-emerald-500 text-white text-sm font-medium px-4 py-2 rounded-lg transition-colors"
            >
              <Plus size={14} />
              创建智能体
            </button>
          </div>
        </div>
        <p className="text-xs text-gray-500 mb-4">
          会话是智能体协作的工作区。一个会话可以有多个智能体，通过消息互相通信。点开会话即可查看其中的智能体。
        </p>
        {sessions.length === 0 ? (
          <p className="text-gray-500 text-sm">暂无活跃会话。在上方创建智能体即可新建。</p>
        ) : (
          <div className="space-y-2">
            {sessions.filter(s => !sessionSearch || s.id.includes(sessionSearch) || s.name.includes(sessionSearch)).map(s => (
              <div
                key={s.id}
                className={`flex items-center justify-between p-3 rounded-lg cursor-pointer transition-colors ${
                  activeSession === s.id ? 'bg-emerald-900/30 border border-emerald-700/50' : 'bg-gray-900/50 border border-gray-700/30 hover:bg-gray-800/80'
                }`}
                onClick={() => selectSession(activeSession === s.id ? null : s.id)}
              >
                <div className="flex items-center gap-3">
                  <Bot size={16} className="text-emerald-400" />
                  <span className="text-sm text-gray-200 font-mono">{s.id}</span>
                  <span className={`text-xs px-2 py-0.5 rounded-full ${s.status === 'active' ? 'bg-emerald-900/50 text-emerald-400' : 'bg-gray-700 text-gray-400'}`}>
                    {s.status}
                  </span>
                </div>
                <div className="flex items-center gap-2">
                  <button
                    onClick={e => { e.stopPropagation(); deleteSession(s.id) }}
                    className="p-1.5 text-gray-500 hover:text-red-400 transition-colors rounded-sm"
                    title="删除会话"
                  >
                    <Trash2 size={14} />
                  </button>
                  <ChevronRight size={14} className={`text-gray-500 transition-transform ${activeSession === s.id ? 'rotate-90' : ''}`} />
                </div>
              </div>
            ))}
          </div>
        )}
      </div>

      {/* Session Detail */}
      {activeSessionDetail && (
        <div className="bg-gray-800/60 border border-gray-700/50 rounded-xl p-5">
          <div className="flex items-center justify-between mb-4">
            <h3 className="text-sm font-semibold text-gray-300 uppercase tracking-wide">
              {activeSession} 的终端
            </h3>
            <button
              onClick={() => setShowAddAgent(!showAddAgent)}
              className="flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium text-gray-400 hover:text-emerald-400 bg-gray-900/50 hover:bg-gray-900 border border-gray-700/50 hover:border-emerald-700/50 rounded-lg transition-colors"
              title="往这个会话里再加一个智能体，让它们协同工作"
            >
              <Plus size={14} />
              添加智能体
            </button>
          </div>

          {/* Add Agent Inline Form */}
          {showAddAgent && (
            <div className="mb-4 p-4 bg-gray-900/70 border border-gray-700/50 rounded-lg space-y-3">
              <p className="text-xs text-gray-500">
向这个会话再加一个智能体。同一会话内的智能体能互相发消息、协同干活，主管可以把任务派给这里添加的智能体。
              </p>
              <div className="flex gap-3 items-end flex-wrap">
                <div className="min-w-[160px]">
                  <label className="block text-xs text-gray-500 mb-1">提供方</label>
                  <CustomSelect
                    value={addProvider}
                    onChange={setAddProvider}
                    placeholder="选择提供方…"
                    options={(providers.length > 0 ? providers : FALLBACK_PROVIDERS.map(n => ({ name: n, binary: '', installed: true }))).map(p => ({
                      value: p.name,
                      label: p.name.replace(/_/g, ' '),
                      sublabel: !p.installed ? '未安装' : undefined,
                      disabled: !p.installed,
                    }))}
                  />
                </div>
                <div className="flex-1 min-w-[180px]">
                  <label className="block text-xs text-gray-500 mb-1">配置档案</label>
                  {profiles.length > 0 ? (
                    <CustomSelect
                      value={addProfile}
                      onChange={setAddProfile}
                      placeholder="选择配置档案…"
                      options={profiles.map(p => ({
                        value: p.name,
                        label: p.name,
                        sublabel: p.description || undefined,
                        group: SOURCE_LABELS[p.source] || p.source,
                      }))}
                    />
                  ) : (
                    <input
                      type="text"
                      value={addProfile}
                      onChange={e => setAddProfile(e.target.value)}
                      placeholder="例如 developer、reviewer"
                      className="w-full bg-gray-900 border border-gray-700 text-gray-200 text-sm rounded-lg px-3 py-2.5 focus:border-emerald-500 focus:outline-hidden"
                    />
                  )}
                </div>
                <button
                  onClick={handleAddAgent}
                  disabled={!addProfile.trim() || addingAgent}
                  className="flex items-center gap-2 bg-emerald-600 hover:bg-emerald-500 disabled:opacity-40 text-white text-xs font-medium px-4 py-2 rounded-lg transition-colors"
                >
                  <Plus size={14} />
                  {addingAgent ? '正在添加…' : '添加'}
                </button>
              </div>
              <div>
                <label className="block text-xs text-gray-500 mb-1">工作目录</label>
                <div className="relative">
                  <FolderOpen size={14} className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-500" />
                  <input
                    type="text"
                    value={addWorkDir}
                    onChange={e => setAddWorkDir(e.target.value)}
                    onKeyDown={e => e.key === 'Enter' && handleAddAgent()}
                    placeholder="/path/to/project（可选）"
                    className="w-full bg-gray-900 border border-gray-700 text-gray-200 text-sm font-mono rounded-lg pl-9 pr-3 py-2 focus:border-emerald-500 focus:outline-hidden"
                  />
                </div>
              </div>
            </div>
          )}

          <div className="space-y-2">
            {activeSessionDetail.terminals.map(t => (
              <div key={t.id} className="bg-gray-900/50 border border-gray-700/30 rounded-lg p-3 space-y-2">
                <div className="flex items-center justify-between mb-0.5">
                  <div className="flex items-center gap-3">
                    <TermIcon size={14} className="text-gray-400" />
                    <span className="text-sm font-mono text-gray-300">{t.id}</span>
                    <StatusBadge status={terminalStatuses[t.id] || null} />
                    <span className="text-xs text-gray-500">{t.provider}</span>
                    {t.agent_profile && <span className="text-xs text-emerald-400">{t.agent_profile}</span>}
                    {t.ephemeral === true && <span className="text-[10px] text-amber-300">临时</span>}
                  </div>
                  <div className="flex items-center gap-2">
                    <button
                      onClick={() => setInboxTerminalId(t.id)}
                      className="relative flex items-center gap-2 px-3 py-1.5 bg-gray-700 hover:bg-gray-600 text-white text-xs font-medium rounded-lg transition-colors"
                      title="查看收件箱"
                      aria-label={(t.pending_inbox_count ?? 0) > 1 ? `收件箱：${t.pending_inbox_count} 条待处理消息` : '收件箱'}
                    >
                      <Mail size={14} />
                      收件箱
                      {(t.pending_inbox_count ?? 0) > 1 && (
                        <span aria-hidden="true" className="pointer-events-none absolute -top-2.5 -right-1 flex h-4 min-w-4 items-center justify-center whitespace-nowrap rounded-full bg-red-600 px-1 text-[10px] font-semibold leading-none text-white">
                          {t.pending_inbox_count}
                        </span>
                      )}
                    </button>
                    <button
                      onClick={() => openTerminal(t.id, t.provider, t.agent_profile)}
                      className="flex items-center gap-2 px-3 py-1.5 bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-medium rounded-lg transition-colors"
                      title="打开实时终端"
                    >
                      <Monitor size={14} />
                      打开终端
                    </button>
                    <button
                      onClick={() => setOutputTerminalId(t.id)}
                      className="flex items-center gap-2 px-3 py-1.5 bg-gray-700 hover:bg-gray-600 text-white text-xs font-medium rounded-lg transition-colors"
                      title="查看输出"
                    >
                      <FileText size={14} />
                      输出
                    </button>
                    <button
                      onClick={() => setPendingExit(t as TerminalMeta)}
                      disabled={exitingTerminal === t.id}
                      className="flex items-center gap-2 px-3 py-1.5 bg-amber-600 hover:bg-amber-500 disabled:opacity-40 text-white text-xs font-medium rounded-lg transition-colors"
                      title="正常退出"
                    >
                      <LogOut size={14} />
                      {exitingTerminal === t.id ? '正在退出…' : '正常退出'}
                    </button>
                    <button
                      onClick={() => setPendingClose(t as TerminalMeta)}
                      disabled={closingTerminal === t.id}
                      className="flex items-center gap-2 px-3 py-1.5 bg-red-600 hover:bg-red-500 disabled:opacity-40 text-white text-xs font-medium rounded-lg transition-colors"
                      title="关闭终端"
                    >
                      <Trash2 size={14} />
                      {closingTerminal === t.id ? '正在关闭…' : '关闭'}
                    </button>
                  </div>
                </div>
                <AgentDescription className="mt-0.5!" id={t.id} description={t.description} onSaved={description => {
                  useStore.setState(state => ({ activeSessionDetail: state.activeSessionDetail ? {
                    ...state.activeSessionDetail,
                    terminals: state.activeSessionDetail.terminals.map(terminal => terminal.id === t.id ? { ...terminal, description } : terminal),
                  } : null }))
                  const selectedSession = useStore.getState().activeSession
                  if (selectedSession) void selectSession(selectedSession)
                }} />
                {/* Working Directory Display */}
                {terminalWorkDirs[t.id] && (
                  <div className="flex items-center gap-1.5" title={terminalWorkDirs[t.id]!}>
                    <FolderOpen size={12} className="text-gray-600 shrink-0" />
                    <span className="text-xs font-mono text-gray-500 truncate max-w-[400px]">{terminalWorkDirs[t.id]}</span>
                  </div>
                )}
                {/* Quick Send Input */}
                {!sendInputOpen[t.id] ? (
                  <button
                    onClick={() => setSendInputOpen(prev => ({ ...prev, [t.id]: true }))}
                    className="text-xs text-gray-500 hover:text-gray-300 transition-colors"
                  >
                    给智能体发消息…
                  </button>
                ) : (
                  <div className="flex items-center gap-2">
                    <input
                      type="text"
                      value={sendInputValues[t.id] || ''}
                      onChange={e => setSendInputValues(prev => ({ ...prev, [t.id]: e.target.value }))}
                      onKeyDown={e => { if (e.key === 'Enter') handleSendInput(t.id) }}
                      placeholder="输入消息..."
                      className="flex-1 bg-gray-900 border border-gray-700 text-gray-200 text-sm font-mono rounded-lg px-3 py-1.5 focus:border-emerald-500 focus:outline-hidden"
                      autoFocus
                    />
                    <PromptPresets
                      current={sendInputValues[t.id] || ''}
                      onInsert={text => setSendInputValues(prev => ({ ...prev, [t.id]: text }))}
                    />
                    <button
                      onClick={() => handleSendInput(t.id)}
                      disabled={sendingInput === t.id || !(sendInputValues[t.id] || '').trim()}
                      className="flex items-center gap-1.5 px-3 py-1.5 bg-emerald-600 hover:bg-emerald-500 disabled:opacity-40 text-white text-xs font-medium rounded-lg transition-colors"
                    >
                      <Send size={12} />
                      {sendingInput === t.id ? '正在发送…' : '发送'}
                    </button>
                  </div>
                )}
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Inbox Panel */}
      {inboxTerminalId && (
        <InboxPanel terminalId={inboxTerminalId} onClose={() => setInboxTerminalId(null)} />
      )}

      {/* Live Terminal */}
      {liveTerminal && (
        <TerminalView
          terminalId={liveTerminal.id}
          provider={liveTerminal.provider}
          agentProfile={liveTerminal.agentProfile}
          onClose={() => setLiveTerminal(null)}
        />
      )}

      {/* Output Viewer Modal */}
      {outputTerminalId && (
        <OutputViewer
          terminalId={outputTerminalId}
          onClose={() => setOutputTerminalId(null)}
        />
      )}

      {/* Close Confirmation Modal */}
      <ConfirmModal
        open={!!pendingClose}
        title="关闭终端"
        message="这会终止终端窗口并结束智能体进程，操作不可撤销。"
        details={pendingClose ? [
          { label: '终端 ID', value: pendingClose.id },
          { label: '提供方', value: pendingClose.provider },
          { label: '配置档案', value: pendingClose.agent_profile || '无' },
          { label: '会话', value: pendingClose.tmux_session },
        ] : []}
        confirmLabel="关闭终端"
        variant="danger"
        loading={!!closingTerminal}
        onConfirm={handleDeleteTerminal}
        onCancel={() => setPendingClose(null)}
      />

      {/* Shut Down All Sessions Confirmation Modal */}
      <ConfirmModal
        open={confirmShutdownAll}
        title="关闭全部会话"
        message="这会关闭所有会话中的每个智能体终端并删除会话，操作不可撤销。"
        details={[{ label: '会话', value: sessions.map(s => s.name).join(', ') || '无' }]}
        confirmLabel="全部关闭"
        variant="danger"
        loading={shuttingDownAll}
        onConfirm={handleShutdownAll}
        onCancel={() => setConfirmShutdownAll(false)}
      />

      {/* Graceful Exit Confirmation Modal */}
      <ConfirmModal
        open={!!pendingExit}
        title="正常退出"
        message="这会发送该提供方的退出命令（如 /exit），智能体将正常退出。"
        details={pendingExit ? [
          { label: '终端 ID', value: pendingExit.id },
          { label: '提供方', value: pendingExit.provider },
          { label: '配置档案', value: pendingExit.agent_profile || '无' },
          { label: '会话', value: pendingExit.tmux_session },
        ] : []}
        confirmLabel="发送退出命令"
        variant="warning"
        loading={!!exitingTerminal}
        onConfirm={handleExitTerminal}
        onCancel={() => setPendingExit(null)}
      />

      {/* Spawn Agent Modal */}
      {showSpawnModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center">
          <div className="absolute inset-0 bg-black/60 backdrop-blur-xs" onClick={() => closeSpawnModal()} />
          <div className="relative bg-gray-800 border border-gray-700 rounded-2xl shadow-2xl shadow-black/50 w-full max-w-lg mx-4 max-h-[90vh] overflow-y-auto">
            {/* Modal header */}
            <div className="flex items-center justify-between p-5 border-b border-gray-700/50">
              <div>
                <h3 className="text-base font-semibold text-gray-200">创建智能体</h3>
                <p className="text-xs text-gray-500 mt-1">
                  在独立的终端会话里启动一个新的 AI 智能体。
                </p>
              </div>
              <button
                onClick={() => closeSpawnModal()}
                className="p-1.5 text-gray-500 hover:text-gray-300 transition-colors rounded-lg hover:bg-gray-700/50"
              >
                <X size={18} />
              </button>
            </div>

            {/* Modal body */}
            <div className="p-5 space-y-4">
              <div>
                <label className="block text-xs text-gray-500 mb-1">提供方</label>
                <CustomSelect
                  value={provider}
                  onChange={setProvider}
                  placeholder="选择提供方…"
                  options={(providers.length > 0 ? providers : FALLBACK_PROVIDERS.map(n => ({ name: n, binary: '', installed: true }))).map(p => ({
                    value: p.name,
                    label: p.name.replace(/_/g, ' '),
                    sublabel: !p.installed ? '未安装' : undefined,
                    disabled: !p.installed,
                  }))}
                />
              </div>

              <div>
                <label htmlFor={profiles.length === 0 && !loadingProfiles ? "spawn-profile" : undefined} className="block text-xs text-gray-500 mb-1">配置档案</label>
                {loadingProfiles ? (
                  <div className="bg-gray-900 border border-gray-700 text-gray-500 text-sm rounded-lg px-3 py-2.5">正在加载配置档案...</div>
                ) : profiles.length > 0 ? (
                  <CustomSelect
                    searchable
                    searchPlaceholder="搜索配置档案…"
                    noResultsMessage="没有匹配的配置档案"
                    ariaLabel="配置档案"
                    value={profile}
                    onChange={setProfile}
                    placeholder="选择配置档案…"
                    options={profiles.map(p => ({
                      value: p.name,
                      label: p.name,
                      sublabel: p.description || undefined,
                      group: SOURCE_LABELS[p.source] || p.source,
                    }))}
                  />
                ) : (
                  <input
                    id="spawn-profile"
                    type="text"
                    value={profile}
                    onChange={e => setProfile(e.target.value)}
                    placeholder="例如 developer、reviewer"
                    className="w-full bg-gray-900 border border-gray-700 text-gray-200 text-sm rounded-lg px-3 py-2.5 focus:border-emerald-500 focus:outline-hidden"
                  />
                )}
              </div>

              <div>
                <label className="block text-xs text-gray-500 mb-1">会话名称 <span className="text-gray-600">（可选）</span></label>
                <div className="relative">
                  <Tag size={14} className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-500" />
                  <input
                    type="text"
                    value={sessionName}
                    onChange={e => setSessionName(e.target.value)}
                    onKeyDown={e => e.key === 'Enter' && handleCreate()}
                    placeholder="my-session（或随机 id，形如 museloop-a1b2c3d4）"
                    className="w-full bg-gray-900 border border-gray-700 text-gray-200 text-sm rounded-lg pl-9 pr-3 py-2.5 focus:border-emerald-500 focus:outline-hidden"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs text-gray-500 mb-1">工作目录 <span className="text-gray-600">（可选）</span></label>
                <div className="relative">
                  <FolderOpen size={14} className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-500" />
                  <input
                    type="text"
                    value={workingDirectory}
                    onChange={e => setWorkingDirectory(e.target.value)}
                    onKeyDown={e => e.key === 'Enter' && handleCreate()}
                    placeholder="/path/to/project（默认取用户主目录）"
                    className="w-full bg-gray-900 border border-gray-700 text-gray-200 text-sm font-mono rounded-lg pl-9 pr-3 py-2.5 focus:border-emerald-500 focus:outline-hidden"
                  />
                </div>
              </div>

              {/* Quick-pick profiles */}
              {profiles.length > 0 && (
                <div>
                  <label className="block text-xs text-gray-500 mb-2">快速选择</label>
                  <div className="grid grid-cols-2 gap-1.5 max-h-40 overflow-y-auto">
                    {profiles.slice(0, 12).map(p => (
                      <button
                        key={`${p.source}-${p.name}`}
                        onClick={() => setProfile(p.name)}
                        className={`text-left px-2.5 py-2 rounded-lg border text-xs transition-all ${
                          profile === p.name
                            ? 'bg-emerald-900/30 border-emerald-700/50 text-emerald-300'
                            : 'bg-gray-900/50 border-gray-700/30 hover:bg-gray-800/80 text-gray-300'
                        }`}
                      >
                        <span className="font-medium">{p.name}</span>
                        <span className="text-[10px] text-gray-600 ml-1.5">{SOURCE_LABELS[p.source] || p.source}</span>
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </div>

            {/* Modal footer */}
            <div className="flex items-center justify-end gap-3 p-5 border-t border-gray-700/50">
              <button
                onClick={() => closeSpawnModal()}
                className="px-4 py-2 text-sm text-gray-400 hover:text-gray-200 transition-colors"
              >
                取消
              </button>
              <button
                onClick={handleCreate}
                disabled={!profile.trim() || creating}
                className="flex items-center gap-2 bg-emerald-600 hover:bg-emerald-500 disabled:opacity-40 text-white text-sm font-medium px-5 py-2.5 rounded-lg transition-colors"
              >
                <Play size={14} />
                {creating ? '创建中...' : '创建智能体'}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
