import { useState, useEffect, useRef, useMemo } from 'react'
import { useStore } from '../store'
import { api, TerminalMeta, sessionDescriptionRevision } from '../api'
import { Bot, Zap, Package, Monitor, Terminal as TermIcon, Trash2, Mail, FileText, LogOut, Send, ChevronRight, ChevronDown, Users, Filter, ArrowDownUp } from 'lucide-react'
import { TerminalView } from './TerminalView'
import { ConfirmModal } from './ConfirmModal'
import { InboxPanel } from './InboxPanel'
import { StatusBadge, STATUS_CONFIG } from './StatusBadge'
import { OutputViewer } from './OutputViewer'
import { AgentDescription } from './AgentDescription'
import { FleetStatusCard } from './FleetStatusCard'
import { FleetWorkers } from './FleetWorkers'
import { HealthCard } from './HealthCard'
import { parseServerTime } from '../time'

const STATUS_ORDER = ['PROCESSING', 'IDLE', 'WAITING_USER_ANSWER', 'ERROR', 'COMPLETED', 'UNKNOWN']

function fmtRel(dateStr: string | null | undefined): string | null {
  if (!dateStr) return null
  const d = parseServerTime(dateStr)
  if (isNaN(d.getTime())) return null
  const diff = Math.max(0, Math.floor((Date.now() - d.getTime()) / 1000))
  if (diff < 60) return '刚刚'
  const m = Math.floor(diff / 60)
  if (m < 60) return `${m} 分钟前`
  const h = Math.floor(m / 60)
  const rm = m % 60
  if (h < 24) return rm ? `${h} 小时 ${rm} 分钟前` : `${h} 小时前`
  const days = Math.floor(h / 24)
  const rh = h % 24
  return rh ? `${days} 天 ${rh} 小时前` : `${days} 天前`
}

