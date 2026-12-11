// FlowModal — a workflow's flow diagram in a large dialog. Two modes:
//
// - What if: pick a value for each decision and see which steps would run.
// - Run history: pick one of the recent runs and see the path it took.
//
// Hover or focus a step for a card with its agent, condition and prompt; click it
// to keep the card open. Drag to pan, scroll to zoom, Fit to see it all. Escape,
// the close button or the backdrop closes it, and focus goes back to the opener.

import { useEffect, useLayoutEffect, useMemo, useRef, useState, type RefObject } from 'react'
import { Maximize2, Minus, Plus, X } from 'lucide-react'
import { api, type RunInspection, type RunSummaryRow, type WorkflowEvent } from '../../api'
import { FlowDiagram, flowLayout } from './FlowDiagram'
import {
  conditionWords,
  onPath,
  PASS_THROUGH_REASONS,
  runStates,
  whatIfPath,
  type FlowModel,
  type FlowState,
} from './flowModel'
import { formatAgo } from './libraryModel'
import { runCue } from './stateCues'
import { shortRunId, skipReason } from './runPage'

/** How many recent runs the history strip offers. */
export const FLOW_RUNS = 5
/** The most event pages read for one run's skip reasons. */
const MAX_EVENT_PAGES = 20

/**
 * The steps a run skipped and still passed on through: those whose latest
 * `step.skipped` reason is a false guard or a skipped answer. Read from the
 * run's events, since a step row does not say why it was skipped.
 */
async function passedSteps(runId: string, insp: RunInspection): Promise<Set<string>> {
  const skipped = insp.steps.filter(s => s.state === 'skipped').map(s => s.id)
  if (skipped.length === 0) return new Set()
  const events: WorkflowEvent[] = []
  let after: number | undefined
  for (let page = 0; page < MAX_EVENT_PAGES; page++) {
    const batch = await api.getWorkflowRunEvents(runId, after)
    events.push(...batch.events)
    if (batch.next_after_seq == null) break
    after = batch.next_after_seq
  }
  return new Set(skipped.filter(id => PASS_THROUGH_REASONS.has(skipReason(events, id) ?? '')))
}
const MIN_ZOOM = 0.3
const MAX_ZOOM = 2

interface FlowModalProps {
  name: string
  kind: string
  model: FlowModel
  /** The workflow's runs, newest first. */
  runs: RunSummaryRow[]
  onClose: () => void
  onOpenRun: (runId: string) => void
  returnFocusRef?: RefObject<HTMLElement | null>
}

const BADGE: Record<FlowState, { text: string; cls: string }> = {
  run: { text: '已运行', cls: 'bg-emerald-500/15 text-emerald-300' },
  fail: { text: '失败', cls: 'bg-red-500/15 text-red-300' },
  skip: { text: '已跳过', cls: 'bg-gray-800 text-gray-400' },
  none: { text: '未到达', cls: 'bg-gray-800 text-gray-500' },
}

const BAR: Record<FlowState, string> = { run: 'bg-emerald-500', fail: 'bg-red-400', skip: 'bg-gray-700', none: 'bg-gray-800' }

