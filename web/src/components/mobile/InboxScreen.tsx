import { useEffect, useRef, useState } from 'react'
import { Mail, ChevronRight } from 'lucide-react'
import { api, type TerminalMeta } from '../../api'
import { useStore } from '../../store'
import { usePoller } from '../../hooks/usePoller'

// The phone Inbox: one list of every running agent with its pending inbox
// count, busiest first. Tapping a row opens the agent detail.
// It refreshes every 10 s while the page is
// visible, and not at all while it is hidden.

const REFRESH_MS = 10_000

interface Row {
  terminal: TerminalMeta
  session: string
  pending: number
}

function pendingLabel(n: number): string {
  if (n === 0) return '没有待处理消息'
  return `${n} 条待处理消息`
}

export function InboxScreen({ onOpenAgent }: { onOpenAgent: (id: string) => void }) {
  const sessions = useStore(s => s.sessions)
  const connected = useStore(s => s.connected)
  const sessionsFetchAttempted = useStore(s => s.sessionsFetchAttempted)
  const [rows, setRows] = useState<Row[] | null>(null)
  const [failed, setFailed] = useState(0)
  const [loadedKey, setLoadedKey] = useState<string | null>(null)
  const revision = useRef(0)
  const sessionsKey = sessions.map(s => s.name).join('\n')

  const load = async () => {
    const mine = ++revision.current
    const key = sessionsKey
    const results = await Promise.allSettled(sessions.map(s => api.getSession(s.name)))
    if (mine !== revision.current) return
    const next: Row[] = []
    let errors = 0
    results.forEach((r, i) => {
      if (r.status === 'rejected') { errors += 1; return }
      for (const t of r.value.terminals || []) {
        next.push({ terminal: t, session: sessions[i].name, pending: t.pending_inbox_count ?? 0 })
      }
    })
    next.sort((a, b) => b.pending - a.pending
      || a.session.localeCompare(b.session)
      || (a.terminal.agent_profile || '').localeCompare(b.terminal.agent_profile || ''))
    setRows(next)
    setFailed(errors)
    setLoadedKey(key)
    if (errors > 0) throw new Error('部分会话读取失败')
  }

  const { refresh } = usePoller(load, REFRESH_MS)

  // A new or closed session refreshes the list at once; the first load is the poll's.
  const firstKey = useRef(true)
  useEffect(() => {
    if (firstKey.current) { firstKey.current = false; return }
    setRows(previous => previous?.length === 0 ? null : previous)
    refresh()
  }, [sessionsKey])

  const loading = rows === null
  const totalFailure = loadedKey === sessionsKey && !loading && sessions.length > 0 && failed === sessions.length
  const empty = sessions.length === 0 || (!loading && rows.length === 0 && failed === 0)

  return (
    <div className="space-y-3">
      <p className="text-sm text-gray-400">每个智能体等待的消息。点按智能体可阅读并回复。</p>
      {!loading && loadedKey === sessionsKey && failed > 0 && (
        <p role="status" className="text-sm text-amber-300">
          {totalFailure ? '读取智能体失败，稍后会自动重试。' : `有 ${failed} 个会话读取失败，其余照常显示。`}
        </p>
      )}
      {sessions.length === 0 && !connected && sessionsFetchAttempted ? (
        <p role="status" className="text-sm text-amber-300">加载智能体失败，稍后会自动重试。</p>
      ) : sessions.length === 0 && !connected ? (
        <p className="text-sm text-gray-500">加载中…</p>
      ) : loading && sessions.length > 0 ? (
        <p className="text-sm text-gray-500">加载中…</p>
      ) : totalFailure ? null : empty ? (
        <p className="text-sm text-gray-500">当前没有运行中的智能体。</p>
      ) : rows === null ? (
        <p className="text-sm text-gray-500">加载中…</p>
      ) : (
        <ul aria-label="智能体收件箱" className="divide-y divide-gray-800 overflow-hidden rounded-xl border border-gray-800 bg-gray-900/60">
          {rows.map(({ terminal: t, session, pending }) => {
            const profile = t.agent_profile || 'default'
            return (
              <li key={t.id}>
                <button
                  type="button"
                  aria-label={`${session} 里的 ${profile}：${pendingLabel(pending)}`}
                  onClick={() => onOpenAgent(t.id)}
                  className="flex w-full min-h-14 items-center gap-3 px-4 py-3 text-left active:bg-gray-800"
                >
                  <Mail size={18} className={pending > 0 ? 'shrink-0 text-emerald-400' : 'shrink-0 text-gray-600'} aria-hidden="true" />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-base font-medium text-gray-200">{profile}</span>
                    <span className="block truncate text-sm text-gray-500">
                      {session} · <span className="font-mono">{t.id}</span>
                    </span>
                  </span>
                  {pending > 0 ? (
                    <span aria-hidden="true" className="shrink-0 rounded-full bg-emerald-600 px-2 py-0.5 text-sm font-semibold text-white">{pending}</span>
                  ) : (
                    <span aria-hidden="true" className="shrink-0 text-sm text-gray-600">0</span>
                  )}
                  <ChevronRight size={18} className="shrink-0 text-gray-600" aria-hidden="true" />
                </button>
              </li>
            )
          })}
        </ul>
      )}
    </div>
  )
}