function fmtAbs(dateStr: string | null | undefined): string | null {
  if (!dateStr) return null
  const d = parseServerTime(dateStr)
  if (isNaN(d.getTime())) return null
  return d.toLocaleString(undefined, { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' })
}

const STATUS_META: Record<string, { label: string; dot: string; text: string; pulse?: boolean }> = Object.fromEntries(
  Object.entries(STATUS_CONFIG).map(([k, v]) => [k, { label: v.label, dot: v.dotClass, text: v.textClass, pulse: v.pulse }])
)
STATUS_META['UNKNOWN'] = { label: '未知', dot: 'bg-gray-500', text: 'text-gray-500' }

const STATUS_ACTIVE_BG: Record<string, string> = {
  PROCESSING: 'bg-blue-900/40 border-blue-500/50 text-blue-300',
  IDLE: 'bg-emerald-900/40 border-emerald-500/50 text-emerald-300',
  WAITING_USER_ANSWER: 'bg-amber-900/40 border-amber-500/50 text-amber-300',
  ERROR: 'bg-red-900/40 border-red-500/50 text-red-300',
  COMPLETED: 'bg-purple-900/40 border-purple-500/50 text-purple-300',
  UNKNOWN: 'bg-gray-800/40 border-gray-500/50 text-gray-300',
}

function StatusSummary({ counts }: { counts: Record<string, number> }) {
  return (
    <div className="flex items-center gap-3 flex-wrap">
      {STATUS_ORDER.filter(s => counts[s] > 0).map(s => {
        const meta = STATUS_META[s]
        return (
          <span key={s} className="flex items-center gap-1 text-xs">
            <span className={`w-1.5 h-1.5 rounded-full ${meta.dot} ${meta.pulse ? 'animate-pulse' : ''}`} />
            <span className={meta.text}>{counts[s]}</span>
            <span className="text-gray-500">{meta.label}</span>
          </span>
        )
      })}
    </div>
  )
}

interface SessionWithTerminals {
  name: string
  status: string
  terminals: TerminalMeta[]
}

interface DashboardHomeProps {
  onNavigate: (tab: string) => void
  /** Opens one agent's read-and-reply screen; its name and id become the target. */
  onOpenAgent?: (terminalId: string) => void
  suspended?: boolean
}

export function DashboardHome({ onNavigate, onOpenAgent, suspended = false }: DashboardHomeProps) {
  const { sessions, terminalStatuses, setTerminalStatus, clearTerminalStatuses, showSnackbar, deleteSession } = useStore()
  const [profileCount, setProfileCount] = useState(0)
  const [sessionData, setSessionData] = useState<SessionWithTerminals[]>([])
  const sessionDataRef = useRef(sessionData)
  sessionDataRef.current = sessionData
  const [expandedSessions, setExpandedSessions] = useState<Set<string>>(new Set())
  const [liveTerminal, setLiveTerminal] = useState<{ id: string; provider?: string; agentProfile?: string | null } | null>(null)
  const [pendingClose, setPendingClose] = useState<TerminalMeta | null>(null)
  const [closingTerminal, setClosingTerminal] = useState<string | null>(null)
  const [inboxTerminalId, setInboxTerminalId] = useState<string | null>(null)
  const [outputTerminalId, setOutputTerminalId] = useState<string | null>(null)
  const [pendingExit, setPendingExit] = useState<TerminalMeta | null>(null)
  const [exitingTerminal, setExitingTerminal] = useState<string | null>(null)
  const [sendInputOpen, setSendInputOpen] = useState<Record<string, boolean>>({})
  const [sendInputValues, setSendInputValues] = useState<Record<string, string>>({})
  const [sendingInput, setSendingInput] = useState<string | null>(null)
  const [agentTypeFilter, setAgentTypeFilter] = useState<string | null>(null)
  const [statusFilter, setStatusFilter] = useState<string | null>(null)
  const [sortOrder, setSortOrder] = useState<'desc' | 'asc'>('desc')
  const [pendingDeleteSession, setPendingDeleteSession] = useState<string | null>(null)
  const [deletingSession, setDeletingSession] = useState(false)
  const seenSessionsRef = useRef<Set<string>>(new Set())

  const totalTerminals = sessionData.reduce((sum, s) => sum + s.terminals.length, 0)

  const allAgentTypes = useMemo(() => {
    const types = new Set<string>()
    sessionData.forEach(s => s.terminals.forEach(t => { types.add(t.agent_profile || 'default') }))
    return [...types].sort()
  }, [sessionData])

  const filteredSessions = useMemo(() => {
    const filtered = sessionData.filter(s =>
      s.terminals.length === 0 || s.terminals.some(t => {
        const matchAgent = !agentTypeFilter || (t.agent_profile || 'default') === agentTypeFilter
        const matchStatus = !statusFilter || (terminalStatuses[t.id] || 'UNKNOWN') === statusFilter
        return matchAgent && matchStatus
      })
    )
    return filtered.sort((a, b) => {
      const latestA = Math.max(...a.terminals.map(t => t.last_active ? parseServerTime(t.last_active).getTime() : 0))
      const latestB = Math.max(...b.terminals.map(t => t.last_active ? parseServerTime(t.last_active).getTime() : 0))
      return sortOrder === 'desc' ? latestB - latestA : latestA - latestB
    })
  }, [sessionData, agentTypeFilter, statusFilter, sortOrder, terminalStatuses])

  const getStatusCounts = (terminals: TerminalMeta[]) => {
    const counts: Record<string, number> = {}
    terminals.forEach(t => {
      const s = terminalStatuses[t.id] || 'UNKNOWN'
      counts[s] = (counts[s] || 0) + 1
    })
    return counts
  }

  // Fetch session details with terminals
  useEffect(() => {
    if (suspended) return
    const fetchAll = async () => {
      try {
        const revision = sessionDescriptionRevision
        const sessionDetails = await Promise.all(
          sessions.map(async s => {
            try {
              const detail = await api.getSession(s.name)
              return { name: s.name, status: s.status, terminals: detail.terminals || [] }
            } catch {
              return sessionDataRef.current.find(session => session.name === s.name) || { name: s.name, status: s.status, terminals: [] }
            }
          })
        )
        if (revision !== sessionDescriptionRevision) { void fetchAll(); return }
        setSessionData(sessionDetails)
        // Auto-expand only newly seen sessions
        const newNames = sessionDetails.map(s => s.name).filter(n => !seenSessionsRef.current.has(n))
        newNames.forEach(n => seenSessionsRef.current.add(n))
        if (newNames.length > 0) {
          setExpandedSessions(prev => {
            const next = new Set(prev)
            newNames.forEach(n => next.add(n))
            return next
          })
        }
      } catch {}
    }
    fetchAll()
    const interval = setInterval(fetchAll, 5000)
    return () => clearInterval(interval)
  }, [sessions.map(s => s.id).join(','), suspended])

  // Poll statuses
  useEffect(() => {
    if (suspended) return
    const allIds = sessionData.flatMap(s => s.terminals.map(t => t.id))
    if (!allIds.length) return
    clearTerminalStatuses(allIds)
    const fetch = () => {
      allIds.forEach(id => {
        api.getTerminalStatus(id)
          .then(status => { if (status) setTerminalStatus(id, status) })
          .catch(() => {})
      })
    }
    fetch()
    const interval = setInterval(fetch, 3000)
    return () => clearInterval(interval)
  }, [sessionData.flatMap(s => s.terminals.map(t => t.id)).join(','), suspended])

  useEffect(() => {
    api.listProfiles().then(p => setProfileCount(p.length)).catch(() => {})
  }, [])

  const handleDeleteTerminal = async () => {
    if (!pendingClose) return
    setClosingTerminal(pendingClose.id)
    try {
      await api.deleteTerminal(pendingClose.id)
      if (liveTerminal?.id === pendingClose.id) setLiveTerminal(null)
      showSnackbar({ type: 'success', message: `终端 ${pendingClose.id} 已关闭` })
    } catch (e: any) {
      showSnackbar({
        type: 'error',
        message: e.detail || e.message || `关闭终端失败`,
      })
    }
    setClosingTerminal(null)
    setPendingClose(null)
  }

  const handleExitTerminal = async () => {
    if (!pendingExit) return
    setExitingTerminal(pendingExit.id)
    try {
      await api.exitTerminal(pendingExit.id)
      showSnackbar({ type: 'success', message: `已发送正常退出` })
    } catch {
      showSnackbar({ type: 'error', message: `发送退出失败` })
    }
    setExitingTerminal(null)
    setPendingExit(null)
  }

  const handleDeleteSession = async () => {
    if (!pendingDeleteSession) return
    setDeletingSession(true)
    try {
      await deleteSession(pendingDeleteSession)
    } catch {}
    setDeletingSession(false)
    setPendingDeleteSession(null)
  }

  const handleSendInput = async (terminalId: string) => {
    const message = (sendInputValues[terminalId] || '').trim()
    if (!message) return
    setSendingInput(terminalId)
    try {
      await api.sendInput(terminalId, message, true)
      setSendInputValues(prev => ({ ...prev, [terminalId]: '' }))
      showSnackbar({ type: 'success', message: '消息已发送' })
    } catch (error) {
      const failure = error as { status?: number; kind?: string }
      showSnackbar({ type: 'error', message: failure.status === 409 && failure.kind === 'terminal_waiting_for_answer'
        ? '智能体正在等待回答：请打开后回复。' : '发送消息失败' })
    }
    setSendingInput(null)
  }

  const toggleSession = (name: string) => {
    setExpandedSessions(prev => {
      const next = new Set(prev)
      if (next.has(name)) next.delete(name)
      else next.add(name)
      return next
    })
  }

  return (
    <div className="space-y-6">
      {/* Stats Row */}
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
        <div className="bg-linear-to-br from-gray-800/80 to-gray-900/80 rounded-xl p-5 border border-gray-700/50">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-lg bg-emerald-900/50 flex items-center justify-center">
              <Users size={20} className="text-emerald-400" />
            </div>
            <div>
              <div className="text-2xl font-bold text-white">{sessions.length}</div>
              <div className="text-xs text-gray-400 uppercase tracking-wide">会话</div>
            </div>
          </div>
        </div>
        <div className="bg-linear-to-br from-gray-800/80 to-gray-900/80 rounded-xl p-5 border border-gray-700/50">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-lg bg-cyan-900/50 flex items-center justify-center">
              <TermIcon size={20} className="text-cyan-400" />
            </div>
            <div>
              <div className="text-2xl font-bold text-white">{totalTerminals}</div>
              <div className="text-xs text-gray-400 uppercase tracking-wide">运行中的智能体</div>
            </div>
          </div>
        </div>
        <button
          onClick={() => onNavigate('profiles')}
          aria-label="打开配置档案标签页"
          className="bg-linear-to-br from-gray-800/80 to-gray-900/80 rounded-xl p-5 border border-gray-700/50 text-left hover:border-blue-500/60 transition-colors cursor-pointer"
        >
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-lg bg-blue-900/50 flex items-center justify-center">
              <Package size={20} className="text-blue-400" />
            </div>
            <div>
              <div className="text-2xl font-bold text-white">{profileCount}</div>
              <div className="text-xs text-gray-400 uppercase tracking-wide">配置档案</div>
            </div>
          </div>
        </button>
      </div>

      {/* Server and fleet */}
      <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
        <HealthCard />
        <FleetStatusCard suspended={suspended} />
      </div>

      {/* Quick Actions */}
      <div className="flex gap-3 flex-wrap">
        <button onClick={() => onNavigate('agents')} className="flex items-center gap-2 bg-emerald-600 hover:bg-emerald-500 text-white text-sm font-medium px-4 py-2.5 rounded-lg transition-colors">
          <Bot size={16} /> 创建智能体
        </button>
        <button onClick={() => onNavigate('flows')} className="flex items-center gap-2 bg-gray-700 hover:bg-gray-600 text-white text-sm font-medium px-4 py-2.5 rounded-lg transition-colors">
          <Zap size={16} /> 管理定时任务
        </button>
      </div>

      {/* Header with sort toggle */}
      <div>
        <div className="flex items-center justify-between">
          <div>
            <h3 className="text-sm font-semibold text-gray-300 uppercase tracking-wide">活跃会话</h3>
            <p className="text-xs text-gray-500 mt-1">
              每个会话都是一个工作区，其中一个或多个 AI 智能体协同运行。
            </p>
          </div>
          <button onClick={() => setSortOrder(o => o === 'desc' ? 'asc' : 'desc')} className="flex items-center gap-1.5 text-xs text-gray-400 hover:text-gray-200 bg-gray-800 hover:bg-gray-700 px-3 py-1.5 rounded-lg transition-colors">
            <ArrowDownUp size={12} />
            {sortOrder === 'desc' ? '最新优先' : '最早优先'}
          </button>
        </div>
      </div>

      {/* Agent type filter */}
      {allAgentTypes.length > 0 && (
        <div className="flex items-center gap-2 flex-wrap">
          <Filter size={12} className="text-gray-500" />
          <button onClick={() => setAgentTypeFilter(null)} className={`text-xs px-2.5 py-1 rounded-full border transition-colors ${!agentTypeFilter ? 'bg-emerald-900/40 border-emerald-500/50 text-emerald-300' : 'border-gray-700 text-gray-400 hover:text-gray-200'}`}>全部</button>
          {allAgentTypes.map(t => (
            <button key={t} onClick={() => setAgentTypeFilter(agentTypeFilter === t ? null : t)} className={`text-xs px-2.5 py-1 rounded-full border transition-colors ${agentTypeFilter === t ? 'bg-emerald-900/40 border-emerald-500/50 text-emerald-300' : 'border-gray-700 text-gray-400 hover:text-gray-200'}`}>{t}</button>
          ))}
        </div>
      )}

      {/* Status filter */}
      <div className="flex items-center gap-2 flex-wrap">
        <Filter size={12} className="text-gray-500" />
        <button onClick={() => setStatusFilter(null)} className={`text-xs px-2.5 py-1 rounded-full border transition-colors ${!statusFilter ? 'bg-gray-700 border-gray-500/50 text-gray-200' : 'border-gray-700 text-gray-400 hover:text-gray-200'}`}>全部状态</button>
        {STATUS_ORDER.map(s => {
          const meta = STATUS_META[s]
          return (
            <button key={s} onClick={() => setStatusFilter(statusFilter === s ? null : s)} className={`flex items-center gap-1.5 text-xs px-2.5 py-1 rounded-full border transition-colors ${statusFilter === s ? STATUS_ACTIVE_BG[s] : 'border-gray-700 text-gray-400 hover:text-gray-200'}`}>
              <span className={`w-1.5 h-1.5 rounded-full ${meta.dot}`} />
              {meta.label}
            </button>
          )
        })}
      </div>

      {/* Sessions */}
      {filteredSessions.length === 0 ? (
        <div className="bg-gray-800/60 border border-gray-700/50 rounded-xl p-8 text-center">
          <Bot size={32} className="mx-auto text-gray-600 mb-3" />
          {sessionData.length === 0 ? (
            <>
              <p className="text-gray-400 text-sm">暂无活跃会话。</p>
              <p className="text-gray-600 text-xs mt-1">到<span className="text-emerald-400 cursor-pointer" onClick={() => onNavigate('agents')}>智能体</span>标签页创建你的第一个智能体。</p>
            </>
          ) : (
            <p className="text-gray-400 text-sm">没有符合当前筛选条件的会话。</p>
          )}
        </div>
      ) : (
        <div className="space-y-3">
          {filteredSessions.map(session => {
            const visibleTerminals = session.terminals.filter(t => {
              const matchAgent = !agentTypeFilter || t.agent_profile === agentTypeFilter
              const matchStatus = !statusFilter || (terminalStatuses[t.id] || 'UNKNOWN') === statusFilter
              return matchAgent && matchStatus
            })
            const statusCounts = getStatusCounts(session.terminals)
            const sortedTerminals = [...visibleTerminals].sort((a, b) => {
              const ta = a.last_active ? parseServerTime(a.last_active).getTime() : 0
              const tb = b.last_active ? parseServerTime(b.last_active).getTime() : 0
              return sortOrder === 'desc' ? tb - ta : ta - tb
            })
            const grouped: Record<string, TerminalMeta[]> = {}
            sortedTerminals.forEach(t => {
              const key = t.agent_profile || 'default'
              ;(grouped[key] ??= []).push(t)
            })
            const typeSummary = Object.entries(
              session.terminals.reduce<Record<string, number>>((acc, t) => {
                const k = t.agent_profile || 'default'
                acc[k] = (acc[k] || 0) + 1
                return acc
              }, {})
            ).sort((a, b) => b[1] - a[1])
            const sessionStart = session.terminals.reduce<string | null>((earliest, t) => {
              if (!t.created_at) return earliest
              if (!earliest) return t.created_at
              return parseServerTime(t.created_at) < parseServerTime(earliest) ? t.created_at : earliest
            }, null)
            const sessionLastActive = session.terminals.reduce<string | null>((latest, t) => {
              if (!t.last_active) return latest
              if (!latest) return t.last_active
              return parseServerTime(t.last_active) > parseServerTime(latest) ? t.last_active : latest
            }, null)

            return (
              <div key={session.name} className="bg-gray-800/60 border border-gray-700/50 rounded-xl overflow-hidden relative">
                {/* Delete session button */}
                <button
                  onClick={(e) => { e.stopPropagation(); setPendingDeleteSession(session.name) }}
                  className="absolute top-3 right-3 p-1.5 text-gray-600 hover:text-red-400 bg-gray-800/80 hover:bg-gray-700 rounded-lg transition-colors z-10"
                  title="删除会话"
                >
                  <Trash2 size={12} />
                </button>

                {/* Session header */}
                <button onClick={() => toggleSession(session.name)} className="w-full text-left p-4 pr-12 hover:bg-gray-800/40 transition-colors">
                  <div className="flex items-center gap-3">
                    {expandedSessions.has(session.name) ? <ChevronDown size={14} className="text-gray-500" /> : <ChevronRight size={14} className="text-gray-500" />}
                    <Users size={14} className="text-emerald-400" />
                    <span className="text-sm font-mono text-gray-200">{session.name}</span>
                    <span className="text-xs text-gray-500">{session.terminals.length} agent{session.terminals.length !== 1 ? 's' : ''}</span>
                  </div>
                  <div className="ml-8 mt-1.5 flex flex-col gap-1">
                    <div className="flex items-center gap-2 flex-wrap">
                      {typeSummary.map(([type, count]) => (
                        <span key={type} className="text-[10px] bg-gray-700/60 text-gray-400 px-1.5 py-0.5 rounded-sm">{type}{count > 1 ? ` ×${count}` : ''}</span>
                      ))}
                    </div>
                    <StatusSummary counts={statusCounts} />
                    <div className="flex items-center gap-3 text-[10px] text-gray-600">
                      {sessionStart && <span title={fmtAbs(sessionStart) || ''}>启动于 {fmtRel(sessionStart)}</span>}
                      {sessionLastActive && <span title={fmtAbs(sessionLastActive) || ''}>活跃于 {fmtRel(sessionLastActive)}</span>}
                    </div>
                  </div>
                </button>

                {/* Terminals grouped by agent type */}
                {expandedSessions.has(session.name) && (
                  <div className="border-t border-gray-700/30 px-4 pb-4 space-y-3 pt-3">
                    {Object.entries(grouped).map(([agentType, terminals]) => (
                      <div key={agentType}>
                        <div className="flex items-center gap-2 mb-2">
                          <Bot size={11} className="text-gray-500" />
                          <span className="text-[10px] font-semibold text-gray-500 uppercase tracking-wider">{agentType}</span>
                          <span className="text-[10px] text-gray-600">({terminals.length})</span>
                        </div>
                        <div className="space-y-1.5">
                          {terminals.map(t => {
                            const relCreated = fmtRel(t.created_at)
                            const relActive = fmtRel(t.last_active)
                            const showActive = relActive && relActive !== relCreated
                            const pendingInboxCount = t.pending_inbox_count ?? 0
                            return (
                              <div key={t.id} className="bg-gray-900/50 border border-gray-700/30 rounded-lg px-3 py-2 space-y-1.5">
                                <div className="flex items-center justify-between max-lg:flex-wrap max-lg:gap-x-2 max-lg:gap-y-1">
                                  <div className="flex items-center gap-2 min-w-0">
                                    <TermIcon size={12} className="text-gray-500 shrink-0" />
                                    {onOpenAgent ? (
                                      // The same two labels as plain text, made one tap target that
                                      // opens the agent. On touch-size screens it is 44 px tall.
                                      <button
                                        type="button"
                                        onClick={() => onOpenAgent(t.id)}
                                        aria-label={`打开 ${t.agent_profile || '默认'} ${t.id}`}
                                        className="flex items-center gap-2 min-w-0 text-left max-lg:min-h-11"
                                      >
                                        <span className="text-xs font-medium text-gray-300 truncate">{t.agent_profile || 'default'}</span>
                                        {t.ephemeral === true && <span className="text-[10px] text-amber-300">临时</span>}
                                        <span className="text-[10px] font-mono text-gray-600 shrink-0">{t.id.slice(0, 8)}</span>
                                      </button>
                                    ) : (
                                      <>
                                        <span className="text-xs font-medium text-gray-300 truncate">{t.agent_profile || 'default'}</span>
                                        {t.ephemeral === true && <span className="text-[10px] text-amber-300">临时</span>}
                                        <span className="text-[10px] font-mono text-gray-600">{t.id.slice(0, 8)}</span>
                                      </>
                                    )}
                                    <StatusBadge status={terminalStatuses[t.id] || null} />
                                    <span className="text-[10px] text-gray-600">{t.provider}</span>
                                  </div>
                                  <div className="flex items-center gap-1 shrink-0">
                                    <button
                                      onClick={() => setInboxTerminalId(t.id)}
                                      className="relative p-1 text-gray-500 hover:text-white bg-gray-800 hover:bg-gray-700 rounded-sm transition-colors"
                                      title="收件箱"
                                      aria-label={pendingInboxCount > 1 ? `收件箱：${pendingInboxCount} 条待处理消息` : '收件箱'}
                                    >
                                      <Mail size={12} />
                                      {pendingInboxCount > 1 && (
                                        <span aria-hidden="true" className="pointer-events-none absolute -top-2.5 -right-1 flex h-4 min-w-4 items-center justify-center whitespace-nowrap rounded-full bg-red-600 px-1 text-[10px] font-semibold leading-none text-white">
                                          {pendingInboxCount}
                                        </span>
                                      )}
                                    </button>
                                    <button onClick={() => setOutputTerminalId(t.id)} className="p-1 text-gray-500 hover:text-white bg-gray-800 hover:bg-gray-700 rounded-sm transition-colors" title="输出"><FileText size={12} /></button>
                                    <button onClick={() => setLiveTerminal({ id: t.id, provider: t.provider, agentProfile: t.agent_profile })} className="flex items-center gap-1 px-2 py-1 bg-emerald-600 hover:bg-emerald-500 text-white text-[10px] font-medium rounded-sm transition-colors"><Monitor size={12} />终端</button>
                                    <button onClick={() => setPendingExit(t)} disabled={exitingTerminal === t.id} className="p-1 text-gray-500 hover:text-amber-400 bg-gray-800 hover:bg-gray-700 rounded-sm transition-colors" title="正常退出"><LogOut size={12} /></button>
                                    <button onClick={() => setPendingClose(t)} disabled={closingTerminal === t.id} className="p-1 text-gray-500 hover:text-red-400 bg-gray-800 hover:bg-gray-700 rounded-sm transition-colors" title="关闭"><Trash2 size={12} /></button>
                                  </div>
                                </div>
                                <AgentDescription id={t.id} description={t.description} onSaved={description => {
                                  setSessionData(current => current.map(session => ({ ...session,
                                    terminals: session.terminals.map(terminal => terminal.id === t.id ? { ...terminal, description } : terminal),
                                  })))
                                  useStore.setState(state => ({ activeSessionDetail: state.activeSessionDetail ? {
                                    ...state.activeSessionDetail,
                                    terminals: state.activeSessionDetail.terminals.map(terminal => terminal.id === t.id ? { ...terminal, description } : terminal),
                                  } : null }))
                                  const revision = sessionDescriptionRevision
                                  void api.getSession(t.tmux_session).then(detail => {
                                    if (revision !== sessionDescriptionRevision) return
                                    setSessionData(current => current.map(session => session.name === t.tmux_session ? { ...session, terminals: detail.terminals } : session))
                                  }).catch(() => {})
                                }} />
                                {/* Timestamps */}
                                <div className="flex items-center gap-3 text-[10px] text-gray-600">
                                  {relCreated && <span title={fmtAbs(t.created_at) || ''}>{relCreated}</span>}
                                  {showActive && <span title={fmtAbs(t.last_active) || ''}>↻ {relActive}</span>}
                                </div>
                                {/* Quick Send */}
                                {!sendInputOpen[t.id] ? (
                                  <button onClick={() => setSendInputOpen(prev => ({ ...prev, [t.id]: true }))} className="text-[10px] text-gray-600 hover:text-gray-300 transition-colors">发消息给智能体...</button>
                                ) : (
                                  <div className="flex items-center gap-1.5">
                                    <input type="text" value={sendInputValues[t.id] || ''} onChange={e => setSendInputValues(prev => ({ ...prev, [t.id]: e.target.value }))} onKeyDown={e => { if (e.key === 'Enter') handleSendInput(t.id) }} placeholder="输入消息..." className="flex-1 bg-gray-900 border border-gray-700 text-gray-200 text-[11px] font-mono rounded-sm px-2 py-1 focus:border-emerald-500 focus:outline-hidden" autoFocus />
                                    <button onClick={() => handleSendInput(t.id)} disabled={sendingInput === t.id || !(sendInputValues[t.id] || '').trim()} className="flex items-center gap-1 px-2 py-1 bg-emerald-600 hover:bg-emerald-500 disabled:opacity-40 text-white text-[10px] font-medium rounded-sm transition-colors"><Send size={10} /></button>
                                  </div>
                                )}
                              </div>
                            )
                          })}
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            )
          })}
        </div>
      )}

      {/* MUSELOOP cluster workers (read-only); collapsed, fetches only when opened. */}
      <FleetWorkers suspended={suspended} />

      {/* Modals */}
      {inboxTerminalId && <InboxPanel terminalId={inboxTerminalId} onClose={() => setInboxTerminalId(null)} />}
      {liveTerminal && (
        <TerminalView terminalId={liveTerminal.id} provider={liveTerminal.provider} agentProfile={liveTerminal.agentProfile} onClose={() => setLiveTerminal(null)} />
      )}
      {outputTerminalId && <OutputViewer terminalId={outputTerminalId} onClose={() => setOutputTerminalId(null)} />}
      <ConfirmModal
        open={!!pendingClose}
        title="关闭终端"
        message="这会终止终端窗口并结束智能体进程。"
        details={pendingClose ? [
          { label: '终端', value: `${pendingClose.agent_profile || 'default'} (${pendingClose.id})` },
          { label: '会话', value: pendingClose.tmux_session },
        ] : []}
        confirmLabel="关闭终端"
        variant="danger"
        loading={!!closingTerminal}
        onConfirm={handleDeleteTerminal}
        onCancel={() => setPendingClose(null)}
      />
      <ConfirmModal
        open={!!pendingExit}
        title="正常退出"
        message="这会发送该提供方的退出命令（如 /exit）。"
        details={pendingExit ? [
          { label: '终端', value: `${pendingExit.agent_profile || 'default'} (${pendingExit.id})` },
          { label: '提供方', value: pendingExit.provider },
        ] : []}
        confirmLabel="发送退出命令"
        variant="warning"
        loading={!!exitingTerminal}
        onConfirm={handleExitTerminal}
        onCancel={() => setPendingExit(null)}
      />
      <ConfirmModal
        open={!!pendingDeleteSession}
        title="删除会话"
        message="这会终止该会话中的所有智能体并删除会话。"
        details={pendingDeleteSession ? [
          { label: '会话', value: pendingDeleteSession },
        ] : []}
        confirmLabel="删除会话"
        variant="danger"
        loading={deletingSession}
        onConfirm={handleDeleteSession}
        onCancel={() => setPendingDeleteSession(null)}
      />
    </div>
  )
}
