// StepConsole: the run page's right column for one step. A header with the
// step's agent, name and state, four tabs, and Copy:
//
// - Terminal: StepTerminal in its large `console` variant, the live screen
//   while the step runs and the saved transcript after. Watch only.
// - Output: StepOutput, the step's structured output or final answer.
// - Params: the step's params from the workflow file, with its agent,
//   provider and call type. The run's own copy of the spec is not served, so
//   this is the current file, and the tab says so.
// - Events: this step's events with runView's plain labels.
//
// Copy puts the current tab's text on the clipboard. Only the selected tab is
// mounted, so the screen is polled only while Terminal shows. RunDetail keys
// the console by step: a running step opens on Terminal, a settled one on
// Output.

import { useEffect, useId, useRef, useState } from 'react'
import { Clock, Copy, CopyCheck } from 'lucide-react'
import { formatDuration, formatLocalTime, eventOutcome } from './runView'
import { flowStateKey, flowStateView } from './WorkflowFlow'
import { SPIN_CLASS } from './stateCues'
import { StepTerminal } from './StepTerminal'
import { StepOutput } from './StepOutput'
import { isReservedCall } from './workflowYaml'
import { eventsText, stepOutputText, stepParamsText, type LabelledEvent, type RailStep } from './runPage'
import { AgentAvatar, CHIP_TONES, ClockSince, copyText } from './runPageParts'

export type ConsoleTab = 'terminal' | 'output' | 'params' | 'events'

const TABS: { id: ConsoleTab; label: string }[] = [
  { id: 'terminal', label: '终端' },
  { id: 'output', label: '输出' },
  { id: 'params', label: '参数' },
  { id: 'events', label: '事件' },
]

/** Whether the workflow spec could be read for the Params tab. */
export type SpecStatus = 'loading' | 'ready' | 'script' | 'unavailable'

export interface StepConsoleProps {
  runId: string
  step: RailStep
  /** The terminal the Terminal tab reads (runView's stepTerminalId). */
  terminalId: string | null
  runEnded: boolean
  specStatus: SpecStatus
  /** This step's events, labelled over the whole run. */
  events: LabelledEvent[]
}

