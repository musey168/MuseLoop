import { useEffect, useRef, useState } from 'react'
import { Send } from 'lucide-react'
import { api, errorDetailText, type ApiError } from '../../api'

// The bar under an agent's output: type a message and send it. While the agent
// waits for an answer (status WAITING_USER_ANSWER), it becomes an answer bar
// with quick replies: only server-approved choices use the /answer route,
// and keys a phone keyboard lacks (Enter, Esc, arrows) use the guarded route too.
//
// The field is 16 px so iOS does not zoom on focus, every control is at least
// 44 px, and an unsent draft is kept per agent for the browser session.

export const draftKey = (terminalId: string) => `museloop.draft.${terminalId}`

function readDraft(terminalId: string): string {
  try { return sessionStorage.getItem(draftKey(terminalId)) ?? '' } catch { return '' }
}

function writeDraft(terminalId: string, text: string) {
  try {
    if (text) sessionStorage.setItem(draftKey(terminalId), text)
    else sessionStorage.removeItem(draftKey(terminalId))
  } catch { /* private mode: the draft lives only in memory */ }
}

// Text answers, as the label shown and the text sent.
const ANSWERS: { label: string; name: string; text: string }[] = [
  { label: 'y', name: '回复 y', text: 'y' },
  { label: 'n', name: '回复 n', text: 'n' },
  { label: 'p', name: '回复 p', text: 'p' },
  { label: '批准一次', name: '批准一次', text: 'o' },
]

// tmux key names that POST /answer accepts: Enter, Escape, Up, Down.
const KEYS: { label: string; name: string; key: string }[] = [
  { label: 'Enter', name: '按下 Enter', key: 'Enter' },
  { label: 'Esc', name: '按下 Esc', key: 'Escape' },
  { label: '↑', name: '按下 ↑', key: 'Up' },
  { label: '↓', name: '按下 ↓', key: 'Down' },
]

const CHIP = 'shrink-0 min-h-11 min-w-11 rounded-lg bg-gray-800 px-3 text-base font-medium text-gray-100 active:bg-gray-700 disabled:opacity-50'

interface MessageBarProps {
  terminalId: string
  /** True while the agent waits for an answer: offer quick replies. */
  waiting: boolean
  statusGeneration?: number | null
  statusReadAt?: number | null
  statusReadStartedAt?: number | null
  /** Called after anything was delivered. */
  onSent?: () => void
  onWaiting?: () => void
  onOpenLiveTerminal?: () => void
}