export function FlowModal({ name, kind, model, runs, onClose, onOpenRun, returnFocusRef }: FlowModalProps) {
  const recent = runs.slice(0, FLOW_RUNS)
  const [mode, setMode] = useState<'whatif' | 'history'>('whatif')
  const [tried, setTried] = useState<Record<string, string | null>>(() =>
    Object.fromEntries(model.variables.map(v => [v.key, v.choices[0]?.value ?? null])),
  )
  const [runId, setRunId] = useState<string | null>(recent[0]?.run_id ?? null)
  const [inspections, setInspections] = useState<Record<string, RunInspection>>({})
  const [hover, setHover] = useState<string | null>(null)
  const [pinned, setPinned] = useState<string | null>(null)

  // Read the recent runs' step states once, for the strip and the history overlay.
  useEffect(() => {
    let cancelled = false
    for (const r of recent) {
      api.inspectWorkflowRun(r.run_id)
        .then(i => { if (!cancelled) setInspections(prev => ({ ...prev, [r.run_id]: i })) })
        .catch(() => { /* the run's bar stays grey */ })
    }
    return () => { cancelled = true }
  }, [recent.map(r => r.run_id).join(',')])

  // Run history: the steps the shown run skipped on a false guard, read once per run.
  // Until they load, or if the read fails, those steps draw as off the path.
  const [passedByRun, setPassedByRun] = useState<Record<string, Set<string>>>({})
  const shownInspection = mode === 'history' && runId ? inspections[runId] : undefined
  useEffect(() => {
    if (!runId || !shownInspection || passedByRun[runId]) return
    let cancelled = false
    passedSteps(runId, shownInspection)
      .then(passed => { if (!cancelled) setPassedByRun(prev => ({ ...prev, [runId]: passed })) })
      .catch(() => { /* drawn without them */ })
    return () => { cancelled = true }
  }, [runId, shownInspection])

  const { states, passed, taken } = useMemo<{ states: Record<string, FlowState>; passed: Set<string>; taken?: Record<string, number> }>(() => {
    if (mode === 'whatif') return whatIfPath(model, tried)
    const insp = runId ? inspections[runId] : undefined
    return { states: insp ? runStates(insp.steps) : {}, passed: (runId && passedByRun[runId]) || new Set() }
  }, [mode, model, tried, runId, inspections, passedByRun])
  // Run history reads each decision's taken case from the path; What if knows it.
  const path = useMemo(() => onPath(model, states, passed, taken), [model, states, passed, taken])

  // Escape closes; focus the close button on open and give focus back on close.
  const closeRef = useRef<HTMLButtonElement>(null)
  useEffect(() => {
    closeRef.current?.focus()
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') { e.stopPropagation(); onClose() } }
    window.addEventListener('keydown', onKey)
    const opener = returnFocusRef?.current
    return () => {
      window.removeEventListener('keydown', onKey)
      opener?.focus()
    }
  }, [])

  // Pan and zoom.
  const canvasRef = useRef<HTMLDivElement>(null)
  const layout = useMemo(() => flowLayout(model), [model])
  const [view, setView] = useState({ scale: 1, x: 0, y: 0 })
  const fit = () => {
    const el = canvasRef.current
    if (!el) return
    const w = el.clientWidth || 1200
    const h = el.clientHeight || 600
    const scale = Math.max(MIN_ZOOM, Math.min(1.2, (w - 40) / layout.width, (h - 40) / layout.height))
    setView({ scale, x: (w - layout.width * scale) / 2, y: (h - layout.height * scale) / 2 })
  }
  useLayoutEffect(fit, [layout])
  const zoomBy = (factor: number, cx?: number, cy?: number) =>
    setView(v => {
      const el = canvasRef.current
      const px = cx ?? (el ? el.clientWidth / 2 : 0)
      const py = cy ?? (el ? el.clientHeight / 2 : 0)
      const scale = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, v.scale * factor))
      const k = scale / v.scale
      return { scale, x: px - (px - v.x) * k, y: py - (py - v.y) * k }
    })
  useEffect(() => {
    const el = canvasRef.current
    if (!el) return
    const onWheel = (e: WheelEvent) => {
      e.preventDefault()
      const r = el.getBoundingClientRect()
      zoomBy(e.deltaY < 0 ? 1.1 : 1 / 1.1, e.clientX - r.left, e.clientY - r.top)
    }
    el.addEventListener('wheel', onWheel, { passive: false })
    return () => el.removeEventListener('wheel', onWheel)
  }, [])
  const drag = useRef<{ x: number; y: number; vx: number; vy: number } | null>(null)

  const cardId = pinned ?? hover
  const cardStep = cardId ? model.steps[cardId] : undefined
  const cardNode = cardId ? model.nodes.find(n => n.kind === 'step' && n.id === cardId) : undefined
  const cardGuard = cardNode && cardNode.kind === 'step' ? cardNode.guard : null
  /** The decision that can send the run to this step, and the case that does. */
  const routeTo = (id: string) => {
    for (const d of model.decisions) {
      const index = d.cases.findIndex(c => c.target === id)
      if (index >= 0) return { decision: d, kase: d.cases[index] }
    }
    return null
  }
  const selectedRun = recent.find(r => r.run_id === runId) ?? null

  return (
    // z-[60]: above the Workflows message bar (z-[55]), which sits over the other
    // dialogs on purpose but would cover this one's canvas.
    <div className="fixed inset-0 z-[60] flex items-center justify-center p-6" role="dialog" aria-modal="true" aria-label={`${name} 的流程`}>
      <div className="absolute inset-0 bg-black/70" onClick={onClose} data-testid="flow-backdrop" />
      <div className="relative flex h-full max-h-[56rem] w-full max-w-[96rem] flex-col overflow-hidden rounded-2xl border border-gray-700 bg-[#0d131d] shadow-2xl">
        <header className="flex flex-wrap items-center gap-3 border-b border-gray-800 px-5 py-3">
          <h2 className="text-lg font-bold text-white">{name}</h2>
          <span className="rounded-md bg-gray-800 px-1.5 py-0.5 font-mono text-[11px] text-gray-400">{kind}</span>
          <span className="text-xs text-gray-500">
            Flow · {model.order.length} step{model.order.length === 1 ? '' : 's'} · {model.decisions.length} decision{model.decisions.length === 1 ? '' : 's'}
          </span>
          <span className="flex-1" />
          <div role="group" aria-label="流程视图模式" className="inline-flex overflow-hidden rounded-lg border border-gray-700 text-xs">
            {(['whatif', 'history'] as const).map(m => (
              <button
                key={m}
                type="button"
                aria-pressed={mode === m}
                disabled={m === 'history' && recent.length === 0}
                onClick={() => setMode(m)}
                className={`px-3 py-1.5 disabled:opacity-40 ${mode === m ? 'bg-gray-800 text-gray-100' : 'text-gray-400 hover:text-gray-200'}`}
              >
                {m === 'whatif' ? '假设推演' : '运行历史'}
              </button>
            ))}
          </div>
          {mode === 'whatif' && model.variables.map(v => (
            <div key={v.key} role="group" aria-label={`为 ${v.field} 试一个值`} className="flex items-center gap-1.5">
              <span className="font-mono text-xs text-gray-400">{v.field} =</span>
              {v.choices.map(c => {
                const on = tried[v.key] === c.value
                return (
                  <button
                    key={c.label}
                    type="button"
                    aria-pressed={on}
                    onClick={() => setTried(t => ({ ...t, [v.key]: c.value }))}
                    className={`rounded-lg border px-2.5 py-1 font-mono text-xs ${
                      on ? 'border-emerald-600/60 bg-emerald-900/30 text-emerald-200' : 'border-gray-700 text-gray-300 hover:bg-gray-800'
                    }`}
                  >
                    {c.label}
                  </button>
                )
              })}
            </div>
          ))}
          {mode === 'history' && selectedRun && (
            <span className="text-xs text-gray-400">
              显示 <span className="font-mono text-gray-200">{shortRunId(selectedRun.run_id)}</span>{' '}
              <span className={runCue(selectedRun.state).color}>{runCue(selectedRun.state).label}</span>
            </span>
          )}
          <button ref={closeRef} type="button" onClick={onClose} aria-label="关闭流程图" className="ml-1 rounded p-1 text-gray-400 hover:text-gray-200">
            <X size={18} aria-hidden="true" />
          </button>
        </header>

        <div
          ref={canvasRef}
          className="relative min-h-0 flex-1 cursor-grab overflow-hidden bg-[#0a0f17] [background-image:radial-gradient(#1b2433_1px,transparent_1.2px)] [background-size:22px_22px] active:cursor-grabbing"
          onPointerDown={e => {
            if ((e.target as HTMLElement).closest('button')) return
            drag.current = { x: e.clientX, y: e.clientY, vx: view.x, vy: view.y }
          }}
          onPointerMove={e => {
            const d = drag.current
            if (d) setView(v => ({ ...v, x: d.vx + e.clientX - d.x, y: d.vy + e.clientY - d.y }))
          }}
          onPointerUp={() => { drag.current = null }}
          onPointerLeave={() => { drag.current = null }}
          data-testid="flow-canvas"
        >
          <p className="pointer-events-none absolute left-4 top-3 z-10 text-[11.5px] text-gray-500">
            {mode === 'whatif' ? '选择一个取值，看哪些步骤会执行。' : '所选运行实际走过的路径。'} Hover a step for details. Drag to pan, scroll to zoom.
          </p>
          {model.order.length === 0 ? (
            <p className="flex h-full items-center justify-center text-sm text-gray-500">该工作流没有可绘制的步骤。</p>
          ) : (
            <div className="absolute left-0 top-0 origin-top-left" style={{ transform: `translate(${view.x}px, ${view.y}px) scale(${view.scale})` }}>
              <FlowDiagram
                model={model}
                states={states}
                path={path}
                selected={pinned}
                onNodeClick={id => setPinned(p => (p === id ? null : id))}
                onNodeHover={setHover}
                badge={id => {
                  const st = states[id]
                  if (!st) return null
                  const b = mode === 'whatif' && st !== 'fail' ? { ...BADGE[st], text: st === 'run' ? '将运行' : '将被跳过' } : BADGE[st]
                  return <span className={`rounded-full px-1.5 py-px text-[10px] normal-case tracking-normal ${b.cls}`}>{b.text}</span>
                }}
              >
              </FlowDiagram>
            </div>
          )}
          {cardId && cardStep && (() => {
            const route = routeTo(cardId)
            const params = Object.keys(cardStep.params ?? {})
            return (
              <div
                role="tooltip"
                data-testid="flow-card"
                className="pointer-events-none absolute right-4 top-10 z-20 w-80 rounded-xl border border-gray-700 bg-[#0f1622] p-3 text-xs shadow-2xl"
              >
                <div className="flex items-baseline gap-2">
                  <span className="font-mono text-sm font-semibold text-gray-100">{cardId}</span>
                  <span className="ml-auto truncate text-gray-500">{cardStep.agent} · {cardStep.provider}</span>
                </div>
                {cardGuard && (
                  <p className="mt-1.5 text-gray-400">
                    运行条件：<span className="font-mono text-gray-200">{conditionWords(cardGuard)}</span>
                    <span className="text-gray-500">（来自 {cardGuard.stepId}）</span>
                  </p>
                )}
                {route && (
                  <p className="mt-1.5 text-gray-400">
                    当 <span className="font-mono text-gray-200">{route.decision.stepId}</span> 判定为{' '}
                    <span className="font-mono text-gray-200">{route.kase.label}</span> 时到达
                  </p>
                )}
                {cardStep.prompt && <p className="mt-1.5 line-clamp-4 whitespace-pre-line text-gray-300">{cardStep.prompt}</p>}
                <p className="mt-1.5 text-gray-500">
                  {params.length ? `${params.length} 个参数：${params.join(', ')}` : '无参数'}
                  {' · '}
                  {cardStep.on_failure === 'continue' ? '失败后继续' : '失败即终止运行'}
                </p>
                {pinned === cardId && <p className="mt-1.5 text-[11px] text-gray-600">已固定。再次点击该步骤可取消固定。</p>}
              </div>
            )
          })()}
          <div className="absolute bottom-3 left-4 z-10 flex gap-4 rounded-lg border border-gray-800 bg-[#0d131d]/90 px-3 py-1.5 text-[11.5px] text-gray-400">
            <span className="text-emerald-300">━ {mode === 'whatif' ? '将运行' : '已运行'}</span>
            <span>┅ 已跳过</span>
            {mode === 'history' && <span className="text-red-300">▮ 失败</span>}
          </div>
          <div className="absolute bottom-3 right-4 z-10 flex flex-col overflow-hidden rounded-lg border border-gray-700 bg-[#0f1622] text-gray-300">
            <button type="button" aria-label="放大" onClick={() => zoomBy(1.2)} className="grid h-8 w-8 place-items-center border-b border-gray-800 hover:bg-gray-800"><Plus size={14} aria-hidden="true" /></button>
            <button type="button" aria-label="缩小" onClick={() => zoomBy(1 / 1.2)} className="grid h-8 w-8 place-items-center border-b border-gray-800 hover:bg-gray-800"><Minus size={14} aria-hidden="true" /></button>
            <button type="button" aria-label="适应窗口" onClick={fit} className="grid h-8 w-8 place-items-center hover:bg-gray-800"><Maximize2 size={13} aria-hidden="true" /></button>
          </div>
        </div>

        <footer className="flex flex-wrap items-center gap-2.5 border-t border-gray-800 bg-[#0f141d] px-5 py-3">
          <span className="mr-1 text-[11px] font-semibold uppercase tracking-wider text-gray-500">最近运行</span>
          {recent.length === 0 ? (
            <span className="text-xs text-gray-500">该工作流还没有运行过。</span>
          ) : (
            recent.map(r => {
              const insp = inspections[r.run_id]
              const st = insp ? runStates(insp.steps) : null
              const on = mode === 'history' && r.run_id === runId
              const cue = runCue(r.state)
              return (
                <button
                  key={r.run_id}
                  type="button"
                  aria-pressed={on}
                  aria-label={`显示运行 ${shortRunId(r.run_id)} 的路径，${cue.label}`}
                  onClick={() => { setRunId(r.run_id); setMode('history') }}
                  data-testid={`flow-run-${r.run_id}`}
                  className={`min-w-[10rem] rounded-lg border px-2.5 py-1.5 text-left text-xs ${on ? 'border-sky-500/60 bg-sky-950/30' : 'border-gray-700 hover:bg-gray-800/50'}`}
                >
                  <span className="flex items-center gap-2">
                    <span className={cue.color}>● {cue.label}</span>
                    <span className="text-gray-500">{formatAgo(r.started_at)}</span>
                  </span>
                  <span className="mt-1.5 flex gap-1" aria-hidden="true">
                    {model.order.map(id => (
                      <span key={id} className={`h-1.5 w-6 rounded-full ${st ? BAR[st[id] ?? 'none'] : 'bg-gray-800'}`} />
                    ))}
                  </span>
                </button>
              )
            })
          )}
          {mode === 'history' && selectedRun && (
            <button
              type="button"
              onClick={() => onOpenRun(selectedRun.run_id)}
              className="ml-auto rounded-lg border border-gray-700 px-2.5 py-1.5 text-xs text-gray-200 hover:bg-gray-800"
            >
              打开此运行 ↗
            </button>
          )}
        </footer>
      </div>
    </div>
  )
}