export function StepConsole({ runId, step, terminalId, runEnded, specStatus, events }: StepConsoleProps) {
  const uid = useId()
  const [tab, setTab] = useState<ConsoleTab>(() => (step.activity === 'running' ? 'terminal' : 'output'))
  const tabRefs = useRef<Partial<Record<ConsoleTab, HTMLButtonElement | null>>>({})
  const [terminalText, setTerminalText] = useState<string | null>(null)
  const [copied, setCopied] = useState<'idle' | 'copied' | 'failed'>('idle')

  useEffect(() => {
    if (copied === 'idle') return
    const timer = setTimeout(() => setCopied('idle'), 2000)
    return () => clearTimeout(timer)
  }, [copied])

  const select = (next: ConsoleTab, focus: boolean) => {
    setTab(next)
    setCopied('idle')
    if (focus) tabRefs.current[next]?.focus()
  }
  const onTabKey = (e: React.KeyboardEvent) => {
    const i = TABS.findIndex(t => t.id === tab)
    let next: number | null = null
    if (e.key === 'ArrowRight') next = (i + 1) % TABS.length
    else if (e.key === 'ArrowLeft') next = (i - 1 + TABS.length) % TABS.length
    else if (e.key === 'Home') next = 0
    else if (e.key === 'End') next = TABS.length - 1
    if (next == null) return
    e.preventDefault()
    select(TABS[next].id, true)
  }

  const copyValue =
    tab === 'terminal'
      ? terminalText
      : tab === 'output'
        ? stepOutputText(step.inspection)
        : tab === 'params'
          ? step.spec
            ? stepParamsText(step.spec)
            : null
          : events.length > 0
            ? eventsText(events)
            : null
  const tabLabel = TABS.find(t => t.id === tab)?.label ?? ''
  const doCopy = async () => {
    if (!copyValue) return
    setCopied((await copyText(copyValue)) ? 'copied' : 'failed')
  }

  return (
    <section aria-label={`步骤 ${step.id}`} className="flex min-h-0 flex-1 flex-col gap-3" data-testid="step-console">
      <header className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <AgentAvatar agent={step.agent} large />
        <h2 className="truncate text-base font-semibold text-white">{step.id}</h2>
        <ConsoleStateChip step={step} runEnded={runEnded} />
        <div
          role="tablist"
          aria-label={`步骤 ${step.id}`}
          className="ml-1 inline-flex rounded-[9px] border border-gray-800 bg-[#0f151d] p-[3px]"
        >
          {TABS.map(t => (
            <button
              key={t.id}
              ref={el => {
                tabRefs.current[t.id] = el
              }}
              type="button"
              role="tab"
              id={`${uid}-tab-${t.id}`}
              aria-selected={tab === t.id}
              aria-controls={`${uid}-panel-${t.id}`}
              tabIndex={tab === t.id ? 0 : -1}
              onClick={() => select(t.id, false)}
              onKeyDown={onTabKey}
              className={`inline-flex items-center gap-1.5 rounded-[7px] px-3 py-1 text-[12.5px] font-medium transition-colors focus:outline-hidden focus-visible:ring-2 focus-visible:ring-blue-500 ${
                tab === t.id ? 'bg-[#18212d] text-white' : 'text-gray-400 hover:text-gray-200'
              }`}
            >
              {t.id === 'terminal' && step.activity === 'running' && (
                <span
                  aria-hidden="true"
                  data-testid="console-live-dot"
                  className="size-[7px] rounded-full bg-emerald-400 shadow-[0_0_0_3px_rgba(52,211,153,0.15)]"
                />
              )}
              {t.label}
            </button>
          ))}
        </div>
        <button
          type="button"
          onClick={doCopy}
          disabled={!copyValue}
          title={copyValue ? `复制${tabLabel}文本` : `${tabLabel}标签页没有可复制的内容`}
          className="ml-auto inline-flex h-7 items-center gap-1.5 rounded-lg border border-gray-700 bg-[#131b25] px-2.5 text-xs font-medium text-gray-200 hover:bg-gray-800 disabled:cursor-not-allowed disabled:opacity-40"
        >
          {copied === 'copied' ? <CopyCheck size={13} aria-hidden="true" /> : <Copy size={13} aria-hidden="true" />}
          {copied === 'copied' ? '已复制' : copied === 'failed' ? '复制失败' : '复制'}
        </button>
        <span aria-live="polite" className="sr-only" data-testid="console-copy-status">
          {copied === 'copied' ? `已复制${tabLabel}文本` : copied === 'failed' ? '复制失败' : ''}
        </span>
      </header>
      <div
        role="tabpanel"
        id={`${uid}-panel-${tab}`}
        aria-labelledby={`${uid}-tab-${tab}`}
        className="flex min-h-0 flex-1 flex-col"
      >
        {tab === 'terminal' && (
          <StepTerminal
            variant="console"
            runId={runId}
            stepId={step.id}
            state={step.state}
            terminalId={terminalId}
            runEnded={runEnded}
            onText={setTerminalText}
          />
        )}
        {tab === 'output' && (
          // The console has room, so the answer is not capped at StepOutput's compact height.
          <div className="min-h-0 flex-1 overflow-auto rounded-xl border border-gray-800 bg-[#0f151d] p-4 [&_pre]:max-h-none">
            <StepOutput step={step.inspection} state={step.state} runEnded={runEnded} />
          </div>
        )}
        {tab === 'params' && <ParamsView step={step} specStatus={specStatus} />}
        {tab === 'events' && <EventsView stepId={step.id} rows={events} />}
      </div>
    </section>
  )
}

function ConsoleStateChip({ step, runEnded }: { step: RailStep; runEnded: boolean }) {
  const key = flowStateKey(step.state)
  const { cue, text } = flowStateView(step.state)
  const running = step.activity === 'running'
  let label: React.ReactNode
  if (running) {
    label = step.since != null ? (
      <>
        {text} · <ClockSince since={step.since} />
      </>
    ) : (
      text
    )
  } else if (step.activity === 'pending') {
    label = runEnded ? '未运行' : '等待中'
  } else if (step.seconds != null && key === 'completed') {
    label = `${text} 用时 ${formatDuration(step.seconds)}`
  } else if (step.seconds != null && key === 'failed') {
    label = `${text} 之后用时 ${formatDuration(step.seconds)}`
  } else {
    label = text
  }
  return (
    <span
      className={`inline-flex h-6 shrink-0 items-center gap-1.5 rounded-full px-2.5 text-xs font-semibold ${CHIP_TONES[key]}`}
      data-testid="console-state"
    >
      <cue.Icon size={13} aria-hidden="true" className={running ? SPIN_CLASS : undefined} />
      {label}
    </span>
  )
}