export function MessageBar({ terminalId, waiting, statusGeneration, statusReadAt, statusReadStartedAt, onSent, onWaiting, onOpenLiveTerminal }: MessageBarProps) {
  const [text, setText] = useState(() => readDraft(terminalId))
  const [sending, setSending] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [menuMoved, setMenuMoved] = useState(false)
  const [answeredGeneration, setAnsweredGeneration] = useState<number | null>(null)
  const [answeredAt, setAnsweredAt] = useState<number | null>(null)
  const [options, setOptions] = useState<string[]>([])
  const [promptBinding, setPromptBinding] = useState<{ prompt_digest: string; server_run_id: string } | null>(null)
  const [optionsFailed, setOptionsFailed] = useState(false)
  const [optionsRetry, setOptionsRetry] = useState(0)
  const shownFor = useRef(terminalId)

  useEffect(() => {
    if (!waiting || statusGeneration == null) { setOptions([]); setPromptBinding(null); setOptionsFailed(false); return }
    let cancelled = false
    setOptions([])
    setPromptBinding(null)
    setOptionsFailed(false)
    api.getPromptOptions(terminalId).then(result => {
      if (!cancelled) {
        setOptions(result.answers)
        setPromptBinding(result.prompt_digest && result.server_run_id
          ? { prompt_digest: result.prompt_digest, server_run_id: result.server_run_id } : null)
        setOptionsFailed(false)
      }
    }).catch(() => { if (!cancelled) setOptionsFailed(true) })
    return () => { cancelled = true }
  }, [terminalId, waiting, statusGeneration, optionsRetry])

  useEffect(() => {
    if (shownFor.current === terminalId) return
    shownFor.current = terminalId
    setText(readDraft(terminalId))
    setError(null)
    setMenuMoved(false)
    setAnsweredGeneration(null)
    setAnsweredAt(null)
  }, [terminalId])

  useEffect(() => { setMenuMoved(false) }, [terminalId, waiting, statusGeneration])

  const recordAnswer = (generation: number) => {
    setAnsweredGeneration(generation)
    setAnsweredAt(Date.now())
  }

  const change = (next: string) => {
    setText(next)
    writeDraft(terminalId, next)
  }

  const deliver = async (action: () => Promise<unknown>, clearsField: boolean) => {
    setSending(true)
    setError(null)
    setMenuMoved(false)
    try {
      await action()
      if (clearsField) change('')
      onSent?.()
    } catch (e) {
      const err = e as ApiError
      if (err.status === 409 && err.kind === 'terminal_waiting_for_answer') {
        setError('智能体正在等待回答：请在下方或实时终端中回复。')
        onWaiting?.()
        return
      }
      if (err.status === 409 && errorDetailText(err) === '可见的提示内容已变化') {
        setError('可见的提示内容已变化，请确认提示词后再点按。')
        setOptionsRetry(attempt => attempt + 1)
        return
      }
      if (err.status === 422 && err.kind === 'unsupported_prompt_answer') {
        setError(`这个回答对当前提示词不可用。可接受的回答：${options.join('、') || '无'}；其它回答请到实时终端里输入。`)
        return
      }
      if (err.status === 422 && err.kind === 'hermes_numbered_answer_unavailable') {
        setError(errorDetailText(err) || err.message)
        return
      }
      const prefix = err.name === 'AbortError' || err.name === 'TypeError' || (err.status ?? 0) >= 500
        ? '投递结果不确定，请先查看终端再重试' : '发送失败'
      setError(`${prefix}: ${errorDetailText(err) || err.message || '未知错误'}`)
    } finally {
      setSending(false)
    }
  }

  const send = () => {
    const message = text.trim()
    if (!message || sending) return
    if (waiting && (statusGeneration == null || optionsFailed || options.length === 0)) return
    void deliver(async () => {
      if (waiting) {
        await api.answerPrompt(terminalId, { answer: message, ...(promptBinding ?? {}) }, statusGeneration!)
        recordAnswer(statusGeneration!)
      } else {
        await api.sendInput(terminalId, message, true)
      }
    }, true)
  }

  const label = waiting ? '给智能体的回答' : '发给智能体的消息'
  const answeredSameGeneration = waiting && statusGeneration != null && answeredGeneration === statusGeneration
  const answeredPromptOpen = answeredSameGeneration && answeredAt != null && statusReadAt != null
    && statusReadStartedAt != null && statusReadAt >= statusReadStartedAt
    && statusReadStartedAt - answeredAt >= 6_000
  const menuHint = waiting && !optionsFailed && (statusGeneration == null || options.length === 0)

  return (
    <div className="shrink-0 border-t border-gray-800 bg-gray-900 px-3 pt-2 pb-[max(0.5rem,env(safe-area-inset-bottom))]">
      {waiting && statusGeneration != null && answeredGeneration !== statusGeneration && (
        <div role="group" aria-label="快捷回复" className="-mx-3 mb-2 flex flex-nowrap gap-2 overflow-x-auto overscroll-x-contain px-3">
          {ANSWERS.filter(a => options.includes(a.text)).map(a => (
            <button key={a.name} type="button" aria-label={a.name} disabled={sending} className={CHIP}
              onClick={() => void deliver(async () => {
                await api.answerPrompt(terminalId, { answer: a.text, ...(promptBinding ?? {}) }, statusGeneration)
                recordAnswer(statusGeneration)
              }, false)}>
              {a.label}
            </button>
          ))}
          {KEYS.map(k => (
            <button key={k.name} type="button" aria-label={k.name} disabled={sending || optionsFailed || promptBinding == null} className={`${CHIP} text-gray-300`}
              onClick={() => void deliver(async () => {
                await api.answerPrompt(terminalId, { key: k.key, ...(promptBinding ?? {}) }, statusGeneration)
                if (k.key === 'Up' || k.key === 'Down') {
                  setMenuMoved(true)
                  setOptionsRetry(attempt => attempt + 1)
                } else recordAnswer(statusGeneration)
              }, false)}>
              {k.label}
            </button>
          ))}
        </div>
      )}
      {error && <p role="alert" className="mb-2 text-sm text-red-300">{error}</p>}
      {menuMoved && <p role="status" className="mb-2 text-sm text-gray-300">菜单位置已移动，请确认后再按 Enter。</p>}
      {waiting && optionsFailed && <div role="alert" className="mb-2 flex min-h-11 items-center gap-2 text-sm text-amber-300">
        <span>快捷回复加载失败。请重试后再用手机回答。</span>
        <button type="button" onClick={() => setOptionsRetry(attempt => attempt + 1)} className={CHIP}>重试加载快捷回复</button>
      </div>}
      {answeredSameGeneration ? <div role="status" className="flex min-h-11 flex-wrap items-center gap-2 text-sm text-gray-300">
        {answeredPromptOpen ? <>
          <span>提示词仍未关闭：请打开实时终端。</span>
          <button type="button" onClick={onOpenLiveTerminal} className={CHIP}>打开实时终端</button>
        </> : '回答已发送，等待智能体处理。'}
      </div> : waiting && statusGeneration == null ? <p className="min-h-11 text-sm text-gray-300">这个后端不支持在手机上回答，请打开实时终端。</p> : menuHint ? <p className="min-h-11 text-sm text-gray-300">这个提示词还没有快捷回复。如果它是菜单，用方向键加 Enter，或按 Esc；否则请打开实时终端。</p> : <div className="flex items-center gap-2">
        <input
          type="text"
          aria-label={label}
          value={text}
          onChange={e => change(e.target.value)}
          onKeyDown={e => {
            if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) {
              e.preventDefault()
              send()
            }
          }}
          enterKeyHint="send"
          autoComplete="off"
          placeholder={waiting ? '输入回答…' : '给智能体发消息…'}
          className="min-h-11 min-w-0 flex-1 rounded-lg border border-gray-700 bg-gray-950 px-3 text-base text-gray-100 placeholder-gray-500 focus:border-emerald-500 focus:outline-hidden"
        />
        <button
          type="button"
          aria-label="发送"
          onClick={send}
          disabled={sending || !text.trim() || (waiting && optionsFailed)}
          className="flex min-h-11 min-w-11 items-center justify-center rounded-lg bg-emerald-600 px-3 text-white active:bg-emerald-500 disabled:opacity-40"
        >
          <Send size={18} aria-hidden="true" />
        </button>
      </div>}
    </div>
  )
}
