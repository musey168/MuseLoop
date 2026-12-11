// DeleteWorkflowButton: delete a stored workflow (DELETE /workflows/{name}).
// The confirm button stays disabled until the exact workflow name is typed.

import { useState } from 'react'
import { Trash2 } from 'lucide-react'
import { api, type ApiError } from '../../api'
import { useStore } from '../../store'
import { ConfirmModal } from '../ConfirmModal'

interface DeleteWorkflowButtonProps {
  name: string
  /** Called after the delete succeeds, so the caller can refresh its list. */
  onDeleted?: (name: string) => void
}

export function DeleteWorkflowButton({ name, onDeleted }: DeleteWorkflowButtonProps) {
  const [open, setOpen] = useState(false)
  const [loading, setLoading] = useState(false)
  const showNotice = useStore(s => s.showWorkflowNotice)

  const handleConfirm = async () => {
    if (loading) return
    setLoading(true)
    try {
      await api.deleteWorkflow(name)
      showNotice({ type: 'success', message: `已删除工作流 ${name}` })
      setOpen(false)
      onDeleted?.(name)
    } catch (e) {
      const err = e as ApiError
      showNotice({ type: 'error', message: err?.detail || err?.message || '删除工作流失败' })
    } finally {
      setLoading(false)
    }
  }

  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        aria-label={`删除工作流 ${name}`}
        className="inline-flex items-center gap-1 rounded-lg border border-red-900/60 px-2 py-1 text-xs text-red-300 hover:bg-red-950/40"
      >
        <Trash2 size={13} aria-hidden="true" /> 删除
      </button>
      <ConfirmModal
        open={open}
        title="删除工作流"
        message="这会删除工作流文件并把它从列表中移除，无法撤销。"
        details={[{ label: '工作流', value: name }]}
        confirmLabel="删除"
        variant="danger"
        loading={loading}
        confirmationText={name}
        onConfirm={handleConfirm}
        onCancel={() => setOpen(false)}
      />
    </>
  )
}