function Note({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex items-center gap-2 rounded-xl border border-gray-800 bg-[#0f151d] p-4 text-xs text-gray-400" role="status">
      <Clock size={14} className="shrink-0 text-gray-500" aria-hidden="true" />
      <span>{children}</span>
    </div>
  )
}

function ParamsView({ step, specStatus }: { step: RailStep; specStatus: SpecStatus }) {
  const spec = step.spec
  if (!spec) {
    if (specStatus === 'loading') return <Note>正在读取工作流文件…</Note>
    if (specStatus === 'script') {
      return <Note>这是 Python 工作流，步骤参数不在工作流文件里。</Note>
    }
    if (specStatus === 'unavailable') {
      return <Note>工作流文件读取失败，无法显示该步骤的参数。</Note>
    }
    return <Note>当前工作流文件中没有这个步骤。</Note>
  }
  const call = spec.call ?? 'handoff'
  const params = Object.entries(spec.params ?? {})
  return (
    <div className="min-h-0 flex-1 overflow-auto rounded-xl border border-gray-800 bg-[#0f151d] p-4" data-testid="step-params">
      <dl className="grid grid-cols-[7rem_minmax(0,1fr)] gap-x-3 gap-y-2 text-sm">
        <dt className="text-gray-500">智能体</dt>
        <dd className="break-all font-mono text-gray-200">{spec.agent}</dd>
        <dt className="text-gray-500">提供方</dt>
        <dd className="break-all font-mono text-gray-200">{spec.provider}</dd>
        <dt className="text-gray-500">调用类型</dt>
        <dd className="font-mono text-gray-200">
          {call}
          {isReservedCall(call) && <span className="ml-2 font-sans text-xs text-amber-300">尚未实现</span>}
        </dd>
      </dl>
      <h3 className="mt-5 text-[11px] font-semibold uppercase tracking-wider text-gray-500">参数</h3>
      {params.length === 0 ? (
        <p className="mt-2 text-sm text-gray-400">该步骤没有参数。</p>
      ) : (
        <table className="mt-2 w-full text-sm" aria-label={`步骤 ${step.id} 的参数`}>
          <tbody>
            {params.map(([name, value]) => (
              <tr key={name} className="border-t border-gray-800/70 first:border-t-0">
                <th scope="row" className="w-40 py-1.5 pr-3 text-left align-top font-mono font-normal text-gray-400">{name}</th>
                <td className="whitespace-pre-wrap break-all py-1.5 font-mono text-gray-200">{value}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <p className="mt-5 text-xs text-gray-500" data-testid="step-params-source">
        取自当前工作流文件。这次运行可能是从更早的版本启动的。
      </p>
    </div>
  )
}

function EventsView({ stepId, rows }: { stepId: string; rows: LabelledEvent[] }) {
  if (rows.length === 0) return <Note>该步骤暂无事件。</Note>
  return (
    <ol
      aria-label={`步骤 ${stepId} 的事件`}
      className="min-h-0 flex-1 divide-y divide-gray-800/70 overflow-auto rounded-xl border border-gray-800 bg-[#0f151d]"
    >
      {rows.map(row => {
        const outcome = eventOutcome(row.event)
        const badge = outcome ? flowStateView(outcome) : null
        return (
          <li
            key={row.event.seq}
            className="flex items-center gap-3 px-4 py-2 text-xs"
            title={row.event.event_type}
            data-testid={`console-event-${row.event.seq}`}
          >
            <span className="w-24 shrink-0 font-mono tabular-nums text-gray-500">{formatLocalTime(row.event.ts)}</span>
            <span className="min-w-0 truncate text-gray-200">{row.label}</span>
            {badge && (
              <span className={`ml-auto inline-flex shrink-0 items-center gap-1 ${badge.cue.color}`}>
                <badge.cue.Icon size={12} aria-hidden="true" />
                <span>{badge.text}</span>
              </span>
            )}
          </li>
        )
      })}
    </ol>
  )
}
