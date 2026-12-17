// DeleteRunButton — explicit run deletion (#504 / U8, FR-11). A destructive
// action gated behind the reused ConfirmModal, invoking the U7 DELETE endpoint.
// On success it refreshes the run list, clears the selected run, and notifies.
//
// DeleteRunDialog is the confirm on its own, opened by its caller: the run
// page's More menu closes before the dialog opens, so the dialog cannot live
// inside the menu.

import { useState } from 'react'
import { Trash2 } from 'lucide-react'
import { api, type ApiError } from '../../api'
import { useStore } from '../../store'
import { ConfirmModal } from '../ConfirmModal'

interface DeleteRunButtonProps {
  runId: string
  workflowName: string
}

export interface DeleteRunDialogProps extends DeleteRunButtonProps {
  open: boolean
  onClose: () => void
}

export function DeleteRunDialog({ runId, workflowName, open, onClose }: DeleteRunDialogProps) {
  const [loading, setLoading] = useState(false)
  const showSnackbar = useStore(s => s.showSnackbar)
  const fetchWorkflowRuns = useStore(s => s.fetchWorkflowRuns)
  const clearSelectedRun = useStore(s => s.clearSelectedRun)

  const handleConfirm = async () => {
    setLoading(true)
    try {
      await api.deleteWorkflowRun(runId)
      showSnackbar({ type: 'success', message: `Deleted run ${runId.slice(0, 8)}` })
      clearSelectedRun()
      await fetchWorkflowRuns()
      onClose()
    } catch (e) {
      const err = e as ApiError
      showSnackbar({ type: 'error', message: err?.detail || err?.message || 'Failed to delete run' })
    } finally {
      setLoading(false)
    }
  }

  return (
    <ConfirmModal
      open={open}
      title="删除运行"
      message="这会永久删除该次运行及其保留的全部诊断数据。此操作不可撤销。"
      details={[
        { label: 'Run', value: runId },
        { label: 'Workflow', value: workflowName },
      ]}
      confirmLabel="删除"
      variant="danger"
      loading={loading}
      onConfirm={handleConfirm}
      onCancel={onClose}
    />
  )
}

export function DeleteRunButton({ runId, workflowName }: DeleteRunButtonProps) {
  const [open, setOpen] = useState(false)
  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        aria-label="删除这次运行"
        className="inline-flex items-center gap-2 px-3 py-2 text-sm font-medium text-red-300 bg-red-950/40 hover:bg-red-900/50 rounded-lg transition-colors focus:outline-hidden focus:ring-2 focus:ring-red-500"
      >
        <Trash2 size={14} aria-hidden="true" />
        删除运行
      </button>
      <DeleteRunDialog runId={runId} workflowName={workflowName} open={open} onClose={() => setOpen(false)} />
    </>
  )
}
